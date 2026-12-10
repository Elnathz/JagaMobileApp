import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 1.07 — Drift schema, atomic outbox+overlay, force-stop file durability,
/// collision rejection, and scope-revocation cache purge preserving outbox.
void main() {
  group('WBS 1.07 Drift OutboxDao durability & atomicity', () {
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

    test(
      'enqueued signed event and overlay survive simulated force-stop (close & reopen)',
      () async {
        const accountId = '10000000-0000-4000-8000-000000000011';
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
            accountId: accountId,
            communityId: '10000000-0000-4000-8000-000000000001',
            mode: 'operational',
            type: Jaga2EventType.ackReceived.wireName,
            subjectKind: SubjectKind.household.wireName,
            subjectId: '10000000-0000-4000-8000-000000000051',
            actorId: accountId,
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
            accountId: accountId,
            entityKind: 'household',
            entityId: '10000000-0000-4000-8000-000000000051',
            projectedStatus: 'PENDING_ACK',
            createdAtUtc: now,
          ),
        );
        await db1.close();

        // Session 2: reopen same SQLite file and verify exact bytes persisted
        final db2 = openFileDb();
        addTearDown(db2.close);

        final pending = await db2.outboxDao.listPendingForAccount(accountId);
        expect(pending.length, 1);
        expect(pending.first.eventId, eventId);
        expect(pending.first.bodySha256Hex, hash);
        expect(pending.first.canonicalBodyBytes, bodyBytes);
        expect(pending.first.signatureBytes, sigBytes);

        // Idempotent duplicate same ID + same hash returns existing row
        final dup = await db2.outboxDao.enqueueEventAtomic(
          event: OutboxEventsCompanion.insert(
            eventId: eventId,
            accountId: accountId,
            communityId: '10000000-0000-4000-8000-000000000001',
            mode: 'operational',
            type: Jaga2EventType.ackReceived.wireName,
            subjectKind: SubjectKind.household.wireName,
            subjectId: '10000000-0000-4000-8000-000000000051',
            actorId: accountId,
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
            accountId: accountId,
            entityKind: 'household',
            entityId: '10000000-0000-4000-8000-000000000051',
            projectedStatus: 'PENDING_ACK',
            createdAtUtc: now,
          ),
        );
        expect(dup.eventId, eventId);

        // Collision: same eventId with different hash must fail closed
        expect(
          () => db2.outboxDao.enqueueEventAtomic(
            event: OutboxEventsCompanion.insert(
              eventId: eventId,
              accountId: accountId,
              communityId: '10000000-0000-4000-8000-000000000001',
              mode: 'operational',
              type: Jaga2EventType.ackReceived.wireName,
              subjectKind: SubjectKind.household.wireName,
              subjectId: '10000000-0000-4000-8000-000000000051',
              actorId: accountId,
              deviceId: '10000000-0000-4000-8000-000000000061',
              keyId: '10000000-0000-4000-8000-000000000071',
              leaseId: '10000000-0000-4000-8000-000000000081',
              origin: 'direct',
              canonicalBodyBytes: Uint8List.fromList(
                '{"tampered":1}'.codeUnits,
              ),
              signatureBytes: sigBytes,
              bodySha256Hex: 'deadbeef',
              status: OutboxStatus.pending.name,
              localCreatedAtUtc: now,
            ),
            overlay: LocalOverlaysCompanion.insert(
              eventId: eventId,
              accountId: accountId,
              entityKind: 'household',
              entityId: '10000000-0000-4000-8000-000000000051',
              projectedStatus: 'PENDING_ACK',
              createdAtUtc: now,
            ),
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'EVENT_ID_COLLISION',
            ),
          ),
        );

        // Purging private cache on scope revocation MUST preserve pending outbox
        await db2
            .into(db2.scopedHouseholds)
            .insert(
              ScopedHouseholdsCompanion.insert(
                id: '10000000-0000-4000-8000-000000000051',
                accountId: accountId,
                communityId: '10000000-0000-4000-8000-000000000001',
                areaId: '10000000-0000-4000-8000-0000000000a1',
                areaLabel: 'RT 01',
                localCode: 'RT01-HH01',
                memberCount: 2,
                version: 1,
              ),
            );
        await db2.outboxDao.purgePrivateCachePreserveOutbox(accountId);

        final remainingHouseholds = await db2
            .select(db2.scopedHouseholds)
            .get();
        expect(remainingHouseholds, isEmpty);

        final preservedOutbox = await db2.outboxDao.listPendingForAccount(
          accountId,
        );
        expect(preservedOutbox.length, 1);

        // Cross-account isolation: other account sees empty outbox
        const otherAccountId = '10000000-0000-4000-8000-000000000099';
        expect(
          await db2.outboxDao.listPendingForAccount(otherAccountId),
          isEmpty,
        );

        // Cross-account EVENT_ID_COLLISION: same eventId & hash under different account fails closed
        await expectLater(
          db2.outboxDao.enqueueEventAtomic(
            event: OutboxEventsCompanion.insert(
              eventId: eventId,
              accountId: otherAccountId,
              communityId: '10000000-0000-4000-8000-000000000001',
              mode: 'operational',
              type: Jaga2EventType.ackReceived.wireName,
              subjectKind: SubjectKind.household.wireName,
              subjectId: '10000000-0000-4000-8000-000000000051',
              actorId: otherAccountId,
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
              accountId: otherAccountId,
              entityKind: 'household',
              entityId: '10000000-0000-4000-8000-000000000051',
              projectedStatus: 'PENDING_ACK',
              createdAtUtc: now,
            ),
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'EVENT_ID_COLLISION',
            ),
          ),
        );

        // Receipt hash mismatch must fail closed and leave outbox pending
        await expectLater(
          db2.outboxDao.applyServerReceiptAtomic(
            receipt: EventReceiptsCompanion.insert(
              eventId: eventId,
              bodySha256Hex: 'wronghash',
              result: 'accepted',
              applied: true,
              code: 'OK',
              serverReceivedAtUtc: now.add(const Duration(minutes: 1)),
              changeSeq: const Value(27),
            ),
            nextStatus: OutboxStatus.synced,
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'RECEIPT_HASH_MISMATCH',
            ),
          ),
        );
        expect(
          (await db2.outboxDao.listPendingForAccount(accountId)).length,
          1,
        );

        // Applying authoritative server receipt transitions outbox -> synced & clears overlay
        await db2.outboxDao.applyServerReceiptAtomic(
          receipt: EventReceiptsCompanion.insert(
            eventId: eventId,
            bodySha256Hex: hash,
            result: 'accepted',
            applied: true,
            code: 'OK',
            serverReceivedAtUtc: now.add(const Duration(minutes: 1)),
            changeSeq: const Value(27),
          ),
          nextStatus: OutboxStatus.synced,
        );

        final pendingAfterSync = await db2.outboxDao.listPendingForAccount(
          accountId,
        );
        expect(pendingAfterSync, isEmpty);
        final overlaysAfterSync = await db2.select(db2.localOverlays).get();
        expect(overlaysAfterSync, isEmpty);
      },
    );
  });
}
