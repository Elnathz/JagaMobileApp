import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.06 — login lifecycle: role mapping, device lease, gate, single-flight
/// refresh, and refresh lifetime.
class _Router implements HttpClientAdapter {
  _Router(this._handle);

  final ResponseBody Function(String path, RequestOptions options) _handle;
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
  bool mustChangePassword = false,
  bool deviceRegistered = false,
  int accessExpiresIn = 900,
}) => {
  'account_id': 'acc-1',
  'membership_id': membershipId,
  'community_id': 'com-1',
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

({AuthSessionClient client, SessionStore store, _Router router}) build({
  Map<String, Object?> Function()? loginData,
  Map<String, Object?> Function()? refreshData,
}) {
  final router = _Router((path, options) {
    switch (path) {
      case '/api/v1/auth/login':
        return jsonBody((loginData ?? sessionData)());
      case '/api/v1/auth/refresh':
        return jsonBody((refreshData ?? sessionData)());
      case '/api/v1/auth/change-password':
        return jsonBody({'account_id': 'acc-1', 'must_change_password': false});
      case '/api/v1/auth/logout':
        return jsonBody({'logged_out': true});
      case '/api/v1/devices/provision':
        return jsonBody(leaseData(), status: 201);
      default:
        return jsonBody(<String, Object?>{});
    }
  });
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = router;
  final store = SessionStore(InMemorySecretStore());
  final client = AuthSessionClient(
    api: AuthApi(ApiClient(dio)),
    store: store,
    deviceKeys: DeviceKeyManager(InMemorySecretStore()),
  );
  return (client: client, store: store, router: router);
}

void main() {
  group('WBS 2.06 AuthSessionClient role mapping', () {
    test('resident maps to warga', () async {
      final h = build();
      final result = await h.client.login(username: 'w', password: 'p');

      expect(result.isSuccess, isTrue);
      expect(h.client.toSessionState(result.dataOrNull!).role, UserRole.warga);
    });

    test('volunteer maps to relawan, never to petugasPosko', () async {
      final h = build(loginData: () => sessionData(role: 'volunteer'));
      final result = await h.client.login(username: 'v', password: 'p');

      // Petugas posko needs a site grant the login payload does not carry.
      expect(
        h.client.toSessionState(result.dataOrNull!).role,
        UserRole.relawan,
      );
    });

    test('coordinator without area is desa, with area is RT', () async {
      final desa = build(loginData: () => sessionData(role: 'coordinator'));
      final desaResult = await desa.client.login(username: 'd', password: 'p');
      expect(
        desa.client.toSessionState(desaResult.dataOrNull!).role,
        UserRole.koordinatorDesa,
      );

      final rt = build(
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
        final h = build(loginData: () => sessionData(membershipId: null));
        final result = await h.client.login(username: 'x', password: 'p');

        expect(result.isFailure, isTrue);
        expect(result.failureOrNull!.code, 'NO_MEMBERSHIP');
      },
    );

    test('unknown role string fails closed', () async {
      final h = build(loginData: () => sessionData(role: 'superadmin'));
      final result = await h.client.login(username: 'x', password: 'p');

      expect(result.failureOrNull!.kind, AppFailureKind.malformedPayload);
    });
  });

  group('WBS 2.06 AuthSessionClient device lease', () {
    test('provisions a lease when the device is not registered', () async {
      final h = build();
      final result = await h.client.login(username: 'w', password: 'p');

      expect(h.router.calls['/api/v1/devices/provision'], 1);
      final state = h.client.toSessionState(result.dataOrNull!);
      expect(state.leaseId, 'lease-1');
      expect(state.leaseStatus, LeaseStatus.active);
      expect(state.isPrivateScopeLocked, isFalse);
    });

    test('skips provisioning when the device is already registered', () async {
      final h = build(loginData: () => sessionData(deviceRegistered: true));
      final result = await h.client.login(username: 'w', password: 'p');

      expect(h.router.calls['/api/v1/devices/provision'], isNull);
      // No lease means private scope must stay locked rather than assumed open.
      expect(
        h.client.toSessionState(result.dataOrNull!).isPrivateScopeLocked,
        isTrue,
      );
    });
  });

  group('WBS 2.06 AuthSessionClient password gate', () {
    test('keeps the gate when the server still requires a change', () async {
      final h = build(loginData: () => sessionData(mustChangePassword: true));
      final login = await h.client.login(username: 'w', password: 'p');

      expect(
        h.client.toSessionState(login.dataOrNull!).mustChangePassword,
        isTrue,
      );

      final change = await h.client.changePassword(
        currentPassword: 'temp',
        newPassword: 'permanen-panjang',
      );
      expect(change.isSuccess, isTrue);
      expect((await h.store.read())!.mustChangePassword, isFalse);
    });
  });

  group('WBS 2.06 AuthSessionClient refresh', () {
    test(
      'expired access token refreshes once even under concurrent calls',
      () async {
        final h = build(loginData: () => sessionData(accessExpiresIn: 0));
        await h.client.login(username: 'w', password: 'p');

        final results = await Future.wait([
          h.client.accessToken(),
          h.client.accessToken(),
        ]);

        expect(results.every((r) => r.isSuccess), isTrue);
        expect(h.router.calls['/api/v1/auth/refresh'], 1);
      },
    );

    test('restore drops a session whose refresh lifetime ended', () async {
      final h = build();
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
      final h = build();
      await h.client.login(username: 'w', password: 'p');
      await h.client.logout();

      expect(await h.store.read(), isNull);
    });
  });
}
