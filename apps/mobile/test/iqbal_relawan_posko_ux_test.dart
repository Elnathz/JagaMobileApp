import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/governance/governance_screen.dart';
import 'package:jaga_mobile/features/qr/qr_relay_screen.dart';
import 'package:jaga_mobile/features/recovery/recovery_lifecycle_screen.dart';
import 'package:jaga_mobile/features/relawan/relawan_shell.dart';
import 'package:jaga_mobile/features/roads/road_report_screen.dart';
import 'package:jaga_mobile/features/shared_screens/shift_handover_screen.dart';
import 'package:jaga_mobile/shared/widgets/jaga_widgets.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapScreen(Widget child) {
  return MaterialApp(theme: JagaTheme.light(), home: child);
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  final verticalScroll = find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .first;
  await tester.scrollUntilVisible(finder, 200, scrollable: verticalScroll);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final center = tester.getCenter(finder);
  if (center.dy > 460) {
    await tester.drag(verticalScroll, const Offset(0, -180));
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('Iqbal Relawan & Posko UX improvements', () {
    testWidgets(
      'Road reports show unverified badge, optional photo, and auto-verify on 2 endorsements',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        await controller.signIn(username: 'warga', password: 'demo-password');
        final seg = controller.roadGraph!.segments.first;
        final tinyPng = base64Encode(const <int>[
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00,
          0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00,
          0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
          0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
          0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
          0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
          0x82,
        ]);

        final created = await controller.submitRoadReport(
          segment: seg,
          category: RoadReportCategory.closed,
          observedAtUtc: DateTime.now().toUtc(),
          note: 'Batu besar menutup jalan evakuasi',
          photoDataUrl: 'data:image/png;base64,$tinyPng',
        );
        expect(created, isNotNull);
        expect(created!.endorsementCount, 0);
        expect(created.state, RoadReportState.pending);

        // Self-endorse blocked
        final selfRes = await controller.endorseRoadReport(created);
        expect(selfRes, isNull);
        expect(controller.lastFailureCode, 'SELF_APPROVAL_FORBIDDEN');

        // 1st endorsement by relawan -> still PENDING (1/2)
        await controller.signIn(username: 'relawan', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(RoadConditionsScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        final endorseBtn = find.byKey(
          ValueKey('road-endorse-${created.reportId}'),
        );
        await tester.scrollUntilVisible(
          endorseBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(endorseBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Belum Terverifikasi'), findsWidgets);
        expect(
          find.byKey(ValueKey('road-report-photo-${created.reportId}')),
          findsOneWidget,
        );
        await _scrollAndTap(tester, endorseBtn);

        final afterFirst = controller.communityRoadReports.firstWhere(
          (r) => r.reportId == created.reportId,
        );
        expect(afterFirst.endorsementCount, 1);
        expect(afterFirst.state, RoadReportState.pending);

        // 2nd endorsement by posko -> auto-VERIFIED (2/2) + closes segment
        await controller.signIn(username: 'posko', password: 'demo-password');
        await tester.pumpAndSettle();

        final endorseBtn2 = find.byKey(
          ValueKey('road-endorse-${created.reportId}'),
        );
        await _scrollAndTap(tester, endorseBtn2);

        final afterSecond = controller.communityRoadReports.firstWhere(
          (r) => r.reportId == created.reportId,
        );
        expect(afterSecond.endorsementCount, 2);
        expect(afterSecond.state, RoadReportState.verified);
        final updatedSeg = controller.roadGraph!.segments.firstWhere(
          (s) => s.segmentId == seg.segmentId,
        );
        expect(updatedSeg.status, RoadRestrictionStatus.closed);
      },
    );

    testWidgets(
      'QR panel displays distinct item summary, copy/PNG export controls, and Relawan helper',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        await controller.signIn(username: 'relawan', password: 'demo-password');
        final r1 = controller.scopedResidents.first;
        final shelter = controller.publicSites.firstWhere(
          (s) => s.kind == SiteKind.shelter,
        );
        final saved = await controller.reportPoskoArrival(
          siteId: shelter.id,
          residentIds: [r1.id],
        );
        expect(saved, 1);

        await tester.pumpWidget(
          _wrapScreen(Scaffold(body: QrRelayPanel(controller: controller))),
        );
        await tester.pumpAndSettle();

        // Item card displays human summary distinguishing the report
        expect(
          find.textContaining('Lapor kehadiran awal · ${r1.displayName}'),
          findsOneWidget,
        );

        final exportBtn = find.byKey(
          ValueKey(
            'qr-export-button-${controller.recentReceipts.first.eventId}',
          ),
        );
        await tester.scrollUntilVisible(
          exportBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(exportBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('qr-export-png-button')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('qr-export-copy-button')),
          findsOneWidget,
        );

        // Scan tab for relawan keeps gate key + workflow helper button
        await tester.tap(find.byKey(const ValueKey('qr-tab-scan')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('qr-scan-forbidden-card')),
          findsOneWidget,
        );
        expect(find.text('Buka Tab Ekspor QR'), findsOneWidget);
      },
    );

    testWidgets(
      'Relawan & Posko shells include nearest volcano distance, Map tab, status filters, and anti-spam task confirmation',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        await controller.signIn(username: 'relawan', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(RelawanShell(controller: controller, initialTab: 0)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(JagaNearestVolcanoSection), findsWidgets);
        expect(find.text('Peta'), findsOneWidget);

        // Anti-spam assistance confirmation
        final openTask = controller.scopedTasks.firstWhere(
          (t) => t.kind == 'OUTREACH' && t.subjectKind == 'household',
        );
        final assistBtn = find.byKey(
          ValueKey('task-assisted-ack-${openTask.id}'),
        );
        await _scrollAndTap(tester, assistBtn);

        expect(
          find.byKey(ValueKey('task-assisted-done-${openTask.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey('task-assisted-ack-${openTask.id}')),
          findsNothing,
        );

        // Switch to Posko tab (index 1) -> status filters + Relawan arrival report available
        await tester.tap(
          find.descendant(
            of: find.byType(JagaFloatingNavBar),
            matching: find.text('Posko'),
          ),
        );
        await tester.pumpAndSettle();
        final poskoScroll = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first;
        final filterChip = find.byKey(
          const ValueKey('posko-filter-notAtShelter'),
        );
        await tester.scrollUntilVisible(filterChip, 180, scrollable: poskoScroll);
        expect(filterChip, findsOneWidget);
        await tester.drag(poskoScroll, const Offset(0, -180));
        await tester.pumpAndSettle();
        final checkboxFinder = find.byType(Checkbox).first;
        await tester.ensureVisible(checkboxFinder);
        await tester.pumpAndSettle();
        await tester.tap(checkboxFinder);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('posko-initial-report-submit')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Governance shows plain guidance, Recovery shows case stepper, and Handover enforces role hierarchy',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        // Relawan on Governance sees plain guidance and no raw capability string
        await controller.signIn(username: 'relawan', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(GovernanceScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('contingency_record'), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey('governance-tab-contingency')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('contingency-permission-info-card')),
          findsOneWidget,
        );

        // Posko on Recovery sees segmented tabs + running step indicator in case detail
        await controller.signIn(username: 'posko', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(RecoveryLifecycleScreen(controller: controller)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('recovery-tab-cases')));
        await tester.pumpAndSettle();
        final firstCase = controller.recoveryCases.first;
        final openDetail = find.byKey(
          ValueKey('recovery-case-card-${firstCase.caseId}'),
        );
        await tester.scrollUntilVisible(
          openDetail,
          200,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.tap(openDetail);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ui59-case-flow-stepper')),
          findsOneWidget,
        );
        expect(find.text('Sedang berjalan'), findsWidgets);

        // Handover: Petugas Posko cannot choose Koordinator Desa and displays clean names
        await tester.pumpWidget(
          _wrapScreen(ShiftHandoverScreen(controller: controller)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('_demo'), findsNothing);
        expect(
          find.byKey(const ValueKey('handover-role-KOORDINATOR_DESA')),
          findsNothing,
        );
        expect(displayHumanAccountName('posko_demo'), 'Raka · Petugas Posko');
      },
    );
  });
}
