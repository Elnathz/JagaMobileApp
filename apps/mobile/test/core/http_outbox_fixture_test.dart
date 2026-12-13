import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _FixtureOutbox {
  _FixtureOutbox(this.client)
    : database = JagaDatabase(NativeDatabase.memory()),
      secrets = InMemorySecretStore();

  final ApiClient client;
  final JagaDatabase database;
  final InMemorySecretStore secrets;
  late final sessions = SessionStore(secrets);
  late final repository = HttpJagaRepository(
    client: client,
    database: database,
    projectionSecrets: secrets,
    sessionClient: AuthSessionClient(
      api: AuthApi(client),
      store: sessions,
      deviceKeys: DeviceKeyManager(secrets),
    ),
  );

  Future<SyncBootstrap> signIn(String username) async {
    final login = await repository.login(
      username: username,
      password: Platform.environment['JAGA_TEST_FIXTURE_PASSWORD']!,
      deviceLabel: 'Pengujian outbox fixture',
    );
    expect(login.failureOrNull, isNull);
    final session = login.dataOrNull!;
    expect(session.dataMode, DataMode.fixture);
    final identity = (await sessions.read())!;
    return SyncApi(client).bootstrap(session: session, identity: identity);
  }

  Future<SyncRunResult> sync() async {
    final result = await repository.syncNow();
    expect(result.failureOrNull, isNull);
    return result.dataOrNull!;
  }

  Future<void> close() async {
    repository.dispose();
    await database.close();
  }
}

void main() {
  final fixturePort = int.tryParse(
    Platform.environment['JAGA_TEST_FIXTURE_PORT'] ?? '',
  );
  ApiClient fixtureClient() => ApiClient.forBaseUrl(
    baseUrl: 'http://127.0.0.1:$fixturePort',
    connectTimeout: const Duration(seconds: 3),
    receiveTimeout: const Duration(seconds: 10),
  );
  final enabled =
      fixturePort != null &&
      Platform.environment['JAGA_TEST_OUTBOX_WRITES'] == '1';

  test(
    'Axum accepts signed acknowledgement and assistance through the local outbox',
    () async {
      final h = _FixtureOutbox(fixtureClient());
      addTearDown(h.close);
      final snapshot = await h.signIn('warga_demo');
      final household = snapshot.projections.entries
          .firstWhere((entry) => entry.key.startsWith('household/'))
          .value;
      final cycle = snapshot.projections.entries
          .firstWhere(
            (entry) =>
                entry.key.startsWith('cycle/') &&
                entry.value['status'] == 'OPEN',
          )
          .value;
      final ack = await h.repository.enqueueAcknowledgement(
        AckCommand(
          cycleId: cycle['id']! as String,
          reportVersionId: cycle['report_version_id']! as String,
          householdId: household['id']! as String,
          channel: 'app',
          confirmationMethod: 'self',
        ),
      );
      final help = await h.repository.enqueueHelpRequest(
        HelpRequestCommand(
          subjectKind: SubjectKind.household,
          subjectId: household['id']! as String,
          category: 'transport',
          cycleId: cycle['id']! as String,
        ),
      );
      expect(
        ack.dataOrNull?.status,
        OutboxStatus.pending,
        reason: ack.failureOrNull?.code,
      );
      expect(
        help.dataOrNull?.status,
        OutboxStatus.pending,
        reason: help.failureOrNull?.code,
      );
      final sync = await h.sync();
      expect(sync.pushedAccepted, 2);
      final receipts = await h.database.select(h.database.eventReceipts).get();
      expect(
        receipts.map((r) => r.eventId),
        unorderedEquals([ack.dataOrNull!.eventId, help.dataOrNull!.eventId]),
      );
      expect(receipts.map((r) => r.result), everyElement('accepted'));
    },
    skip: enabled
        ? false
        : 'Requires disposable seeded fixture Axum over loopback',
  );

  test(
    'Axum accepts signed task start and outcome at the expected versions',
    () async {
      final h = _FixtureOutbox(fixtureClient());
      addTearDown(h.close);
      final snapshot = await h.signIn('relawan_demo');
      final task = snapshot.projections.entries
          .firstWhere(
            (entry) =>
                entry.key.startsWith('task/') &&
                entry.value['status'] == 'ASSIGNED',
          )
          .value;
      final taskId = task['id']! as String;
      final start = await h.repository.enqueueTaskStart(
        TaskStartCommand(
          taskId: taskId,
          expectedVersion: task['version']! as int,
        ),
      );
      expect(
        start.dataOrNull?.status,
        OutboxStatus.pending,
        reason: start.failureOrNull?.code,
      );
      expect((await h.sync()).pushedAccepted, 1);
      final startReceipt = await h.database
          .select(h.database.eventReceipts)
          .getSingle();
      final outcome = await h.repository.enqueueTaskOutcome(
        TaskOutcomeCommand(
          taskId: taskId,
          expectedVersion: startReceipt.resourceVersion!,
          outcomeCode: 'DELIVERED',
        ),
      );
      expect(
        outcome.dataOrNull?.status,
        OutboxStatus.pending,
        reason: outcome.failureOrNull?.code,
      );
      expect((await h.sync()).pushedAccepted, 1);
      final receipts = await h.database.select(h.database.eventReceipts).get();
      expect(
        receipts.map((r) => r.eventId),
        unorderedEquals([
          start.dataOrNull!.eventId,
          outcome.dataOrNull!.eventId,
        ]),
      );
      expect(receipts.map((r) => r.result), everyElement('accepted'));
    },
    skip: enabled
        ? false
        : 'Requires disposable seeded fixture Axum over loopback',
  );
}
