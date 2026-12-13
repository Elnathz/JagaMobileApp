import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../crypto/jaga2_codec.dart';
import '../crypto/jcs_canonicalizer.dart';
import '../database/jaga_database.dart';
import '../errors/app_failure.dart';
import '../models/models.dart';
import '../network/auth_api.dart';
import '../network/auth_session_client.dart';
import '../network/sync_api.dart';

class HttpOutbox {
  HttpOutbox(this._db);

  static const _uuid = Uuid();
  static final _uuidShape = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  final JagaDatabase _db;
  final _jitter = Random();

  Future<EventLocalReceipt> enqueue({
    required SessionState session,
    required AuthSessionClient auth,
    required void Function() assertCurrent,
    required Jaga2EventType type,
    required SubjectKind subjectKind,
    required String subjectId,
    required Map<String, Object?> payload,
    String? cycleId,
    String? reportVersionId,
    String? operationId,
    String? journalId,
    int? expectedVersion,
  }) async {
    assertCurrent();
    final identity = await auth.signingIdentity(session);
    final eventId = _uuid.v4();
    final ids = [
      session.accountId!,
      session.communityId!,
      subjectId,
      identity.deviceId,
      identity.keyId,
      identity.leaseId,
      ?cycleId,
      ?reportVersionId,
      ?operationId,
      ?journalId,
      if (payload['task_id'] case final String taskId) taskId,
      if (payload['site_id'] case final String siteId) siteId,
    ];
    if (ids.any((id) => !_uuidShape.hasMatch(id))) {
      throw AppFailure.validation(
        code: 'INVALID_EVENT_CONTEXT',
        userMessage: 'Identitas untuk mencatat tindakan belum lengkap.',
      );
    }

    final body = Uint8List.fromList(
      JcsCanonicalizer.canonicalizeToBytes({
        'schema_version': 2,
        'event_id': eventId,
        'type': type.wireName,
        'community_id': session.communityId!,
        'mode': session.appMode.wireName,
        'cycle_id': ?cycleId,
        'report_version_id': ?reportVersionId,
        'operation_id': ?operationId,
        'journal_id': ?journalId,
        'subject_kind': subjectKind.wireName,
        'subject_id': subjectId,
        'actor_id': session.accountId!,
        'device_id': identity.deviceId,
        'key_id': identity.keyId,
        'lease_id': identity.leaseId,
        'occurred_at': identity.occurredAtUtc.toIso8601String(),
        'expected_version': ?expectedVersion,
        'payload': payload,
      }),
    );
    final signature = await Jaga2Codec.signEventBytes(
      keyPair: identity.key.keyPair,
      canonicalBodyBytes: body,
    );
    final hash = Jaga2Codec.sha256Hex(body);
    final now = identity.occurredAtUtc;
    await _db.transaction(() async {
      assertCurrent();
      await _db.outboxDao.enqueueEventAtomic(
        event: OutboxEventsCompanion.insert(
          eventId: eventId,
          accountId: session.accountId!,
          communityId: session.communityId!,
          mode: session.appMode.wireName,
          type: type.wireName,
          subjectKind: subjectKind.wireName,
          subjectId: subjectId,
          actorId: session.accountId!,
          deviceId: identity.deviceId,
          keyId: identity.keyId,
          leaseId: identity.leaseId,
          origin: 'direct',
          originDataMode: Value(session.dataMode.wireName),
          originScopeEpoch: Value(session.scopeEpoch),
          canonicalBodyBytes: body,
          signatureBytes: signature,
          bodySha256Hex: hash,
          status: OutboxStatus.pending.name,
          localCreatedAtUtc: now,
        ),
        overlay: LocalOverlaysCompanion.insert(
          eventId: eventId,
          accountId: session.accountId!,
          mode: session.appMode.wireName,
          entityKind: subjectKind.wireName,
          entityId: subjectId,
          projectedStatus: 'PENDING',
          createdAtUtc: now,
        ),
      );
      assertCurrent();
    });
    return EventLocalReceipt(
      eventId: eventId,
      type: type,
      status: OutboxStatus.pending,
      savedAtUtc: now,
      bodySha256Hex: hash,
    );
  }

  Future<Map<String, int>> counts(SessionState session) async {
    if (session.accountId == null || session.communityId == null) return {};
    final table = _db.outboxEvents;
    final total = countAll();
    final query = _db.selectOnly(table)
      ..addColumns([table.status, total])
      ..where(_scope(table, session))
      ..groupBy([table.status]);
    return {
      for (final row in await query.get())
        row.read(table.status)!: row.read(total)!,
    };
  }

