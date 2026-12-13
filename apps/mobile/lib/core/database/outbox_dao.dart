import 'package:drift/drift.dart';

import '../errors/app_failure.dart';
import '../models/sync_event_models.dart';
import 'jaga_database.dart';
import 'tables.dart';

part 'outbox_dao.g.dart';

/// Atomic persistence operations for the JAGA2 outbox, overlays, receipts,
/// and scope-revocation cache purging (WBS 1.07).
@DriftAccessor(
  tables: [
    SessionMetas,
    OutboxEvents,
    EventReceipts,
    LocalOverlays,
    ScopedCycles,
    ScopedOperations,
    ScopedHouseholds,
    ScopedResidents,
    ScopedTasks,
    ScopedHelpRequests,
    TrustRosters,
    SyncMetas,
    ScopedSyncSnapshots,
    InboxItems,
  ],
)
class OutboxDao extends DatabaseAccessor<JagaDatabase> with _$OutboxDaoMixin {
  OutboxDao(super.attachedDatabase);

  static const Set<String> _validModes = <String>{'operational', 'drill'};

  void _assertValidMode(String mode) {
    if (!_validModes.contains(mode)) {
      throw AppFailure.validation(
        code: 'INVALID_MODE',
        userMessage: 'Mode operasi/latihan tidak valid.',
      );
    }
  }

  /// Atomically stores a signed JAGA2 event in `outbox_events` and its
  /// pending projection in `local_overlays` in a single SQLite transaction.
  ///
  /// - Validates mode (`operational` | `drill`) and exact `event`/`overlay` alignment.
  /// - Same `eventId` + same `accountId` + same `mode` + same hash: idempotent no-op.
  /// - Any collision (different hash, account, or mode) fails closed with `EVENT_ID_COLLISION`.
  Future<OutboxEvent> enqueueEventAtomic({
    required OutboxEventsCompanion event,
    required LocalOverlaysCompanion overlay,
  }) {
    return transaction(() async {
      final eventId = event.eventId.value;
      final accountId = event.accountId.value;
      final mode = event.mode.value;
      final incomingHash = event.bodySha256Hex.value;

      _assertValidMode(mode);

      if (overlay.eventId.value != eventId ||
          overlay.accountId.value != accountId ||
          overlay.mode.value != mode ||
          overlay.entityKind.value != event.subjectKind.value ||
          overlay.entityId.value != event.subjectId.value) {
        throw AppFailure.validation(
          code: 'OVERLAY_MISMATCH',
          userMessage:
              'Identitas atau cakupan overlay tidak cocok dengan event.',
        );
      }

      final existing = await (select(
        outboxEvents,
      )..where((t) => t.eventId.equals(eventId))).getSingleOrNull();

      if (existing != null) {
        if (existing.accountId == accountId &&
            existing.mode == mode &&
            existing.bodySha256Hex == incomingHash) {
          return existing;
        }
        throw AppFailure.conflict(
          code: 'EVENT_ID_COLLISION',
          userMessage:
              'Konflik ID event dengan isi, akun, atau mode berbeda; tidak ditimpa.',
        );
      }

      await into(outboxEvents).insert(event);
      await into(localOverlays).insert(overlay);

      return (select(
        outboxEvents,
      )..where((t) => t.eventId.equals(eventId))).getSingle();
    });
  }

  OutboxStatus? _deriveReceiptStatus(String result, bool applied) {
    switch (result) {
      case 'accepted':
        return OutboxStatus.synced;
      case 'conflict':
        if (applied) {
          throw AppFailure.validation(
            code: 'CONTRADICTORY_RECEIPT',
            userMessage: 'Receipt conflict tidak boleh bertanda applied=true.',
          );
        }
        return OutboxStatus.conflict;
      case 'rejected':
        if (applied) {
          throw AppFailure.validation(
            code: 'CONTRADICTORY_RECEIPT',
            userMessage: 'Receipt rejected tidak boleh bertanda applied=true.',
          );
        }
        return OutboxStatus.rejected;
      case 'review_required':
        if (applied) {
          throw AppFailure.validation(
            code: 'CONTRADICTORY_RECEIPT',
            userMessage:
                'Receipt review_required tidak boleh bertanda applied=true.',
          );
        }
        return OutboxStatus.reviewRequired;
      case 'retryable':
        if (applied) {
          throw AppFailure.validation(
            code: 'CONTRADICTORY_RECEIPT',
            userMessage: 'Receipt retryable tidak boleh bertanda applied=true.',
          );
        }
        return null;
      default:
        throw AppFailure.validation(
          code: 'UNKNOWN_RECEIPT_RESULT',
          userMessage: 'Status receipt server tidak dikenali.',
        );
    }
  }

