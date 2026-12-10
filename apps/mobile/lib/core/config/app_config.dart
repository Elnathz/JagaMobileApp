/// Build-time configuration for the HTTP-backed repository.
///
/// `API_URL` is injected with `--dart-define=API_URL=https://...`. When it is
/// absent the app keeps [FakeJagaRepository] and stays labelled SIMULASI, so a
/// build can never silently mix fixture data with a real backend.
///
/// Authenticated traffic is never allowed over plain HTTP to a remote host:
/// tokens would travel in clear text. Loopback hosts stay allowed outside
/// release builds because the local emulator flow needs them.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    this.blockedReason,
    this.connectTimeout = const Duration(seconds: 10),
    this.receiveTimeout = const Duration(seconds: 20),
  });

  final String? apiBaseUrl;

  /// Set when `API_URL` was provided but rejected; the app then runs SIMULASI
  /// instead of silently downgrading security.
  final String? blockedReason;
  final Duration connectTimeout;
  final Duration receiveTimeout;

  bool get hasApi => apiBaseUrl != null && apiBaseUrl!.isNotEmpty;

  static const Set<String> loopbackHosts = {
    'localhost',
    '127.0.0.1',
    '10.0.2.2',
    '::1',
  };

  factory AppConfig.fromEnvironment() {
    const raw = String.fromEnvironment('API_URL');
    const isRelease = bool.fromEnvironment('dart.vm.product');
    return AppConfig.resolve(raw, isReleaseBuild: isRelease);
  }

  factory AppConfig.resolve(String raw, {required bool isReleaseBuild}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const AppConfig(apiBaseUrl: null);

    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty || !uri.hasScheme) {
      return const AppConfig(
        apiBaseUrl: null,
        blockedReason: 'INVALID_API_URL',
      );
    }
    if (uri.scheme == 'https') return AppConfig(apiBaseUrl: trimmed);

    final isLoopback = loopbackHosts.contains(uri.host);
    if (uri.scheme == 'http' && isLoopback && !isReleaseBuild) {
      return AppConfig(apiBaseUrl: trimmed);
    }

    return const AppConfig(apiBaseUrl: null, blockedReason: 'INSECURE_API_URL');
  }
}
