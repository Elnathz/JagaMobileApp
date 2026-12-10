import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.06 — login lifecycle: password-gate ordering, device lease, single-flight
/// refresh, generation safety, and locked restore.
class _Router implements HttpClientAdapter {
  _Router(this._handle);

  final Future<ResponseBody> Function(String path, RequestOptions options)
  _handle;
  final Map<String, int> calls = <String, int>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    calls[path] = (calls[path] ?? 0) + 1;
    return _handle(path, options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonBody(Object? data, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode({
        'data': data,
        'meta': {
          'request_id': 'req-auth',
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

Map<String, Object?> sessionData({
  String role = 'resident',
  String? areaId,
  String? membershipId = 'mem-1',
  String accountId = 'acc-1',
  String communityId = 'com-1',
  bool mustChangePassword = false,
  bool deviceRegistered = false,
  int accessExpiresIn = 900,
}) => {
  'account_id': accountId,
  'membership_id': membershipId,
  'community_id': communityId,
  'role': membershipId == null ? null : role,
  'area_id': areaId,
  'household_id': membershipId == null ? null : 'hh-1',
  'must_change_password': mustChangePassword,
  'device_registered': deviceRegistered,
  'access_token': 'access-1',
  'access_expires_in': accessExpiresIn,
  'refresh_token': 'refresh-1',
  'refresh_expires_in': 604800,
};

Map<String, Object?> leaseData() => {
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

class _Harness {
  _Harness({
    Map<String, Object?> Function()? loginData,
    Map<String, Object?> Function()? refreshData,
    bool provisionRejected = false,
    bool changePasswordStillGated = false,
    Duration refreshDelay = Duration.zero,
  }) {
    router = _Router((path, options) async {
      switch (path) {
        case '/api/v1/auth/login':
          return jsonBody((loginData ?? sessionData)());
        case '/api/v1/auth/refresh':
          if (refreshDelay > Duration.zero) {
            await Future<void>.delayed(refreshDelay);
          }
          return jsonBody((refreshData ?? sessionData)());
        case '/api/v1/auth/change-password':
          return jsonBody({
            'account_id': 'acc-1',
            'must_change_password': changePasswordStillGated,
          });
        case '/api/v1/auth/logout':
          return jsonBody({'logged_out': true});
        case '/api/v1/devices/provision':
          if (provisionRejected) {
            return jsonBody({
              'error': {
                'code': 'PASSWORD_CHANGE_REQUIRED',
                'message': 'ganti sandi dulu',
              },
            }, status: 403);
          }
          return jsonBody(leaseData(), status: 201);
        default:
          return jsonBody(<String, Object?>{});
      }
    });
    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://jaga.test',
        responseType: ResponseType.json,
      ),
    );
    dio.httpClientAdapter = router;
    store = SessionStore(InMemorySecretStore());
    client = AuthSessionClient(
      api: AuthApi(ApiClient(dio)),
      store: store,
      deviceKeys: DeviceKeyManager(InMemorySecretStore()),
    );
  }

  late final _Router router;
  late final SessionStore store;
  late final AuthSessionClient client;
}

void main() {
  group('WBS 2.06 role mapping', () {
    test('resident maps to warga', () async {
      final h = _Harness();
      final result = await h.client.login(username: 'w', password: 'p');

      expect(result.isSuccess, isTrue);
      expect(h.client.toSessionState(result.dataOrNull!).role, UserRole.warga);
    });

    test('volunteer maps to relawan, never to petugasPosko', () async {
      final h = _Harness(loginData: () => sessionData(role: 'volunteer'));
      final result = await h.client.login(username: 'v', password: 'p');

      expect(
        h.client.toSessionState(result.dataOrNull!).role,
        UserRole.relawan,
      );
    });

    test('coordinator without area is desa, with area is RT', () async {
      final desa = _Harness(loginData: () => sessionData(role: 'coordinator'));
      final desaResult = await desa.client.login(username: 'd', password: 'p');
      expect(
        desa.client.toSessionState(desaResult.dataOrNull!).role,
        UserRole.koordinatorDesa,
      );

      final rt = _Harness(
        loginData: () => sessionData(role: 'coordinator', areaId: 'area-1'),
      );
      final rtResult = await rt.client.login(username: 'r', password: 'p');
      expect(
        rt.client.toSessionState(rtResult.dataOrNull!).role,
        UserRole.koordinatorRt,
      );
    });

    test(
      'account without membership fails closed instead of defaulting',
      () async {
        final h = _Harness(loginData: () => sessionData(membershipId: null));
        final result = await h.client.login(username: 'x', password: 'p');

        expect(result.isFailure, isTrue);
        expect(result.failureOrNull!.code, 'NO_MEMBERSHIP');
      },
    );

    test('unknown role string fails closed', () async {
      final h = _Harness(loginData: () => sessionData(role: 'superadmin'));
      final result = await h.client.login(username: 'x', password: 'p');

      expect(result.failureOrNull!.kind, AppFailureKind.malformedPayload);
    });
  });

  group('WBS 2.06 password gate must run before provisioning', () {
    test(
      'gated login skips provisioning and stores a lease-less session',
      () async {
        final h = _Harness(
          loginData: () => sessionData(mustChangePassword: true),
          provisionRejected: true,
        );
        final result = await h.client.login(username: 'w', password: 'p');

        expect(result.isSuccess, isTrue, reason: 'login must not deadlock');
        expect(
          h.router.calls['/api/v1/devices/provision'],
          isNull,
          reason: 'server rejects provisioning while the gate is open',
        );
        final stored = (await h.store.read())!;
        expect(stored.mustChangePassword, isTrue);
        expect(stored.leaseId, isNull);
        final state = h.client.toSessionState(
          stored,
          leaseVerifiedOnline: true,
        );
        expect(state.leaseStatus, LeaseStatus.none);
        expect(state.isPrivateScopeLocked, isTrue);
      },
    );

    test(
      'provisioning runs after the gate clears and unlocks private scope',
      () async {
        final h = _Harness(
          loginData: () => sessionData(mustChangePassword: true),
        );
        await h.client.login(username: 'w', password: 'p');
        expect(h.router.calls['/api/v1/devices/provision'], isNull);

        final change = await h.client.changePassword(
          currentPassword: 'temp',
          newPassword: 'permanen-panjang',
        );

        expect(change.isSuccess, isTrue);
        expect(h.router.calls['/api/v1/devices/provision'], 1);
        final stored = (await h.store.read())!;
        expect(stored.mustChangePassword, isFalse);
        expect(stored.leaseId, 'lease-1');
        final state = h.client.toSessionState(
          stored,
          leaseVerifiedOnline: true,
        );
        expect(state.leaseStatus, LeaseStatus.active);
        expect(state.isPrivateScopeLocked, isFalse);
      },
    );

    test(
      'failed provisioning keeps the gate cleared but the scope locked',
      () async {
        final h = _Harness(
          loginData: () => sessionData(mustChangePassword: true),
          provisionRejected: true,
        );
        await h.client.login(username: 'w', password: 'p');

        final change = await h.client.changePassword(
          currentPassword: 'temp',
          newPassword: 'permanen-panjang',
        );

        expect(
          change.isFailure,
          isTrue,
          reason: 'provision failure must surface',
        );
        final stored = (await h.store.read())!;
        expect(
          stored.mustChangePassword,
          isFalse,
          reason: 'server cleared the gate',
        );
        expect(stored.leaseId, isNull);
        expect(
          h.client
              .toSessionState(stored, leaseVerifiedOnline: true)
              .isPrivateScopeLocked,
          isTrue,
        );
      },
    );

    test('server still gated is reported, not treated as success', () async {
      final h = _Harness(
        loginData: () => sessionData(mustChangePassword: true),
        changePasswordStillGated: true,
      );
      await h.client.login(username: 'w', password: 'p');

      final change = await h.client.changePassword(
        currentPassword: 'temp',
        newPassword: 'permanen-panjang',
      );

      expect(change.failureOrNull!.code, 'PASSWORD_STILL_GATED');
      expect(h.router.calls['/api/v1/devices/provision'], isNull);
    });
  });

  group('WBS 2.06 device lease', () {
    test(
      'provisions a lease when the device is not registered and not gated',
      () async {
        final h = _Harness();
        final result = await h.client.login(username: 'w', password: 'p');

        expect(h.router.calls['/api/v1/devices/provision'], 1);
        final state = h.client.toSessionState(
          result.dataOrNull!,
          leaseVerifiedOnline: true,
        );
        expect(state.leaseId, 'lease-1');
        expect(state.leaseStatus, LeaseStatus.active);
      },
    );

    test('skips provisioning when the device is already registered', () async {
      final h = _Harness(loginData: () => sessionData(deviceRegistered: true));
      final result = await h.client.login(username: 'w', password: 'p');

      expect(h.router.calls['/api/v1/devices/provision'], isNull);
      expect(
        h.client
            .toSessionState(result.dataOrNull!, leaseVerifiedOnline: true)
            .isPrivateScopeLocked,
        isTrue,
      );
    });

    test(
      'a restored session is locked until the lease is validated online',
      () async {
        final h = _Harness();
        final login = await h.client.login(username: 'w', password: 'p');

        final restored = h.client.toSessionState(login.dataOrNull!);
        expect(restored.leaseStatus, LeaseStatus.clockUncertain);
        expect(restored.isPrivateScopeLocked, isTrue);
      },
    );
  });

  group('WBS 2.06 refresh safety', () {
    test(
      'expired access token refreshes once even under concurrent calls',
      () async {
        final h = _Harness(loginData: () => sessionData(accessExpiresIn: 0));
        await h.client.login(username: 'w', password: 'p');

        final results = await Future.wait([
          h.client.accessToken(),
          h.client.accessToken(),
        ]);

        expect(results.every((r) => r.isSuccess), isTrue);
        expect(h.router.calls['/api/v1/auth/refresh'], 1);
      },
    );

    test('a refresh that lands after logout is discarded', () async {
      final h = _Harness(
        loginData: () => sessionData(accessExpiresIn: 0),
        refreshDelay: const Duration(milliseconds: 60),
      );
      await h.client.login(username: 'w', password: 'p');

      final pending = h.client.accessToken();
      await h.client.logout();
      final result = await pending;

      expect(result.isFailure, isTrue);
      expect(result.failureOrNull!.code, 'SESSION_CHANGED');
      expect(await h.store.read(), isNull, reason: 'logout must not be undone');
    });

    test('a lease is dropped when the refreshed identity changed', () async {
      final h = _Harness(
        loginData: () => sessionData(accessExpiresIn: 0),
        refreshData: () =>
            sessionData(accountId: 'acc-2', accessExpiresIn: 900),
      );
      await h.client.login(username: 'w', password: 'p');
      expect((await h.store.read())!.leaseId, 'lease-1');

      await h.client.accessToken();

      final stored = (await h.store.read())!;
      expect(stored.accountId, 'acc-2');
      expect(stored.leaseId, isNull, reason: 'lease belongs to acc-1');
    });

    test('KEY_REVOKED clears the session instead of retrying', () async {
      final h = _Harness(loginData: () => sessionData(accessExpiresIn: 0));
      await h.client.login(username: 'w', password: 'p');

      // Swap the router to reject the refresh with a revoked key.
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://jaga.test',
          responseType: ResponseType.json,
        ),
      );
      dio.httpClientAdapter = _Router((path, options) async {
        // Backend error bodies are top-level {error: {...}}, not enveloped.
        return ResponseBody.fromString(
          jsonEncode({
            'error': {'code': 'KEY_REVOKED', 'message': 'revoked'},
          }),
          401,
          headers: {
            'content-type': ['application/json'],
          },
        );
      });
      final revoked = AuthSessionClient(
        api: AuthApi(ApiClient(dio)),
        store: h.store,
        deviceKeys: DeviceKeyManager(InMemorySecretStore()),
      );

      final result = await revoked.accessToken();

      expect(result.failureOrNull!.code, 'KEY_REVOKED');
      expect(await h.store.read(), isNull);
    });

    test('restore drops a session whose refresh lifetime ended', () async {
      final h = _Harness();
      await h.store.save(
        StoredSession(
          accountId: 'acc-1',
          role: 'resident',
          dataMode: 'fixture',
          accessToken: 'a',
          refreshToken: 'r',
          accessExpiresAtUtc: DateTime.utc(2020),
          refreshExpiresAtUtc: DateTime.utc(2020),
          mustChangePassword: false,
        ),
      );

      expect(await h.client.restore(), isNull);
      expect(await h.store.read(), isNull);
    });

    test('logout clears the local session', () async {
      final h = _Harness();
      await h.client.login(username: 'w', password: 'p');
      await h.client.logout();

      expect(await h.store.read(), isNull);
    });
  });
}
