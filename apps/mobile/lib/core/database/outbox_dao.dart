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
    OutboxEvents,
    EventReceipts,
    LocalOverlays,
    ScopedCycles,
    ScopedOperations,
    ScopedHouseholds,
    ScopedResidents,
    ScopedTasks,
    ScopedHelpRequests,
    SyncMetas,
  ],
)
class OutboxDao extends DatabaseAccessor<JagaDatabase> with _$OutboxDaoMixin {
  OutboxDao(super.attachedDatabase);

  /// Atomically stores a signed JAGA2 event in `outbox_events` and its
  /// pending projection in `local_overlays` in a single SQLite transaction.
  ///
  /// - Same `eventId` + same `bodySha256Hex`: idempotent no-op returning existing row.
  /// - Same `eventId` + different `bodySha256Hex`: rejects with `EVENT_ID_COLLISION`.
  Future<OutboxEvent> enqueueEventAtomic({
    required OutboxEventsCompanion event,
    required LocalOverlaysCompanion overlay,
  }) {
    return transaction(() async {
      final eventId = event.eventId.value;
      final accountId = event.accountId.value;
      final incomingHash = event.bodySha256Hex.value;

      final existing = await (select(
        outboxEvents,
      )..where((t) => t.eventId.equals(eventId))).getSingleOrNull();

      if (existing != null) {
        if (existing.accountId == accountId &&
            existing.bodySha256Hex == incomingHash) {
          return existing;
        }
        throw AppFailure.conflict(
          code: 'EVENT_ID_COLLISION',
          userMessage:
              'Konflik ID event dengan isi atau akun berbeda; tidak ditimpa.',
        );
      }

      await into(outboxEvents).insert(event);
      await into(localOverlays).insertOnConflictUpdate(overlay);

      return (select(
        outboxEvents,
      )..where((t) => t.eventId.equals(eventId))).getSingle();
    });
  }

  /// Atomically records an authoritative server receipt, updates outbox status,
  /// and removes the pending overlay only if the event is accepted (`synced`).
  Future<void> applyServerReceiptAtomic({
    required EventReceiptsCompanion receipt,
    required OutboxStatus nextStatus,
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

      await into(eventReceipts).insertOnConflictUpdate(receipt);

      await (update(
        outboxEvents,
      )..where((t) => t.eventId.equals(eventId))).write(
        OutboxEventsCompanion(
          status: Value(nextStatus.name),
          errorCode: Value(errorCode),
          lastAttemptAtUtc: Value(DateTime.now().toUtc()),
        ),
      );

      if (nextStatus == OutboxStatus.synced) {
        await (delete(
          localOverlays,
        )..where((t) => t.eventId.equals(eventId))).go();
      }
    });
  }

  /// Lists all pending or relayed events for [accountId] ordered by creation time.
  Future<List<OutboxEvent>> listPendingForAccount(String accountId) {
    return (select(outboxEvents)
          ..where(
            (t) =>
                t.accountId.equals(accountId) &
                (t.status.equals(OutboxStatus.pending.name) |
                    t.status.equals(OutboxStatus.relayed.name)),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.localCreatedAtUtc)]))
        .get();
  }

  Stream<List<OutboxEvent>> watchPendingForAccount(String accountId) {
    return (select(outboxEvents)
          ..where(
            (t) =>
                t.accountId.equals(accountId) &
                (t.status.equals(OutboxStatus.pending.name) |
                    t.status.equals(OutboxStatus.relayed.name)),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.localCreatedAtUtc)]))
        .watch();
  }

  /// Purges unauthorized private projections for [accountId] on scope revocation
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
    });
  }
}
