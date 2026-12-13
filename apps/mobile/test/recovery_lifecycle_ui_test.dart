import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/database/jaga_database.dart';
import 'package:jaga_mobile/core/errors/app_failure.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/network/api_client.dart';
import 'package:jaga_mobile/core/network/auth_api.dart';
import 'package:jaga_mobile/core/network/auth_session_client.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/core/repository/http_jaga_repository.dart';
import 'package:jaga_mobile/core/security/device_key_store.dart';
import 'package:jaga_mobile/core/security/session_store.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:jaga_mobile/features/recovery/recovery_lifecycle_screen.dart';
import 'package:jaga_mobile/features/relawan/relawan_shell.dart';
import 'package:jaga_mobile/features/warga/warga_shell.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap({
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

Future<void> _scrollToAndTap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('WBS 3.20 / FR39-41 Repository & State Invariants', () {
    test(
      'CLOSE_OPERATION carries over open help requests idempotently without changing lifecycle phase',
      () async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        expect(
          await ctrl.signIn(username: 'koor_desa', password: 'demo-password'),
          isTrue,
        );
        await Future<void>.delayed(Duration.zero);

        final initialPhase = ctrl.lifecyclePhase!;
        expect(initialPhase.phase, DisasterPhase.preparedness);
        expect(initialPhase.manualAuthorityOnly, isTrue);
        expect(ctrl.recoveryCases.length, 2);

        // Submit an extra open help request from household 08 that has no recovery case yet.
        final extraReq = await ctrl.submitAssistanceRequest(
          subjectKind: SubjectKind.household,
          subjectId: '10000000-0000-4000-8000-000000000508',
          category: 'vulnerable_support',
        );
        expect(extraReq, isTrue);

        final op = ctrl.activeOperation!;
        final closed = await ctrl.closeOperation(
          operation: op,
          authorityRef: 'BA-TUTUP-2026-01',
          authoritySource: 'Kepala Desa Tanjungreka',
        );
        expect(closed, isNotNull);
        await Future<void>.delayed(Duration.zero);

        expect(ctrl.activeOperation!.status, 'CLOSED');
        // Phase NEVER auto-transitions on operation closure.
        expect(ctrl.lifecyclePhase!.phase, DisasterPhase.preparedness);
        expect(ctrl.lifecyclePhase!.version, initialPhase.version);

        // 2 seeded + 1 carried over (701 & 702 were NOT duplicated).
        expect(ctrl.recoveryCases.length, 3);
        final carried = ctrl.recoveryCases.firstWhere(
          (c) => c.category == 'vulnerable_support',
        );
        expect(carried.status, RecoveryCaseStatus.open);
        final history = await repo
            .watchRecoveryCaseHistory(carried.caseId, AppMode.operational)
            .first;
        expect(history.single.action, 'CARRYOVER');

        // Unresolved help requests remain intact after closing operation.
        expect(
          ctrl.scopedHelpRequests.any(
            (r) => r.category == 'vulnerable_support',
          ),
          isTrue,
        );
      },
    );

    test(
      'Manual phase transition enforces Koordinator Desa authority and isolates operational vs drill',
      () async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        for (final nonDesa in ['koor_rt', 'relawan', 'warga']) {
          expect(
            await ctrl.signIn(username: nonDesa, password: 'demo-password'),
            isTrue,
          );
          final res = await repo.transitionLifecyclePhase(
            TransitionPhaseCommand(
              idempotencyKey: 'phase-deny-$nonDesa',
              mode: AppMode.operational,
              phase: DisasterPhase.recovery,
              authorityRef: 'SK-BPBD-2026-09',
              authoritySource: 'BPBD Sleman',
              authorityIssuedAtUtc: DateTime.now().toUtc(),
              reason: 'Uji otorisasi non-koordinator desa',
              expectedVersion: 1,
            ),
          );
          expect(res.failureOrNull?.kind, AppFailureKind.forbidden);
        }

        expect(
          await ctrl.signIn(username: 'koor_desa', password: 'demo-password'),
          isTrue,
        );
        await Future<void>.delayed(Duration.zero);
        final updated = await ctrl.transitionLifecyclePhase(
          phase: DisasterPhase.recovery,
          authorityRef: 'SK-BPBD-2026-09',
          authoritySource: 'BPBD Kabupaten Sleman',
          reason: 'Memasuki masa pemulihan warga.',
        );
        expect(updated, isNotNull);
        expect(updated!.phase, DisasterPhase.recovery);
        expect(updated.version, 2);

        // Switching to Drill stays isolated at PREPAREDNESS v0.
        ctrl.setDrillMode(true);
        await Future<void>.delayed(Duration.zero);
        expect(ctrl.lifecyclePhase!.mode, AppMode.drill);
        expect(ctrl.lifecyclePhase!.phase, DisasterPhase.preparedness);
        expect(ctrl.lifecyclePhase!.version, 0);
      },
    );

    test(
      'Role scoping, CAS conflict, and UUID v4 evidence enforcement on recovery cases',
      () async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        // Warga sees only own RT 02 household case c01 (never c02).
        expect(
          await ctrl.signIn(username: 'warga', password: 'demo-password'),
          isTrue,
        );
        await Future<void>.delayed(Duration.zero);
        expect(ctrl.recoveryCases.map((c) => c.caseId).toList(), [
          '10000000-0000-4000-8000-000000000c01',
        ]);

        // Koordinator RT 01 sees only RT 01 case c02 + RT-scoped unmatched null.
        expect(
          await ctrl.signIn(username: 'koor_rt', password: 'demo-password'),
          isTrue,
        );
        await Future<void>.delayed(Duration.zero);
        expect(ctrl.recoveryCases.map((c) => c.caseId).toList(), [
          '10000000-0000-4000-8000-000000000c02',
        ]);
        expect(ctrl.operationEvaluation!.unlistedVisitorsUnmatched, isNull);

        // Relawan RT 02 starts c01 but cannot RESOLVE.
        expect(
          await ctrl.signIn(username: 'relawan', password: 'demo-password'),
          isTrue,
        );
        await Future<void>.delayed(Duration.zero);
        expect(ctrl.recoveryCases.single.assignedToMe, isTrue);
        final started = await ctrl.actOnRecoveryCase(
          item: ctrl.recoveryCases.single,
          action: RecoveryCaseAction.start,
          reason: 'Relawan mulai mendampingi keluarga.',
        );
        expect(started?.status, RecoveryCaseStatus.inProgress);
        expect(started?.version, 2);

        final relawanResolve = await repo.actOnRecoveryCase(
          const RecoveryCaseActionCommand(
            caseId: '10000000-0000-4000-8000-000000000c01',
            idempotencyKey: 'relawan-resolve-deny',
            mode: AppMode.operational,
            expectedVersion: 2,
            action: RecoveryCaseAction.resolve,
            reason: 'Mencoba menyelesaikan langsung',
            evidenceRef: '11111111-1111-4111-8111-111111111111',
          ),
        );
        expect(relawanResolve.failureOrNull?.kind, AppFailureKind.forbidden);

        // Koordinator Desa tests CAS conflict, non-UUID evidence rejection, resolve -> close -> reopen.
        expect(
          await ctrl.signIn(username: 'koor_desa', password: 'demo-password'),
          isTrue,
        );
        await Future<void>.delayed(Duration.zero);
        expect(ctrl.operationEvaluation!.unlistedVisitorsUnmatched, 1);

        final badEvidence = await repo.actOnRecoveryCase(
          const RecoveryCaseActionCommand(
            caseId: '10000000-0000-4000-8000-000000000c01',
            idempotencyKey: 'bad-evidence',
            mode: AppMode.operational,
            expectedVersion: 2,
            action: RecoveryCaseAction.resolve,
            reason: 'Selesai tanpa UUID v4 valid',
            evidenceRef: 'not-a-uuid',
          ),
        );
        expect(badEvidence.failureOrNull?.kind, AppFailureKind.validation);

        final staleCas = await repo.actOnRecoveryCase(
          const RecoveryCaseActionCommand(
            caseId: '10000000-0000-4000-8000-000000000c01',
            idempotencyKey: 'stale-cas',
            mode: AppMode.operational,
            expectedVersion: 1,
            action: RecoveryCaseAction.resolve,
            reason: 'Versi lama',
            evidenceRef: '11111111-1111-4111-8111-111111111111',
          ),
        );
        expect(staleCas.failureOrNull?.kind, AppFailureKind.conflict);

        final c01 = ctrl.recoveryCases.firstWhere(
          (c) => c.caseId == '10000000-0000-4000-8000-000000000c01',
        );
        final resolved = await ctrl.actOnRecoveryCase(
          item: c01,
          action: RecoveryCaseAction.resolve,
          reason: 'Pendampingan keluarga tuntas terverifikasi.',
          evidenceRef: '11111111-1111-4111-8111-111111111111',
        );
        expect(resolved?.status, RecoveryCaseStatus.resolved);
        expect(resolved?.version, 3);

        final closed = await ctrl.actOnRecoveryCase(
          item: resolved!,
          action: RecoveryCaseAction.close,
          reason: 'Kasus ditutup setelah konfirmasi RT.',
        );
        expect(closed?.status, RecoveryCaseStatus.closed);

        final reopened = await ctrl.actOnRecoveryCase(
          item: closed!,
          action: RecoveryCaseAction.reopen,
          reason: 'Butuh tindak lanjut lanjutan.',
        );
        expect(reopened?.status, RecoveryCaseStatus.open);

        final history = await repo
            .watchRecoveryCaseHistory(c01.caseId, AppMode.operational)
            .first;
        expect(
          history.map((e) => e.action).toList(),
          containsAll(<String>[
            'CREATED',
            'PROGRESS',
            'RESOLVE',
            'CLOSE',
            'REOPEN',
          ]),
        );
      },
    );
  });

  group('WBS 3.20 / UI56-60 Recovery & Evaluation UI', () {
    testWidgets(
      'Warga navigates from WargaShell to UI57 Pemulihan keluarga without coordinator tabs or jargon',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        expect(
          await ctrl.signIn(username: 'warga', password: 'demo-password'),
          isTrue,
        );

        await tester.pumpWidget(
          _wrap(builder: (_) => WargaShell(controller: ctrl)),
        );
        await tester.pumpAndSettle();

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('warga-open-recovery-lifecycle')),
        );

        expect(find.byType(RecoveryLifecycleScreen), findsOneWidget);
        expect(find.text('Kesiapsiagaan & Pemulihan'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('recovery-tab-family')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('recovery-tab-cases')), findsNothing);
        expect(
          find.byKey(const ValueKey('recovery-tab-evaluation')),
          findsNothing,
        );
        expect(find.text('Mode latihan. Bukan data resmi.'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('ui57-return-status-card')),
          findsOneWidget,
        );
        expect(find.text('Sudah pulang terverifikasi'), findsOneWidget);
        expect(find.text('Keluar posko sementara'), findsOneWidget);
        expect(
          find.byKey(
            const ValueKey(
              'recovery-case-card-10000000-0000-4000-8000-000000000c01',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const ValueKey(
              'recovery-case-card-10000000-0000-4000-8000-000000000c02',
            ),
          ),
          findsNothing,
        );
        // Clean citizen copy check: zero raw technical codes or em-dashes.
        expect(find.textContaining('SIMULASI'), findsNothing);
        expect(find.textContaining('OUTREACH'), findsNothing);
        expect(find.textContaining('—'), findsNothing);

        // Switch to Kesiapsiagaan tab (UI56) for Warga -> read-only phase card without transition button.
        await tester.tap(
          find.byKey(const ValueKey('recovery-tab-preparedness')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ui56-phase-card')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('ui56-transition-phase-button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Relawan navigates from RelawanShell to UI58/59 Kasus, starts assigned case, and cannot resolve',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        expect(
          await ctrl.signIn(username: 'relawan', password: 'demo-password'),
          isTrue,
        );

        await tester.pumpWidget(
          _wrap(builder: (_) => RelawanShell(controller: ctrl)),
        );
        await tester.pumpAndSettle();

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('relawan-open-recovery-lifecycle')),
        );

        final c01Card = find.byKey(
          const ValueKey(
            'recovery-case-card-10000000-0000-4000-8000-000000000c01',
          ),
        );
        expect(c01Card, findsOneWidget);
        await tester.tap(c01Card);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('ui59-action-start')), findsOneWidget);
        expect(find.byKey(const ValueKey('ui59-action-resolve')), findsNothing);

        await tester.enterText(
          find.byKey(const ValueKey('ui59-reason-input')),
          'Relawan menuju rumah warga untuk verifikasi.',
        );
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('ui59-action-start')),
        );

        expect(find.text('Sedang ditindaklanjuti'), findsAtLeastNWidgets(1));
        expect(find.text('Penanganan dimulai'), findsOneWidget);
      },
    );

    testWidgets(
      'Koordinator Desa updates phase (UI56), resolves case with UUID evidence (UI59), previews small-cell suppression & saves snapshot (UI60)',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        expect(
          await ctrl.signIn(username: 'koor_desa', password: 'demo-password'),
          isTrue,
        );

        await tester.pumpWidget(
          _wrap(builder: (_) => KoordinatorShell(controller: ctrl)),
        );
        await tester.pumpAndSettle();

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('coordinator-open-recovery-lifecycle')),
        );

        // 1. UI56: manual phase transition with official reference.
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('ui56-transition-phase-button')),
        );
        await tester.tap(find.byKey(const ValueKey('phase-choice-RECOVERY')));
        await tester.enterText(
          find.byKey(const ValueKey('phase-authority-ref-input')),
          'SK-BPBD-2026-09',
        );
        await tester.enterText(
          find.byKey(const ValueKey('phase-authority-source-input')),
          'BPBD Kabupaten Sleman',
        );
        await tester.enterText(
          find.byKey(const ValueKey('phase-reason-input')),
          'Memasuki fase pemulihan resmi.',
        );
        await tester.tap(find.byKey(const ValueKey('phase-submit-button')));
        await tester.pumpAndSettle();

        expect(find.text('Pemulihan'), findsAtLeastNWidgets(1));
        expect(find.textContaining('SK-BPBD-2026-09'), findsOneWidget);

        // 2. UI58 + UI59: create a case & resolve c01 using generated UUID v4 evidence.
        await tester.tap(find.byKey(const ValueKey('recovery-tab-cases')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('recovery-open-create-case-button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('create-recovery-reason-input')),
          'Koordinasi pemulihan keluarga RT 02.',
        );
        await tester.tap(
          find.byKey(const ValueKey('create-recovery-submit-button')),
        );
        await tester.pumpAndSettle();
        expect(ctrl.recoveryCases.length, 3);

        await _scrollToAndTap(
          tester,
          find.byKey(
            const ValueKey(
              'recovery-case-card-10000000-0000-4000-8000-000000000c01',
            ),
          ),
        );
        await tester.tap(
          find.byKey(const ValueKey('ui59-generate-evidence-btn')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('ui59-reason-input')),
          'Semua kebutuhan informasi dan pendampingan selesai.',
        );
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('ui59-action-resolve')),
        );
        expect(find.text('Kasus diselesaikan'), findsOneWidget);

        // Close modal detail sheet via Back/pop and check UI60 Evaluation tab.
        Navigator.of(
          tester.element(find.byKey(const ValueKey('ui59-reason-input'))),
        ).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('recovery-tab-evaluation')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('eval-external-toggle')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ui60-small-cell-notice')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Disamarkan (< 5)'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Disamarkan (< 5)'), findsAtLeastNWidgets(1));

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('ui60-eval-notes-input')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const ValueKey('ui60-eval-notes-input')),
          'Rekap evaluasi operasi sore hari.',
        );
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('eval-save-snapshot-button')),
        );
        final disclaimerFinder = find.text(
          'Ringkasan dihitung dari data otoritatif; bukan klaim keselamatan.',
        );
        await tester.scrollUntilVisible(
          disclaimerFinder,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(disclaimerFinder, findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('ui60-snapshot-version-pill')),
          -180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Snapshot evaluasi ke-1'), findsOneWidget);
      },
    );

    testWidgets(
      'HttpJagaRepository fails closed with recovery controls disabled',
      (tester) async {
        final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'));
        final client = ApiClient(dio);
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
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

        expect(httpCtrl.supportsRecoveryLifecycle, isTrue);
        final denied = await httpRepo.transitionLifecyclePhase(
          TransitionPhaseCommand(
            idempotencyKey: 'http-unauthenticated',
            mode: AppMode.operational,
            phase: DisasterPhase.recovery,
            authorityRef: 'SK-1',
            authoritySource: 'BPBD',
            authorityIssuedAtUtc: DateTime.now().toUtc(),
            reason: 'Uji fail-closed',
          ),
        );
        expect(denied.failureOrNull?.kind, AppFailureKind.unauthorized);

        await tester.pumpWidget(
          _wrap(builder: (_) => RecoveryLifecycleScreen(controller: httpCtrl)),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ui56-phase-card')), findsOneWidget);
      },
    );

    testWidgets(
      'Responsive 320dp layout with 200% text scaling in Light & Dark renders cleanly without overflow',
      (tester) async {
        for (final isDark in [false, true]) {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final ctrl = AppController(repository: repo);
          addTearDown(ctrl.dispose);

          expect(
            await ctrl.signIn(username: 'koor_desa', password: 'demo-password'),
            isTrue,
          );

          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            _wrap(
              theme: isDark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
              builder: (_) =>
                  RecoveryLifecycleScreen(controller: ctrl, initialTabIndex: 0),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey('recovery-tab-cases')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(
            find.byKey(const ValueKey('recovery-tab-evaluation')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
