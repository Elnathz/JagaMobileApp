/// Build-time configuration for the HTTP-backed repository.
///
/// `API_URL` is injected with `--dart-define=API_URL=https://...`. When it is
/// absent the app keeps [FakeJagaRepository] and stays labelled SIMULASI, so a
/// build can never silently mix fixture data with a real backend.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    this.connectTimeout = const Duration(seconds: 10),
    this.receiveTimeout = const Duration(seconds: 20),
  });

  final String? apiBaseUrl;
  final Duration connectTimeout;
  final Duration receiveTimeout;

  bool get hasApi => apiBaseUrl != null && apiBaseUrl!.isNotEmpty;

  factory AppConfig.fromEnvironment() {
    const raw = String.fromEnvironment('API_URL');
    final trimmed = raw.trim();
    return AppConfig(apiBaseUrl: trimmed.isEmpty ? null : trimmed);
  }
}
