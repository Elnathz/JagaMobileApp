import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 1.07 — Drift schema, atomic outbox+overlay, receipt contract derivation,
/// mode isolation, force-stop file durability, and full private cache purge.
void main() {
  group('WBS 1.07 Drift OutboxDao invariants & durability', () {
    late Directory tempDir;
    late File dbFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('jaga_drift_test_');
      dbFile = File('${tempDir.path}/jaga_test.sqlite');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    JagaDatabase openFileDb() => JagaDatabase(NativeDatabase(dbFile));

    const account1 = '10000000-0000-4000-8000-000000000011';
    const account2 = '10000000-0000-4000-8000-000000000099';
    const communityId = '10000000-0000-4000-8000-000000000001';
    const householdId = '10000000-0000-4000-8000-000000000051';

    test(
      'rejects mismatched event/overlay scope and rolls back without mutation',
      () async {
        final db = openFileDb();
        addTearDown(db.close);

        final bodyBytes = Uint8List.fromList('{"schema_version":2}'.codeUnits);
        final sigBytes = Uint8List.fromList(List<int>.filled(64, 7));
        final hash = Jaga2Codec.sha256Hex(bodyBytes);
        final now = DateTime.utc(2026, 12, 10, 12, 0, 0);

        await expectLater(
          db.outboxDao.enqueueEventAtomic(
            event: OutboxEventsCompanion.insert(
              eventId: '10000000-0000-4000-8000-000000000201',
              accountId: account1,
              communityId: communityId,
              mode: 'operational',
              type: Jaga2EventType.ackReceived.wireName,
              subjectKind: SubjectKind.household.wireName,
              subjectId: householdId,
              actorId: account1,
              deviceId: '10000000-0000-4000-8000-000000000061',
              keyId: '10000000-0000-4000-8000-000000000071',
              leaseId: '10000000-0000-4000-8000-000000000081',
              origin: 'direct',
              canonicalBodyBytes: bodyBytes,
              signatureBytes: sigBytes,
              bodySha256Hex: hash,
              status: OutboxStatus.pending.name,
              localCreatedAtUtc: now,
            ),
            overlay: LocalOverlaysCompanion.insert(
              eventId: '10000000-0000-4000-8000-000000000201',
              accountId: account2, // mismatched accountId
              mode: 'operational',
              entityKind: 'household',
              entityId: householdId,
              projectedStatus: 'PENDING_ACK',
              createdAtUtc: now,
            ),
          ),
          throwsA(
            isA<AppFailure>().having((f) => f.code, 'code', 'OVERLAY_MISMATCH'),
          ),
        );

        // Zero mutation in either table after rollback
        expect(await db.select(db.outboxEvents).get(), isEmpty);
        expect(await db.select(db.localOverlays).get(), isEmpty);

        // Invalid mode also fails closed
        await expectLater(
          db.outboxDao.enqueueEventAtomic(
            event: OutboxEventsCompanion.insert(
              eventId: '10000000-0000-4000-8000-000000000202',
              accountId: account1,
              communityId: communityId,
              mode: 'invalid_mode',
              type: Jaga2EventType.ackReceived.wireName,
              subjectKind: SubjectKind.household.wireName,
              subjectId: householdId,
              actorId: account1,
              deviceId: '10000000-0000-4000-8000-000000000061',
              keyId: '10000000-0000-4000-8000-000000000071',
              leaseId: '10000000-0000-4000-8000-000000000081',
              origin: 'direct',
              canonicalBodyBytes: bodyBytes,
              signatureBytes: sigBytes,
              bodySha256Hex: hash,
              status: OutboxStatus.pending.name,
              localCreatedAtUtc: now,
            ),
            overlay: LocalOverlaysCompanion.insert(
              eventId: '10000000-0000-4000-8000-000000000202',
              accountId: account1,
              mode: 'invalid_mode',
              entityKind: 'household',
              entityId: householdId,
              projectedStatus: 'PENDING_ACK',
              createdAtUtc: now,
            ),
          ),
          throwsA(
            isA<AppFailure>().having((f) => f.code, 'code', 'INVALID_MODE'),
          ),
        );
      },
    );

    test(
      'survives force-stop, enforces receipt state machine + awaitingPull lifecycle, isolates mode/account, and purges private cache safely',
      () async {
        const eventId = '10000000-0000-4000-8000-000000000101';
        final bodyBytes = Uint8List.fromList('{"schema_version":2}'.codeUnits);
        final sigBytes = Uint8List.fromList(List<int>.filled(64, 7));
        final hash = Jaga2Codec.sha256Hex(bodyBytes);
        final now = DateTime.utc(2026, 12, 10, 12, 0, 0);

        // Session 1: enqueue atomically then close DB (simulates process force-stop)
        final db1 = openFileDb();
        await db1.outboxDao.enqueueEventAtomic(
          event: OutboxEventsCompanion.insert(
            eventId: eventId,
            accountId: account1,
            communityId: communityId,
            mode: 'operational',
            type: Jaga2EventType.ackReceived.wireName,
            subjectKind: SubjectKind.household.wireName,
            subjectId: householdId,
            actorId: account1,
            deviceId: '10000000-0000-4000-8000-000000000061',
            keyId: '10000000-0000-4000-8000-000000000071',
            leaseId: '10000000-0000-4000-8000-000000000081',
            origin: 'direct',
            canonicalBodyBytes: bodyBytes,
            signatureBytes: sigBytes,
            bodySha256Hex: hash,
            status: OutboxStatus.pending.name,
            localCreatedAtUtc: now,
          ),
          overlay: LocalOverlaysCompanion.insert(
            eventId: eventId,
            accountId: account1,
            mode: 'operational',
            entityKind: 'household',
            entityId: householdId,
            projectedStatus: 'PENDING_ACK',
            createdAtUtc: now,
          ),
        );
        await db1.close();

        // Session 2: reopen same SQLite file and verify exact bytes persisted
        final db2 = openFileDb();
        addTearDown(db2.close);

        final pending = await db2.outboxDao.listPendingForAccount(
          account1,
          mode: 'operational',
        );
        expect(pending.length, 1);
        expect(pending.first.eventId, eventId);
        expect(pending.first.bodySha256Hex, hash);

        // Mode isolation: operational event not returned under drill mode
        expect(
          await db2.outboxDao.listPendingForAccount(account1, mode: 'drill'),
          isEmpty,
        );

        // Mode-bound scoped households: drill row with same ID does not overwrite operational
        await db2
            .into(db2.scopedHouseholds)
            .insert(
              ScopedHouseholdsCompanion.insert(
                id: householdId,
                accountId: account1,
                communityId: communityId,
                mode: 'operational',
                areaId: '10000000-0000-4000-8000-0000000000a1',
                areaLabel: 'RT 01',
                localCode: 'OP-HH01',
                memberCount: 2,
                version: 1,
              ),
            );
        await db2
            .into(db2.scopedHouseholds)
            .insert(
              ScopedHouseholdsCompanion.insert(
                id: householdId,
                accountId: account1,
                communityId: communityId,
                mode: 'drill',
                areaId: '10000000-0000-4000-8000-0000000000a1',
                areaLabel: 'RT 01 Latihan',
                localCode: 'DRILL-HH01',
                memberCount: 2,
                version: 1,
              ),
            );
        final bothModes = await db2.select(db2.scopedHouseholds).get();
        expect(bothModes.length, 2);

        // Contradictory receipt (rejected + applied: true) rejected
        await expectLater(
          db2.outboxDao.applyServerReceiptAtomic(
            receipt: EventReceiptsCompanion.insert(
              eventId: eventId,
              bodySha256Hex: hash,
              result: 'rejected',
              applied: true,
              code: 'FORBIDDEN',
              serverReceivedAtUtc: now.add(const Duration(minutes: 1)),
            ),
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'CONTRADICTORY_RECEIPT',
            ),
          ),
        );

        // Retryable receipt keeps event pending without writing terminal event_receipts row
        await db2.outboxDao.applyServerReceiptAtomic(
          receipt: EventReceiptsCompanion.insert(
            eventId: eventId,
            bodySha256Hex: hash,
            result: 'retryable',
            applied: false,
            code: 'DEPENDENCY_PENDING',
            serverReceivedAtUtc: now.add(const Duration(minutes: 1)),
          ),
        );
        expect(await db2.select(db2.eventReceipts).get(), isEmpty);
        expect(
          (await db2.outboxDao.listPendingForAccount(
            account1,
          )).first.retryCount,
          1,
        );

        // Accepted receipt derives synced AND transitions overlay to awaitingPull (not deleted prematurely)
        final acceptedReceipt = EventReceiptsCompanion.insert(
          eventId: eventId,
          bodySha256Hex: hash,
          result: 'accepted',
          applied: true,
          code: 'OK',
          serverReceivedAtUtc: now.add(const Duration(minutes: 2)),
          changeSeq: const Value(27),
        );
        await db2.outboxDao.applyServerReceiptAtomic(receipt: acceptedReceipt);

        expect(await db2.outboxDao.listPendingForAccount(account1), isEmpty);
        final overlaysAfterAccept = await db2.select(db2.localOverlays).get();
        expect(overlaysAfterAccept.length, 1);
        expect(overlaysAfterAccept.first.awaitingPull, isTrue);

        // Exact duplicate terminal receipt is idempotent no-op
        await db2.outboxDao.applyServerReceiptAtomic(receipt: acceptedReceipt);

        // Conflicting/stale receipt trying to overwrite accepted with rejected fails closed
        await expectLater(
          db2.outboxDao.applyServerReceiptAtomic(
            receipt: EventReceiptsCompanion.insert(
              eventId: eventId,
              bodySha256Hex: hash,
              result: 'rejected',
              applied: false,
              code: 'LATE_REJECT',
              serverReceivedAtUtc: now.add(const Duration(minutes: 3)),
            ),
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'TERMINAL_RECEIPT_CONFLICT',
            ),
          ),
        );

        // Overlay remains until pull catches up to changeSeq 27
        expect(
          await db2.outboxDao.clearSyncedOverlaysAfterPull(
            accountId: account1,
            mode: 'operational',
            appliedChangeSeq: 26,
          ),
          0,
        );
        expect(
          await db2.outboxDao.clearSyncedOverlaysAfterPull(
            accountId: account1,
            mode: 'operational',
            appliedChangeSeq: 27,
          ),
          1,
        );
        expect(await db2.select(db2.localOverlays).get(), isEmpty);

        // Seed all private caches for account1 AND account2, then purge account1
        await db2
            .into(db2.inboxItems)
            .insert(
              InboxItemsCompanion.insert(
                itemId: 'item-1',
                accountId: account1,
                kind: 'report',
                title: 'T1',
                body: 'B1',
                createdAtUtc: now,
              ),
            );
        await db2
            .into(db2.inboxItems)
            .insert(
              InboxItemsCompanion.insert(
                itemId: 'item-2',
                accountId: account2,
                kind: 'report',
                title: 'T2',
                body: 'B2',
                createdAtUtc: now,
              ),
            );
        await db2
            .into(db2.trustRosters)
            .insert(
              TrustRostersCompanion.insert(
                accountId: account1,
                keyId: '10000000-0000-4000-8000-000000000071',
                communityId: communityId,
                deviceId: '10000000-0000-4000-8000-000000000061',
                actorId: account1,
                role: 'volunteer',
                publicKeyB64: '0EqyMnQrtKs6E2i9RhXk5tAiSrcaAWuvhSCjMsl3hzc',
                leaseExpiresAtUtc: now.add(const Duration(hours: 72)),
                rosterVersion: 1,
              ),
            );
        await db2
            .into(db2.syncMetas)
            .insert(
              SyncMetasCompanion.insert(
                accountId: account1,
                communityId: communityId,
                cursor: const Value('cursor-27'),
              ),
            );
        await db2
            .into(db2.sessionMetas)
            .insert(
              SessionMetasCompanion.insert(
                accountId: account1,
                membershipId: account1,
                communityId: communityId,
                role: 'volunteer',
              ),
            );

        await db2.outboxDao.purgePrivateCachePreserveOutbox(account1);

        // All account1 private projections, inbox, trust roster, sync cursor, and session meta purged
        expect(
          await (db2.select(
            db2.scopedHouseholds,
          )..where((t) => t.accountId.equals(account1))).get(),
          isEmpty,
        );
        expect(
          await (db2.select(
            db2.inboxItems,
          )..where((t) => t.accountId.equals(account1))).get(),
          isEmpty,
        );
        expect(await db2.select(db2.trustRosters).get(), isEmpty);
        expect(await db2.select(db2.syncMetas).get(), isEmpty);
        expect(await db2.select(db2.sessionMetas).get(), isEmpty);

        // Account2 inbox untouched; immutable outbox + receipt for account1 preserved!
        expect((await db2.select(db2.inboxItems).get()).length, 1);
        expect((await db2.select(db2.outboxEvents).get()).length, 1);
        expect((await db2.select(db2.eventReceipts).get()).length, 1);
      },
    );
  });
}
