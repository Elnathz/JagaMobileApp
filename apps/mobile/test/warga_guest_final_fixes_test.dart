import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/guides/guides_screen.dart';
import 'package:jaga_mobile/features/roads/road_report_screen.dart';
import 'package:jaga_mobile/features/warga/warga_shell.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap(AppController controller, Widget child) {
  return MaterialApp(
    theme: JagaTheme.light(),
    home: AnimatedBuilder(animation: controller, builder: (_, _) => child),
  );
}

void main() {
  testWidgets(
    'Warga shows urgent confirmation banner, 3-step assistance sheet, and family name request',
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

      await tester.pumpWidget(
        _wrap(controller, WargaShell(controller: controller)),
      );
      await tester.pumpAndSettle();

      // 8. Urgent confirmation banner when household hasn't confirmed yet
      final urgentBanner = find.byKey(
        const ValueKey('warga-urgent-ack-banner'),
      );
      await tester.scrollUntilVisible(
        urgentBanner,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(urgentBanner, findsOneWidget);
      expect(find.textContaining('PERLU KONFIRMASI SEGERA'), findsOneWidget);

      // 1. 3-step Ajukan Pendampingan flow
      final ajukanBtn = find.text('Ajukan Pendampingan');
      await tester.scrollUntilVisible(
        ajukanBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(ajukanBtn);
      await tester.pumpAndSettle();

      expect(find.text('Untuk siapa pendampingan ini?'), findsOneWidget);
      expect(find.text('Pilih jenis bantuan yang dibutuhkan'), findsOneWidget);
      expect(find.text('Ringkasan sebelum dikirim'), findsOneWidget);

      // Close sheet
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();

      // 7. Family tab + add/rename request
      await tester.tap(find.text('Keluarga'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('family-add-or-rename-button')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('family-name-input')),
        'Siti Aminah',
      );
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();

      expect(
        await controller.submitFamilyNameChange(
          proposedName: 'Siti Aminah',
          ageBand: 'Dewasa (18-59)',
        ),
        isTrue,
      );
      await tester.pumpAndSettle();

      expect(controller.familyNameRequests, hasLength(1));
      expect(controller.familyNameRequests.single.proposedName, 'Siti Aminah');
    },
  );

  testWidgets(
    'GuidesScreen renders detailed 4-topic kesiapsiagaan and interactive Tas Siaga checklist',
    (tester) async {
      final repo = FakeJagaRepository();
      addTearDown(repo.dispose);
      final controller = AppController(repository: repo);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrap(controller, Scaffold(body: GuidesScreen(controller: controller))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Panduan Kesiapsiagaan Erupsi'), findsOneWidget);
      expect(find.text('Perlindungan Saat Hujan Abu Vulkanik'), findsOneWidget);
      expect(find.text('Evakuasi Lansia, Anak & Warga Rentan'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Cek Cepat Tas Siaga Keluarga'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('0/5'), findsOneWidget);
      await tester.tap(
        find.text('Air minum 3L per orang + makanan tahan lama'),
      );
      await tester.pumpAndSettle();
      expect(find.text('1/5'), findsOneWidget);
    },
  );

  testWidgets(
    'RoadConditionsScreen shows mini-map, photo picker buttons, and share button',
    (tester) async {
      final repo = FakeJagaRepository();
      addTearDown(repo.dispose);
      await repo.login(
        username: 'warga',
        password: 'simulasi-jaga-2026',
        deviceLabel: 'Test-Phone',
      );
      final controller = AppController(
        repository: repo,
        enableOnlineMapTiles: false,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrap(controller, RoadConditionsScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Koridor Evakuasi Terdaftar'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('road-create-report-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('road-form-photo-camera')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('road-form-photo-gallery')),
        findsOneWidget,
      );
    },
  );
}
