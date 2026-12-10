import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.06/2.07 — envelope contract, 401 code preservation, API_URL policy.
class _Stub implements HttpClientAdapter {
  _Stub(this._body, this._status);

  final Object? _body;
  final int _status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    _body is String ? _body : jsonEncode(_body),
    _status,
    headers: {
      'content-type': ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

ApiClient clientWith(Object? body, {int status = 200}) {
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = _Stub(body, status);
  return ApiClient(dio);
}

Map<String, Object?> wrap(Object? data, {Map<String, Object?>? meta}) => {
  'data': data,
  'meta':
      meta ??
      {
        'request_id': 'req-1',
        'server_time': '2026-12-10T12:00:00Z',
        'mode': 'fixture',
      },
};

void main() {
  group('WBS 2.06 envelope meta is validated, not cast', () {
    test('accepts a well-formed envelope and exposes typed meta', () async {
      final envelope = await clientWith(
        wrap(
          <Object?>[],
          meta: {
            'request_id': 'req-9',
            'server_time': '2026-12-10T05:00:00Z',
            'mode': 'live',
            'scope_epoch': 4,
          },
        ),
      ).get('/api/v1/public/volcanoes');

      expect(envelope.requestId, 'req-9');
      expect(envelope.mode, DataMode.live);
      expect(envelope.scopeEpoch, 4);
      expect(envelope.serverTimeUtc, DateTime.utc(2026, 12, 10, 5));
    });

    test('missing mode is malformed', () {
      final broken = wrap(
        <Object?>[],
        meta: {'request_id': 'req-1', 'server_time': '2026-12-10T12:00:00Z'},
      );

      expect(
        () => clientWith(broken).get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.malformedPayload,
          ),
        ),
      );
    });

    test('unknown mode is malformed instead of defaulting to fixture', () {
      final broken = wrap(
        <Object?>[],
        meta: {
          'request_id': 'req-1',
          'server_time': '2026-12-10T12:00:00Z',
          'mode': 'staging',
        },
      );

      expect(
        () => clientWith(broken).get('/api/v1/public/volcanoes'),
        throwsA(isA<AppFailure>()),
      );
    });

    test('unparseable server_time is malformed', () {
      final broken = wrap(
        <Object?>[],
        meta: {
          'request_id': 'req-1',
          'server_time': 'kemarin',
          'mode': 'fixture',
        },
      );

      expect(
        () => clientWith(broken).get('/api/v1/public/volcanoes'),
        throwsA(isA<AppFailure>()),
      );
    });

    test('non-integer scope_epoch is malformed', () {
      final broken = wrap(
        <Object?>[],
        meta: {
          'request_id': 'req-1',
          'server_time': '2026-12-10T12:00:00Z',
          'mode': 'fixture',
          'scope_epoch': '3',
        },
      );

      expect(
        () => clientWith(broken).get('/api/v1/public/volcanoes'),
        throwsA(isA<AppFailure>()),
      );
    });
  });

  group('WBS 2.06 401 keeps the server code', () {
    test('KEY_REVOKED stays distinguishable from an expired session', () {
      final client = clientWith({
        'error': {'code': 'KEY_REVOKED', 'message': 'revoked'},
      }, status: 401);

      expect(
        () => client.get('/api/v1/devices/trust'),
        throwsA(
          isA<AppFailure>()
              .having((f) => f.kind, 'kind', AppFailureKind.unauthorized)
              .having((f) => f.code, 'code', 'KEY_REVOKED'),
        ),
      );
    });

    test('401 without a code falls back to SESSION_EXPIRED', () {
      final client = clientWith({
        'error': {'message': 'no code'},
      }, status: 401);

      expect(
        () => client.get('/api/v1/devices/trust'),
        throwsA(
          isA<AppFailure>().having((f) => f.code, 'code', 'SESSION_EXPIRED'),
        ),
      );
    });
  });

  group('WBS 2.06 API_URL policy', () {
    test('https is accepted', () {
      final config = AppConfig.resolve(
        'https://jaga.example.id',
        isReleaseBuild: true,
      );

      expect(config.hasApi, isTrue);
      expect(config.blockedReason, isNull);
    });

    test('http loopback is allowed outside release builds', () {
      for (final host in ['localhost', '127.0.0.1', '10.0.2.2']) {
        final config = AppConfig.resolve(
          'http://$host:8080',
          isReleaseBuild: false,
        );
        expect(config.hasApi, isTrue, reason: host);
      }
    });

    test('http loopback is rejected in release builds', () {
      final config = AppConfig.resolve(
        'http://10.0.2.2:8080',
        isReleaseBuild: true,
      );

      expect(config.hasApi, isFalse);
      expect(config.blockedReason, 'INSECURE_API_URL');
    });

    test('http to a remote host is rejected in any build', () {
      for (final release in [false, true]) {
        final config = AppConfig.resolve(
          'http://jaga.example.id',
          isReleaseBuild: release,
        );
        expect(config.hasApi, isFalse, reason: 'release=$release');
        expect(config.blockedReason, 'INSECURE_API_URL');
      }
    });

    test('malformed URL is rejected', () {
      final config = AppConfig.resolve('bukan-url', isReleaseBuild: false);

      expect(config.hasApi, isFalse);
      expect(config.blockedReason, 'INVALID_API_URL');
    });
  });

  group('WBS 2.07 report identity and mode are validated', () {
    Map<String, Object?> reportRow({
      String volcanoId = 'v-1',
      String mode = 'fixture',
    }) => {
      'id': 'r-1',
      'volcano_id': volcanoId,
      'version_seq': 1,
      'is_current': true,
      'freshness': 'partial',
      'source': 'SIMULASI',
      'mode': mode,
    };

    test('a report for another volcano is rejected, not mislabelled', () {
      final api = PublicApi(clientWith(wrap([reportRow(volcanoId: 'v-2')])));

      expect(
        () => api.fetchReports(
          'v-1',
          volcanoName: 'Gunung Contoh',
          expectedMode: DataMode.fixture,
        ),
        throwsA(isA<AppFailure>()),
      );
    });

    test('a report whose mode disagrees with the envelope is rejected', () {
      final api = PublicApi(clientWith(wrap([reportRow(mode: 'live')])));

      expect(
        () => api.fetchReports(
          'v-1',
          volcanoName: 'Gunung Contoh',
          expectedMode: DataMode.fixture,
        ),
        throwsA(isA<AppFailure>()),
      );
    });
  });
}
