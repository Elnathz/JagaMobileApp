import 'dart:async';
import 'dart:io';

/// Failure categories required at mobile I/O boundaries (AGENTS.md §4).
enum AppFailureKind {
  timeout,
  offline,
  malformedPayload,
  permission,
  unauthorized,
  forbidden,
  notFound,
  conflict,
  validation,
  rateLimited,
  storageFailure,
  unexpected,
}

/// Typed, sanitized failure safe to surface in UI without leaking raw exceptions or PII.
class AppFailure implements Exception {
  const AppFailure({
    required this.kind,
    required this.code,
    required this.userMessage,
    this.retryAfter,
    this.requestId,
    this.currentVersion,
    this.isRetryable = false,
  });

  final AppFailureKind kind;
  final String code;
  final String userMessage;
  final Duration? retryAfter;
  final String? requestId;
  final int? currentVersion;
  final bool isRetryable;

  factory AppFailure.timeout({String? requestId}) => AppFailure(
        kind: AppFailureKind.timeout,
        code: 'REQUEST_TIMEOUT',
        userMessage: 'Koneksi terlalu lama. Coba lagi saat jaringan stabil.',
        requestId: requestId,
        isRetryable: true,
      );

  factory AppFailure.offline({String? message}) => AppFailure(
        kind: AppFailureKind.offline,
        code: 'OFFLINE',
        userMessage: message ??
            'Perangkat sedang offline. Data lokal tetap disimpan aman.',
        isRetryable: true,
      );

  factory AppFailure.malformedPayload({String? requestId}) => AppFailure(
        kind: AppFailureKind.malformedPayload,
        code: 'MALFORMED_PAYLOAD',
        userMessage: 'Format data tidak valid dan tidak dapat diproses.',
        requestId: requestId,
      );

  factory AppFailure.permission({
    required String code,
    required String userMessage,
  }) =>
      AppFailure(
        kind: AppFailureKind.permission,
        code: code,
        userMessage: userMessage,
      );

  factory AppFailure.unauthorized({String? requestId}) => AppFailure(
        kind: AppFailureKind.unauthorized,
        code: 'SESSION_EXPIRED',
        userMessage: 'Sesi berakhir. Silakan masuk ulang saat online.',
        requestId: requestId,
      );

  factory AppFailure.forbidden({
    String code = 'FORBIDDEN',
    String? userMessage,
    String? requestId,
  }) =>
      AppFailure(
        kind: AppFailureKind.forbidden,
        code: code,
        userMessage:
            userMessage ?? 'Akses tidak tersedia untuk peran atau wilayah ini.',
        requestId: requestId,
      );

  factory AppFailure.notFound({String? requestId}) => AppFailure(
        kind: AppFailureKind.notFound,
        code: 'NOT_FOUND',
        userMessage: 'Data tidak ditemukan atau di luar cakupan.',
        requestId: requestId,
      );

  factory AppFailure.conflict({
    String code = 'VERSION_CONFLICT',
    String? userMessage,
    int? currentVersion,
    String? requestId,
  }) =>
      AppFailure(
        kind: AppFailureKind.conflict,
        code: code,
        userMessage: userMessage ??
            'Data sudah berubah di server. Perlu tinjauan atau muat ulang.',
        currentVersion: currentVersion,
        requestId: requestId,
      );

  factory AppFailure.validation({
    String code = 'INVALID_INPUT',
    required String userMessage,
    String? requestId,
  }) =>
      AppFailure(
        kind: AppFailureKind.validation,
        code: code,
        userMessage: userMessage,
        requestId: requestId,
      );

  factory AppFailure.rateLimited({Duration? retryAfter, String? requestId}) =>
      AppFailure(
        kind: AppFailureKind.rateLimited,
        code: 'RATE_LIMITED',
        userMessage:
            'Terlalu banyak permintaan. Tunggu sebentar lalu coba lagi.',
        retryAfter: retryAfter,
        requestId: requestId,
        isRetryable: true,
      );

  factory AppFailure.storageFailure({String? userMessage}) => AppFailure(
        kind: AppFailureKind.storageFailure,
        code: 'LOCAL_STORAGE_ERROR',
        userMessage: userMessage ??
            'Gagal menyimpan ke penyimpanan lokal. Pastikan ruang tersedia.',
      );

  factory AppFailure.unexpected({String? requestId}) => AppFailure(
        kind: AppFailureKind.unexpected,
        code: 'INTERNAL_ERROR',
        userMessage: 'Terjadi gangguan tak terduga. Silakan coba lagi.',
        requestId: requestId,
      );

  @override
  String toString() => 'AppFailure(kind: $kind, code: $code)';
}

/// Maps low-level Dart I/O exceptions into sanitized [AppFailure] values.
AppFailure mapExceptionToAppFailure(Object error) {
  if (error is AppFailure) return error;
  if (error is TimeoutException) return AppFailure.timeout();
  if (error is SocketException) return AppFailure.offline();
  if (error is FormatException) return AppFailure.malformedPayload();
  return AppFailure.unexpected();
}