  Future<({int accepted, int duplicate, int conflict, int rejected})> push({
    required SessionState session,
    required AuthSessionClient auth,
    required SyncApi api,
    required void Function() assertCurrent,
  }) async {
    var accepted = 0;
    var duplicate = 0;
    var conflict = 0;
    var rejected = 0;
    for (var attempt = 0; attempt < 8; attempt++) {
      assertCurrent();
      final table = _db.outboxEvents;
      final queue =
          await (_db.select(table)
                ..where(
                  (t) =>
                      _scope(t, session) &
                      t.originScopeEpoch.equals(session.scopeEpoch) &
                      ((t.origin.equals('direct') &
                              t.actorId.equals(session.accountId!) &
                              t.status.equals(OutboxStatus.pending.name)) |
                          (t.origin.equals('relay') &
                              t.status.equals(OutboxStatus.relayed.name))),
                )
                // Drift stores DateTime at second precision. SQLite's rowid keeps
                // committed enqueue order for actions recorded in the same second.
                ..orderBy([
                  (t) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
                ]))
              .get();
      if (queue.isEmpty) break;

      var batch = <OutboxEvent>[];
      SyncSubmissionResult? result;
      try {
        result = await auth.scopedRequest(session, (identity) async {
          if (identity.deviceId == null || identity.keyId == null) return null;
          final now = DateTime.now().toUtc();
          final tasks = <String>{};
          batch = [];
          for (final event in queue) {
            if (event.origin == 'direct' &&
                (event.deviceId != identity.deviceId ||
                    event.keyId != identity.keyId)) {
              continue;
            }
            if (event.nextRetryAtUtc?.isAfter(now) ?? false) break;
            if (event.subjectKind == SubjectKind.task.wireName &&
                !tasks.add(event.subjectId)) {
              break;
            }
            batch.add(event);
            if (batch.length == 25) break;
          }
          if (batch.isEmpty) return null;
          assertCurrent();
          return api.submitEvents(
            events: batch
                .map(
                  (row) => SignedEventEnvelope(
                    eventId: row.eventId,
                    bodySha256Hex: row.bodySha256Hex,
                    canonicalBodyBytes: row.canonicalBodyBytes,
                    signatureBytes: row.signatureBytes,
                  ),
                )
                .toList(growable: false),
            accessToken: identity.accessToken,
            expectedDataMode: session.dataMode,
            expectedScopeEpoch: session.scopeEpoch,
          );
        });
      } on AppFailure catch (failure) {
        if (failure.isRetryable && batch.isNotEmpty) {
          await _db.transaction(() async {
            assertCurrent();
            for (final event in batch) {
              await _db.outboxDao.deferHttpRetry(
                event,
                errorCode: failure.code,
                nextRetryAtUtc: _retryAt(event.retryCount, failure.retryAfter),
              );
            }
            assertCurrent();
          });
        }
        rethrow;
      }
      if (result == null) break;
      final receipts = result.receipts;
      await _db.transaction(() async {
        assertCurrent();
        for (var i = 0; i < receipts.length; i++) {
          final receipt = receipts[i];
          await _db.outboxDao.applyServerReceiptAtomic(
            receipt: EventReceiptsCompanion.insert(
              eventId: receipt.eventId,
              bodySha256Hex: receipt.bodySha256Hex,
              result: receipt.result,
              applied: receipt.applied,
              code: receipt.code,
              serverReceivedAtUtc: receipt.serverReceivedAtUtc,
              changeSeq: Value(receipt.changeSeq),
              resourceVersion: Value(receipt.resourceVersion),
            ),
            errorCode: receipt.result == 'accepted' ? null : receipt.code,
            nextRetryAtUtc: receipt.result == 'retryable'
                ? _retryAt(batch[i].retryCount, null)
                : null,
          );
        }
        assertCurrent();
      });

      for (final receipt in receipts) {
        if (receipt.duplicate) duplicate++;
        switch (receipt.result) {
          case 'accepted':
            if (!receipt.duplicate) accepted++;
          case 'conflict':
            conflict++;
          case 'rejected':
            rejected++;
        }
      }
      if (receipts.any((receipt) => receipt.result == 'retryable')) break;
    }
    return (
      accepted: accepted,
      duplicate: duplicate,
      conflict: conflict,
      rejected: rejected,
    );
  }

