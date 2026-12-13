import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.07 — transport boundary: envelope parsing and typed failure mapping.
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

ApiClient clientWith(
  int status,
  Object? body, {
  Map<String, List<String>> headers = const {},
}) {
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = _StubAdapter(
    (_) => ResponseBody.fromString(
      body is String ? body : jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
        ...headers,
      },
    ),
  );
  return ApiClient(dio);
}

Map<String, Object?> envelope(Object? data, {String mode = 'fixture'}) => {
  'data': data,
  'meta': {
    'request_id': 'req-1',
    'server_time': '2026-12-10T12:00:00Z',
    'mode': mode,
  },
};

void main() {
  group('WBS 2.07 ApiClient envelope & failure mapping', () {
    test(
      'parses data plus meta and exposes request id and data mode',
      () async {
        final client = clientWith(200, envelope(<Object?>[], mode: 'live'));

        final result = await client.get('/api/v1/public/volcanoes');

        expect(result.requestId, 'req-1');
        expect(result.mode, DataMode.live);
        expect(result.serverTimeUtc, DateTime.utc(2026, 12, 10, 12));
        expect(result.scopeEpoch, isNull);
        expect(result.data, isA<List<Object?>>());
      },
    );

    test('response without meta is a malformed payload, never defaulted', () {
      final client = clientWith(200, {'data': <Object?>[]});

      expect(
        () => client.get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.malformedPayload,
          ),
        ),
      );
    });

    test('422 becomes a validation failure carrying the server code', () async {
      final client = clientWith(422, {
        'error': {
          'code': 'INVALID_GRAPH_VERSION',
          'message': 'nope',
          'request_id': 'req-422',
        },
      });

      await expectLater(
        client.get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>()
              .having((f) => f.kind, 'kind', AppFailureKind.validation)
              .having((f) => f.code, 'code', 'INVALID_GRAPH_VERSION')
              .having((f) => f.requestId, 'requestId', 'req-422'),
        ),
      );
    });

    test('403 keeps the server error code so scope denial is not generic', () {
      final client = clientWith(403, {
        'error': {'code': 'SCOPE_EPOCH_MISMATCH', 'message': 'nope'},
      });

      expect(
        () => client.get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>()
              .having((f) => f.kind, 'kind', AppFailureKind.forbidden)
              .having((f) => f.code, 'code', 'SCOPE_EPOCH_MISMATCH'),
        ),
      );
    });

    test('429 honours Retry-After instead of inventing a backoff', () {
      final client = clientWith(
        429,
        {
          'error': {'code': 'RATE_LIMITED', 'message': 'slow down'},
        },
        headers: {
          'retry-after': ['5'],
        },
      );

      expect(
        () => client.get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>()
              .having((f) => f.kind, 'kind', AppFailureKind.rateLimited)
              .having(
                (f) => f.retryAfter,
                'retryAfter',
                const Duration(seconds: 5),
              )
              .having((f) => f.isRetryable, 'isRetryable', true),
        ),
      );
    });

    test('503 is an explicit unavailable state, not an unexpected error', () {
      final client = clientWith(503, {
        'error': {'code': 'DB_UNAVAILABLE', 'message': 'down'},
      });

      expect(
        () => client.get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.unavailable,
          ),
        ),
      );
    });

    test('connection error maps to offline and stays retryable', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
      dio.httpClientAdapter = _StubAdapter(
        (options) => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
      );

      await expectLater(
        ApiClient(dio).get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>()
              .having((f) => f.kind, 'kind', AppFailureKind.offline)
              .having((f) => f.isRetryable, 'isRetryable', true),
        ),
      );
    });

    test('receive timeout maps to timeout, not offline', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
      dio.httpClientAdapter = _StubAdapter(
        (options) => throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
        ),
      );

      await expectLater(
        ApiClient(dio).get('/api/v1/public/volcanoes'),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.timeout,
          ),
        ),
      );
    });
  });
}
