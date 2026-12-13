import 'package:flutter/rendering.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/warga/warga_shell.dart';
import 'package:jaga_mobile/shared/widgets/jaga_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Docked nav bar avoids body overlap and renders unclipped 200% text scaling at 320dp',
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

      final navFinder = find.byType(JagaFloatingNavBar);
      final navRect = tester.getRect(navFinder);
      expect(navRect.left, greaterThanOrEqualTo(0));
      expect(navRect.right, lessThanOrEqualTo(320));
      expect(navRect.top, greaterThan(0));
      expect(navRect.bottom, lessThanOrEqualTo(640));

      final bodyRect = tester.getRect(
        find.byKey(const ValueKey('warga-tab-0')),
      );
      expect(bodyRect.bottom, lessThanOrEqualTo(navRect.top));

      for (final label in const ['Beranda', 'Peta', 'Keluarga', 'Profil']) {
        final labelInNav = find.descendant(
          of: navFinder,
          matching: find.text(label),
        );
        expect(labelInNav, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(labelInNav);
        expect(paragraph.textScaler.scale(10), 20.0);
        expect(paragraph.didExceedMaxLines, isFalse);
      }
    },
  );

  testWidgets(
    'Ajukan Pendampingan household chip wraps cleanly at 320dp 200% and sheet uses full width',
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

      expect(tester.takeException(), isNull);
      final chipTextFinder = find.text('Seluruh Keluarga No. 08, RT 02');
      expect(chipTextFinder, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(chipTextFinder);
      expect(paragraph.textScaler.scale(10), 20.0);
      expect(paragraph.didExceedMaxLines, isFalse);

      final sheetBox = tester.getSize(find.byType(BottomSheet).first);
      expect(sheetBox.width, 320);
    },
  );
}