  Stream<List<EventLocalReceipt>> watchReceipts(SessionState session) {
    if (session.accountId == null || session.communityId == null) {
      return Stream<List<EventLocalReceipt>>.value(const <EventLocalReceipt>[]);
    }
    final table = _db.outboxEvents;
    return (_db.select(table)
          ..where((t) => _scope(t, session))
          ..orderBy([
            (t) => OrderingTerm.desc(const CustomExpression<int>('rowid')),
          ]))
        .watch()
        .map(
          (rows) => rows
              .map((row) {
                final type = Jaga2EventType.values
                    .where((t) => t.wireName == row.type)
                    .firstOrNull;
                final status = OutboxStatus.values
                    .where((s) => s.name == row.status)
                    .firstOrNull;
                if (type == null || status == null) return null;
                return EventLocalReceipt(
                  eventId: row.eventId,
                  type: type,
                  status: status,
                  savedAtUtc: row.localCreatedAtUtc,
                  bodySha256Hex: row.bodySha256Hex,
                );
              })
              .whereType<EventLocalReceipt>()
              .toList(growable: false),
        );
  }

  Future<String> exportQr(SessionState session, String eventId) async {
    final table = _db.outboxEvents;
    final row =
        await (_db.select(table)..where(
              (t) =>
                  _scope(t, session) &
                  t.eventId.equals(eventId) &
                  t.origin.equals('direct') &
                  t.status.isIn([
                    OutboxStatus.pending.name,
                    OutboxStatus.relayed.name,
                  ]),
            ))
            .getSingleOrNull();
    if (row == null) throw AppFailure.notFound();
    return Jaga2Codec.encodeQr(
      canonicalBodyBytes: row.canonicalBodyBytes,
      signatureBytes: row.signatureBytes,
    );
  }

  Future<void> refreshTrustRoster(
    SessionState session,
    AuthSessionClient auth,
    AuthApi authApi,
  ) async {
    final accountId = session.accountId;
    final communityId = session.communityId;
    if (accountId == null || communityId == null) return;
    final roster = await auth.scopedRequest(
      session,
      (identity) => authApi.fetchTrust(accessToken: identity.accessToken),
    );
    await _db.outboxDao.replaceTrustRoster(
      accountId: accountId,
      communityId: communityId,
      rosterVersion: roster.rosterVersion,
      devices: [
        for (final d in roster.devices)
          if (d.leaseExpiresAtUtc != null)
            (
              deviceId: d.deviceId,
              keyId: d.keyId,
              accountId: d.accountId,
              role: d.role,
              publicKeyB64: d.publicKeyB64,
              leaseExpiresAtUtc: d.leaseExpiresAtUtc!,
            ),
      ],
    );
  }

  Future<QrPreview> inspectQr(SessionState session, String rawEnvelope) async {
    final parsed = await _parseAndVerifyQr(session, rawEnvelope);
    return parsed.preview;
  }