  /// Atomically validates and records a server receipt, deriving outbox status
  /// directly from the receipt contract (`result`, `applied`) and enforcing
  /// monotonic/idempotent terminal receipts.
  ///
  /// Accepted events transition their overlay to `awaitingPull = true` rather than
  /// deleting it immediately, so pending state remains visible until pull catches up.
  Future<void> applyServerReceiptAtomic({
    required EventReceiptsCompanion receipt,
    String? errorCode,
    DateTime? nextRetryAtUtc,
  }) {
    return transaction(() async {
      final eventId = receipt.eventId.value;
      final stored = await (select(
        outboxEvents,
      )..where((t) => t.eventId.equals(eventId))).getSingleOrNull();
      if (stored == null) {
        throw AppFailure.notFound();
      }
      if (stored.bodySha256Hex != receipt.bodySha256Hex.value) {
        throw AppFailure.conflict(
          code: 'RECEIPT_HASH_MISMATCH',
          userMessage:
              'Hash receipt server tidak cocok dengan byte event lokal.',
        );
      }

      final derivedStatus = _deriveReceiptStatus(
        receipt.result.value,
        receipt.applied.value,
      );

      final existingReceipt = await (select(
        eventReceipts,
      )..where((t) => t.eventId.equals(eventId))).getSingleOrNull();

      if (derivedStatus == null) {
        if (existingReceipt != null) {
          throw AppFailure.conflict(
            code: 'TERMINAL_RECEIPT_CONFLICT',
            userMessage:
                'Receipt terminal sudah tercatat dan tidak dapat diubah ke retryable.',
          );
        }
        await (update(
          outboxEvents,
        )..where((t) => t.eventId.equals(eventId))).write(
          OutboxEventsCompanion(
            retryCount: Value(stored.retryCount + 1),
            errorCode: Value(errorCode ?? receipt.code.value),
            lastAttemptAtUtc: Value(DateTime.now().toUtc()),
            nextRetryAtUtc: Value(nextRetryAtUtc),
          ),
        );
        return;
      }

      if (existingReceipt != null) {
        final incomingChangeSeq = receipt.changeSeq.present
            ? receipt.changeSeq.value
            : null;
        final incomingResourceVersion = receipt.resourceVersion.present
            ? receipt.resourceVersion.value
            : null;
        final isExactDuplicate =
            existingReceipt.bodySha256Hex == receipt.bodySha256Hex.value &&
            existingReceipt.result == receipt.result.value &&
            existingReceipt.applied == receipt.applied.value &&
            existingReceipt.code == receipt.code.value &&
            existingReceipt.changeSeq == incomingChangeSeq &&
            existingReceipt.resourceVersion == incomingResourceVersion;
        if (isExactDuplicate) {
          return;
        }
        throw AppFailure.conflict(
          code: 'TERMINAL_RECEIPT_CONFLICT',
          userMessage:
              'Receipt terminal sudah tercatat dengan metadata berbeda dan tidak boleh ditimpa.',
        );
      }

      await into(eventReceipts).insert(receipt);

      await (update(
        outboxEvents,
      )..where((t) => t.eventId.equals(eventId))).write(
        OutboxEventsCompanion(
          status: Value(derivedStatus.name),
          errorCode: Value(errorCode),
          lastAttemptAtUtc: Value(DateTime.now().toUtc()),
          nextRetryAtUtc: const Value(null),
        ),
      );

      if (derivedStatus == OutboxStatus.synced) {
        await (update(
          localOverlays,
        )..where((t) => t.eventId.equals(eventId))).write(
          const LocalOverlaysCompanion(
            awaitingPull: Value(true),
            projectedStatus: Value('AWAITING_PULL'),
          ),
        );
      } else {
        final nextOverlayLabel = switch (derivedStatus) {
          OutboxStatus.conflict => 'CONFLICT',
          OutboxStatus.rejected => 'REJECTED',
          OutboxStatus.reviewRequired => 'REVIEW_REQUIRED',
          _ => stored.status,
        };
        await (update(
          localOverlays,
        )..where((t) => t.eventId.equals(eventId))).write(
          LocalOverlaysCompanion(
            awaitingPull: const Value(false),
            projectedStatus: Value(nextOverlayLabel),
          ),
        );
      }
    });
  }

