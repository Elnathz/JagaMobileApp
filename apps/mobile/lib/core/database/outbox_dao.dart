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
          ),
        );
        return;
      }

      if (existingReceipt != null) {
        final isExactDuplicate =
            existingReceipt.bodySha256Hex == receipt.bodySha256Hex.value &&
            existingReceipt.result == receipt.result.value &&
            existingReceipt.applied == receipt.applied.value &&
            existingReceipt.code == receipt.code.value;
        if (isExactDuplicate) {
          return;
        }
        throw AppFailure.conflict(
          code: 'TERMINAL_RECEIPT_CONFLICT',
          userMessage:
              'Receipt terminal sudah tercatat dan tidak boleh ditimpa.',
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

  /// Removes `awaitingPull` overlays once the scoped pull cursor reaches the
  /// corresponding accepted receipt's `changeSeq`.
  Future<int> clearSyncedOverlaysAfterPull({
    required String accountId,
    required String mode,
    required int appliedChangeSeq,
  }) {
    _assertValidMode(mode);
    return transaction(() async {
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
        final receipt = await (select(
          eventReceipts,
        )..where((r) => r.eventId.equals(overlay.eventId))).getSingleOrNull();
        if (receipt != null &&
            receipt.result == 'accepted' &&
            (receipt.changeSeq == null ||
                receipt.changeSeq! <= appliedChangeSeq)) {
          cleared += await (delete(
            localOverlays,
          )..where((t) => t.eventId.equals(overlay.eventId))).go();
        }
      }
      return cleared;
    });
  }

  /// Lists all pending or relayed events for [accountId] ordered by creation time.
  Future<List<OutboxEvent>> listPendingForAccount(
    String accountId, {
    String? mode,
  }) {
    if (mode != null) _assertValidMode(mode);
    return (select(outboxEvents)
          ..where((t) {
            final base =
                t.accountId.equals(accountId) &
                (t.status.equals(OutboxStatus.pending.name) |
                    t.status.equals(OutboxStatus.relayed.name));
            return mode == null ? base : (base & t.mode.equals(mode));
          })
          ..orderBy([(t) => OrderingTerm.asc(t.localCreatedAtUtc)]))
        .get();
  }

  Stream<List<OutboxEvent>> watchPendingForAccount(
    String accountId, {
    String? mode,
  }) {
    if (mode != null) _assertValidMode(mode);
    return (select(outboxEvents)
          ..where((t) {
            final base =
                t.accountId.equals(accountId) &
                (t.status.equals(OutboxStatus.pending.name) |
                    t.status.equals(OutboxStatus.relayed.name));
            return mode == null ? base : (base & t.mode.equals(mode));
          })
          ..orderBy([(t) => OrderingTerm.asc(t.localCreatedAtUtc)]))
        .watch();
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
        syncMetas,
      )..where((t) => t.accountId.equals(accountId))).go();
      await (delete(
        sessionMetas,
      )..where((t) => t.accountId.equals(accountId))).go();
    });
  }
}
