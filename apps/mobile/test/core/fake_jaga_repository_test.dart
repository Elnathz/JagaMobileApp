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

        final volcanoes = await repo.watchPublicVolcanoes().first;
        expect(volcanoes, isNotEmpty);

        // Private projections must be empty/zeroed for guest
        expect(await repo.watchHouseholds().first, isEmpty);
        expect(await repo.watchResidents().first, isEmpty);
        expect(await repo.watchInbox().first, isEmpty);
        final dash = await repo.watchDashboard().first;
        expect(dash.snapshotHouseholds, 0);
        expect(dash.confirmedHouseholds, 0);
        final sync = await repo.watchSync().first;
        expect(sync.sseConnected, isFalse);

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
      'enforces role scoping for warga, relawan, koordinator RT, and revoked lease lock',
      () async {
        // Warga: sees only own household (1 HH, 2 residents), cannot admin or verify
        await repo.login(
          username: 'warga',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Warga-Phone',
        );
        expect((await repo.watchHouseholds().first).length, 1);
        expect((await repo.watchResidents().first).length, 2);

        final wargaAdmin = await repo.executeAdmin(
          const AdminCommand(
            action: 'OPEN_CYCLE',
            idempotencyKey: 'idem-1',
            payload: <String, dynamic>{},
          ),
        );
        expect(wargaAdmin.failureOrNull?.code, 'ROLE_FORBIDDEN');

        final wargaVerify = await repo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: '10000000-0000-4000-8000-000000000401',
            residentId: '10000000-0000-4000-8000-000000000615',
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'physical',
            evidenceRef: 'ev-1',
          ),
        );
        expect(wargaVerify.failureOrNull?.code, 'CAPABILITY_REQUIRED');

        // Relawan: watchTasks respects onlyAssignedToMe and task scope
        await repo.login(
          username: 'relawan',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Relawan-Phone',
        );
        final myTasks = await repo
            .watchTasks(const TaskFilter(onlyAssignedToMe: true))
            .first;
        expect(myTasks.length, 1);
        expect(myTasks.first.assignedToMe, isTrue);

        // Koordinator RT: isolated to RT 01 (6 households, 12 residents)
        await repo.login(
          username: 'koor_rt',
          password: 'SyntheticPassword123!',
          deviceLabel: 'RT-Phone',
        );
        expect((await repo.watchHouseholds().first).length, 6);
        expect((await repo.watchResidents().first).length, 12);

        // Cross-RT household ACK rejected
        final crossRtAck = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508', // RT 02
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        expect(crossRtAck.failureOrNull?.kind, AppFailureKind.notFound);

        // Revoked lease locks private reads & writes, but public reports stay readable
        repo.setLeaseStatusForTesting(LeaseStatus.revoked);
        expect(await repo.watchHouseholds().first, isEmpty);
        expect(await repo.watchResidents().first, isEmpty);
        expect(await repo.watchInbox().first, isEmpty);
        expect(await repo.watchLatestReport().first, isNotNull);

        final lockedAck = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000501',
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        expect(lockedAck.failureOrNull?.code, 'LEASE_LOCKED');
      },
    );

    test(
      'syncNow applies deterministic idempotent projections and rejects invalid IDs',
      () async {
        await repo.login(
          username: 'koor_desa',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Desa-Phone',
        );

        final beforeDash = await repo.watchDashboard().first;
        expect(beforeDash.snapshotHouseholds, 12);
        expect(beforeDash.confirmedHouseholds, 7);

        // Invalid household ID rejected
        final badAck = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '00000000-0000-4000-8000-999999999999',
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        expect(badAck.failureOrNull?.kind, AppFailureKind.notFound);

        // Go offline and enqueue ACK for unconfirmed household HH08
        repo.simulateOffline = true;
        final ack = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        expect(ack.isSuccess, isTrue);

        // Before sync: server count still 7, pending flag true
        final pendingDash = await repo.watchDashboard().first;
        expect(pendingDash.confirmedHouseholds, 7);
        expect(pendingDash.localPendingEvents, 1);
        final hhPending = (await repo.watchHouseholds().first).firstWhere(
          (h) => h.id == '10000000-0000-4000-8000-000000000508',
        );
        expect(hhPending.acknowledgedCurrentCycle, isFalse);
        expect(hhPending.hasPendingLocalAck, isTrue);

        // Logout blocked while pending exists
        expect(
          (await repo.logout()).failureOrNull?.code,
          'PENDING_OUTBOX_EXISTS',
        );

        // Go online and sync -> count becomes 8, pending flag cleared
        repo.simulateOffline = false;
        final sync1 = await repo.syncNow();
        expect(sync1.isSuccess, isTrue);
        expect(sync1.dataOrNull?.pushedAccepted, 1);

        final afterDash = await repo.watchDashboard().first;
        expect(afterDash.confirmedHouseholds, 8);
        expect(afterDash.localPendingEvents, 0);
        final hhSynced = (await repo.watchHouseholds().first).firstWhere(
          (h) => h.id == '10000000-0000-4000-8000-000000000508',
        );
        expect(hhSynced.acknowledgedCurrentCycle, isTrue);
        expect(hhSynced.hasPendingLocalAck, isFalse);

        // Duplicate ACK for same household -> idempotent no-op, count stays 8
        await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        final sync2 = await repo.syncNow();
        expect(sync2.dataOrNull?.pushedDuplicate, 1);
        expect((await repo.watchDashboard().first).confirmedHouseholds, 8);
      },
    );

    test(
      'QR inspect rejects malformed/missing fields and importQr fails closed when unverified',
      () async {
        await repo.login(
          username: 'koor_desa',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Desa-Phone',
        );

        // Invalid prefix / tampered QR rejected
        final badPrefix = await repo.inspectQr('JAGA1:abc.${'A' * 86}');
        expect(badPrefix.failureOrNull?.kind, AppFailureKind.malformedPayload);

        // Missing required fields (no invented UUID/actor/time)
        final missingFieldsBody = base64Url
            .encode(utf8.encode('{"schema_version":2}'))
            .replaceAll('=', '');
        final missingFields = await repo.inspectQr(
          'JAGA2:$missingFieldsBody.${'A' * 86}',
        );
        expect(
          missingFields.failureOrNull?.kind,
          AppFailureKind.malformedPayload,
        );

        // Exported fixture QR previews exact fields & flags duplicate,
        // but importQr MUST fail closed because signatureVerifiedLocally is false.
        final ack = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'visit',
            confirmationMethod: 'assisted',
          ),
        );
        final qr = (await repo.exportQr(ack.dataOrNull!.eventId)).dataOrNull!;
        final preview = await repo.inspectQr(qr);
        expect(preview.isSuccess, isTrue);
        expect(preview.dataOrNull?.eventId, ack.dataOrNull!.eventId);
        expect(preview.dataOrNull?.isDuplicateLocally, isTrue);
        expect(preview.dataOrNull?.signatureVerifiedLocally, isFalse);

        final imported = await repo.importQr(preview.dataOrNull!);
        expect(imported.isFailure, isTrue);
        expect(imported.failureOrNull?.code, 'UNVERIFIED_QR_SIGNATURE');
      },
    );

    test('TaskFilter supports value equality for Riverpod family keys', () {
      const a = TaskFilter(onlyAssignedToMe: true, status: 'ASSIGNED');
      const b = TaskFilter(onlyAssignedToMe: true, status: 'ASSIGNED');
      const c = TaskFilter(onlyAssignedToMe: false, status: 'ASSIGNED');
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });
}