  /// Commits one regular (cursor-based) pull page atomically.
  ///
  /// The caller passes the active scope it observed *before* issuing the pull
  /// request (`expectedCommunityId`, `expectedScopeEpoch`, `expectedPriorCursor`).
  /// These are compared against the stored `sync_metas` row before
  /// [applyProjections] runs or any row is written, so a delayed response from
  /// an older epoch, a purged scope, or an already-advanced cursor is rejected
  /// without touching projections, cursor, or overlays.
  ///
  /// [applyProjections] is mandatory and runs inside the same transaction. It
  /// returns the highest `changeSeq` it actually wrote, or `null` for a
  /// validated empty page. Overlay cleanup only trusts that returned value:
  /// - `accepted` + `applied=false` (no-op) clears after a validated pull.
  /// - `accepted` + `applied=true` + `changeSeq` clears only when the returned
  ///   high-water mark reaches that `changeSeq`.
  /// - `accepted` + `applied=true` + `changeSeq == null` never clears here; it
  ///   waits for [commitBootstrapAtomic].
  ///
  /// [reconcileOverlays] requires the caller to know that the queued event and
  /// receipt belong to the same server data namespace as this snapshot.
  Future<int> commitRegularPullAtomic({
    required String accountId,
    required String mode,
    required String expectedCommunityId,
    required int expectedScopeEpoch,
    required String? expectedPriorCursor,
    required String nextCursor,
    required Future<int?> Function() applyProjections,
    DateTime? pulledAtUtc,
    bool reconcileOverlays = true,
    String? expectedOriginDataMode,
  }) {
    _assertValidMode(mode);
    _assertValidCursor(nextCursor);
    return transaction(() async {
      final current = await _readSyncMeta(accountId, mode);
      if (current == null) {
        throw AppFailure.conflict(
          code: 'SCOPE_MISSING',
          userMessage:
              'Cakupan sinkronisasi tidak aktif; perlu bootstrap ulang sebelum pull.',
        );
      }
      if (current.scopeEpoch != expectedScopeEpoch ||
          current.communityId != expectedCommunityId) {
        throw _scopeMismatch();
      }
      if (current.cursor != expectedPriorCursor) {
        throw AppFailure.conflict(
          code: 'STALE_PULL_CURSOR',
          userMessage:
              'Respons pull sudah usang terhadap cursor aktif; data lokal tidak diubah.',
        );
      }

      final highWaterSeq = await applyProjections();
      _assertValidHighWater(highWaterSeq);

      final updated =
          await (update(syncMetas)..where(
                (t) =>
                    t.accountId.equals(accountId) &
                    t.mode.equals(mode) &
                    t.communityId.equals(expectedCommunityId) &
                    t.scopeEpoch.equals(expectedScopeEpoch),
              ))
              .write(
                SyncMetasCompanion(
                  cursor: Value(nextCursor),
                  lastPullSuccessUtc: Value(
                    (pulledAtUtc ?? DateTime.now()).toUtc(),
                  ),
                ),
              );
      if (updated != 1) {
        throw _scopeMismatch();
      }

      if (!reconcileOverlays) return 0;
      return _clearEligibleOverlays(
        accountId: accountId,
        mode: mode,
        communityId: expectedCommunityId,
        expectedOriginDataMode: expectedOriginDataMode,
        highWaterSeq: highWaterSeq,
        isBootstrap: false,
      );
    });
  }

