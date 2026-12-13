import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

const _account = '00000000-0000-4000-8000-000000000001';
const _membership = '00000000-0000-4000-8000-000000000002';
const _community = '00000000-0000-4000-8000-000000000003';
const _resident = '00000000-0000-4000-8000-000000000004';
const _time = '2026-12-13T10:00:00Z';

Map<String, Object?> _bootstrap() => {
  'mode': 'operational',
  'data_mode': 'fixture',
  'epoch': 2,
  'last_seq': 10,
  'cursor': 'snapshot-cursor',
  'server_time_utc': _time,
  'active_cycle_id': null,
  'active_operation_id': null,
  'session': {
    'account_id': _account,
    'membership_id': _membership,
    'community_id': _community,
    'role': 'resident',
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
    for (final key in [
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
      key: key == 'residents'
          ? [
              {
                'id': _resident,
                'community_id': _community,
                'display_name': 'Nama Fixture',
              },
            ]
          : [],
  },
};

class _Transport implements HttpClientAdapter {
  _Transport(this.respond);

  final FutureOr<(int, Map<String, Object?>)> Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, data) = switch (options.path) {
      '/api/v1/public/volcanoes' ||
      '/api/v1/public/guides' ||
      '/api/v1/public/sites' => (200, const <Object?>[]),
      '/api/v1/public/roads' || '/api/v1/inbox' || '/api/v1/road-reports' => (
        404,
        <String, Object?>{
          'error': {
            'code': 'NOT_FOUND',
            'message': 'Not mocked',
            'request_id': 'fixture-request',
          },
        },
      ),
      _ => await respond(options),
    };
    return ResponseBody.fromString(
      jsonEncode(
        status == 200
            ? {
                'data': data,
                'meta': {
                  'request_id': 'fixture-request',
                  'server_time': _time,
                  'mode': 'fixture',
                  'scope_epoch': 3,
                },
              }
            : data,
      ),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<({HttpJagaRepository repo, JagaDatabase db})> _repository(
  FutureOr<(int, Map<String, Object?>)> Function(RequestOptions) respond, {
  File? file,
  InMemorySecretStore? secrets,
  bool registerCleanup = true,
}) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
  dio.httpClientAdapter = _Transport(respond);
  final api = ApiClient(dio);
  final store = SessionStore(InMemorySecretStore());
  final now = DateTime.now().toUtc();
  await store.save(
    StoredSession(
      accountId: _account,
      communityId: _community,
      membershipId: _membership,
      role: 'resident',
      dataMode: 'fixture',
      accessToken: 'fixture-access-token',
      refreshToken: 'fixture-refresh-token',
      accessExpiresAtUtc: now.add(const Duration(hours: 1)),
      refreshExpiresAtUtc: now.add(const Duration(days: 1)),
      mustChangePassword: false,
      scopeEpoch: 3,
      leaseId: 'fixture-lease',
      leaseExpiresAtUtc: now.add(const Duration(hours: 1)),
    ),
  );
  final db = JagaDatabase(
    file == null ? NativeDatabase.memory() : NativeDatabase(file),
  );
  final repo = HttpJagaRepository(
    client: api,
    database: db,
    projectionSecrets: secrets ?? InMemorySecretStore(),
    sessionClient: AuthSessionClient(api: AuthApi(api), store: store),
  );
  if (registerCleanup) {
    addTearDown(() async {
      repo.dispose();
      await db.close();
    });
  }
  await repo.watchSession().first;
  return (repo: repo, db: db);
}

Map<String, Object?> _error(String code) => {
  'error': {'code': code, 'message': 'Fixture', 'request_id': 'fixture-error'},
};

Map<String, Object?> _pull(
  int sequence,
  String cursor, {
  int epoch = 2,
  bool more = false,
  List<Map<String, Object?>> changes = const [],
}) => {
  'mode': 'operational',
  'epoch': epoch,
  'scope_epoch': 3,
  'last_seq': sequence,
  'next_cursor': cursor,
  'has_more': more,
  'items': changes,
};

Map<String, Object?> _residentChange(int sequence, String id) => {
  'seq': sequence,
  'entity_kind': 'resident',
  'entity_id': _resident,
  'op': 'upsert',
  'entity_version': sequence,
  'scope_area_id': null,
  'scope_operation_id': null,
  'scope_site_id': null,
  'created_at': _time,
  'entity': {
    'id': id,
    'community_id': _community,
    'display_name': 'Nama Fixture Diperbarui',
  },
};

const _operationA = '00000000-0000-4000-8000-000000000101';
const _operationB = '00000000-0000-4000-8000-000000000102';
const _stay = '00000000-0000-4000-8000-000000000103';
const _inbox = '00000000-0000-4000-8000-000000000104';

Map<String, Object?> _delta({
  required int seq,
  required String kind,
  required String id,
  String? operationId,
  Map<String, Object?>? entity,
}) => {
  'seq': seq,
  'entity_kind': kind,
  'entity_id': id,
  'op': entity == null ? 'delete' : 'upsert',
  'entity_version': null,
  'scope_area_id': null,
  'scope_operation_id': operationId,
  'scope_site_id': null,
  'created_at': _time,
  'entity': entity,
};

Future<Map<String, Object?>> _cachedProjections(
  JagaDatabase db,
  InMemorySecretStore secrets, {
  SessionState? session,
}) async {
  final row = await db.select(db.scopedSyncSnapshots).getSingle();
  final accountId = session?.accountId ?? _account;
  final key = await secrets.read(
    'jaga.scoped-projections.aes256.v1.fixture.$accountId',
  );
  final cipher = AesGcm.with256bits();
  final plaintext = await cipher.decrypt(
    SecretBox.fromConcatenation(
      row.encryptedProjections,
      nonceLength: cipher.nonceLength,
      macLength: cipher.macAlgorithm.macLength,
    ),
    secretKey: SecretKey(base64Decode(key!)),
    aad: utf8.encode(
      jsonEncode([
        accountId,
        session?.membershipId ?? _membership,
        session?.communityId ?? _community,
        'fixture',
        'operational',
        row.scopeEpoch,
        row.cursor,
        row.epoch,
        row.lastSequence,
      ]),
    ),
  );
  return Map<String, Object?>.from(jsonDecode(utf8.decode(plaintext)) as Map);
}

void main() {
  test(
    'operation targets, stays and inbox deltas update the durable snapshot',
    () async {
      final secrets = InMemorySecretStore();
      final h = await _repository((request) {
        if (request.path == '/api/v1/bootstrap') {
          final data = _bootstrap();
          (data['snapshot']! as Map<String, Object?>)['operation_targets'] = [
            {
              'operation_id': _operationA,
              'resident_id': _resident,
              'excluded_at': null,
            },
            {
              'operation_id': _operationB,
              'resident_id': _resident,
              'excluded_at': null,
            },
          ];
          return (200, data);
        }
        return (
          200,
          _pull(
            13,
            'three-deltas',
            changes: [
              _delta(
                seq: 11,
                kind: 'operation_target',
                id: _resident,
                operationId: _operationA,
              ),
              _delta(
                seq: 12,
                kind: 'stay',
                id: _stay,
                operationId: _operationA,
                entity: {'id': _stay, 'operation_id': _operationA},
              ),
              _delta(
                seq: 13,
                kind: 'inbox_item',
                id: _inbox,
                entity: {'id': _inbox, 'mode': 'operational', 'read_at': _time},
              ),
            ],
          ),
        );
      }, secrets: secrets);
      expect((await h.repo.syncNow()).dataOrNull?.pulledChanges, 3);
      final rows = await _cachedProjections(h.db, secrets);
      expect(rows, isNot(contains('operation_target/$_operationA/$_resident')));
      expect(rows, contains('operation_target/$_operationB/$_resident'));
      expect(rows, contains('stay/$_stay'));
      expect(rows['inbox_item/$_inbox'], containsPair('read_at', _time));
    },
  );

  test(
    'target tombstone without an operation cannot advance the cursor',
    () async {
      final h = await _repository((request) {
        if (request.path == '/api/v1/bootstrap') return (200, _bootstrap());
        return (
          200,
          _pull(
            11,
            'malformed',
            changes: [_delta(seq: 11, kind: 'operation_target', id: _resident)],
          ),
        );
      });
      expect((await h.repo.syncNow()).failureOrNull?.code, 'MALFORMED_PAYLOAD');
      expect(
        (await h.db.select(h.db.syncMetas).getSingle()).cursor,
        'snapshot-cursor',
      );
    },
  );

  test(
    'bootstrap requests authenticated snapshot and commits its opaque cursor',
    () async {
      final paths = <String>[];
      final h = await _repository((request) {
        paths.add(request.path);
        expect(request.uri.queryParameters['mode'], 'operational');
        expect(request.headers['Authorization'], 'Bearer fixture-access-token');
        return (200, _bootstrap());
      });
      final result = await h.repo.bootstrap();
      expect(result.failureOrNull, isNull);
      expect(paths, ['/api/v1/bootstrap']);
      expect(result.dataOrNull?.cursor, 'snapshot-cursor');
      expect(result.dataOrNull?.session.isPrivateScopeLocked, isTrue);
      expect(
        (await h.db.select(h.db.syncMetas).getSingle()).cursor,
        'snapshot-cursor',
      );
    },
  );

  test('a different account in bootstrap never installs a cursor', () async {
    final h = await _repository((_) {
      final data = _bootstrap();
      (data['session']! as Map<String, Object?>)['account_id'] = _resident;
      return (200, data);
    });
    final result = await h.repo.bootstrap();
    expect(result.failureOrNull?.code, 'SCOPE_EPOCH_MISMATCH');
    expect(await h.db.select(h.db.syncMetas).get(), isEmpty);
  });

  test('a missing collection leaves the installed cursor untouched', () async {
    var missingCollection = false;
    final h = await _repository((_) {
      final data = _bootstrap();
      if (missingCollection) {
        data['cursor'] = 'incomplete';
        (data['snapshot']! as Map<String, Object?>).remove('visitors');
      }
      return (200, data);
    });
    expect((await h.repo.bootstrap()).isSuccess, isTrue);
    missingCollection = true;
    expect((await h.repo.bootstrap()).failureOrNull?.code, 'MALFORMED_PAYLOAD');
    expect(
      (await h.db.select(h.db.syncMetas).getSingle()).cursor,
      'snapshot-cursor',
    );
  });

  test(
    'paginates from persisted cursor after restart and rolls back a bad page',
    () async {
      final dir = await Directory.systemTemp.createTemp('jaga-scoped-sync-');
      final file = File('${dir.path}/scope.sqlite');
      final secrets = InMemorySecretStore();
      addTearDown(() => dir.delete(recursive: true));

      final first = await _repository(
        (_) => (200, _bootstrap()),
        file: file,
        secrets: secrets,
        registerCleanup: false,
      );
      try {
        expect((await first.repo.bootstrap()).isSuccess, isTrue);
        final snapshot = await first.db
            .select(first.db.scopedSyncSnapshots)
            .getSingle();
        expect(
          snapshot.encryptedProjections,
          isNot(containsAllInOrder(utf8.encode('Nama Fixture'))),
        );
        expect(snapshot.lastSequence, 10);
      } finally {
        first.repo.dispose();
        await first.db.close();
      }

      final cursors = <String?>[];
      var repairPage = false;
      final second = await _repository(
        (request) {
          expect(request.path, '/api/v1/sync/pull');
          final cursor = request.uri.queryParameters['cursor'];
          cursors.add(cursor);
          if (cursor == 'snapshot-cursor') {
            return (
              200,
              _pull(
                11,
                'page-one',
                changes: [_residentChange(11, _resident)],
                more: true,
              ),
            );
          }
          return (
            200,
            _pull(
              12,
              'page-two',
              changes: [_residentChange(12, repairPage ? _resident : _account)],
            ),
          );
        },
        file: file,
        secrets: secrets,
      );
      expect(
        (await second.repo.syncNow()).failureOrNull?.code,
        'MALFORMED_PAYLOAD',
      );
      final checkpoint = await second.db
          .select(second.db.scopedSyncSnapshots)
          .getSingle();
      expect(checkpoint.lastSequence, 11);
      expect(checkpoint.cursor, 'page-one');
      expect(
        (await second.db.select(second.db.syncMetas).getSingle()).cursor,
        'page-one',
      );

      repairPage = true;
      expect((await second.repo.syncNow()).dataOrNull?.pulledChanges, 1);
      expect(cursors, ['snapshot-cursor', 'page-one', 'page-one']);
      final finalSnapshot = await second.db
          .select(second.db.scopedSyncSnapshots)
          .getSingle();
      expect(finalSnapshot.cursor, 'page-two');
      expect(finalSnapshot.lastSequence, 12);
    },
  );

  test(
    'stale cursor reboots once and pulls only with the new cursor',
    () async {
      final requests = <String>[];
      var stale = true;
      final h = await _repository((request) {
        if (request.path == '/api/v1/bootstrap') {
          requests.add('bootstrap');
          final data = _bootstrap();
          if (!stale) {
            data['epoch'] = 3;
            data['last_seq'] = 0;
            data['cursor'] = 'new-epoch';
          }
          return (200, data);
        }
        final cursor = request.uri.queryParameters['cursor']!;
        requests.add(cursor);
        if (stale) {
          stale = false;
          return (409, _error('CURSOR_RESET_REQUIRED'));
        }
        return (200, _pull(0, 'new-epoch', epoch: 3));
      });

      final result = await h.repo.syncNow();
      expect(result.failureOrNull, isNull);
      expect(requests, [
        'bootstrap',
        'snapshot-cursor',
        'bootstrap',
        'new-epoch',
      ]);
      expect(
        (await h.db.select(h.db.scopedSyncSnapshots).getSingle()).epoch,
        3,
      );
    },
  );

  test(
    'revoked scope purges snapshot and cursor while keeping queued events',
    () async {
      final h = await _repository((request) {
        if (request.path == '/api/v1/bootstrap') return (200, _bootstrap());
        return (403, _error('FORBIDDEN'));
      });
      await h.db
          .into(h.db.outboxEvents)
          .insert(
            OutboxEventsCompanion.insert(
              eventId: 'local-pending-event',
              accountId: _account,
              communityId: _community,
              mode: 'operational',
              type: 'ACK_RECEIVED',
              subjectKind: 'household',
              subjectId: _resident,
              actorId: _membership,
              deviceId: 'device-fixture',
              keyId: 'key-fixture',
              leaseId: 'lease-fixture',
              origin: 'direct',
              canonicalBodyBytes: Uint8List.fromList([1, 2, 3]),
              signatureBytes: Uint8List(64),
              bodySha256Hex: 'fixture-hash',
              status: 'pending',
              localCreatedAtUtc: DateTime.utc(2026, 12, 13),
            ),
          );
      expect((await h.repo.bootstrap()).isSuccess, isTrue);
      expect(
        (await h.repo.syncNow()).failureOrNull?.kind,
        AppFailureKind.forbidden,
      );
      expect(await h.db.select(h.db.scopedSyncSnapshots).get(), isEmpty);
      expect(await h.db.select(h.db.syncMetas).get(), isEmpty);
      final event = await h.db.select(h.db.outboxEvents).getSingle();
      expect(event.canonicalBodyBytes, [1, 2, 3]);
      expect(event.status, 'pending');
      expect(
        (await h.repo.watchSession().first).leaseStatus,
        LeaseStatus.revoked,
      );
    },
  );

  test(
    'bootstrap response arriving after logout cannot repopulate private storage',
    () async {
      final started = Completer<void>();
      final response = Completer<(int, Map<String, Object?>)>();
      final h = await _repository((request) {
        if (request.path == '/api/v1/bootstrap') {
          started.complete();
          return response.future;
        }
        expect(request.path, '/api/v1/auth/logout');
        return (200, {'revoked': true});
      });
      final bootstrap = h.repo.bootstrap();
      await started.future;
      expect((await h.repo.logout()).isSuccess, isTrue);
      response.complete((200, _bootstrap()));
      expect((await bootstrap).failureOrNull?.code, 'SESSION_CHANGED');
      expect((await h.repo.watchSession().first).isGuest, isTrue);
      expect(await h.db.select(h.db.syncMetas).get(), isEmpty);
      expect(await h.db.select(h.db.scopedSyncSnapshots).get(), isEmpty);
    },
  );

  test(
    'a new account starts bootstrap while the old account response is held',
    () async {
      final held = Completer<(int, Map<String, Object?>)>();
      final started = Completer<void>();
      final h = await _repository((request) {
        switch (request.path) {
          case '/api/v1/auth/login':
            return (
              200,
              {
                'account_id': _resident,
                'membership_id': _membership,
                'community_id': _community,
                'role': 'resident',
                'must_change_password': false,
                'device_registered': true,
                'access_token': 'fixture-account-b',
                'refresh_token': 'fixture-refresh-b',
                'access_expires_in': 3600,
                'refresh_expires_in': 86400,
              },
            );
          case '/api/v1/auth/logout':
            return (200, {'revoked': true});
          default:
            expect(request.path, '/api/v1/bootstrap');
            if (request.headers['Authorization'] ==
                'Bearer fixture-access-token') {
              started.complete();
              return held.future;
            }
            final data = _bootstrap();
            (data['session']! as Map<String, Object?>)['account_id'] =
                _resident;
            data['cursor'] = 'second-account-cursor';
            return (200, data);
        }
      });
      final oldBootstrap = h.repo.bootstrap();
      await started.future;
      try {
        expect((await h.repo.logout()).isSuccess, isTrue);
        expect(
          (await h.repo.login(
            username: 'fixture-b',
            password: 'synthetic-fixture-password',
            deviceLabel: 'Fixture',
          )).isSuccess,
          isTrue,
        );
        final next = await h.repo.bootstrap().timeout(
          const Duration(seconds: 3),
        );
        expect(next.dataOrNull?.cursor, 'second-account-cursor');
      } finally {
        held.complete((200, _bootstrap()));
      }
      expect((await oldBootstrap).failureOrNull?.code, 'SESSION_CHANGED');
      final cached = await h.db.select(h.db.scopedSyncSnapshots).getSingle();
      expect(cached.accountId, _resident);
      expect(cached.cursor, 'second-account-cursor');
    },
  );

  final fixturePort = int.tryParse(
    Platform.environment['JAGA_TEST_FIXTURE_PORT'] ?? '',
  );
  test(
    'Axum fixture login, full bootstrap, and pull over loopback HTTP',
    () async {
      final client = ApiClient.forBaseUrl(
        baseUrl: 'http://127.0.0.1:$fixturePort',
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 10),
      );
      final secrets = InMemorySecretStore();
      final db = JagaDatabase(NativeDatabase.memory());
      final repo = HttpJagaRepository(
        client: client,
        database: db,
        projectionSecrets: secrets,
        sessionClient: AuthSessionClient(
          api: AuthApi(client),
          store: SessionStore(secrets),
          deviceKeys: DeviceKeyManager(secrets),
        ),
      );
      addTearDown(() async {
        repo.dispose();
        await db.close();
      });
      final login = await repo.login(
        username: 'koordinator_demo',
        password: Platform.environment['JAGA_TEST_FIXTURE_PASSWORD']!,
        deviceLabel: 'Fixture contract test',
      );
      expect(login.failureOrNull, isNull);
      expect(login.dataOrNull?.dataMode, DataMode.fixture);
      final bootstrap = await repo.bootstrap();
      expect(bootstrap.failureOrNull, isNull);
      final cursor = bootstrap.dataOrNull!.cursor;
      expect(cursor, isNot('initial'));
      final sync = await repo.syncNow();
      expect(sync.failureOrNull, isNull);
      expect(sync.dataOrNull?.pulledChanges, 0);
      expect(
        (await db.select(db.scopedSyncSnapshots).getSingle()).cursor,
        cursor,
      );
      final drill = await repo.bootstrap(mode: AppMode.drill);
      expect(drill.failureOrNull, isNull);
      expect(drill.dataOrNull?.session.appMode, AppMode.operational);
      expect(drill.dataOrNull?.cursor, isNot(cursor));
      expect((await repo.syncNow(mode: AppMode.drill)).failureOrNull, isNull);
      final snapshots = await db.select(db.scopedSyncSnapshots).get();
      expect(
        {for (final row in snapshots) row.mode: row.cursor},
        {'operational': cursor, 'drill': drill.dataOrNull!.cursor},
      );
    },
    skip: fixturePort == null
        ? 'Requires a seeded fixture Axum instance on loopback'
        : false,
  );
  test(
    'Axum target amendment updates the cached compound projection over HTTP',
    () async {
      final client = ApiClient.forBaseUrl(
        baseUrl: 'http://127.0.0.1:$fixturePort',
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 10),
      );
      final db = JagaDatabase(NativeDatabase.memory());
      final secrets = InMemorySecretStore();
      final sessions = SessionStore(secrets);
      final repo = HttpJagaRepository(
        client: client,
        database: db,
        projectionSecrets: secrets,
        sessionClient: AuthSessionClient(
          api: AuthApi(client),
          store: sessions,
          deviceKeys: DeviceKeyManager(secrets),
        ),
      );
      addTearDown(() async {
        repo.dispose();
        await db.close();
      });
      final login = await repo.login(
        username: 'koordinator_demo',
        password: Platform.environment['JAGA_TEST_FIXTURE_PASSWORD']!,
        deviceLabel: 'Fixture delta contract test',
      );
      expect(login.failureOrNull, isNull);
      final session = login.dataOrNull!;
      expect(session.dataMode, DataMode.fixture);
      final bootstrap = await repo.bootstrap();
      expect(bootstrap.failureOrNull, isNull);
      final before = await _cachedProjections(db, secrets, session: session);
      final target = before.entries.firstWhere(
        (entry) =>
            entry.key.startsWith('operation_target/') &&
            (entry.value! as Map)['excluded_at'] == null,
      );
      final targetData = target.value! as Map;
      final operationId = targetData['operation_id'];
      final operation = before['operation/$operationId']! as Map;
      final identity = (await sessions.read())!;
      await client.post(
        '/api/v1/operations/$operationId/amend-targets',
        accessToken: identity.accessToken,
        body: {
          'expected_version': operation['version'],
          'action': 'EXCLUDE',
          'resident_id': targetData['resident_id'],
          'reason': 'Pengujian sinkronisasi fixture',
        },
      );
      final sync = await repo.syncNow();
      expect(sync.failureOrNull, isNull);
      expect(sync.dataOrNull!.pulledChanges, greaterThan(0));
      final after = await _cachedProjections(db, secrets, session: session);
      expect(after[target.key], containsPair('excluded_at', isA<String>()));
    },
    skip:
        fixturePort == null ||
            Platform.environment['JAGA_TEST_SYNC_FEED_DELTAS'] != '1'
        ? 'Requires the new feed contract on a disposable seeded fixture database'
        : false,
  );
}
