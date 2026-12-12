import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/warga/warga_shell.dart';
import 'package:jaga_mobile/shared/widgets/jaga_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Docked nav bar avoids body overlap and renders full tab labels at 320dp 200%',
    (tester) async {
      final repo = FakeJagaRepository();
      addTearDown(repo.dispose);
      await repo.login(
        username: 'warga',
        password: 'simulasi-jaga-2026',
        deviceLabel: 'Test-Phone',
      );
      final controller = AppController(repository: repo);
      addTearDown(controller.dispose);

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: JagaTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: WargaShell(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.extendBody, isFalse);

      // Full labels remain visible without 'B...' / 'P...' truncation
      expect(find.text('Beranda'), findsWidgets);
      expect(find.text('Peta'), findsOneWidget);
      expect(find.text('Keluarga'), findsOneWidget);
      expect(find.text('Profil'), findsOneWidget);

      final navTop = tester.getTopLeft(find.byType(JagaFloatingNavBar)).dy;
      expect(navTop, lessThan(640));
    },
  );

  testWidgets(
    'Ajukan Pendampingan household chip clarifies whole-family scope and sheet uses full width',
    (tester) async {
      final repo = FakeJagaRepository();
      addTearDown(repo.dispose);
      await repo.login(
        username: 'warga',
        password: 'simulasi-jaga-2026',
        deviceLabel: 'Test-Phone',
      );
      final controller = AppController(repository: repo);
      addTearDown(controller.dispose);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: JagaTheme.light(),
          home: WargaShell(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.text('Ajukan Pendampingan');
      await tester.scrollUntilVisible(
        btn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Seluruh Keluarga'), findsOneWidget);
      final sheetBox = tester.getSize(find.byType(BottomSheet).first);
      expect(sheetBox.width, 390);
    },
  );
}
