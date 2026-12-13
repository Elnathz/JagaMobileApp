import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

const _account = '00000000-0000-4000-8000-000000000001';
const _membership = '00000000-0000-4000-8000-000000000002';
const _community = '00000000-0000-4000-8000-000000000003';

class _DelayedSnapshotAdapter implements HttpClientAdapter {
  _DelayedSnapshotAdapter({this.onPullPage});

  final List<Completer<ResponseBody>> pendingVolcanoes =
      <Completer<ResponseBody>>[];
  final Future<ResponseBody> Function(String? cursor)? onPullPage;
  int reportCalls = 0;
  int pullCalls = 0;
  bool bootstrapped = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final path = options.uri.path;
    if (path == '/api/v1/public/volcanoes') {
      final pending = Completer<ResponseBody>();
      pendingVolcanoes.add(pending);
      return pending.future;
    }
    if (path.endsWith('/reports')) {
      reportCalls++;
      return Future<ResponseBody>.value(_response(const <Object?>[]));
    }
    if (path == '/api/v1/public/guides' || path == '/api/v1/public/sites') {
      return Future<ResponseBody>.value(_response(const <Object?>[]));
    }
    if (path == '/api/v1/bootstrap') {
      bootstrapped = true;
      return Future<ResponseBody>.value(
        _response({
          'mode': 'operational',
          'data_mode': 'fixture',
          'epoch': 2,
          'last_seq': 10,
          'cursor': 'snapshot-cursor',
          'server_time_utc': '2026-12-13T10:00:00Z',
          'active_cycle_id': null,
          'active_operation_id': null,
          'session': {
            'account_id': _account,
            'membership_id': _membership,
            'community_id': _community,
            'role': 'resident',
            'area_id': null,
            'household_id': '00000000-0000-4000-8000-000000000005',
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
              key: const <Object?>[],
          },
        }, scopeEpoch: 3),
      );
    }
    if (path == '/api/v1/sync/pull') {
      pullCalls++;
      final cursor = options.uri.queryParameters['cursor'];
      if (onPullPage != null) {
        return onPullPage!(cursor);
      }
      return Future<ResponseBody>.value(
        _response({
          'mode': 'operational',
          'epoch': 2,
          'scope_epoch': 3,
          'last_seq': 10,
          'next_cursor': 'snapshot-cursor',
          'has_more': false,
          'items': const <Object?>[],
        }, scopeEpoch: 3),
      );
    }
    return Future<ResponseBody>.value(_notFound());
  }

  void completeVolcanoes(
    int index, {
    required String id,
    required String name,
  }) {
    pendingVolcanoes[index].complete(
      _response([
        {
          'id': id,
          'source_key': id,
          'name': name,
          'latitude': -7.5,
          'longitude': 110.4,
          'coords_verified': true,
          'mode': 'fixture',
        },
      ]),
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeSseTransport implements SseTransport {
  final List<StreamController<SseFrame>> connections =
      <StreamController<SseFrame>>[];

  @override
  Stream<SseFrame> connect({required String accessToken}) {
    final connection = StreamController<SseFrame>();
    connections.add(connection);
    return connection.stream;
  }

  void emit(int connection, SseFrame frame) {
    connections[connection].add(frame);
  }

  Future<void> dispose() async {
    for (final connection in connections) {
      if (!connection.isClosed) await connection.close();
    }
  }
}

ResponseBody _response(Object? data, {int? scopeEpoch}) =>
    ResponseBody.fromString(
      jsonEncode({
        'data': data,
        'meta': {
          'request_id': 'request-id',
          'server_time': '2026-12-12T09:00:00Z',
          'mode': 'fixture',
          'scope_epoch': ?scopeEpoch,
        },
      }),
      200,
      headers: const {
        'content-type': ['application/json'],
      },
    );

ResponseBody _notFound() => ResponseBody.fromString(
  jsonEncode({
    'error': {
      'code': 'NOT_FOUND',
      'message': 'Not mocked',
      'request_id': 'request-id',
    },
  }),
  404,
  headers: const {
    'content-type': ['application/json'],
  },
);

StoredSession _signedIn() => StoredSession(
  accountId: _account,
  role: 'resident',
  dataMode: 'fixture',
  accessToken: 'access-token',
  refreshToken: 'refresh-token',
  accessExpiresAtUtc: DateTime.now().toUtc().add(const Duration(minutes: 10)),
  refreshExpiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 5)),
  mustChangePassword: false,
  membershipId: _membership,
  communityId: _community,
  householdId: '00000000-0000-4000-8000-000000000005',
  scopeEpoch: 3,
  leaseId: 'lease-1',
  leaseExpiresAtUtc: DateTime.now().toUtc().add(const Duration(hours: 20)),
  rosterVersion: 7,
);

