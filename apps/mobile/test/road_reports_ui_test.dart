import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/database/jaga_database.dart';
import 'package:jaga_mobile/core/errors/app_failure.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/network/api_client.dart';
import 'package:jaga_mobile/core/network/auth_api.dart';
import 'package:jaga_mobile/core/network/auth_session_client.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/core/repository/http_jaga_repository.dart';
import 'package:jaga_mobile/core/security/device_key_store.dart';
import 'package:jaga_mobile/core/security/session_store.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:jaga_mobile/features/roads/road_report_screen.dart';
import 'package:material_ui/material_ui.dart';

class _TrackingRoadRepository extends FakeJagaRepository {
  final List<CreateRoadReportCommand> capturedCreateCommands =
      <CreateRoadReportCommand>[];
  final List<VerifyRoadReportCommand> capturedVerifyCommands =
      <VerifyRoadReportCommand>[];

  @override
  Future<AppResult<RoadReportView>> submitRoadReport(
    CreateRoadReportCommand command,
  ) {
    capturedCreateCommands.add(command);
    return super.submitRoadReport(command);
  }

  @override
  Future<AppResult<VerifyRoadReportResult>> verifyRoadReport(
    VerifyRoadReportCommand command,
  ) {
    capturedVerifyCommands.add(command);
    return super.verifyRoadReport(command);
  }
}

Widget _wrap({
  required AppController controller,
  required WidgetBuilder builder,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? JagaTheme.light(),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: Builder(builder: builder),
  );
}

