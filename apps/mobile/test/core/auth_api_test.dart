import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.06 — auth/device DTO parsing against the real backend shape.
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._respond);

  final ResponseBody Function(RequestOptions options) _respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => _respond(options);

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> envelope(Object? data) => {
  'data': data,
  'meta': {
    'request_id': 'req-auth',
    'server_time': '2026-12-10T12:00:00Z',
    'mode': 'fixture',
    'scope_epoch': 3,
  },
};

AuthApi apiFor(
  Object? data, {
  int status = 200,
  Map<String, List<String>>? headers,
}) {
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = _StubAdapter(
    (_) => ResponseBody.fromString(
      jsonEncode(envelope(data)),
      status,
      headers: {
        'content-type': ['application/json'],
        ...?headers,
      },
    ),
  );
  return AuthApi(ApiClient(dio));
}

Map<String, Object?> sessionJson({bool mustChangePassword = false}) => {
  'account_id': 'acc-1',
  'membership_id': 'mem-1',
  'community_id': 'com-1',
  'role': 'resident',
  'area_id': null,
  'household_id': 'hh-1',
  'must_change_password': mustChangePassword,
  'device_registered': false,
  'access_token': 'access-1',
  'access_expires_in': 900,
  'refresh_token': 'refresh-1',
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
    'expires_at': '2026-12-11T12:00:00Z',
    'scope_epoch': 3,
    'roster_version': 7,
  },
};

void main() {
  group('WBS 2.06 AuthApi session', () {
    test('login maps identity, gate flag, and token lifetimes', () async {
      final session = await apiFor(
        sessionJson(mustChangePassword: true),
      ).login(username: 'koordinator.rt01', password: 'rahasia');

      expect(session.accountId, 'acc-1');
      expect(session.membershipId, 'mem-1');
      expect(session.householdId, 'hh-1');
      expect(session.role, 'resident');
      expect(session.mustChangePassword, isTrue);
      expect(session.deviceRegistered, isFalse);
      expect(session.tokens.accessToken, 'access-1');
      expect(session.tokens.accessExpiresInSeconds, 900);
      expect(session.tokens.refreshExpiresInSeconds, 604800);
    });

    test(
      'access expiry is derived from server lifetime, not a local guess',
      () {
        const tokens = AuthTokens(
          accessToken: 'a',
          accessExpiresInSeconds: 900,
          refreshToken: 'r',
          refreshExpiresInSeconds: 604800,
        );

        expect(
          tokens.accessExpiresAtUtc(DateTime.utc(2026, 12, 10, 12)),
          DateTime.utc(2026, 12, 10, 12, 15),
        );
      },
    );

    test('token toString never leaks the token material', () {
      const tokens = AuthTokens(
        accessToken: 'super-secret-access',
        accessExpiresInSeconds: 900,
        refreshToken: 'super-secret-refresh',
        refreshExpiresInSeconds: 604800,
      );

      expect(tokens.toString(), isNot(contains('super-secret-access')));
      expect(tokens.toString(), isNot(contains('super-secret-refresh')));
    });

    test(
      'session without a token fails closed instead of half-authenticating',
      () {
        final broken = sessionJson()..remove('access_token');

        expect(
          () => apiFor(broken).login(username: 'x', password: 'y'),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.kind,
              'kind',
              AppFailureKind.malformedPayload,
            ),
          ),
        );
      },
    );
  });

  group('WBS 2.06 AuthApi password gate', () {
    test(
      'change-password returns the server gate, not local optimism',
      () async {
        final stillGated =
            await apiFor({
              'account_id': 'acc-1',
              'must_change_password': true,
            }).changePassword(
              currentPassword: 'temporary',
              newPassword: 'permanen-yang-panjang',
              accessToken: 'access-1',
            );

        expect(stillGated, isTrue);
      },
    );

    test(
      'PASSWORD_CHANGE_REQUIRED is recognized as a gate, not a scope denial',
      () {
        final api = apiFor(<String, Object?>{});
        const failure = AppFailure(
          kind: AppFailureKind.forbidden,
          code: 'PASSWORD_CHANGE_REQUIRED',
          userMessage: 'ganti sandi dulu',
        );

        expect(api.isPasswordChangeRequired(failure), isTrue);
        expect(
          api.isPasswordChangeRequired(
            const AppFailure(
              kind: AppFailureKind.forbidden,
              code: 'FORBIDDEN',
              userMessage: 'no',
            ),
          ),
          isFalse,
        );
      },
    );
  });

  group('WBS 2.06 AuthApi device lease', () {
    test('provision maps lease id, expiry, and roster version', () async {
      final lease = await apiFor(
        leaseJson(),
      ).provisionDevice(keyId: 'key-1', publicKeyB64: 'pub', accessToken: 'a');

      expect(lease.deviceId, 'dev-1');
      expect(lease.leaseId, 'lease-1');
      expect(lease.expiresAtUtc, DateTime.utc(2026, 12, 11, 12));
      expect(lease.issuedAtUtc, DateTime.utc(2026, 12, 10, 12));
      expect(lease.scopeEpoch, 3);
      expect(lease.rosterVersion, 7);
      expect(lease.toString(), isNot(contains('lease-1-x')));
    });

    test('lease without expires_at fails closed', () {
      final broken = leaseJson();
      final lease = broken['lease'] as Map<String, Object?>;
      lease.remove('expires_at');

      expect(
        () => apiFor(
          broken,
        ).provisionDevice(keyId: 'k', publicKeyB64: 'p', accessToken: 'a'),
        throwsA(isA<AppFailure>()),
      );
    });

    test(
      'trust roster keeps lease expiry per device for offline QR checks',
      () async {
        final roster = await apiFor({
          'roster_version': 7,
          'server_keys': [
            {'key_id': 'srv-key-1', 'public_key_b64': 'srv-pub'},
          ],
          'devices': [
            {
              'device_id': 'dev-1',
              'key_id': 'key-1',
              'membership_id': 'mem-1',
              'account_id': 'acc-1',
              'role': 'resident',
              'area_id': null,
              'public_key_b64': 'pub',
              'label': 'HP 1',
              'lease_id': 'lease-1',
              'lease_expires_at': '2026-12-11T12:00:00Z',
            },
          ],
        }).fetchTrust(accessToken: 'a');

        expect(roster.rosterVersion, 7);
        expect(roster.devices.single.leaseId, 'lease-1');
        expect(
          roster.devices.single.leaseExpiresAtUtc,
          DateTime.utc(2026, 12, 11, 12),
        );
      },
    );
  });
}
