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
  unavailable,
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
    userMessage:
        message ?? 'Perangkat sedang offline. Data lokal tetap disimpan aman.',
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
  }) => AppFailure(
    kind: AppFailureKind.permission,
    code: code,
    userMessage: userMessage,
  );

  factory AppFailure.unauthorized({
    String code = 'SESSION_EXPIRED',
    String? userMessage,
    String? requestId,
  }) => AppFailure(
    kind: AppFailureKind.unauthorized,
    code: code,
    userMessage:
        userMessage ?? 'Sesi berakhir. Silakan masuk ulang saat online.',
    requestId: requestId,
  );

  factory AppFailure.forbidden({
    String code = 'FORBIDDEN',
    String? userMessage,
    String? requestId,
  }) => AppFailure(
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
  }) => AppFailure(
    kind: AppFailureKind.conflict,
    code: code,
    userMessage:
        userMessage ??
        'Data sudah berubah di server. Perlu tinjauan atau muat ulang.',
    currentVersion: currentVersion,
    requestId: requestId,
  );

  factory AppFailure.validation({
    String code = 'INVALID_INPUT',
    required String userMessage,
    String? requestId,
  }) => AppFailure(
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
    userMessage:
        userMessage ??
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

/// Maps an internal capability identifier into plain, non-technical Indonesian.
String friendlyCapabilityMessage(String? capability) => switch (capability) {
  'verify_whereabouts' =>
    'Verifikasi resmi di posko hanya dapat dilakukan oleh Petugas Posko atau Koordinator yang bertugas. Gunakan pencatatan kehadiran awal atau hubungi petugas posko.',
  'contingency_record' =>
    'Pencatatan darurat sementara memerlukan izin tugas dari Koordinator Desa atau Koordinator RT.',
  'manage_recovery' =>
    'Pembaruan tindak lanjut kasus ini hanya dapat dilakukan oleh koordinator atau relawan yang sedang ditugaskan.',
  'manage_operation' =>
    'Pengelolaan operasi evakuasi hanya tersedia untuk Koordinator yang berwenang.',
  'manage_sites' =>
    'Pengaturan data dan kapasitas posko hanya tersedia untuk Koordinator atau petugas pengelola posko.',
  'manage_roster' =>
    'Pengelolaan daftar warga dan keluarga hanya tersedia untuk Koordinator wilayah.',
  'issue_grants' =>
    'Pemberian atau pencabutan wewenang petugas hanya dapat dilakukan oleh Koordinator Desa.',
  'review_conflict' =>
    'Peninjauan perbedaan catatan warga hanya dapat diputuskan oleh Koordinator.',
  'review_priority' =>
    'Penilaian prioritas pendampingan warga hanya dapat dilakukan oleh Koordinator atau petugas yang ditugaskan.',
  'verify_road_report' =>
    'Keputusan status ruas jalan resmi dilakukan oleh Koordinator Desa atau melalui persetujuan bersama warga dan relawan.',
  'transcribe_paper' =>
    'Penyalinan catatan kertas ke sistem memerlukan wewenang pencatat dari Koordinator.',
  _ =>
    'Akun Anda belum memiliki wewenang untuk melakukan tindakan ini. Hubungi koordinator wilayah bila perlu bantuan akses.',
};

/// Sanitizes technical server/internal error wording into plain Indonesian.
String humanizeErrorMessage(String? code, String? rawMessage) {
  final msg = rawMessage?.trim() ?? '';
  if (msg.isNotEmpty) {
    final capMatch = RegExp(
      r'izin khusus\s*\(([^)]+)\)',
      caseSensitive: false,
    ).firstMatch(msg);
    if (capMatch != null) {
      return friendlyCapabilityMessage(capMatch.group(1)?.trim());
    }
    final lower = msg.toLowerCase();
    final hasTechTerms =
        lower.contains('contingency') ||
        lower.contains('verify_whereabouts') ||
        lower.contains('manage_') ||
        lower.contains('issue_grants') ||
        lower.contains('forbidden') ||
        lower.contains('sqlx') ||
        lower.contains('uuid') ||
        lower.contains('payload');
    if (!hasTechTerms) {
      return msg;
    }
  }
  return switch (code) {
    'CAPABILITY_REQUIRED' => friendlyCapabilityMessage(null),
    'ROLE_FORBIDDEN' || 'FORBIDDEN' =>
      'Tindakan ini belum tersedia untuk peran akun Anda pada wilayah ini.',
    'LEASE_LOCKED' || 'SCOPE_REVERIFICATION_REQUIRED' =>
      'Akses offline terkunci sementara karena masa izin perangkat habis. Hubungkan internet lalu muat ulang sesi.',
    'PASSWORD_CHANGE_REQUIRED' =>
      'Silakan ganti kata sandi sementara Anda terlebih dahulu sebelum melanjutkan.',
    'INVALID_INPUT' =>
      'Isian belum lengkap atau formatnya belum sesuai. Periksa kembali data yang dimasukkan.',
    'VERSION_CONFLICT' =>
      'Data sudah lebih dulu diperbarui oleh petugas lain. Muat ulang halaman lalu coba kembali.',
    _ =>
      'Tindakan belum bisa diproses saat ini. Periksa kembali wewenang atau muat ulang data.',
  };
}

/// Maps low-level Dart I/O exceptions into sanitized [AppFailure] values.
AppFailure mapExceptionToAppFailure(Object error) {
  if (error is AppFailure) return error;
  if (error is TimeoutException) return AppFailure.timeout();
  if (error is SocketException) return AppFailure.offline();
  if (error is FormatException) return AppFailure.malformedPayload();
  return AppFailure.unexpected();
}
