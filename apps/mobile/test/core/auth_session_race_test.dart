import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.06 — session generation must survive out-of-order completions.
///
/// These are the exact races raised in review: a slow refresh from account A
/// returning after B logged in, and a slow password change returning after
/// logout. In both cases the newer state must win.
class ScriptedAdapter implements HttpClientAdapter {
  ScriptedAdapter(this._handle);

  final Future<ResponseBody> Function(String path, int call) _handle;
  final Map<String, int> calls = <String, int>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final path = options.uri.path;
    final call = (calls[path] ?? 0) + 1;
    calls[path] = call;
    return _handle(path, call);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody ok(Object? data, {int status = 200}) => ResponseBody.fromString(
  jsonEncode({
    'data': data,
    'meta': {
      'request_id': 'req-race',
      'server_time': '2026-12-10T12:00:00Z',
      'mode': 'fixture',
      'scope_epoch': 3,
    },
  }),
  status,
  headers: {
    'content-type': ['application/json'],
  },
);

ResponseBody error(String code, {int status = 401}) => ResponseBody.fromString(
  jsonEncode({
    'error': {'code': code, 'message': 'test'},
  }),
  status,
  headers: {
    'content-type': ['application/json'],
  },
);

Map<String, Object?> sessionJson({
  required String accountId,
  bool mustChangePassword = false,
  int accessExpiresIn = 900,
}) => {
  'account_id': accountId,
  'membership_id': 'mem-$accountId',
  'community_id': 'com-1',
  'role': 'resident',
  'area_id': null,
  'household_id': 'hh-1',
  'must_change_password': mustChangePassword,
  'device_registered': false,
  'access_token': 'access-$accountId',
  'access_expires_in': accessExpiresIn,
  'refresh_token': 'refresh-$accountId',
  'refresh_expires_in': 604800,
};

Map<String, Object?> leaseJson() => {
  'device_id': 'dev-1',
  'key_id': 'key-1',
  'lease': {
    'lease_id': 'lease-1',
    'claims_b64': 'claims',
    'signature_b64': 'sig',
    'server_key_id': 'srv-key-1',
    'server_public_key_b64': 'srv-pub',
    'issued_at': '2026-12-10T12:00:00Z',
    'expires_at': '2099-12-11T12:00:00Z',
    'scope_epoch': 3,
    'roster_version': 7,
  },
};

({AuthSessionClient client, SessionStore store}) build(ScriptedAdapter router) {
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = router;
  final store = SessionStore(InMemorySecretStore());
  return (
    client: AuthSessionClient(
      api: AuthApi(ApiClient(dio)),
      store: store,
      deviceKeys: DeviceKeyManager(InMemorySecretStore()),
    ),
    store: store,
  );
}

void main() {
  group('WBS 2.06 late refresh must not touch a newer session', () {
    test(
      'a stale KEY_REVOKED does not erase the session from a later login',
      () async {
        final router = ScriptedAdapter((path, call) async {
          switch (path) {
            case '/api/v1/auth/login':
              // First login = account A, second = account B.
              return ok(
                sessionJson(
                  accountId: call == 1 ? 'acc-A' : 'acc-B',
                  accessExpiresIn: call == 1 ? 0 : 900,
                ),
              );
            case '/api/v1/auth/refresh':
              await Future<void>.delayed(const Duration(milliseconds: 80));
              return error('KEY_REVOKED');
            case '/api/v1/devices/provision':
              return ok(leaseJson(), status: 201);
            default:
              return ok(<String, Object?>{});
          }
        });
        final h = build(router);

        await h.client.login(username: 'a', password: 'p');
        // A's refresh is in flight and will fail later.
        final staleRefresh = h.client.accessToken();
        // Let A's refresh actually start and capture generation 1 before B logs in.
        await Future<void>.delayed(const Duration(milliseconds: 15));

        // Account B logs in while A's refresh is still pending.
        await h.client.login(username: 'b', password: 'p');
        expect((await h.store.read())!.accountId, 'acc-B');

        final staleResult = await staleRefresh;

        expect(staleResult.isFailure, isTrue);
        expect(staleResult.failureOrNull!.code, 'SESSION_CHANGED');
        final stored = await h.store.read();
        expect(
          stored?.accountId,
          'acc-B',
          reason: 'a stale refresh from A must never clear B',
        );
      },
    );
  });

  group('WBS 2.06 late password change must not resurrect a session', () {
    test('a change-password completing after logout is rejected', () async {
      final router = ScriptedAdapter((path, call) async {
        switch (path) {
          case '/api/v1/auth/login':
            return ok(
              sessionJson(accountId: 'acc-1', mustChangePassword: true),
            );
          case '/api/v1/auth/change-password':
            await Future<void>.delayed(const Duration(milliseconds: 80));
            return ok({'account_id': 'acc-1', 'must_change_password': false});
          default:
            return ok(<String, Object?>{});
        }
      });
      final h = build(router);
      await h.client.login(username: 'w', password: 'p');

      final pending = h.client.changePassword(
        currentPassword: 'temp',
        newPassword: 'permanen-panjang',
      );
      await h.client.logout();
      final result = await pending;

      expect(result.isFailure, isTrue);
      expect(result.failureOrNull!.code, 'SESSION_CHANGED');
      expect(await h.store.read(), isNull, reason: 'logout must stay final');
    });

    test(
      'provisioning that completes after logout does not save a session',
      () async {
        final router = ScriptedAdapter((path, call) async {
          switch (path) {
            case '/api/v1/auth/login':
              return ok(
                sessionJson(accountId: 'acc-1', mustChangePassword: true),
              );
            case '/api/v1/auth/change-password':
              return ok({'account_id': 'acc-1', 'must_change_password': false});
            case '/api/v1/devices/provision':
              await Future<void>.delayed(const Duration(milliseconds: 80));
              return ok(leaseJson(), status: 201);
            default:
              return ok(<String, Object?>{});
          }
        });
        final h = build(router);
        await h.client.login(username: 'w', password: 'p');

        final pending = h.client.changePassword(
          currentPassword: 'temp',
          newPassword: 'permanen-panjang',
        );
        // Give changePassword time to clear the gate and enter provisioning.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await h.client.logout();
        final result = await pending;

        expect(result.isFailure, isTrue);
        expect(result.failureOrNull!.code, 'SESSION_CHANGED');
        expect(await h.store.read(), isNull);
      },
    );
  });

  group('WBS 2.06 repository emits the post-change state', () {
    test(
      'a failed post-change provisioning still surfaces the locked state',
      () async {
        final router = ScriptedAdapter((path, call) async {
          switch (path) {
            case '/api/v1/auth/login':
              return ok(
                sessionJson(accountId: 'acc-1', mustChangePassword: true),
              );
            case '/api/v1/auth/change-password':
              return ok({'account_id': 'acc-1', 'must_change_password': false});
            case '/api/v1/devices/provision':
              return error('PASSWORD_CHANGE_REQUIRED', status: 403);
            default:
              return ok(<String, Object?>{});
          }
        });
        final dio = Dio(
          BaseOptions(
            baseUrl: 'https://jaga.test',
            responseType: ResponseType.json,
          ),
        );
        dio.httpClientAdapter = router;
        final client = ApiClient(dio);
        final db = JagaDatabase(NativeDatabase.memory());
        final store = SessionStore(InMemorySecretStore());
        final sessionClient = AuthSessionClient(
          api: AuthApi(client),
          store: store,
          deviceKeys: DeviceKeyManager(InMemorySecretStore()),
        );
        final repo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
        );
        addTearDown(() async {
          repo.dispose();
          await db.close();
        });

        await repo.login(username: 'w', password: 'p', deviceLabel: 'HP');
        final sessions = <SessionState>[];
        final sub = repo.watchSession().listen(sessions.add);
        addTearDown(sub.cancel);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(sessions.last.mustChangePassword, isTrue);

        final change = await repo.changePassword(
          currentPassword: 'temp',
          newPassword: 'permanen-panjang',
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(change.isFailure, isTrue);
        expect(
          sessions.last.mustChangePassword,
          isFalse,
          reason:
              'server cleared the gate; UI must stop showing the gate screen',
        );
        expect(
          sessions.last.isPrivateScopeLocked,
          isTrue,
          reason: 'no lease means private scope stays locked',
        );
      },
    );
  });
}
