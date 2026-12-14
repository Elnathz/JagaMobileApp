import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

const _account = '00000000-0000-4000-8000-000000000001';
const _membership = '00000000-0000-4000-8000-000000000002';
const _community = '00000000-0000-4000-8000-000000000003';
const _household = '00000000-0000-4000-8000-000000000004';
const _device = '00000000-0000-4000-8000-000000000005';
const _lease = '00000000-0000-4000-8000-000000000006';
const _serverKey = '00000000-0000-4000-8000-000000000007';
const _cycle = '00000000-0000-4000-8000-000000000008';
const _report = '00000000-0000-4000-8000-000000000009';
const _task = '00000000-0000-4000-8000-000000000010';

const _ack = AckCommand(
  cycleId: _cycle,
  reportVersionId: _report,
  householdId: _household,
  channel: 'app',
  confirmationMethod: 'self',
);

typedef _SignedBody = ({
  Map<String, dynamic> body,
  List<int> bytes,
  List<int> signature,
});

String _utc(DateTime value) => value.toUtc().toIso8601String();

class _FixtureTransport implements HttpClientAdapter {
  _FixtureTransport({this.badLease = false});

  final bool badLease;
  final List<List<_SignedBody>> submissions = [];
  FutureOr<(int, Object)> Function(List<_SignedBody>)? submit;
  late List<int> devicePublicKey;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, data) = await _route(options);
    return ResponseBody.fromString(
      jsonEncode(
        status >= 400
            ? data
            : {
                'data': data,
                'meta': {
                  'request_id': 'fixture-request',
                  'server_time': _utc(DateTime.now()),
                  'mode': 'fixture',
                  'scope_epoch': 3,
                },
              },
      ),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  Future<(int, Object)> _route(RequestOptions options) async {
    switch (options.path) {
      case '/api/v1/auth/login':
        return (
          200,
          {
            'account_id': _account,
            'membership_id': _membership,
            'community_id': _community,
            'role': 'coordinator',
            'area_id': null,
            'household_id': null,
            'must_change_password': false,
            'device_registered': false,
            'access_token': 'fixture-access',
            'access_expires_in': 900,
            'refresh_token': 'fixture-refresh',
            'refresh_expires_in': 86400,
          },
        );
      case '/api/v1/devices/provision':
        final keyId = (options.data as Map)['key_id'];
        devicePublicKey = Jaga2Codec.decodeBase64UrlNoPad(
          options.data['public_key_b64'] as String,
        );
        final engine = Ed25519();
        final server = await engine.newKeyPair();
        final publicKey = await server.extractPublicKey();
        final now = DateTime.now().toUtc();
        final issued = _utc(now);
        final expires = _utc(now.add(const Duration(hours: 1)));
        final claims = JcsCanonicalizer.canonicalizeToBytes({
          'v': 2,
          'actor_id': badLease ? _household : _account,
          'community_id': _community,
          'membership_id': _membership,
          'device_id': _device,
          'key_id': keyId,
          'lease_id': _lease,
          'scope_epoch': 3,
          'roster_version': 1,
          'server_key_id': _serverKey,
          'issued_at': issued,
          'expires_at': expires,
        });
        final signature = await engine.sign([
          ...utf8.encode('JAGA-LEASE-V2\u0000'),
          ...claims,
        ], keyPair: server);
        return (
          201,
          {
            'device_id': _device,
            'key_id': keyId,
            'lease': {
              'lease_id': _lease,
              'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claims),
              'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(signature.bytes),
              'server_key_id': _serverKey,
              'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(
                publicKey.bytes,
              ),
              'issued_at': issued,
              'expires_at': expires,
              'scope_epoch': 3,
              'roster_version': 1,
            },
          },
        );
      case '/api/v1/sync/events':
        expect(options.headers['Authorization'], 'Bearer fixture-access');
        final decoded = <_SignedBody>[];
        for (final raw in (options.data as Map)['events'] as List) {
          final bytes = Jaga2Codec.decodeBase64UrlNoPad(
            raw['body_b64'] as String,
          );
          final signature = Jaga2Codec.decodeBase64UrlNoPad(
            raw['signature_b64'] as String,
          );
          decoded.add((
            body: jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
            bytes: bytes,
            signature: signature,
          ));
        }
        submissions.add(decoded);
        return submit?.call(decoded) ?? (200, _receipts(decoded));
      case '/api/v1/bootstrap':
        return (200, _bootstrap());
      case '/api/v1/sync/pull':
        return (
          200,
          {
            'mode': 'operational',
            'epoch': 1,
            'scope_epoch': 3,
            'last_seq': 10,
            'next_cursor': 'fixture-cursor',
            'has_more': false,
            'items': [],
          },
        );
      case '/api/v1/public/volcanoes':
      case '/api/v1/public/guides':
      case '/api/v1/public/sites':
        return (200, []);
      case '/api/v1/public/roads':
      case '/api/v1/inbox':
      case '/api/v1/road-reports':
      case '/api/v1/devices/trust':
      case '/api/v1/accounts':
      case '/api/v1/handovers':
      case '/api/v1/reviews':
      case '/api/v1/visitors':
      case '/api/v1/followups':
      case '/api/v1/contingency':
        return (
          404,
          {
            'error': {
              'code': 'NOT_FOUND',
              'message': 'Not mocked',
              'request_id': 'fixture-request',
            },
          },
        );
      case '/api/v1/auth/logout':
        return (200, {});
      default:
        throw StateError('Unexpected route ${options.path}');
    }
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _receipts(
  List<_SignedBody> batch, {
  bool duplicate = false,
}) => {
  'receipts': [
    for (final item in batch)
      {
        'event_id': item.body['event_id'],
        'body_sha256_hex': Jaga2Codec.sha256Hex(item.bytes),
        'result': 'accepted',
        'applied': true,
        'duplicate': duplicate,
        'code': 'APPLIED',
        'server_received_at': _utc(DateTime.now()),
        'change_seq': 1,
        'resource_version': 1,
      },
  ],
};

Map<String, Object?> _bootstrap() => {
  'mode': 'operational',
  'data_mode': 'fixture',
  'epoch': 1,
  'last_seq': 10,
  'cursor': 'fixture-cursor',
  'server_time_utc': _utc(DateTime.now()),
  'active_cycle_id': null,
  'active_operation_id': null,
  'session': {
    'account_id': _account,
    'membership_id': _membership,
    'community_id': _community,
    'role': 'coordinator',
    'area_id': null,
    'household_id': null,
    'scope_epoch': 3,
  },
  'counts': {
    'open_help_requests': 0,
    'unread_inbox_items': 0,
    'open_reviews': 0,
  },
  'snapshot': {
    for (final name in [
      'areas',
      'households',
      'cycles',
      'acknowledgements',
      'operations',
      'operation_targets',
      'sites',
      'residents',
      'priority_assessments',
      'person_operation_state',
      'visitors',
      'help_requests',
      'tasks',
      'stays',
      'recovery_cases',
      'contingency_journals',
      'review_cases',
      'inbox_items',
    ])
      name: [],
  },
};

Future<
  ({HttpJagaRepository repo, JagaDatabase db, AppResult<SessionState> login})
>
_repository(_FixtureTransport fixture) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
  dio.httpClientAdapter = fixture;
  final api = ApiClient(dio);
  final secrets = InMemorySecretStore();
  final db = JagaDatabase(NativeDatabase.memory());
  final repo = HttpJagaRepository(
    client: api,
    database: db,
    projectionSecrets: secrets,
    sessionClient: AuthSessionClient(
      api: AuthApi(api),
      store: SessionStore(secrets),
      deviceKeys: DeviceKeyManager(secrets),
    ),
  );
  addTearDown(() async {
    repo.dispose();
    await db.close();
  });
  final login = await repo.login(
    username: 'fixture',
    password: 'fixture',
    deviceLabel: 'Fixture',
  );
  return (repo: repo, db: db, login: login);
}