  /// Installs a full bootstrap snapshot for `(accountId, mode)` atomically.
  ///
  /// Transition rules, all checked before any write:
  /// - `expectedPriorScopeEpoch == null`: no active scope may exist (first
  ///   install or after [purgePrivateCachePreserveOutbox]).
  /// - otherwise the stored scope must exist with exactly that epoch and the
  ///   same [communityId]; switching community requires a purge first.
  /// - [newScopeEpoch] must not go below the stored or expected prior epoch.
  ///
  /// Existing mode-bound private projections for the account are replaced
  /// inside the transaction before [applyProjections] writes the snapshot.
  /// Bootstrap is the only path that may clear `applied=true` overlays whose
  /// receipt carried no `changeSeq`. [reconcileOverlays] has the same
  /// namespace requirement as [commitRegularPullAtomic].
  Future<int> commitBootstrapAtomic({
    required String accountId,
    required String mode,
    required String communityId,
    required int? expectedPriorScopeEpoch,
    required int newScopeEpoch,
    required String nextCursor,
    required Future<int?> Function() applyProjections,
    DateTime? pulledAtUtc,
    bool reconcileOverlays = true,
    String? expectedOriginDataMode,
  }) {
    _assertValidMode(mode);
    _assertValidCursor(nextCursor);
    if (newScopeEpoch < 0) {
      throw AppFailure.validation(
        code: 'INVALID_SCOPE_EPOCH',
        userMessage: 'Epoch cakupan sinkronisasi tidak valid.',
      );
    }
    return transaction(() async {
      final current = await _readSyncMeta(accountId, mode);
      if (expectedPriorScopeEpoch == null) {
        if (current != null) {
          throw _scopeMismatch();
        }
      } else {
        if (current == null) {
          throw AppFailure.conflict(
            code: 'SCOPE_MISSING',
            userMessage:
                'Cakupan sinkronisasi sudah dicabut; bootstrap lama ditolak.',
          );
        }
        if (current.scopeEpoch != expectedPriorScopeEpoch ||
            current.communityId != communityId) {
          throw _scopeMismatch();
        }
        if (newScopeEpoch < current.scopeEpoch) {
          throw AppFailure.conflict(
            code: 'STALE_SCOPE_EPOCH',
            userMessage: 'Epoch bootstrap lebih lama dari cakupan aktif.',
          );
        }
      }

      await _deleteScopedProjections(accountId, mode);
      final highWaterSeq = await applyProjections();
      _assertValidHighWater(highWaterSeq);

      await into(syncMetas).insertOnConflictUpdate(
        SyncMetasCompanion(
          accountId: Value(accountId),
          mode: Value(mode),
          communityId: Value(communityId),
          scopeEpoch: Value(newScopeEpoch),
          cursor: Value(nextCursor),
          lastPullSuccessUtc: Value((pulledAtUtc ?? DateTime.now()).toUtc()),
        ),
      );

      if (!reconcileOverlays) return 0;
      return _clearEligibleOverlays(
        accountId: accountId,
        mode: mode,
        communityId: communityId,
        expectedOriginDataMode: expectedOriginDataMode,
        highWaterSeq: highWaterSeq,
        isBootstrap: true,
      );
    });
  }