Future<void> _waitFor(
  bool Function() condition, [
  String Function()? describe,
]) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail(describe?.call() ?? 'Condition not reached before timeout');
}

void main() {
  test(
    'a new realtime generation starts its own refresh and stale completion cannot replace cache',
    () async {
      final adapter = _DelayedSnapshotAdapter();
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://jaga.test',
          responseType: ResponseType.json,
        ),
      )..httpClientAdapter = adapter;
      final client = ApiClient(dio);
      final database = JagaDatabase(NativeDatabase.memory());
      final secretStore = InMemorySecretStore();
      final sessionStore = SessionStore(secretStore);
      await sessionStore.save(_signedIn());
      final sseTransport = _FakeSseTransport();
      final repository = HttpJagaRepository(
        client: client,
        database: database,
        projectionSecrets: secretStore,
        sessionClient: AuthSessionClient(
          api: AuthApi(client),
          store: sessionStore,
          deviceKeys: DeviceKeyManager(InMemorySecretStore()),
        ),
        realtimeTransport: sseTransport,
      );
      addTearDown(() async {
        repository.dispose();
        await sseTransport.dispose();
        await database.close();
      });

      await repository.watchSession().first;
      expect(
        sseTransport.connections,
        isEmpty,
        reason: 'SSE must stay stopped until foreground is entered',
      );
      repository.setForeground(true);
      await _waitFor(
        () => sseTransport.connections.length == 1,
        () => 'sse connection 1',
      );
      sseTransport.emit(0, const SseFrame(heartbeat: true));
      sseTransport.emit(
        0,
        const SseFrame(
          event: 'invalidate',
          data: '{"kind":"changes_available"}',
        ),
      );
      await _waitFor(
        () => adapter.pendingVolcanoes.length == 1,
        () =>
            'volcanoes call 1 (bootstrapped=${adapter.bootstrapped}, pulls=${adapter.pullCalls})',
      );

      repository.setForeground(false);
      repository.setForeground(true);
      await _waitFor(
        () => sseTransport.connections.length == 2,
        () => 'sse connection 2',
      );
      sseTransport.emit(1, const SseFrame(heartbeat: true));
      sseTransport.emit(
        1,
        const SseFrame(
          event: 'invalidate',
          data: '{"kind":"changes_available"}',
        ),
      );
      await _waitFor(
        () => adapter.pendingVolcanoes.length == 2,
        () =>
            'volcanoes call 2 (pendingV=${adapter.pendingVolcanoes.length}, bootstrapped=${adapter.bootstrapped}, conns=${sseTransport.connections.length})',
      );

      adapter.completeVolcanoes(1, id: 'current', name: 'Snapshot current');
      await _waitFor(() => adapter.reportCalls == 1, () => 'reports call 1');
      final currentRows = await PublicCache(
        database,
      ).watchVolcanoes().firstWhere((rows) => rows.isNotEmpty);
      expect(currentRows.single.name, 'Snapshot current');

      adapter.completeVolcanoes(0, id: 'stale', name: 'Snapshot stale');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(
        adapter.reportCalls,
        1,
        reason: 'stale generation stops before follow-up reads',
      );
      expect(
        (await PublicCache(database).watchVolcanoes().first).single.name,
        'Snapshot current',
        reason: 'stale completion must not publish over the current snapshot',
      );
    },
  );

  test(
    'SSE wake pulls scoped changes and fences stale generation before commit',
    () async {
      final pullCompleters = <Completer<ResponseBody>>[];
      final adapter = _DelayedSnapshotAdapter(
        onPullPage: (_) {
          final completer = Completer<ResponseBody>();
          pullCompleters.add(completer);
          return completer.future;
        },
      );
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://jaga.test',
          responseType: ResponseType.json,
        ),
      )..httpClientAdapter = adapter;
      final client = ApiClient(dio);
      final database = JagaDatabase(NativeDatabase.memory());
      final secretStore = InMemorySecretStore();
      final sessionStore = SessionStore(secretStore);
      await sessionStore.save(_signedIn());
      final sseTransport = _FakeSseTransport();
      final repository = HttpJagaRepository(
        client: client,
        database: database,
        projectionSecrets: secretStore,
        sessionClient: AuthSessionClient(
          api: AuthApi(client),
          store: sessionStore,
          deviceKeys: DeviceKeyManager(InMemorySecretStore()),
        ),
        realtimeTransport: sseTransport,
      );
      addTearDown(() async {
        repository.dispose();
        await sseTransport.dispose();
        await database.close();
      });

      SyncView? lastSync;
      final syncSub = repository.watchSync().listen((s) => lastSync = s);
      addTearDown(syncSub.cancel);
      final restoredSession = await repository.watchSession().first;
      expect(sseTransport.connections, isEmpty);
      repository.setForeground(true);
      await _waitFor(
        () => sseTransport.connections.length == 1,
        () => 'scoped sse connection 1',
      );

      sseTransport.emit(0, const SseFrame(heartbeat: true));
      await repository.watchSync().firstWhere((s) => s.sseConnected);
      sseTransport.emit(
        0,
        const SseFrame(
          event: 'invalidate',
          data: '{"kind":"changes_available"}',
        ),
      );
      await _waitFor(
        () => pullCompleters.length == 1,
        () =>
            'scoped pull 1 (bootstrapped=${adapter.bootstrapped}, pulls=${adapter.pullCalls}, pendingV=${adapter.pendingVolcanoes.length}, sse=${lastSync?.sseConnected}, err=${lastSync?.lastErrorMessage})',
      );
      adapter.completeVolcanoes(0, id: 'v-1', name: 'Merapi');

      // Switch generation before first pull completes.
      repository.setForeground(false);
      repository.setForeground(true);
      await _waitFor(
        () => sseTransport.connections.length == 2,
        () => 'scoped sse connection 2',
      );
      sseTransport.emit(1, const SseFrame(heartbeat: true));
      sseTransport.emit(
        1,
        const SseFrame(
          event: 'invalidate',
          data: '{"kind":"changes_available"}',
        ),
      );
      await _waitFor(() => pullCompleters.length == 2, () => 'scoped pull 2');
      adapter.completeVolcanoes(1, id: 'v-1', name: 'Merapi');

      pullCompleters[1].complete(
        _response({
          'mode': 'operational',
          'epoch': 2,
          'scope_epoch': 3,
          'last_seq': 11,
          'next_cursor': 'cursor-current',
          'has_more': false,
          'items': [
            {
              'seq': 11,
              'op': 'upsert',
              'entity_kind': 'area',
              'entity_id': '00000000-0000-4000-8000-000000000010',
              'entity_version': 1,
              'created_at': '2026-12-13T10:05:00Z',
              'scope_area_id': '00000000-0000-4000-8000-000000000010',
              'scope_operation_id': null,
              'scope_site_id': null,
              'entity': {
                'id': '00000000-0000-4000-8000-000000000010',
                'community_id': _community,
                'label': 'RT Baru Terkini',
                'code': 'RT01',
                'mode': 'operational',
                'data_mode': 'fixture',
              },
            },
          ],
        }, scopeEpoch: 3),
      );

      final scopedCache = ScopedSyncCache(database, secretStore);
      ScopedSyncSnapshot? committedSnap;
      for (var i = 0; i < 200; i++) {
        committedSnap = await scopedCache.read(restoredSession);
        if (committedSnap?.cursor == 'cursor-current') break;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(committedSnap?.cursor, 'cursor-current');
      final currentProj = await scopedCache.readProjections(restoredSession);
      expect(
        (currentProj?.projections['area/00000000-0000-4000-8000-000000000010']
            as Map?)?['label'],
        'RT Baru Terkini',
      );

      // Now complete stale generation 0 pull with conflicting area name: must be fenced!
      pullCompleters[0].complete(
        _response({
          'mode': 'operational',
          'epoch': 2,
          'scope_epoch': 3,
          'last_seq': 11,
          'next_cursor': 'cursor-stale',
          'has_more': false,
          'items': [
            {
              'seq': 11,
              'op': 'upsert',
              'entity_kind': 'area',
              'entity_id': '00000000-0000-4000-8000-000000000010',
              'entity_version': 1,
              'created_at': '2026-12-13T10:04:00Z',
              'scope_area_id': '00000000-0000-4000-8000-000000000010',
              'scope_operation_id': null,
              'scope_site_id': null,
              'entity': {
                'id': '00000000-0000-4000-8000-000000000010',
                'community_id': _community,
                'label': 'RT Stale Lama',
                'code': 'RT01',
                'mode': 'operational',
                'data_mode': 'fixture',
              },
            },
          ],
        }, scopeEpoch: 3),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final afterSnap = await scopedCache.read(restoredSession);
      expect(afterSnap?.cursor, 'cursor-current');
      final afterProj = await scopedCache.readProjections(restoredSession);
      expect(
        (afterProj?.projections['area/00000000-0000-4000-8000-000000000010']
            as Map?)?['label'],
        'RT Baru Terkini',
      );
    },
  );
}
