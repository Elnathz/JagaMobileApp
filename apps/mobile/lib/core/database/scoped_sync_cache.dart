import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import '../errors/app_failure.dart';
import '../models/models.dart';
import '../network/sync_api.dart';
import '../security/device_key_store.dart';
import 'jaga_database.dart';

/// Encrypted projections and the checkpoint used to request the next page.
/// A checkpoint is usable only by the session and namespace that installed it.
class ScopedSyncCache {
  ScopedSyncCache(this._db, this._secrets);

  final JagaDatabase _db;
  final SecretKeyStore _secrets;
  final _cipher = AesGcm.with256bits();

  Future<ScopedSyncSnapshot?> read(SessionState session) async {
    final row = await _row(session);
    if (!_matchesSession(session, row)) {
      return null;
    }
    return row;
  }

  Future<({DateTime? asOfUtc, Map<String, Object?> projections})?>
  readProjections(SessionState session) async {
    final row = await read(session);
    if (row == null) return null;
    final meta = await _meta(session);
    final projections = await _decrypt(session, row);
    return (
      asOfUtc: meta?.lastPullSuccessUtc ?? meta?.serverTimeAnchorUtc,
      projections: projections,
    );
  }

  Stream<({DateTime? asOfUtc, Map<String, Object?> projections})?>
  watchProjections(SessionState session) {
    final accountId = session.accountId;
    if (accountId == null) {
      return Stream<
        ({DateTime? asOfUtc, Map<String, Object?> projections})?
      >.value(null);
    }
    return (_db.select(_db.scopedSyncSnapshots)..where(
          (t) =>
              t.accountId.equals(accountId) &
              t.mode.equals(session.appMode.wireName),
        ))
        .watchSingleOrNull()
        .asyncMap((row) async {
          if (!_matchesSession(session, row)) return null;
          final meta = await _meta(session);
          final projections = await _decrypt(session, row!);
          return (
            asOfUtc: meta?.lastPullSuccessUtc ?? meta?.serverTimeAnchorUtc,
            projections: projections,
          );
        });
  }

  bool _matchesSession(SessionState session, ScopedSyncSnapshot? row) =>
      row != null &&
      row.dataMode == session.dataMode.wireName &&
      row.communityId == session.communityId &&
      row.scopeEpoch == session.scopeEpoch;

  Future<void> install(
    SessionState session,
    SyncBootstrap bootstrap, {
    required void Function() assertCurrent,
  }) {
    return _db.transaction(() async {
      assertCurrent();
      final row = await _row(session);
      final meta = await _meta(session);
      if (meta != null &&
          (meta.communityId != session.communityId ||
              meta.scopeEpoch != session.scopeEpoch ||
              (row != null && row.dataMode != session.dataMode.wireName))) {
        await purge(session.accountId!);
      }
      final prior = await read(session);
      if (prior != null &&
          (prior.epoch > bootstrap.epoch ||
              (prior.epoch == bootstrap.epoch &&
                  prior.lastSequence > bootstrap.lastSequence))) {
        throw AppFailure.conflict(
          code: 'STALE_BOOTSTRAP',
          userMessage: 'Snapshot lebih lama dari data yang sudah tersimpan.',
        );
      }
      final currentMeta = await _meta(session);
      await _db.outboxDao.commitBootstrapAtomic(
        accountId: session.accountId!,
        mode: session.appMode.wireName,
        communityId: session.communityId!,
        expectedPriorScopeEpoch: currentMeta?.scopeEpoch,
        newScopeEpoch: session.scopeEpoch,
        nextCursor: bootstrap.snapshot.cursor,
        expectedOriginDataMode: session.dataMode.wireName,
        applyProjections: () async {
          await _write(
            session,
            epoch: bootstrap.epoch,
            lastSequence: bootstrap.lastSequence,
            cursor: bootstrap.snapshot.cursor,
            projections: bootstrap.projections,
          );
          assertCurrent();
          return bootstrap.lastSequence;
        },
      );
      assertCurrent();
    });
  }

  Future<void> apply(
    SessionState session,
    ScopedSyncSnapshot prior,
    SyncPullPage page, {
    required void Function() assertCurrent,
  }) {
    return _db.transaction(() async {
      assertCurrent();
      await _db.outboxDao.commitRegularPullAtomic(
        accountId: session.accountId!,
        mode: session.appMode.wireName,
        expectedCommunityId: session.communityId!,
        expectedScopeEpoch: session.scopeEpoch,
        expectedPriorCursor: prior.cursor,
        nextCursor: page.nextCursor,
        expectedOriginDataMode: session.dataMode.wireName,
        applyProjections: () async {
          final current = await read(session);
          if (current == null ||
              current.cursor != prior.cursor ||
              current.epoch != prior.epoch ||
              current.lastSequence != prior.lastSequence) {
            throw AppFailure.conflict(
              code: 'STALE_PULL_CURSOR',
              userMessage:
                  'Sinkronisasi sudah berjalan dari cursor yang lebih baru.',
            );
          }
          final projections = await _decrypt(session, current);
          if (page.changes.isEmpty && page.nextCursor == prior.cursor) {
            assertCurrent();
            return null;
          }
          for (final change in page.changes) {
            final entity = change.entity;
            final kind = change.entityKind;
            final id = change.entityId;
            final compound = syncProjectionHasCompoundId(kind);
            final operationId = compound ? change.scopeOperationId : null;
            if ((compound || kind == 'stay') &&
                change.scopeOperationId == null) {
              throw AppFailure.malformedPayload();
            }
            final key = syncProjectionKey(kind, id, operationId);
            if (change.operation == 'delete' || entity == null) {
              projections.remove(key);
              continue;
            }
            if (entity[syncProjectionIdField(kind)] != id ||
                ((compound || kind == 'stay') &&
                    entity['operation_id'] != change.scopeOperationId)) {
              throw AppFailure.malformedPayload();
            }
            projections[key] = entity;
          }
          await _write(
            session,
            epoch: page.epoch,
            lastSequence: page.lastSequence,
            cursor: page.nextCursor,
            projections: projections,
          );
          assertCurrent();
          return page.changes.isEmpty ? null : page.lastSequence;
        },
      );
      assertCurrent();
    });
  }