void main() {
  test(
    'four commands store pending canonical events and push their exact signatures',
    () async {
      final fixture = _FixtureTransport();
      final h = await _repository(fixture);
      expect(h.login.isSuccess, isTrue);
      final local = [
        await h.repo.enqueueAcknowledgement(_ack),
        await h.repo.enqueueHelpRequest(
          const HelpRequestCommand(
            subjectKind: SubjectKind.household,
            subjectId: _household,
            category: 'mobility',
            cycleId: _cycle,
          ),
        ),
        await h.repo.enqueueTaskStart(
          const TaskStartCommand(taskId: _task, expectedVersion: 1),
        ),
        await h.repo.enqueueTaskOutcome(
          const TaskOutcomeCommand(
            taskId: _task,
            expectedVersion: 2,
            outcomeCode: 'ASSISTED',
          ),
        ),
      ];
      expect(
        local.map((item) => item.dataOrNull?.status),
        List.filled(4, OutboxStatus.pending),
      );
      expect(fixture.submissions, isEmpty);
      final stored = await h.db.select(h.db.outboxEvents).get();
      expect(stored.length, 4);
      expect((await h.db.select(h.db.localOverlays).get()).length, 4);
      expect((await h.db.select(h.db.eventReceipts).get()), isEmpty);
      final result = await h.repo.syncNow();
      expect(result.failureOrNull, isNull);
      expect(result.dataOrNull?.pushedAccepted, 4);
      expect(fixture.submissions.map((item) => item.length), [3, 1]);
      final batch = [for (final item in fixture.submissions) ...item];
      expect(batch.map((item) => item.body['type']), [
        'ACK_RECEIVED',
        'HELP_REQUESTED',
        'TASK_STARTED',
        'TASK_OUTCOME',
      ]);
      expect(batch[0].body['report_version_id'], _report);
      expect(batch[1].body['payload'], {
        'category': 'mobility',
        'subject_ref_id': _household,
      });
      expect(batch[2].body['expected_version'], 1);
      expect(batch[3].body['expected_version'], 2);
      expect(batch[3].body['payload'], {'outcome': 'ASSISTED'});
      for (final item in batch) {
        final row = stored.singleWhere(
          (row) => row.eventId == item.body['event_id'],
        );
        expect(item.body['actor_id'], _account);
        expect(item.body['device_id'], _device);
        expect(item.body['lease_id'], _lease);
        expect(item.bytes, row.canonicalBodyBytes);
        expect(item.signature, row.signatureBytes);
        expect(
          await Jaga2Codec.verifyEventSignature(
            publicKeyBytes: fixture.devicePublicKey,
            canonicalBodyBytes: item.bytes,
            signatureBytes: item.signature,
          ),
          isTrue,
        );
      }
      expect((await h.db.select(h.db.eventReceipts).get()).length, 4);
    },
  );

  test(
    'a signed grant for another actor cannot create a local event',
    () async {
      final fixture = _FixtureTransport(badLease: true);
      final h = await _repository(fixture);
      final result = await h.repo.enqueueAcknowledgement(_ack);
      expect(result.isSuccess, isFalse);
      expect(await h.db.select(h.db.outboxEvents).get(), isEmpty);
      expect(fixture.submissions, isEmpty);
    },
  );

  test(
    'lost response keeps bytes and id pending for the duplicate receipt',
    () async {
      final fixture = _FixtureTransport();
      final h = await _repository(fixture);
      expect((await h.repo.enqueueAcknowledgement(_ack)).isSuccess, isTrue);
      fixture.submit = (_) => (
        503,
        {
          'error': {
            'code': 'UNAVAILABLE',
            'message': 'Fixture',
            'request_id': 'fixture-request',
          },
        },
      );
      expect((await h.repo.syncNow()).isSuccess, isFalse);
      final initial = await h.db.select(h.db.outboxEvents).getSingle();
      expect(initial.status, OutboxStatus.pending.name);
      expect(await h.db.select(h.db.eventReceipts).get(), isEmpty);
      await h.db
          .update(h.db.outboxEvents)
          .write(const OutboxEventsCompanion(nextRetryAtUtc: Value(null)));
      fixture.submit = (batch) => (200, _receipts(batch, duplicate: true));
      expect((await h.repo.syncNow()).dataOrNull?.pushedDuplicate, 1);
      final sent = fixture.submissions.last.single;
      expect(sent.body['event_id'], initial.eventId);
      expect(sent.bytes, initial.canonicalBodyBytes);
      expect(sent.signature, initial.signatureBytes);
      expect(
        (await h.db.select(h.db.outboxEvents).getSingle()).status,
        OutboxStatus.synced.name,
      );
    },
  );
}
