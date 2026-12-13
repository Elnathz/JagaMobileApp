import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/jaga_app.dart';
import 'core/config/app_config.dart';

void main() {
  final config = AppConfig.fromEnvironment();
  runApp(
    ProviderScope(
      child: JagaApp(enableOnlineMapTiles: config.enableOnlineMapTiles),
    ),
  );
}