Future<void> _scrollToAndEnsure(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('WBS 3.19 / UI53–54: Road Report & Verification UI', () {
    testWidgets(
      'Guest views public corridor status read-only on VolcanoMapScreen and RoadConditionsScreen without mutating',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        controller.enterGuestMode();

        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) =>
                Scaffold(body: VolcanoMapScreen(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();

        final roadBtn = find.byKey(
          const ValueKey('map-open-road-reports-button'),
        );
        // Drag along the outer margin so FlutterMap's pan gesture doesn't capture it.
        for (var i = 0; i < 4 && roadBtn.evaluate().isEmpty; i++) {
          await tester.dragFrom(const Offset(10, 100), const Offset(0, -350));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(roadBtn);
        await tester.pumpAndSettle();
        expect(find.text('Kondisi Akses Jalan Koridor'), findsOneWidget);
        expect(
          find.text(
            'Rute berdasarkan koridor terdaftar, bukan jaminan keselamatan.',
          ),
          findsOneWidget,
        );
        await tester.tap(roadBtn);
        await tester.pumpAndSettle();

        expect(find.byType(RoadConditionsScreen), findsOneWidget);
        expect(find.text('Koridor Evakuasi Terdaftar'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('road-create-report-button')),
          findsNothing,
        );
        expect(
          find.textContaining('Masuk dengan akun warga atau petugas'),
          findsOneWidget,
        );

        final guestCreateRes = await repo.submitRoadReport(
          CreateRoadReportCommand(
            idempotencyKey: 'guest-key-1',
            mode: AppMode.operational,
            graphVersion: 1,
            segmentId: '10000000-0000-4000-8000-000000000701',
            category: RoadReportCategory.closed,
            observedAtUtc: DateTime.now().toUtc(),
          ),
        );
        expect(guestCreateRes, isA<AppError<RoadReportView>>());
      },
    );

    testWidgets(
      'UI53 offline draft preserves UUID idempotencyKey on retry, never restricts road before review',
      (tester) async {
        final repo = _TrackingRoadRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        await controller.signIn(username: 'warga', password: 'demo-password');

        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) => RoadConditionsScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        repo.simulateOffline = true;

        // Open report form while offline
        final createBtn = find.byKey(
          const ValueKey('road-create-report-button'),
        );
        await _scrollToAndEnsure(tester, createBtn);
        await tester.tap(createBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('road-form-note')),
          'Ada batu besar di dekat jembatan.',
        );
        final submitFormBtn = find.byKey(const ValueKey('road-form-submit'));
        await tester.ensureVisible(submitFormBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitFormBtn);
        await tester.pumpAndSettle();

        expect(repo.capturedCreateCommands.length, 1);
        final firstKey = repo.capturedCreateCommands.single.idempotencyKey;
        expect(controller.scopedRoadReportDrafts.length, 1);
        expect(
          controller.scopedRoadReportDrafts.single.pendingIdempotencyKey,
          firstKey,
        );
        await _scrollToAndEnsure(tester, find.text('Draf Belum Terkirim'));
        expect(find.text('Draf Belum Terkirim'), findsOneWidget);

        // Segment must remain unrestricted while only draft/pending exists
        final seg01 = controller.roadGraph!.segments.first;
        expect(seg01.status, isNull);

        // Go back online and retry draft -> must reuse exact same UUID key
        repo.simulateOffline = false;
        final retryBtn = find.byKey(ValueKey('road-draft-retry-$firstKey'));
        await _scrollToAndEnsure(tester, retryBtn);
        await tester.tap(retryBtn);
        await tester.pumpAndSettle();

        expect(repo.capturedCreateCommands.length, 2);
        expect(repo.capturedCreateCommands[1].idempotencyKey, firstKey);
        expect(controller.scopedRoadReportDrafts, isEmpty);
        expect(controller.roadReports.length, 1);
        expect(controller.roadReports.single.state, RoadReportState.pending);
        expect(controller.roadGraph!.segments.first.status, isNull);
        expect(controller.roadGraph!.routingRevision, 1);

        // Idempotency mismatch guard at repository boundary
        final mismatch = await repo.submitRoadReport(
          CreateRoadReportCommand(
            idempotencyKey: firstKey,
            mode: AppMode.operational,
            graphVersion: 1,
            segmentId: '10000000-0000-4000-8000-000000000701',
            category: RoadReportCategory.hazard,
            observedAtUtc: DateTime.now().toUtc(),
          ),
        );
        expect(
          (mismatch as AppError<RoadReportView>).failure.code,
          'IDEMPOTENCY_KEY_REUSE',
        );
      },
    );

    testWidgets(
      'UI54 blocks Koordinator RT & self-approval, supports CLOSED/REJECTED/OPEN_REVIEWED with review_due, and enforces CAS stale conflict',
      (tester) async {
        final repo = _TrackingRoadRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        // 1. Koordinator RT (area-scoped) must fail closed on verify
        await controller.signIn(username: 'koor_rt', password: 'demo-password');
        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) => RoadConditionsScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.canVerifyRoadReports, isFalse);
        await _scrollToAndEnsure(
          tester,
          find.byKey(const ValueKey('road-scope-readonly-banner')),
        );
        expect(
          find.byKey(const ValueKey('road-scope-readonly-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const ValueKey(
              'road-verify-open-10000000-0000-4000-8000-000000000801',
            ),
          ),
          findsNothing,
        );

        final rtAttempt = await repo.verifyRoadReport(
          const VerifyRoadReportCommand(
            reportId: '10000000-0000-4000-8000-000000000801',
            idempotencyKey: 'rt-attempt',
            mode: AppMode.operational,
            decision: RoadVerifyDecision.closed,
            expectedVersion: 1,
            expectedRoutingRevision: 1,
            reason: 'Uji lintas batas wilayah',
          ),
        );
        expect(
          (rtAttempt as AppError<VerifyRoadReportResult>).failure.code,
          'FORBIDDEN',
        );

        // 2. Koordinator Desa submits own report -> self-approval blocked in UI & repo
        await controller.signIn(
          username: 'koor_desa',
          password: 'demo-password',
        );
        await tester.pumpAndSettle();

        final ownReport = await controller.submitRoadReport(
          segment: controller.roadGraph!.segments.first,
          category: RoadReportCategory.hazard,
          observedAtUtc: DateTime.now().toUtc(),
          note: 'Abu vulkanik tebal di tanjakan.',
        );
        expect(ownReport, isNotNull);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('road-verify-open-${ownReport!.reportId}')),
          findsNothing,
        );
        final selfAttempt = await controller.verifyRoadReport(
          report: ownReport,
          decision: RoadVerifyDecision.closed,
          reason: 'Coba setujui laporan sendiri',
        );
        expect(selfAttempt, isNull);
        expect(controller.lastFailureCode, 'SELF_APPROVAL_FORBIDDEN');

        // 3. Relawan also submits a second PENDING report for later REJECT & CAS tests
        await controller.signIn(username: 'relawan', password: 'demo-password');
        final secondRelawanReport = await controller.submitRoadReport(
          segment: controller.roadGraph!.segments[2],
          category: RoadReportCategory.other,
          observedAtUtc: DateTime.now().toUtc(),
          note: 'Laporan jalur barat perlu dicek.',
        );
        expect(secondRelawanReport, isNotNull);

        // Switch back to Koordinator Desa for verification flow
        await controller.signIn(
          username: 'koor_desa',
          password: 'demo-password',
        );
        await tester.pumpAndSettle();

        // Scroll to seeded Relawan report (801) and open verify sheet
        final seededVerifyBtn = find.byKey(
          const ValueKey(
            'road-verify-open-10000000-0000-4000-8000-000000000801',
          ),
        );
        await _scrollToAndEnsure(tester, seededVerifyBtn);
        await tester.tap(seededVerifyBtn);
        await tester.pumpAndSettle();

        // Empty reason rejected inline
        final verifySubmitBtn = find.byKey(
          const ValueKey('road-verify-submit'),
        );
        await tester.ensureVisible(verifySubmitBtn);
        await tester.pumpAndSettle();
        await tester.tap(verifySubmitBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Alasan verifikasi wajib diisi'),
          findsOneWidget,
        );

        // Select CLOSED and submit valid reason
        final closedChip = find.byKey(const ValueKey('road-verify-dec-CLOSED'));
        await tester.ensureVisible(closedChip);
        await tester.pumpAndSettle();
        await tester.tap(closedChip);
        await tester.enterText(
          find.byKey(const ValueKey('road-verify-reason')),
          'Tim desa mengonfirmasi abu menutup jalur menuju posko.',
        );
        await tester.ensureVisible(verifySubmitBtn);
        await tester.pumpAndSettle();
        await tester.tap(verifySubmitBtn);
        await tester.pumpAndSettle();

        expect(controller.roadGraph!.routingRevision, 2);
        final segBD = controller.roadGraph!.segments.firstWhere(
          (s) => s.segmentId == '10000000-0000-4000-8000-000000000702',
        );
        expect(segBD.status, RoadRestrictionStatus.closed);
        expect(
          controller.inboxItems.any((i) => i.kind == 'road_restriction'),
          isTrue,
        );

        // 4. Stale CAS conflict: open sheet on secondRelawanReport while revision==2,
        // submit an OPEN_REVIEWED missing reviewDue first (rejected 422), then test CAS 409!
        final noDue = await repo.verifyRoadReport(
          VerifyRoadReportCommand(
            reportId: secondRelawanReport!.reportId,
            idempotencyKey: 'no-due-open',
            mode: AppMode.operational,
            decision: RoadVerifyDecision.openReviewed,
            expectedVersion: 1,
            expectedRoutingRevision: 2,
            reason: 'Tanpa review_due harus ditolak.',
          ),
        );
        expect(
          (noDue as AppError<VerifyRoadReportResult>).failure.kind,
          AppFailureKind.validation,
        );

        // Stale routing revision (expected 1 while server at 2)
        final staleRev = await controller.verifyRoadReport(
          report: secondRelawanReport,
          decision: RoadVerifyDecision.openReviewed,
          reason: 'Sudah dibersihkan setelah pemeriksaan lapangan.',
          reviewDueUtc: DateTime.now().toUtc().add(const Duration(hours: 6)),
          expectedRoutingRevision: 1,
        );
        expect(staleRev, isNull);
        expect(controller.lastFailureCode, 'ROUTING_REVISION_STALE');

        // Reject secondRelawanReport at current revision 2 -> does NOT bump revision
        final rejected = await controller.verifyRoadReport(
          report: secondRelawanReport,
          decision: RoadVerifyDecision.rejected,
          reason: 'Kondisi jalur barat tetap normal setelah dicek.',
        );
        expect(rejected, isNotNull);
        expect(rejected!.reportState, RoadReportState.rejected);
        expect(rejected.routingRevision, 2);
        expect(controller.roadGraph!.segments[2].status, isNull);

        // Relawan submits new report to reopen segBD -> OPEN_REVIEWED with reviewDueUtc
        await controller.signIn(username: 'relawan', password: 'demo-password');
        final reopenReq = await controller.submitRoadReport(
          segment: segBD,
          category: RoadReportCategory.other,
          observedAtUtc: DateTime.now().toUtc(),
          note: 'Jalur sudah dibersihkan tim kerja bakti.',
        );
        expect(reopenReq, isNotNull);

        await controller.signIn(
          username: 'koor_desa',
          password: 'demo-password',
        );
        final reopenRes = await controller.verifyRoadReport(
          report: reopenReq!,
          decision: RoadVerifyDecision.openReviewed,
          reason:
              'Diverifikasi bersih, buka kembali sampai tinjauan berikutnya.',
          reviewDueUtc: DateTime.now().toUtc().add(const Duration(hours: 6)),
        );
        expect(reopenRes, isNotNull);
        expect(
          reopenRes!.restrictionStatus,
          RoadRestrictionStatus.openReviewed,
        );
        expect(reopenRes.routingRevision, 3);
      },
    );

    testWidgets(
      'T42 drill mode road state stays isolated from operational and HttpJagaRepository disables road actions cleanly',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        await controller.signIn(
          username: 'koor_desa',
          password: 'demo-password',
        );
        await tester.pumpAndSettle();

        expect(controller.roadGraph!.routingRevision, 1);
        final opReportsBefore = controller.roadReports.length;

        controller.setDrillMode(true);
        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) => RoadConditionsScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('road-drill-banner')), findsOneWidget);

        // Report in drill mode must NOT appear in operational mode
        final drillReport = await controller.submitRoadReport(
          segment: controller.roadGraph!.segments.first,
          category: RoadReportCategory.closed,
          observedAtUtc: DateTime.now().toUtc(),
          note: 'Catatan latihan saja.',
        );
        expect(drillReport, isNotNull);
        expect(drillReport!.mode, AppMode.drill);

        controller.setDrillMode(false);
        await tester.pumpAndSettle();
        expect(controller.roadReports.length, opReportsBefore);
        expect(
          controller.roadReports.any((r) => r.note == 'Catatan latihan saja.'),
          isFalse,
        );

        // HttpJagaRepository fail-closed check
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final client = ApiClient(
          Dio(
            BaseOptions(
              baseUrl: 'https://jaga.test',
              responseType: ResponseType.json,
            ),
          ),
        );
        final store = SessionStore(InMemorySecretStore());
        final sessionClient = AuthSessionClient(
          api: AuthApi(client),
          store: store,
          deviceKeys: DeviceKeyManager(InMemorySecretStore()),
        );
        final httpRepo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
        );
        addTearDown(httpRepo.dispose);

        final httpCtrl = AppController(repository: httpRepo);
        addTearDown(httpCtrl.dispose);
        await tester.pumpWidget(
          _wrap(
            controller: httpCtrl,
            builder: (_) => RoadConditionsScreen(controller: httpCtrl),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('road-unsupported-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('road-create-report-button')),
          findsNothing,
        );
      },
    );

    for (final dark in [false, true]) {
      testWidgets(
        '320dp 200% text scaling responsive QA has zero overflow (dark=$dark)',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              theme: dark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
              builder: (_) => RoadConditionsScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Open UI53 form sheet at 320dp 200%
          final createBtn = find.byKey(
            const ValueKey('road-create-report-button'),
          );
          await _scrollToAndEnsure(tester, createBtn);
          await tester.tap(createBtn);
          await tester.pumpAndSettle();
          expect(find.text('Laporkan Akses Jalan'), findsOneWidget);
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.text('Laporkan Akses Jalan'))).pop();
          await tester.pumpAndSettle();

          // Open UI54 verify sheet at 320dp 200%
          final verifyBtn = find.byKey(
            const ValueKey(
              'road-verify-open-10000000-0000-4000-8000-000000000801',
            ),
          );
          await _scrollToAndEnsure(tester, verifyBtn);
          await tester.tap(verifyBtn);
          await tester.pumpAndSettle();
          final openReviewedChip = find.byKey(
            const ValueKey('road-verify-dec-OPEN_REVIEWED'),
          );
          await tester.ensureVisible(openReviewedChip);
          await tester.pumpAndSettle();
          await tester.tap(openReviewedChip);
          await tester.pumpAndSettle();
          expect(find.text('Verifikasi Akses Jalan'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
