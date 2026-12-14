import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../errors/app_failure.dart';
import '../models/models.dart';

/// Parsed `{data, meta}` envelope used by every JAGA endpoint (TDD §5).
///
/// `meta` is validated, not cast: a response without a typed `request_id`,
/// parseable `server_time`, or a known `mode` is treated as malformed. Services
/// that trust these fields (freshness, SIMULASI labelling, scope epochs) would
/// otherwise operate on defaults.
class ApiEnvelope {
  const ApiEnvelope({
    required this.data,
    required this.meta,
    required this.requestId,
    required this.serverTimeUtc,
    required this.mode,
    required this.scopeEpoch,
  });

  final Object? data;
  final Map<String, dynamic> meta;
  final String requestId;
  final DateTime serverTimeUtc;
  final DataMode mode;

  /// Present only on authenticated scoped responses.
  final int? scopeEpoch;
}

/// Single transport boundary: the only class that knows about HTTP status
/// codes, headers, and the `{error: {code, message, request_id}}` body shape.
///
/// Everything leaves this class either as data or as a sanitized
/// [AppFailure], so callers never see a raw [DioException]. Server error codes
/// are preserved on 401/403/409 so callers can distinguish a revoked key from
/// an expired session (both are 401).
class ApiClient {
  ApiClient(this._dio);

