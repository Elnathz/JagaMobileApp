import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/governance/governance_screen.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapGovernance({
  required AppController controller,
  GovernanceSection initialSection = GovernanceSection.reconciliation,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? JagaTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: GovernanceScreen(
      controller: controller,
      initialSection: initialSection,
    ),
  );
}

void _usePhoneViewport(WidgetTester tester, {double width = 390}) {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _tapScrollable(
  WidgetTester tester,
  Finder finder, {
  bool inModal = false,
}) async {
  final scrollable = inModal
      ? find.byType(Scrollable).last
      : find.byType(Scrollable).first;
  for (var i = 0; i < 18 && finder.evaluate().isEmpty; i++) {
    await tester.drag(scrollable, const Offset(0, -320));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('WBS 3.13 / UI43-UI45: Governance, Visitor, Follow-up & Contingency', () {
    testWidgets(
      'UI43 & UI45: Coordinator resolves review conflict, matches visitor explicitly, and views follow-ups in plain Indonesian',
      (tester) async {
        _usePhoneViewport(tester);
        final repo = FakeJagaRepository();
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);

        expect(
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          ),
          isTrue,
        );
        await tester.pumpWidget(_wrapGovernance(controller: controller));
        await tester.pumpAndSettle();

        // Raw enum/technical strings must never appear on screen.
        expect(find.textContaining('whereabouts_conflict'), findsNothing);
        expect(find.textContaining('PENDING_MATCH'), findsNothing);
        expect(find.textContaining('SIMULASI'), findsNothing);

        expect(find.text('Konflik catatan keberadaan warga'), findsOneWidget);
        expect(find.text('Tamu Posko Tanpa KTP'), findsOneWidget);

        // Open review resolution modal and resolve explicitly.
        final reviewId = controller.scopedReviews.first.id;
        await tester.tap(
          find.byKey(ValueKey('review-resolve-button-$reviewId')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('review-resolution-sheet')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('review-reason-input')),
          'Sudah dikonfirmasi langsung oleh tim RT 02',
        );
        await tester.tap(find.byKey(const ValueKey('review-submit-button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('governance-receipt-banner')),
          findsOneWidget,
        );
        expect(find.text('Sudah diselesaikan'), findsOneWidget);

        // Explicit visitor matching without automatic merge.
        final visitorId = controller.scopedVisitors.first.id;
        final matchBtn = find.byKey(
          ValueKey('visitor-match-button-$visitorId'),
        );
        await _tapScrollable(tester, matchBtn);
        expect(
          find.byKey(const ValueKey('visitor-match-sheet')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey('visitor-reason-input')),
          'Keluarga mengidentifikasi langsung di posko',
        );
        await tester.tap(find.byKey(const ValueKey('visitor-submit-button')));
        await tester.pumpAndSettle();
        expect(find.text('Cocok dengan warga terdaftar'), findsOneWidget);

        // Switch to follow-up tab (UI45).
        await tester.dragFrom(const Offset(10, 100), const Offset(0, 400));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('governance-tab-followup')));
        await tester.pumpAndSettle();
        expect(
          find.text('Warga belum dapat ditemui di lokasi'),
          findsOneWidget,
        );
        expect(find.text('Perlu ditindaklanjuti'), findsWidgets);
      },
    );

    testWidgets(
      'UI44: Contingency captures offline observation locally and maps provisional journal to active operation online only',
      (tester) async {
        _usePhoneViewport(tester);
        final repo = FakeJagaRepository();
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);

        expect(
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          ),
          isTrue,
        );
        await tester.pumpWidget(
          _wrapGovernance(
            controller: controller,
            initialSection: GovernanceSection.contingency,
          ),
        );
        await tester.pumpAndSettle();

        // Record provisional observation while offline.
        repo.simulateOffline = true;
        await tester.tap(
          find.byKey(const ValueKey('contingency-new-observation-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('contingency-observation-sheet')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey('contingency-authority-input')),
          'Arahan Kades Tanjungreka',
        );
        await _tapScrollable(
          tester,
          find.byKey(const ValueKey('contingency-submit-button')),
          inModal: true,
        );

        expect(
          find.byKey(const ValueKey('governance-receipt-banner')),
          findsOneWidget,
        );
        expect(find.text('Catatan kondisi darurat'), findsOneWidget);
        expect(find.text('Menunggu terkirim'), findsOneWidget);

        // Mapping provisional journal while offline fails explicitly without false success.
        final journalId = controller.scopedContingencyJournals.first.id;
        final mapBtn = find.byKey(
          ValueKey('contingency-map-button-$journalId'),
        );
        await _tapScrollable(tester, mapBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('contingency-map-reason-input')),
          'Sesuai operasi aktif desa',
        );
        await tester.tap(
          find.byKey(const ValueKey('contingency-map-submit-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('contingency-map-sheet')),
          findsOneWidget,
        );

        // Online mapping succeeds cleanly.
        repo.simulateOffline = false;
        await tester.tap(
          find.byKey(const ValueKey('contingency-map-submit-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('contingency-map-sheet')),
          findsNothing,
        );
        expect(find.text('Sudah dipetakan ke operasi aktif'), findsOneWidget);
      },
    );

    testWidgets(
      'Role & drill isolation: Relawan sees no coordinator conflict buttons and Koordinator Operation tab exposes governance entry',
      (tester) async {
        _usePhoneViewport(tester);
        final repo = FakeJagaRepository();
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);

        expect(
          await controller.signIn(
            username: 'relawan',
            password: 'demo-password',
          ),
          isTrue,
        );
        await tester.pumpWidget(_wrapGovernance(controller: controller));
        await tester.pumpAndSettle();

        expect(find.text('Antrean Tinjauan Konflik'), findsNothing);
        expect(find.byIcon(Icons.link), findsNothing);

        // Switch to Koordinator in drill mode: operational reviews are isolated.
        expect(
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          ),
          isTrue,
        );
        controller.setDrillMode(true);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('reviews-empty-card')),
          findsOneWidget,
        );

        // Open from KoordinatorShell Operation tab cleanly.
        await tester.pumpWidget(
          MaterialApp(
            theme: JagaTheme.light(),
            home: KoordinatorShell(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Operasi').last);
        await tester.pumpAndSettle();
        final entryBtn = find.byKey(
          const ValueKey('coordinator-open-governance-button'),
        );
        await _tapScrollable(tester, entryBtn);
        expect(find.text('Tata Kelola & Darurat'), findsOneWidget);
      },
    );

    for (final dark in [false, true]) {
      testWidgets(
        'Responsive QA at 320dp 200% text scaling for GovernanceScreen (dark=$dark) has zero overflow',
        (tester) async {
          tester.view.physicalSize = const Size(320, 740);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final repo = FakeJagaRepository();
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          addTearDown(repo.dispose);

          expect(
            await controller.signIn(
              username: 'koor_desa',
              password: 'demo-password',
            ),
            isTrue,
          );
          await tester.pumpWidget(
            _wrapGovernance(
              controller: controller,
              theme: dark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(
            find.byKey(const ValueKey('governance-tab-followup')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(
            find.byKey(const ValueKey('governance-tab-contingency')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