  Future<SyncMeta?> _readSyncMeta(String accountId, String mode) {
    return (select(syncMetas)
          ..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode)))
        .getSingleOrNull();
  }

  AppFailure _scopeMismatch() => AppFailure.conflict(
    code: 'SCOPE_EPOCH_MISMATCH',
    userMessage:
        'Epoch atau cakupan sinkronisasi tidak cocok; data lokal tidak diubah.',
  );

  void _assertValidCursor(String cursor) {
    if (cursor.isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_CURSOR',
        userMessage: 'Cursor sinkronisasi tidak valid.',
      );
    }
  }

  void _assertValidHighWater(int? highWaterSeq) {
    if (highWaterSeq != null && highWaterSeq < 0) {
      throw AppFailure.validation(
        code: 'INVALID_CHANGE_SEQ',
        userMessage: 'Urutan perubahan pull tidak valid.',
      );
    }
  }

  Future<void> _deleteScopedProjections(String accountId, String mode) async {
    await (delete(
      scopedCycles,
    )..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode))).go();
    await (delete(
      scopedOperations,
    )..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode))).go();
    await (delete(
      scopedHouseholds,
    )..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode))).go();
    await (delete(
      scopedResidents,
    )..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode))).go();
    await (delete(
      scopedTasks,
    )..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode))).go();
    await (delete(
      scopedHelpRequests,
    )..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode))).go();
  }

  /// Must only be called inside [commitRegularPullAtomic] or
  /// [commitBootstrapAtomic] after scope validation and projection writes.
  Future<int> _clearEligibleOverlays({
    required String accountId,
    required String mode,
    required String communityId,
    required String? expectedOriginDataMode,
    required int? highWaterSeq,
    required bool isBootstrap,
  }) async {
    final candidates =
        await (select(localOverlays)..where(
              (t) =>
                  t.accountId.equals(accountId) &
                  t.mode.equals(mode) &
                  t.awaitingPull.equals(true),
            ))
            .get();

    var cleared = 0;
    for (final overlay in candidates) {
      if (expectedOriginDataMode != null) {
        final matchingOrigin =
            await (select(outboxEvents)..where(
                  (t) =>
                      t.eventId.equals(overlay.eventId) &
                      t.accountId.equals(accountId) &
                      t.communityId.equals(communityId) &
                      t.mode.equals(mode) &
                      t.originDataMode.equals(expectedOriginDataMode),
                ))
                .getSingleOrNull();
        if (matchingOrigin == null) continue;
      }
      final receipt = await (select(
        eventReceipts,
      )..where((r) => r.eventId.equals(overlay.eventId))).getSingleOrNull();
      if (receipt == null || receipt.result != 'accepted') {
        continue;
      }
      final bool canClear;
      if (!receipt.applied) {
        canClear = true;
      } else if (receipt.changeSeq != null) {
        canClear = highWaterSeq != null && receipt.changeSeq! <= highWaterSeq;
      } else {
        canClear = isBootstrap;
      }
      if (canClear) {
        cleared += await (delete(
          localOverlays,
        )..where((t) => t.eventId.equals(overlay.eventId))).go();
      }
    }
    return cleared;
  }

  Future<void> deferHttpRetry(
    OutboxEvent event, {
    required String errorCode,
    required DateTime nextRetryAtUtc,
  }) async {
    await (update(outboxEvents)..where(
          (t) =>
              t.eventId.equals(event.eventId) &
              t.bodySha256Hex.equals(event.bodySha256Hex) &
              t.status.isIn([
                OutboxStatus.pending.name,
                OutboxStatus.relayed.name,
              ]),
        ))
        .write(
          OutboxEventsCompanion(
            retryCount: Value(event.retryCount + 1),
            errorCode: Value(errorCode),
            lastAttemptAtUtc: Value(DateTime.now().toUtc()),
            nextRetryAtUtc: Value(nextRetryAtUtc),
          ),
        );
  }

  Future<void> replaceTrustRoster({
    required String accountId,
    required String communityId,
    required int rosterVersion,
    required List<
      ({
        String deviceId,
        String keyId,
        String accountId,
        String role,
        String publicKeyB64,
        DateTime leaseExpiresAtUtc,
      })
    >
    devices,
  }) {
    return transaction(() async {
      await (delete(
        trustRosters,
      )..where((t) => t.accountId.equals(accountId))).go();
      for (final d in devices) {
        await into(trustRosters).insertOnConflictUpdate(
          TrustRostersCompanion.insert(
            accountId: accountId,
            keyId: d.keyId,
            communityId: communityId,
            deviceId: d.deviceId,
            actorId: d.accountId,
            role: d.role,
            publicKeyB64: d.publicKeyB64,
            leaseExpiresAtUtc: d.leaseExpiresAtUtc,
            rosterVersion: rosterVersion,
          ),
        );
      }
    });
  }

  Future<TrustRoster?> findTrustedDevice({
    required String accountId,
    required String communityId,
    required String deviceId,
    required String keyId,
    required String actorId,
  }) =>
      (select(trustRosters)..where(
            (t) =>
                t.accountId.equals(accountId) &
                t.communityId.equals(communityId) &
                t.deviceId.equals(deviceId) &
                t.keyId.equals(keyId) &
                t.actorId.equals(actorId),
          ))
          .getSingleOrNull();

  /// Lists all pending or relayed events for [accountId] within explicit [mode]
  /// ordered by creation time.
  Future<List<OutboxEvent>> listPendingForAccount(
    String accountId, {
    required String mode,
  }) {
    _assertValidMode(mode);
    return (select(outboxEvents)
          ..where(
            (t) =>
                t.accountId.equals(accountId) &
                t.mode.equals(mode) &
                (t.status.equals(OutboxStatus.pending.name) |
                    t.status.equals(OutboxStatus.relayed.name)),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.localCreatedAtUtc)]))
        .get();
  }

  Stream<List<OutboxEvent>> watchPendingForAccount(
    String accountId, {
    required String mode,
  }) {
    _assertValidMode(mode);
    return (select(outboxEvents)
          ..where(
            (t) =>
                t.accountId.equals(accountId) &
                t.mode.equals(mode) &
                (t.status.equals(OutboxStatus.pending.name) |
                    t.status.equals(OutboxStatus.relayed.name)),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.localCreatedAtUtc)]))
        .watch();
  }

  /// Drops a stale feed checkpoint in one operation namespace.
  Future<void> resetPullCheckpoint(String accountId, {required String mode}) {
    _assertValidMode(mode);
    return transaction(() async {
      await _deleteScopedProjections(accountId, mode);
      await (delete(scopedSyncSnapshots)
            ..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode)))
          .go();
      await (delete(syncMetas)
            ..where((t) => t.accountId.equals(accountId) & t.mode.equals(mode)))
          .go();
    });
  }

  /// Purges ALL unauthorized private projections, overlays, inbox items,
  /// trust rosters, session metadata, and sync cursors/clock anchors for [accountId],
  /// while strictly preserving `outbox_events` and `event_receipts`.
  Future<void> purgePrivateCachePreserveOutbox(String accountId) {
    return transaction(() async {
      await (delete(
        scopedCycles,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        scopedOperations,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        scopedHouseholds,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        scopedResidents,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        scopedTasks,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        scopedHelpRequests,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        inboxItems,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        localOverlays,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        trustRosters,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        scopedSyncSnapshots,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        syncMetas,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        sessionMetas,
      )..where((t) => t.accountId.equals(accountId))).go();
    });
  }
}
