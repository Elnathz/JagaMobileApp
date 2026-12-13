import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/config/app_config.dart';

void main() {
  const baseUrl = String.fromEnvironment('API_BASE_URL');
  test(
    'API_BASE_URL configures the HTTPS API at build time',
    () => expect(AppConfig.fromEnvironment().apiBaseUrl, baseUrl),
    skip: baseUrl.isEmpty ? 'Run with --dart-define=API_BASE_URL=...' : false,
  );
  const legacyUrl = String.fromEnvironment('API_URL');
  test(
    'API_URL remains available for older build commands',
    () => expect(AppConfig.fromEnvironment().apiBaseUrl, legacyUrl),
    skip: legacyUrl.isEmpty || baseUrl.isNotEmpty
        ? 'Run with API_URL and without API_BASE_URL'
        : false,
  );
}
