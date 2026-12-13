import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

void main() {
  group('FakeJagaRepository v0.5 contract', () {
    late FakeJagaRepository repo;

    setUp(() {
      repo = FakeJagaRepository();
    });

    tearDown(() {
      repo.dispose();
    });

    test(
      'guest mode exposes public fixture data only and blocks all private reads/writes',
      () async {
        final session = await repo.watchSession().first;
        expect(session.isGuest, isTrue);
        expect(session.dataMode, DataMode.fixture);
        expect(await repo.watchPublicVolcanoes().first, isNotEmpty);

        expect(await repo.watchHouseholds().first, isEmpty);
        expect(await repo.watchResidents().first, isEmpty);
        expect(await repo.watchInbox().first, isEmpty);
        final dash = await repo.watchDashboard().first;
        expect(dash.snapshotHouseholds, 0);
        expect(dash.confirmedHouseholds, 0);
        expect((await repo.watchSync().first).sseConnected, isFalse);

        final ackResult = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'app',
            confirmationMethod: 'self',
          ),
        );
        expect(ackResult.failureOrNull?.code, 'GUEST_READ_ONLY');
      },
    );

    test(
      'enforces role/area/posko scope, valid capabilities, admin guards, and lease lock',
      () async {
        // Warga: 1 HH, 2 residents, no admin/verify
        await repo.login(
          username: 'warga',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Warga-Phone',
        );
        expect((await repo.watchHouseholds().first).length, 1);
        expect((await repo.watchResidents().first).length, 2);
        expect(
          (await repo.executeAdmin(
            const AdminCommand(
              action: 'OPEN_CYCLE',
              idempotencyKey: 'idem-warga',
              payload: <String, dynamic>{},
            ),
          )).failureOrNull?.code,
          'CAPABILITY_REQUIRED',
        );

        // Relawan: no fictitious capability, sees only assigned task & subject request
        final relawanSession = (await repo.login(
          username: 'relawan',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Relawan-Phone',
        )).dataOrNull!;
        expect(relawanSession.capabilities, isEmpty);
        expect(
          (await repo
                  .watchTasks(const TaskFilter(onlyAssignedToMe: true))
                  .first)
              .length,
          1,
        );
        final relawanRequests = await repo.watchHelpRequests().first;
        expect(relawanRequests.length, 1);
        expect(
          relawanRequests.first.id,
          '10000000-0000-4000-8000-000000000702',
        );

        // Petugas posko: only 16 operation target residents, no global roster/tasks/requests
        await repo.login(
          username: 'posko',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Posko-Phone',
        );
        expect((await repo.watchResidents().first).length, 16);
        expect(await repo.watchHouseholds().first, isEmpty);
        expect(
          await repo
              .watchTasks(const TaskFilter(onlyAssignedToMe: false))
              .first,
          isEmpty,
        );
        expect(await repo.watchHelpRequests().first, isEmpty);

        // Koordinator RT: isolated to RT 01 (6 HH, 12 residents, 1 RT01 task, 1 RT01 request)
        await repo.login(
          username: 'koor_rt',
          password: 'SyntheticPassword123!',
          deviceLabel: 'RT-Phone',
        );
        expect((await repo.watchHouseholds().first).length, 6);
        expect((await repo.watchResidents().first).length, 12);
        final rtTasks = await repo
            .watchTasks(const TaskFilter(onlyAssignedToMe: false))
            .first;
        expect(rtTasks.length, 1);
        expect(rtTasks.first.id, '10000000-0000-4000-8000-000000000092');
        final rtRequests = await repo.watchHelpRequests().first;
        expect(rtRequests.length, 1);
        expect(rtRequests.first.id, '10000000-0000-4000-8000-000000000701');

        // Koordinator RT cannot OPEN_OPERATION (desa-only capability) or unknown action
        expect(
          (await repo.executeAdmin(
            const AdminCommand(
              action: 'OPEN_OPERATION',
              idempotencyKey: 'idem-rt-op',
              payload: <String, dynamic>{},
            ),
          )).failureOrNull?.code,
          'CAPABILITY_REQUIRED',
        );
        expect(
          (await repo.executeAdmin(
            const AdminCommand(
              action: 'UNKNOWN_ADMIN_OP',
              idempotencyKey: 'idem-unknown',
              payload: <String, dynamic>{},
            ),
          )).failureOrNull?.code,
          'UNSUPPORTED_ADMIN_ACTION',
        );

        // Revoked lease locks private reads/writes while public reports remain readable
        repo.setLeaseStatusForTesting(LeaseStatus.revoked);
        expect(await repo.watchHouseholds().first, isEmpty);
        expect(await repo.watchResidents().first, isEmpty);
        expect(await repo.watchLatestReport().first, isNotNull);
        expect(
          (await repo.enqueueAcknowledgement(
            const AckCommand(
              cycleId: '10000000-0000-4000-8000-000000000041',
              reportVersionId: '10000000-0000-4000-8000-000000000031',
              householdId: '10000000-0000-4000-8000-000000000501',
              channel: 'visit',
              confirmationMethod: 'assisted',
            ),
          )).failureOrNull?.code,
          'LEASE_LOCKED',
        );
      },
    );

    test(
      'syncNow validates ACK context (old report, drill mode), task state/version (OUTCOME_RECORDED), and whereabouts verified_kind',
      () async {
        await repo.login(
          username: 'koor_desa',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Desa-Phone',
        );

        // 1. ACK with old report_version_id and drill mode MUST NOT increment active cycle
        await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId:
                '10000000-0000-4000-8000-000000000099', // old/mismatch
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'visit',
            confirmationMethod: 'assisted',
            mode: AppMode.drill,
          ),
        );
        await repo.syncNow();
        expect((await repo.watchDashboard().first).confirmedHouseholds, 7);
        expect((await repo.watchSync().first).reviewRequiredCount, 2);

        // 2. Valid ACK increments 7 -> 8; duplicate ACK stays 8
        await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        final ackSync = await repo.syncNow();
        expect(ackSync.dataOrNull?.pushedAccepted, 1);
        expect((await repo.watchDashboard().first).confirmedHouseholds, 8);

        // 3. Task transitions ASSIGNED -> IN_PROGRESS (v2) -> OUTCOME_RECORDED (v3); stale version -> conflict
        await repo.enqueueTaskStart(
          const TaskStartCommand(
            taskId: '10000000-0000-4000-8000-000000000091',
            expectedVersion: 99, // stale
          ),
        );
        final staleTaskSync = await repo.syncNow();
        expect(staleTaskSync.dataOrNull?.pushedConflict, 1);

        await repo.enqueueTaskStart(
          const TaskStartCommand(
            taskId: '10000000-0000-4000-8000-000000000091',
            expectedVersion: 1,
          ),
        );
        await repo.syncNow();
        final startedTask =
            (await repo
                    .watchTasks(const TaskFilter(onlyAssignedToMe: false))
                    .first)
                .firstWhere(
                  (t) => t.id == '10000000-0000-4000-8000-000000000091',
                );
        expect(startedTask.status, 'IN_PROGRESS');
        expect(startedTask.version, 2);

        const outcome = TaskOutcomeCommand(
          taskId: '10000000-0000-4000-8000-000000000091',
          expectedVersion: 2,
          outcomeCode: 'DELIVERED',
        );
        final outcomeReceipt = await repo.enqueueTaskOutcome(outcome);
        expect((await repo.enqueueTaskOutcome(outcome)).dataOrNull, isNull);
        // Verify exported canonical envelope matches 18-field schema & uses `outcome` key
        final qr = (await repo.exportQr(
          outcomeReceipt.dataOrNull!.eventId,
        )).dataOrNull!;
        final bodyPart = qr.substring('JAGA2:'.length).split('.').first;
        final decoded =
            jsonDecode(
                  utf8.decode(base64Url.decode(base64Url.normalize(bodyPart))),
                )
                as Map<String, dynamic>;
        expect(decoded.length, 18);
        expect(decoded['expected_version'], 2);
        expect(
          (decoded['payload'] as Map<String, dynamic>)['outcome'],
          'DELIVERED',
        );

        await repo.syncNow();
        final recordedTask =
            (await repo
                    .watchTasks(const TaskFilter(onlyAssignedToMe: false))
                    .first)
                .firstWhere(
                  (t) => t.id == '10000000-0000-4000-8000-000000000091',
                );
        expect(recordedTask.status, 'OUTCOME_RECORDED');
        expect(recordedTask.version, 3);

        // 4. Whereabouts verification: maps non-shelter kind accurately, rejects wrong op / non-target / missing site
        await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000610', // target #10
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_DEPARTED',
            methodCode: 'physical',
          ),
        );
        // Non-target resident (#20) rejected
        await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000620',
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_DEPARTED',
            methodCode: 'physical',
          ),
        );
        // Shelter verify without site_id rejected
        await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000611',
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'physical',
            siteId: null,
          ),
        );
        final verifySync = await repo.syncNow();
        expect(verifySync.dataOrNull?.pushedAccepted, 1);
        expect(verifySync.dataOrNull?.pushedRejected, 2);

        final res10 = (await repo.watchResidents().first).firstWhere(
          (r) => r.id == '10000000-0000-4000-8000-000000000610',
        );
        expect(res10.whereabouts, WhereaboutsStatus.verifiedDeparted);
      },
    );

    test(
      'QR inspect rejects padded/non-ASCII input and importQr always fails closed even with constructed preview true',
      () async {
        await repo.login(
          username: 'koor_desa',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Desa-Phone',
        );

        // Padded base64url rejected
        final paddedBody = base64Url.encode(utf8.encode('{"a":1}'));
        expect(paddedBody, contains('='));
        expect(
          (await repo.inspectQr(
            'JAGA2:$paddedBody.${'A' * 86}',
          )).failureOrNull?.kind,
          AppFailureKind.malformedPayload,
        );

        // Non-ASCII rejected
        expect(
          (await repo.inspectQr(
            'JAGA2:abc\u00e9.${'A' * 86}',
          )).failureOrNull?.kind,
          AppFailureKind.malformedPayload,
        );

        // Caller-constructed QrPreview with signatureVerifiedLocally: true MUST still fail closed
        final forgedPreview = QrPreview(
          rawEnvelope: 'JAGA2:abc.${'A' * 86}',
          eventId: '10000000-0000-4000-8000-000000000999',
          type: Jaga2EventType.ackReceived,
          subjectId: '10000000-0000-4000-8000-000000000508',
          actorId: '10000000-0000-4000-8000-000000000014',
          occurredAtUtc: DateTime.utc(2026, 12, 10, 12, 0, 0),
          bodySha256Hex: 'deadbeef',
          signatureVerifiedLocally: true,
          isDuplicateLocally: false,
        );
        final imported = await repo.importQr(forgedPreview);
        expect(imported.isFailure, isTrue);
        expect(imported.failureOrNull?.code, 'QR_VERIFICATION_UNAVAILABLE');
      },
    );

    test(
      'outbox is isolated per account across logins and TaskFilter supports value equality',
      () async {
        await repo.login(
          username: 'relawan',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Relawan-Phone',
        );
        repo.simulateOffline = true;
        await repo.enqueueTaskStart(
          const TaskStartCommand(
            taskId: '10000000-0000-4000-8000-000000000091',
            expectedVersion: 1,
          ),
        );
        expect((await repo.watchSync().first).pendingCount, 1);

        // Switching account must not leak relawan's pending outbox to koor_desa
        repo.simulateOffline = false;
        await repo.login(
          username: 'koor_desa',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Desa-Phone',
        );
        expect((await repo.watchSync().first).pendingCount, 0);

        const a = TaskFilter(onlyAssignedToMe: true, status: 'ASSIGNED');
        const b = TaskFilter(onlyAssignedToMe: true, status: 'ASSIGNED');
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
      },
    );

    test(
      'isolates drill mode for help/task events and enforces site.kind & posko grant on whereabouts verification',
      () async {
        await repo.login(
          username: 'koor_desa',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Desa-Phone',
        );

        final initialHelpCount = (await repo.watchHelpRequests().first).length;
        final initialDash = await repo.watchDashboard().first;

        // 1. Drill help & task events must NOT leak into operational overlays or state
        await repo.enqueueHelpRequest(
          const HelpRequestCommand(
            subjectKind: SubjectKind.household,
            subjectId: '10000000-0000-4000-8000-000000000508',
            category: 'mobility',
            mode: AppMode.drill,
          ),
        );
        await repo.enqueueTaskStart(
          const TaskStartCommand(
            taskId: '10000000-0000-4000-8000-000000000091',
            expectedVersion: 1,
            mode: AppMode.drill,
          ),
        );
        await repo.enqueueTaskOutcome(
          const TaskOutcomeCommand(
            taskId: '10000000-0000-4000-8000-000000000091',
            expectedVersion: 1,
            outcomeCode: 'DELIVERED',
            mode: AppMode.drill,
          ),
        );

        // No drill pending overlay added to operational lists
        expect((await repo.watchHelpRequests().first).length, initialHelpCount);
        final taskBeforeSync =
            (await repo
                    .watchTasks(const TaskFilter(onlyAssignedToMe: false))
                    .first)
                .firstWhere(
                  (t) => t.id == '10000000-0000-4000-8000-000000000091',
                );
        expect(taskBeforeSync.hasPendingLocalUpdate, isFalse);

        final drillSync = await repo.syncNow();
        expect(drillSync.dataOrNull?.pushedAccepted, 0);
        expect((await repo.watchSync().first).reviewRequiredCount, 3);
        expect((await repo.watchHelpRequests().first).length, initialHelpCount);
        final taskAfterSync =
            (await repo
                    .watchTasks(const TaskFilter(onlyAssignedToMe: false))
                    .first)
                .firstWhere(
                  (t) => t.id == '10000000-0000-4000-8000-000000000091',
                );
        expect(taskAfterSync.status, 'ASSIGNED');
        expect(taskAfterSync.version, 1);
        expect(
          (await repo.watchDashboard().first).openHelpRequests,
          initialDash.openHelpRequests,
        );

        // 2. Site kind mismatch rejected: VERIFIED_SHELTER using assembly site (302)
        //    and VERIFIED_ASSEMBLY using shelter site (301)
        await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000612',
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'physical',
            siteId: '10000000-0000-4000-8000-000000000302',
          ),
        );
        await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000613',
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_ASSEMBLY',
            methodCode: 'physical',
            siteId: '10000000-0000-4000-8000-000000000301',
          ),
        );
        final mismatchSync = await repo.syncNow();
        expect(mismatchSync.dataOrNull?.pushedAccepted, 0);
        expect(mismatchSync.dataOrNull?.pushedRejected, 2);

        // 3. Posko officer site grant: rejected on ungranted assembly site (302),
        //    accepted on granted shelter site (301)
        await repo.login(
          username: 'posko',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Posko-Phone',
        );
        await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000614',
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_ASSEMBLY',
            methodCode: 'physical',
            siteId: '10000000-0000-4000-8000-000000000302',
          ),
        );
        await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000615',
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'physical',
            siteId: '10000000-0000-4000-8000-000000000301',
          ),
        );
        final poskoSync = await repo.syncNow();
        expect(poskoSync.dataOrNull?.pushedRejected, 1);
        expect(poskoSync.dataOrNull?.pushedAccepted, 1);
      },
    );
  });
}
