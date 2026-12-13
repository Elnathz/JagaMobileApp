import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.06 — public provenance must never overwrite an authenticated identity.
class _Adapter implements HttpClientAdapter {
  _Adapter(this._mode);

  final String _mode;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path == '/api/v1/public/roads') {
      return ResponseBody.fromString(
        jsonEncode({
          'error': {
            'code': 'NOT_FOUND',
            'message': 'Graph not mocked',
            'request_id': 'req-1',
          },
        }),
        404,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    final Object? data;
    if (path.endsWith('/reports')) {
      data = [
        {
          'id': 'r-1',
          'volcano_id': 'v-1',
          'version_seq': 1,
          'is_current': true,
          'freshness': 'partial',
          'source': 'SIMULASI',
          'mode': _mode,
        },
      ];
    } else if (path == '/api/v1/public/guides' ||
        path == '/api/v1/public/sites') {
      data = const <Object?>[];
    } else {
      data = [
        {
          'id': 'v-1',
          'source_key': 'gunung-contoh',
          'name': 'Gunung Contoh',
          'latitude': -7.5,
          'longitude': 110.4,
          'coords_verified': true,
          'mode': _mode,
        },
      ];
    }
    return ResponseBody.fromString(
      jsonEncode({
        'data': data,
        'meta': {
          'request_id': 'req-1',
          'server_time': '2026-12-10T12:00:00Z',
          'mode': _mode,
        },
      }),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

StoredSession signedIn({String dataMode = 'fixture'}) => StoredSession(
  accountId: 'acc-1',
  role: 'resident',
  dataMode: dataMode,
  accessToken: 'access-1',
  refreshToken: 'refresh-1',
  accessExpiresAtUtc: DateTime.now().toUtc().add(const Duration(minutes: 10)),
  refreshExpiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 5)),
  mustChangePassword: false,
  membershipId: 'mem-1',
  communityId: 'com-1',
  householdId: 'hh-1',
  scopeEpoch: 3,
  leaseId: 'lease-1',
  leaseExpiresAtUtc: DateTime.now().toUtc().add(const Duration(hours: 20)),
  rosterVersion: 7,
);

({HttpJagaRepository repo, JagaDatabase db}) build({
  required String serverMode,
  StoredSession? session,
}) {
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = _Adapter(serverMode);
  final client = ApiClient(dio);
  final db = JagaDatabase(NativeDatabase.memory());
  final store = SessionStore(InMemorySecretStore());
  if (session != null) unawaitedSave(store, session);
  final sessionClient = AuthSessionClient(
    api: AuthApi(client),
    store: store,
    deviceKeys: DeviceKeyManager(InMemorySecretStore()),
  );
  return (
    repo: HttpJagaRepository(
      client: client,
      database: db,
      sessionClient: sessionClient,
    ),
    db: db,
  );
}

/// Saves without awaiting so the harness stays synchronous; tests drain it by
/// listening to the session stream afterwards.
void unawaitedSave(SessionStore store, StoredSession session) {
  store.save(session);
}

void main() {
  group('WBS 2.06 public sync vs authenticated session', () {
    test('a successful public refresh keeps the signed-in identity', () async {
      final h = build(serverMode: 'fixture', session: signedIn());
      addTearDown(() async {
        h.repo.dispose();
        await h.db.close();
      });

      final sessions = <SessionState>[];
      final sub = h.repo.watchSession().listen(sessions.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final refresh = h.repo.watchSync().firstWhere(
        (view) => view.lastServerContactUtc != null,
      );
      final volcanoes = h.repo.watchPublicVolcanoes();
      await refresh;
      expect(await volcanoes.first, isNotEmpty);
      final last = sessions.last;
      expect(
        last.isAuthenticated,
        isTrue,
        reason: 'public provenance must not emit a guest session',
      );
      expect(last.accountId, 'acc-1');
      expect(last.role, UserRole.warga);
    });

    test(
      'a server mode mismatch is rejected without touching the session',
      () async {
        final h = build(serverMode: 'live', session: signedIn());
        addTearDown(() async {
          h.repo.dispose();
          await h.db.close();
        });

        final sessions = <SessionState>[];
        final sub = h.repo.watchSession().listen(sessions.add);
        addTearDown(sub.cancel);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final before = sessions.last;

        final refresh = h.repo.watchSync().firstWhere(
          (view) => view.lastErrorMessage != null,
        );
        h.repo.watchPublicVolcanoes();
        expect((await refresh).lastErrorMessage, contains('Mode data server'));
        expect(sessions.last.accountId, before.accountId);
        expect(
          await PublicCache(h.db).watchVolcanoes().first,
          isEmpty,
          reason: 'a mismatched snapshot must not be published',
        );
      },
    );
  });
}