  Future<RelayReceipt> importQr(
    SessionState session,
    QrPreview preview, {
    required void Function() assertCurrent,
  }) async {
    assertCurrent();
    final parsed = await _parseAndVerifyQr(session, preview.rawEnvelope);
    if (!parsed.preview.signatureVerifiedLocally) {
      throw AppFailure.forbidden(
        code: 'QR_UNTRUSTED_OR_INVALID',
        userMessage:
            'Tanda tangan QR belum terverifikasi atau lease perangkat pengirim tidak aktif.',
      );
    }
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      assertCurrent();
      await _db.outboxDao.enqueueEventAtomic(
        event: OutboxEventsCompanion.insert(
          eventId: parsed.preview.eventId,
          accountId: session.accountId!,
          communityId: session.communityId!,
          mode: session.appMode.wireName,
          type: parsed.preview.type.wireName,
          subjectKind: parsed.subjectKind,
          subjectId: parsed.preview.subjectId,
          actorId: parsed.preview.actorId,
          deviceId: parsed.deviceId,
          keyId: parsed.keyId,
          leaseId: parsed.leaseId,
          origin: 'relay',
          originDataMode: Value(session.dataMode.wireName),
          originScopeEpoch: Value(session.scopeEpoch),
          canonicalBodyBytes: parsed.decoded.canonicalBodyBytes,
          signatureBytes: parsed.decoded.signatureBytes,
          bodySha256Hex: parsed.decoded.bodySha256Hex,
          status: OutboxStatus.relayed.name,
          localCreatedAtUtc: parsed.preview.occurredAtUtc,
        ),
        overlay: LocalOverlaysCompanion.insert(
          eventId: parsed.preview.eventId,
          accountId: session.accountId!,
          mode: session.appMode.wireName,
          entityKind: parsed.subjectKind,
          entityId: parsed.preview.subjectId,
          projectedStatus: 'RELAYED',
          createdAtUtc: now,
        ),
      );
      assertCurrent();
    });
    return RelayReceipt(
      eventId: parsed.preview.eventId,
      status: OutboxStatus.relayed,
      importedAtUtc: now,
      wasDuplicate: parsed.preview.isDuplicateLocally,
    );
  }

  Future<
    ({
      QrPreview preview,
      DecodedJaga2Envelope decoded,
      String deviceId,
      String keyId,
      String leaseId,
      String subjectKind,
    })
  >
  _parseAndVerifyQr(SessionState session, String rawEnvelope) async {
    final decoded = Jaga2Codec.decodeQr(rawEnvelope);
    final body = JcsCanonicalizer.decodeStrictCanonicalObject(
      decoded.canonicalBodyBytes,
    );
    if (body['schema_version'] != 2) {
      throw AppFailure.malformedPayload();
    }
    String uuidField(String key) {
      final value = body[key];
      if (value is! String || !_uuidShape.hasMatch(value)) {
        throw AppFailure.malformedPayload();
      }
      return value;
    }

    final eventId = uuidField('event_id');
    final communityId = uuidField('community_id');
    if (communityId != session.communityId) {
      throw AppFailure.forbidden(
        code: 'COMMUNITY_MISMATCH',
        userMessage: 'Event QR bukan untuk komunitas sesi aktif.',
      );
    }
    final mode = body['mode'];
    if (mode != session.appMode.wireName) {
      throw AppFailure.forbidden(
        code: 'MODE_MISMATCH',
        userMessage: 'Mode QR berbeda dengan mode aplikasi yang sedang dibuka.',
      );
    }
    final actorId = uuidField('actor_id');
    final deviceId = uuidField('device_id');
    final keyId = uuidField('key_id');
    final leaseId = uuidField('lease_id');
    final subjectId = uuidField('subject_id');
    final subjectKind = body['subject_kind'];
    final typeWire = body['type'];
    final occurredRaw = body['occurred_at'];
    if (subjectKind is! String ||
        subjectKind.isEmpty ||
        typeWire is! String ||
        occurredRaw is! String) {
      throw AppFailure.malformedPayload();
    }
    final type = Jaga2EventType.values
        .where((t) => t.wireName == typeWire)
        .firstOrNull;
    final occurredAtUtc = DateTime.tryParse(occurredRaw)?.toUtc();
    if (type == null || occurredAtUtc == null) {
      throw AppFailure.malformedPayload();
    }

    final duplicate =
        await (_db.select(
          _db.outboxEvents,
        )..where((t) => t.eventId.equals(eventId))).getSingleOrNull() !=
        null;

    final trusted = await _db.outboxDao.findTrustedDevice(
      accountId: session.accountId!,
      communityId: session.communityId!,
      deviceId: deviceId,
      keyId: keyId,
      actorId: actorId,
    );

    var verified = false;
    if (trusted != null && !trusted.leaseExpiresAtUtc.isBefore(occurredAtUtc)) {
      verified = await Jaga2Codec.verifyEventSignature(
        publicKeyBytes: Jaga2Codec.decodeBase64UrlNoPad(trusted.publicKeyB64),
        canonicalBodyBytes: decoded.canonicalBodyBytes,
        signatureBytes: decoded.signatureBytes,
      );
    }

    return (
      preview: QrPreview(
        rawEnvelope: rawEnvelope,
        eventId: eventId,
        type: type,
        subjectId: subjectId,
        actorId: actorId,
        occurredAtUtc: occurredAtUtc,
        bodySha256Hex: decoded.bodySha256Hex,
        signatureVerifiedLocally: verified,
        isDuplicateLocally: duplicate,
      ),
      decoded: decoded,
      deviceId: deviceId,
      keyId: keyId,
      leaseId: leaseId,
      subjectKind: subjectKind,
    );
  }

  Expression<bool> _scope($OutboxEventsTable table, SessionState session) =>
      table.accountId.equals(session.accountId!) &
      table.communityId.equals(session.communityId!) &
      table.mode.equals(session.appMode.wireName) &
      table.originDataMode.equals(session.dataMode.wireName);

  DateTime _retryAt(int priorAttempts, Duration? retryAfter) {
    final milliseconds = 1000 * (1 << priorAttempts.clamp(0, 6));
    final delay = Duration(milliseconds: milliseconds + _jitter.nextInt(500));
    return DateTime.now().toUtc().add(
      retryAfter != null && retryAfter > delay ? retryAfter : delay,
    );
  }
}