  Future<void> resetCheckpoint(SessionState session) => _db.outboxDao
      .resetPullCheckpoint(session.accountId!, mode: session.appMode.wireName);

  Future<void> purge(String accountId) =>
      _db.outboxDao.purgePrivateCachePreserveOutbox(accountId);

  Future<ScopedSyncSnapshot?> _row(SessionState session) =>
      (_db.select(_db.scopedSyncSnapshots)..where(
            (t) =>
                t.accountId.equals(session.accountId!) &
                t.mode.equals(session.appMode.wireName),
          ))
          .getSingleOrNull();

  Future<SyncMeta?> _meta(SessionState session) =>
      (_db.select(_db.syncMetas)..where(
            (t) =>
                t.accountId.equals(session.accountId!) &
                t.mode.equals(session.appMode.wireName),
          ))
          .getSingleOrNull();

  List<int> _context(
    SessionState session,
    String cursor,
    int epoch,
    int lastSequence,
  ) => utf8.encode(
    jsonEncode([
      session.accountId,
      session.membershipId,
      session.communityId,
      session.dataMode.wireName,
      session.appMode.wireName,
      session.scopeEpoch,
      cursor,
      epoch,
      lastSequence,
    ]),
  );

  Future<void> _write(
    SessionState session, {
    required int epoch,
    required int lastSequence,
    required String cursor,
    required Map<String, Object?> projections,
  }) async {
    final secret = await _loadKey(session, create: true);
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(projections)),
      secretKey: secret,
      aad: _context(session, cursor, epoch, lastSequence),
    );
    await _db
        .into(_db.scopedSyncSnapshots)
        .insertOnConflictUpdate(
          ScopedSyncSnapshotsCompanion.insert(
            accountId: session.accountId!,
            communityId: session.communityId!,
            mode: session.appMode.wireName,
            dataMode: session.dataMode.wireName,
            scopeEpoch: session.scopeEpoch,
            epoch: epoch,
            lastSequence: lastSequence,
            cursor: cursor,
            encryptedProjections: Uint8List.fromList(box.concatenation()),
          ),
        );
  }

  Future<Map<String, Object?>> _decrypt(
    SessionState session,
    ScopedSyncSnapshot row,
  ) async {
    try {
      final bytes = await _cipher.decrypt(
        SecretBox.fromConcatenation(
          row.encryptedProjections,
          nonceLength: _cipher.nonceLength,
          macLength: _cipher.macAlgorithm.macLength,
        ),
        secretKey: await _loadKey(session, create: false),
        aad: _context(session, row.cursor, row.epoch, row.lastSequence),
      );
      return Map<String, Object?>.from(jsonDecode(utf8.decode(bytes)) as Map);
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw AppFailure.storageFailure(
        userMessage:
            'Cache privat gagal diverifikasi. Muat ulang data dari server.',
      );
    }
  }

  Future<SecretKey> _loadKey(
    SessionState session, {
    required bool create,
    String purpose = 'scoped-projections',
  }) async {
    final keyName =
        'jaga.$purpose.aes256.v1.'
        '${session.dataMode.wireName}.${session.accountId}';
    try {
      final encoded = await _secrets.read(keyName);
      if (encoded != null) {
        final bytes = base64Decode(encoded);
        if (bytes.length == 32) return SecretKey(bytes);
      } else if (create) {
        final key = await _cipher.newSecretKey();
        await _secrets.write(keyName, base64Encode(await key.extractBytes()));
        return key;
      }
    } catch (_) {
      throw AppFailure.storageFailure();
    }
    throw AppFailure.storageFailure();
  }

  Future<String> sealRoadPhoto(
    SessionState session,
    String draftId,
    String photo,
  ) async {
    final box = await _cipher.encrypt(
      utf8.encode(photo),
      secretKey: await _loadKey(session, create: true, purpose: 'road-photos'),
      aad: _roadPhotoContext(session, draftId),
    );
    return base64Encode(box.concatenation());
  }

  Future<String> openRoadPhoto(
    SessionState session,
    String draftId,
    String value,
  ) async {
    try {
      final bytes = await _cipher.decrypt(
        SecretBox.fromConcatenation(
          base64Decode(value),
          nonceLength: _cipher.nonceLength,
          macLength: _cipher.macAlgorithm.macLength,
        ),
        secretKey: await _loadKey(
          session,
          create: false,
          purpose: 'road-photos',
        ),
        aad: _roadPhotoContext(session, draftId),
      );
      return utf8.decode(bytes);
    } catch (_) {
      throw AppFailure.storageFailure(
        userMessage: 'Foto yang tersimpan belum bisa dibuka.',
      );
    }
  }

  List<int> _roadPhotoContext(SessionState session, String draftId) =>
      utf8.encode(
        jsonEncode([
          session.accountId,
          session.communityId,
          session.dataMode.wireName,
          session.appMode.wireName,
          draftId,
        ]),
      );
}
