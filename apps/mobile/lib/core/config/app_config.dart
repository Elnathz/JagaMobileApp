/// Build-time configuration for the HTTP-backed repository.
///
/// `API_BASE_URL` is injected with `--dart-define=API_BASE_URL=https://...`.
/// `API_URL` remains supported for older builds. When both are absent,
/// the app keeps [FakeJagaRepository] and stays labelled SIMULASI, so a
/// build can never silently mix fixture data with a real backend.
///
/// Authenticated traffic is never allowed over plain HTTP to a remote host:
/// tokens would travel in clear text. Loopback hosts stay allowed outside
/// release builds because the local emulator flow needs them.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    this.community,
    this.blockedReason,
    this.enableOnlineMapTiles = false,
    this.enableBackgroundPush = false,
    this.connectTimeout = const Duration(seconds: 10),
    this.receiveTimeout = const Duration(seconds: 20),
  });

  final String? apiBaseUrl;
  final String? community;

  /// Set when `API_URL` was provided but rejected; the app then runs SIMULASI
  /// instead of silently downgrading security.
  final String? blockedReason;
  final bool enableOnlineMapTiles;
  final bool enableBackgroundPush;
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
    const baseUrl = String.fromEnvironment('API_BASE_URL');
    const legacyUrl = String.fromEnvironment('API_URL');
    final raw = baseUrl.trim().isNotEmpty ? baseUrl : legacyUrl;
    const rawCommunity = String.fromEnvironment('COMMUNITY');
    const isRelease = bool.fromEnvironment('dart.vm.product');
    const enableOnlineTiles = bool.fromEnvironment(
      'ENABLE_ONLINE_MAP_TILES',
      defaultValue: true,
    );
    const enableBgPush = bool.fromEnvironment(
      'ENABLE_BACKGROUND_PUSH',
      defaultValue: false,
    );
    final cleanCommunity = rawCommunity.trim();
    return AppConfig.resolve(
      raw,
      isReleaseBuild: isRelease,
      community: cleanCommunity.isEmpty ? null : cleanCommunity,
      enableOnlineMapTiles: enableOnlineTiles,
      enableBackgroundPush: enableBgPush,
    );
  }

  factory AppConfig.resolve(
    String raw, {
    required bool isReleaseBuild,
    String? community,
    bool enableOnlineMapTiles = false,
    bool enableBackgroundPush = false,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return AppConfig(
        apiBaseUrl: null,
        community: community,
        enableOnlineMapTiles: enableOnlineMapTiles,
        enableBackgroundPush: enableBackgroundPush,
      );
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty || !uri.hasScheme) {
      return AppConfig(
        apiBaseUrl: null,
        community: community,
        blockedReason: 'INVALID_API_URL',
        enableOnlineMapTiles: enableOnlineMapTiles,
        enableBackgroundPush: enableBackgroundPush,
      );
    }
    if (uri.scheme == 'https') {
      return AppConfig(
        apiBaseUrl: trimmed,
        community: community,
        enableOnlineMapTiles: enableOnlineMapTiles,
        enableBackgroundPush: enableBackgroundPush,
      );
    }

    final isLoopback = loopbackHosts.contains(uri.host);
    if (uri.scheme == 'http' && isLoopback && !isReleaseBuild) {
      return AppConfig(
        apiBaseUrl: trimmed,
        community: community,
        enableOnlineMapTiles: enableOnlineMapTiles,
        enableBackgroundPush: enableBackgroundPush,
      );
    }

    return AppConfig(
      apiBaseUrl: null,
      community: community,
      blockedReason: 'INSECURE_API_URL',
      enableOnlineMapTiles: enableOnlineMapTiles,
      enableBackgroundPush: enableBackgroundPush,
    );
  }
}