  factory ApiClient.forBaseUrl({
    required String baseUrl,
    required Duration connectTimeout,
    required Duration receiveTimeout,
  }) {
    return ApiClient(
      Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: connectTimeout,
          receiveTimeout: receiveTimeout,
          responseType: ResponseType.json,
          headers: const {'Accept': 'application/json'},
        ),
      ),
    );
  }

  final Dio _dio;

  String? get baseUrl => _dio.options.baseUrl;

  Future<ApiEnvelope> get(
    String path, {
    Map<String, dynamic>? query,
    String? accessToken,
  }) async {
    try {
      final response = await _dio.get<Object?>(
        path,
        queryParameters: query,
        options: accessToken == null
            ? null
            : Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
      return _parseEnvelope(response);
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on FormatException {
      throw AppFailure.malformedPayload();
    }
  }

  Future<Uint8List> getBytes(
    String path, {
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) async {
    try {
      final response = await _dio.get<List<int>>(
        path,
        queryParameters: query,
        options: Options(
          responseType: ResponseType.bytes,
          headers: headers ?? const {'Accept': 'image/png'},
        ),
      );
      final data = response.data;
      if (data == null || data.isEmpty) {
        throw AppFailure.malformedPayload();
      }
      return Uint8List.fromList(data);
    } on DioException catch (error) {
      throw _mapDioException(error);
    }
  }

  Future<ApiEnvelope> post(
    String path, {
    Object? body,
    String? accessToken,
    Map<String, String>? headers,
  }) async {
    try {
      final response = await _dio.post<Object?>(
        path,
        data: body,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            if (accessToken != null) 'Authorization': 'Bearer $accessToken',
            ...?headers,
          },
        ),
      );
      return _parseEnvelope(response);
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on FormatException {
      throw AppFailure.malformedPayload();
    }
  }

  /// Opens a long-lived `text/event-stream` response (the authenticated wake
  /// stream). The bearer token travels in the `Authorization` header, never the
  /// URL. `receiveTimeout: Duration.zero` disables the idle timeout because the
  /// stream is expected to stay open between server heartbeats; a dead stream is
  /// detected by the caller's heartbeat watchdog instead.
  Stream<List<int>> openEventStream(
    String path, {
    required String accessToken,
  }) async* {
    final Response<ResponseBody> response;
    try {
      response = await _dio.get<ResponseBody>(
        path,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: Duration.zero,
          headers: {
            'Accept': 'text/event-stream',
            'Cache-Control': 'no-cache',
            'Accept-Encoding': 'identity',
            'Authorization': 'Bearer $accessToken',
          },
        ),
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on FormatException {
      throw AppFailure.malformedPayload();
    }
    final body = response.data;
    if (body == null) {
      throw AppFailure.malformedPayload(requestId: _requestIdOf(response));
    }
    yield* body.stream;
  }

  ApiEnvelope _parseEnvelope(Response<Object?> response) {
    final body = response.data;
    if (body is! Map) {
      throw AppFailure.malformedPayload(requestId: _requestIdOf(response));
    }
    final meta = body['meta'];
    if (meta is! Map) {
      throw AppFailure.malformedPayload(requestId: _requestIdOf(response));
    }
    final requestId = meta['request_id'];
    final serverTime = meta['server_time'];
    final mode = meta['mode'];
    final scopeEpoch = meta['scope_epoch'];
    if (requestId is! String || requestId.isEmpty) {
      throw AppFailure.malformedPayload();
    }
    if (serverTime is! String) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final parsedServerTime = DateTime.tryParse(serverTime);
    if (parsedServerTime == null) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    if (mode is! String) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final parsedMode = switch (mode) {
      'live' => DataMode.live,
      'fixture' => DataMode.fixture,
      _ => throw AppFailure.malformedPayload(requestId: requestId),
    };
    if (scopeEpoch != null && scopeEpoch is! int) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }

    return ApiEnvelope(
      data: body['data'],
      meta: Map<String, dynamic>.from(meta),
      requestId: requestId,
      serverTimeUtc: parsedServerTime.toUtc(),
      mode: parsedMode,
      scopeEpoch: scopeEpoch as int?,
    );
  }

  String? _requestIdOf(Response<Object?>? response) {
    final header = response?.headers.value('x-request-id');
    if (header != null && header.isNotEmpty) return header;
    final body = response?.data;
    if (body is Map) {
      final meta = body['meta'];
      if (meta is Map && meta['request_id'] is String) {
        return meta['request_id'] as String;
      }
      final error = body['error'];
      if (error is Map && error['request_id'] is String) {
        return error['request_id'] as String;
      }
    }
    return null;
  }

  String? _errorCodeOf(Object? body) {
    if (body is Map) {
      final error = body['error'];
      if (error is Map && error['code'] is String) {
        return error['code'] as String;
      }
    }
    return null;
  }

  String? _errorMessageOf(Object? body) {
    if (body is Map) {
      final error = body['error'];
      if (error is Map && error['message'] is String) {
        return error['message'] as String;
      }
    }
    return null;
  }

  Duration? _retryAfterOf(Response<Object?>? response) {
    final raw = response?.headers.value('retry-after');
    if (raw == null) return null;
    final seconds = int.tryParse(raw.trim());
    return seconds == null ? null : Duration(seconds: seconds);
  }

  /// Maps transport and HTTP failures into the categories required at mobile
  /// I/O boundaries (AGENTS.md §4). Retryable flags are set only for failures
  /// that a bounded backoff may actually resolve.
  AppFailure _mapDioException(DioException error) {
    final requestId = _requestIdOf(error.response);
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return AppFailure.timeout(requestId: requestId);
      case DioExceptionType.connectionError:
        return AppFailure.offline();
      case DioExceptionType.badCertificate:
        return AppFailure.unexpected(requestId: requestId);
      case DioExceptionType.cancel:
        return AppFailure.unexpected(requestId: requestId);
      case DioExceptionType.badResponse:
        return _mapStatus(
          error.response?.statusCode,
          error.response?.data,
          requestId,
          error.response,
        );
      case DioExceptionType.unknown:
        return error.error is SocketException
            ? AppFailure.offline()
            : AppFailure.unexpected(requestId: requestId);
    }
  }

  AppFailure _mapStatus(
    int? status,
    Object? body,
    String? requestId,
    Response<Object?>? response,
  ) {
    final code = _errorCodeOf(body);
    final rawMsg = _errorMessageOf(body);
    switch (status) {
      case 400:
      case 422:
        return AppFailure.validation(
          code: code ?? 'INVALID_INPUT',
          userMessage: humanizeErrorMessage(
            code ?? 'INVALID_INPUT',
            rawMsg ?? 'Data yang dikirim tidak valid. Periksa kembali isian.',
          ),
          requestId: requestId,
        );
      case 401:
        // KEY_REVOKED must stay distinguishable from an expiring session: one
        // needs a re-login, the other needs a single refresh attempt.
        return AppFailure.unauthorized(
          code: code ?? 'SESSION_EXPIRED',
          requestId: requestId,
        );
      case 403:
        return AppFailure.forbidden(
          code: code ?? 'FORBIDDEN',
          userMessage: humanizeErrorMessage(code ?? 'FORBIDDEN', rawMsg),
          requestId: requestId,
        );
      case 404:
        return AppFailure.notFound(requestId: requestId);
      case 409:
        return AppFailure.conflict(
          code: code ?? 'VERSION_CONFLICT',
          requestId: requestId,
        );
      case 429:
        return AppFailure.rateLimited(
          retryAfter: _retryAfterOf(response),
          requestId: requestId,
        );
      case 503:
        return AppFailure(
          kind: AppFailureKind.unavailable,
          code: code ?? 'SERVICE_UNAVAILABLE',
          userMessage: 'Layanan sedang tidak tersedia. Coba lagi nanti.',
          requestId: requestId,
          isRetryable: true,
        );
      default:
        return AppFailure.unexpected(requestId: requestId);
    }
  }
}
