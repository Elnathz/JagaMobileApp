import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _DelayedSnapshotAdapter implements HttpClientAdapter {
  final List<Completer<ResponseBody>> pendingVolcanoes =
      <Completer<ResponseBody>>[];
  int reportCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (options.uri.path.endsWith('/reports')) {
      reportCalls++;
      return Future<ResponseBody>.value(_response(const <Object?>[]));
    }
    final pending = Completer<ResponseBody>();
    pendingVolcanoes.add(pending);
    return pending.future;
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

ResponseBody _response(Object? data) => ResponseBody.fromString(
  jsonEncode({
    'data': data,
    'meta': {
      'request_id': 'request-id',
      'server_time': '2026-12-12T09:00:00Z',
      'mode': 'fixture',
    },
  }),
  200,
  headers: const {
    'content-type': ['application/json'],
  },
);

StoredSession _signedIn() => StoredSession(
  accountId: 'account-1',
  role: 'resident',
  dataMode: 'fixture',
  accessToken: 'access-token',
  refreshToken: 'refresh-token',
  accessExpiresAtUtc: DateTime.now().toUtc().add(const Duration(minutes: 10)),
  refreshExpiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 5)),
  mustChangePassword: false,
  membershipId: 'membership-1',
  communityId: 'community-1',
  householdId: 'household-1',
  scopeEpoch: 3,
  leaseId: 'lease-1',
  leaseExpiresAtUtc: DateTime.now().toUtc().add(const Duration(hours: 20)),
  rosterVersion: 7,
);

Future<void> _waitFor(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('Condition not reached before timeout');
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
      await _waitFor(() => sseTransport.connections.length == 1);
      sseTransport.emit(0, const SseFrame(heartbeat: true));
      sseTransport.emit(
        0,
        const SseFrame(
          event: 'invalidate',
          data: '{"kind":"changes_available"}',
        ),
      );
      await _waitFor(() => adapter.pendingVolcanoes.length == 1);

      repository.setForeground(false);
      repository.setForeground(true);
      await _waitFor(() => sseTransport.connections.length == 2);
      sseTransport.emit(1, const SseFrame(heartbeat: true));
      sseTransport.emit(
        1,
        const SseFrame(
          event: 'invalidate',
          data: '{"kind":"changes_available"}',
        ),
      );
      await _waitFor(() => adapter.pendingVolcanoes.length == 2);

      adapter.completeVolcanoes(1, id: 'current', name: 'Snapshot current');
      await _waitFor(() => adapter.reportCalls == 1);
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
}
