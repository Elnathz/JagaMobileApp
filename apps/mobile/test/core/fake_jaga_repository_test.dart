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
      'starts in guest read-only mode with public fixture data only',
      () async {
        final session = await repo.watchSession().first;
        expect(session.isGuest, isTrue);
        expect(session.dataMode, DataMode.fixture);

        final volcanoes = await repo.watchPublicVolcanoes().first;
        expect(volcanoes, isNotEmpty);
        expect(volcanoes.first.dataMode, DataMode.fixture);

        final residents = await repo.watchResidents().first;
        expect(residents, isEmpty);

        final ackResult = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: '10000000-0000-4000-8000-000000000041',
            reportVersionId: '10000000-0000-4000-8000-000000000031',
            householdId: '10000000-0000-4000-8000-000000000508',
            channel: 'app',
            confirmationMethod: 'self',
          ),
        );
        expect(ackResult.isFailure, isTrue);
        expect(ackResult.failureOrNull?.kind, AppFailureKind.forbidden);
        expect(ackResult.failureOrNull?.code, 'GUEST_READ_ONLY');
      },
    );

    test(
      'authenticated enqueue returns local pending receipt without inflating server count',
      () async {
        final login = await repo.login(
          username: 'relawan',
          password: 'SyntheticPassword123!',
          deviceLabel: 'Test-Phone',
        );
        expect(login.isSuccess, isTrue);
        expect(login.dataOrNull?.role, UserRole.relawan);

        final households = await repo.watchHouseholds().first;
        final residents = await repo.watchResidents().first;
        final op = await repo.watchActiveOperation().first;
        expect(households.length, 12);
        expect(residents.length, 24);
        expect(op?.targetPersonCount, 16);

        final beforeDash = await repo.watchDashboard().first;
        expect(beforeDash.confirmedHouseholds, 7);
        expect(beforeDash.localPendingEvents, 0);

        // Simulate going offline before field action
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
        expect(ack.dataOrNull?.status, OutboxStatus.pending);

        // Authoritative server count must NOT increase while pending
        final afterDash = await repo.watchDashboard().first;
        expect(afterDash.confirmedHouseholds, 7);
        expect(afterDash.localPendingEvents, 1);

        // Logout guard prevents losing pending outbox silently
        final logoutBlocked = await repo.logout();
        expect(logoutBlocked.failureOrNull?.code, 'PENDING_OUTBOX_EXISTS');

        // Export JAGA2 QR while offline
        final qr = await repo.exportQr(ack.dataOrNull!.eventId);
        expect(qr.isSuccess, isTrue);
        expect(qr.dataOrNull, startsWith('JAGA2:'));

        // Offline sync returns typed offline failure
        final offlineSync = await repo.syncNow();
        expect(offlineSync.failureOrNull?.kind, AppFailureKind.offline);

        // Restoring connectivity syncs pending event
        repo.simulateOffline = false;
        final onlineSync = await repo.syncNow();
        expect(onlineSync.isSuccess, isTrue);
        expect(onlineSync.dataOrNull?.pushedAccepted, 1);
      },
    );
  });
}
