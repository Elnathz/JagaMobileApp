import 'dart:io';

import 'package:dio/dio.dart';

import '../errors/app_failure.dart';

/// Parsed `{data, meta}` envelope used by every JAGA endpoint (TDD §5).
class ApiEnvelope {
  const ApiEnvelope({required this.data, required this.meta});

  final Object? data;
  final Map<String, dynamic> meta;

  String? get requestId => meta['request_id'] as String?;

  /// `fixture` or `live`; the app must show what the server actually says.
  String? get dataMode => meta['mode'] as String?;

  String? get serverTime => meta['server_time'] as String?;
}

/// Single transport boundary: the only class that knows about HTTP status
/// codes, headers, and the `{error: {code, message, request_id}}` body shape.
///
/// Everything leaves this class either as data or as a sanitized
/// [AppFailure], so callers never see a raw [DioException].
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

  ApiEnvelope _parseEnvelope(Response<Object?> response) {
    final body = response.data;
    if (body is! Map) {
      throw AppFailure.malformedPayload(requestId: _requestIdOf(response));
    }
    final data = body['data'];
    final meta = body['meta'];
    if (meta is! Map) {
      throw AppFailure.malformedPayload(requestId: _requestIdOf(response));
    }
    return ApiEnvelope(data: data, meta: Map<String, dynamic>.from(meta));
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
    switch (status) {
      case 400:
      case 422:
        return AppFailure.validation(
          code: code ?? 'INVALID_INPUT',
          userMessage: 'Data yang dikirim tidak valid. Periksa kembali isian.',
          requestId: requestId,
        );
      case 401:
        return AppFailure.unauthorized(requestId: requestId);
      case 403:
        return AppFailure.forbidden(
          code: code ?? 'FORBIDDEN',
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
