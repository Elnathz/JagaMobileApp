import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/database/jaga_database.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/network/api_client.dart';
import 'package:jaga_mobile/core/network/auth_api.dart';
import 'package:jaga_mobile/core/network/auth_session_client.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/core/repository/http_jaga_repository.dart';
import 'package:jaga_mobile/core/security/device_key_store.dart';
import 'package:jaga_mobile/core/security/session_store.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:jaga_mobile/features/shared_screens/shift_handover_screen.dart';
import 'package:jaga_mobile/features/shared_screens/sync_and_profile_screens.dart';
import 'package:material_ui/material_ui.dart';

class _TrackingHandoverRepository extends FakeJagaRepository {
  bool allowHandovers = true;
  final List<CreateHandoverCommand> capturedCreateHandovers =
      <CreateHandoverCommand>[];
  final List<AckHandoverCommand> capturedAckHandovers = <AckHandoverCommand>[];

  @override
  bool get supportsHandovers => allowHandovers;

  @override
  Future<AppResult<HandoverRecordView>> createHandover(
    CreateHandoverCommand command,
  ) {
    capturedCreateHandovers.add(command);
    return super.createHandover(command);
  }

  @override
  Future<AppResult<HandoverRecordView>> acknowledgeHandover(
    AckHandoverCommand command,
  ) {
    capturedAckHandovers.add(command);
    return super.acknowledgeHandover(command);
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
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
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
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('WBS 3.15 / UI46, UI47, UI50: Drill, Shift Handover & Notifications', () {
    testWidgets(
      'UI46 enforces role scope, offline idempotent retry, self-ack rejection, lost-device flow, and HttpJagaRepository fail-closed',
      (tester) async {
        final repo = _TrackingHandoverRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        // 1. Warga cannot access handover controls in Profile or mutate handovers
        await controller.signIn(username: 'warga', password: 'demo-password');
        expect(controller.canManageHandover, isFalse);
        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) =>
                Scaffold(body: ProfileScreen(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('profile-open-handover-button')),
          findsNothing,
        );

        // 2. Relawan sees pending/unresolved summary, lost-device validation, and retry preserves same UUID key
        await controller.signIn(username: 'relawan', password: 'demo-password');
        expect(controller.canManageHandover, isTrue);
        expect(controller.canAcknowledgeHandover, isFalse);
        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) => ShiftHandoverScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Jangan pernah membagikan kata sandi akun'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('handover-pending-count')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('handover-unresolved-count')),
          findsOneWidget,
        );

        // Select lost device without note -> fails validation cleanly
        await tester.tap(
          find.byKey(const ValueKey('handover-kind-lostDevice')),
        );
        await tester.pumpAndSettle();
        final submitBtn = find.byKey(const ValueKey('handover-submit-button'));
        await _scrollToAndEnsure(tester, submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('handover-feedback-banner')),
          findsOneWidget,
        );

        // Fill note and test offline -> retry keeps identical UUID idempotencyKey
        repo.simulateOffline = true;
        final noteField = find.byKey(const ValueKey('handover-note-field'));
        await tester.ensureVisible(noteField);
        await tester.pumpAndSettle();
        await tester.enterText(
          noteField,
          'Ponsel shift siang tertinggal di posko barat, mohon cabut akses.',
        );
        await _scrollToAndEnsure(tester, submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(repo.capturedCreateHandovers.length, 2);
        final firstKey = repo.capturedCreateHandovers[1].idempotencyKey;

        repo.simulateOffline = false;
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(repo.capturedCreateHandovers.length, 3);
        expect(repo.capturedCreateHandovers[2].idempotencyKey, firstKey);

        // Verify relawan cannot ack own outgoing handover at repository boundary
        final createdId = controller.scopedHandovers.first.id;
        final selfAck = await repo.acknowledgeHandover(
          AckHandoverCommand(
            idempotencyKey: 'ack-self-attempt',
            mode: AppMode.operational,
            handoverId: createdId,
          ),
        );
        // Relawan lacks ack role -> ROLE_FORBIDDEN
        expect(selfAck, isA<AppError<HandoverRecordView>>());

        // 3. Koordinator Desa acknowledges relawan's handover
        await controller.signIn(
          username: 'koor_desa',
          password: 'demo-password',
        );
        expect(controller.canAcknowledgeHandover, isTrue);
        await tester.pumpAndSettle();
        final ackBtn = find.byKey(ValueKey('handover-ack-$createdId'));
        await _scrollToAndEnsure(tester, ackBtn);
        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
        expect(
          controller.scopedHandovers
              .firstWhere((h) => h.id == createdId)
              .status,
          HandoverStatus.acknowledged,
        );

        // Lease lock hides scoped handovers cleanly
        repo.setLeaseStatusForTesting(LeaseStatus.expired);
        await tester.pumpAndSettle();
        expect(controller.scopedHandovers, isEmpty);

        // 4. HttpJagaRepository wires handovers and fails closed when guest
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
        final httpRepo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: AuthSessionClient(
            api: AuthApi(client),
            store: SessionStore(InMemorySecretStore()),
            deviceKeys: DeviceKeyManager(InMemorySecretStore()),
          ),
        );
        addTearDown(httpRepo.dispose);
        final httpCtrl = AppController(repository: httpRepo);
        addTearDown(httpCtrl.dispose);
        expect(httpCtrl.supportsHandovers, isTrue);
        expect(httpCtrl.scopedHandovers, isEmpty);

        // Verify unsupported-handover repository disables creation cleanly
        final unsupportedRepo = _TrackingHandoverRepository()
          ..allowHandovers = false;
        addTearDown(unsupportedRepo.dispose);
        final unsupportedCtrl = AppController(repository: unsupportedRepo);
        addTearDown(unsupportedCtrl.dispose);

        await tester.pumpWidget(
          _wrap(
            controller: unsupportedCtrl,
            builder: (_) => ShiftHandoverScreen(controller: unsupportedCtrl),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('handover-unsupported-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('handover-submit-button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'UI47 gates drill switch by authority, shows permanent SIMULASI LATIHAN banner & evaluation card, and isolates handovers across modes',
      (tester) async {
        final repo = _TrackingHandoverRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        // Non-coordinator cannot activate drill mode
        await controller.signIn(username: 'relawan', password: 'demo-password');
        controller.setDrillMode(true);
        expect(controller.isDrillMode, isFalse);

        // Coordinator activates drill mode
        await controller.signIn(
          username: 'koor_desa',
          password: 'demo-password',
        );
        final operationalHandoverCount = controller.scopedHandovers.length;
        expect(operationalHandoverCount, greaterThan(0));

        controller.setDrillMode(true);
        await tester.pump();
        expect(controller.isDrillMode, isTrue);
        expect(controller.activeAppMode, AppMode.drill);
        // Operational handovers must NOT leak into drill mode
        expect(controller.scopedHandovers, isEmpty);

        // Create handover inside drill mode -> stays strictly isolated from operational
        final drillHandover = await controller.createHandover(
          kind: HandoverKind.shiftChange,
          incomingRoleLabel: 'Koordinator RT',
          siteOrAreaLabel: 'Posko Latihan',
          note: 'Catatan latihan evakuasi meja.',
        );
        expect(drillHandover, isNotNull);
        expect(drillHandover!.mode, AppMode.drill);
        expect(controller.scopedHandovers.length, 1);

        // Verify UI47 banners & drill evaluation card on KoordinatorShell Operasi tab
        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) => KoordinatorShell(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Mode latihan'), findsWidgets);

        await tester.tap(find.text('Operasi'));
        await tester.pumpAndSettle();
        final evalCard = find.byKey(
          const ValueKey('coordinator-drill-evaluation-card'),
        );
        await _scrollToAndEnsure(tester, evalCard);
        expect(evalCard, findsOneWidget);
        expect(find.textContaining('1 serah terima latihan'), findsOneWidget);
        expect(
          find.textContaining('Siaran ke operasi nyata: 0'),
          findsOneWidget,
        );

        // Switching back to operational restores operational handovers without drill record
        controller.setDrillMode(false);
        await tester.pumpAndSettle();
        expect(controller.scopedHandovers.length, operationalHandoverCount);
        expect(
          controller.scopedHandovers.any((h) => h.mode == AppMode.drill),
          isFalse,
        );
      },
    );

    for (final dark in [false, true]) {
      testWidgets(
        'UI50 notification preferences support non-blocking denial, lockscreen privacy, and 320dp 200% QA (dark=$dark)',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final repo = _TrackingHandoverRepository();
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
              builder: (_) =>
                  Scaffold(body: ProfileScreen(controller: controller)),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Lockscreen privacy notice visible after scrolling into view at 320dp 200%
          final lockscreenNote = find.textContaining(
            'Layar kunci tidak pernah menampilkan kondisi medis atau data pribadi warga.',
          );
          await _scrollToAndEnsure(tester, lockscreenNote);
          expect(lockscreenNote, findsOneWidget);

          // Test denied notification permission without blocking app controls
          controller.setNotificationPermission(
            LocalNotificationPermission.denied,
          );
          await tester.pumpAndSettle();
          final deniedBanner = find.byKey(
            const ValueKey('notification-denied-banner'),
          );
          await _scrollToAndEnsure(tester, deniedBanner);
          expect(deniedBanner, findsOneWidget);

          final feedbackBtn = find.byKey(
            const ValueKey('notification-test-feedback-button'),
          );
          await _scrollToAndEnsure(tester, feedbackBtn);
          await tester.tap(feedbackBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('notification-test-preview')),
            findsOneWidget,
          );
          expect(find.textContaining('ditolak'), findsWidgets);
          expect(tester.takeException(), isNull);

          // Switch to ShiftHandoverScreen at 320dp 200% text scaling -> zero overflow
          final handoverBtn = find.byKey(
            const ValueKey('profile-open-handover-button'),
          );
          await tester.scrollUntilVisible(
            handoverBtn,
            -180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(handoverBtn);
          await tester.pumpAndSettle();
          await tester.tap(handoverBtn);
          await tester.pumpAndSettle();
          expect(find.text('Serah Terima Jaga & Perangkat'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'Koordinator RT handover recipients exclude Koordinator Desa and repository rejects RT->Desa handover',
      (tester) async {
        final repo = _TrackingHandoverRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        await controller.signIn(username: 'koor_rt', password: 'demo-password');
        expect(
          controller.allowedHandoverRecipients.any(
            (a) => a.role == UserRole.koordinatorDesa,
          ),
          isFalse,
        );
        expect(
          controller.revocableAccessTargets.any(
            (a) => a.role == UserRole.koordinatorDesa,
          ),
          isFalse,
        );

        final forbidden = await repo.createHandover(
          const CreateHandoverCommand(
            idempotencyKey: 'rt-to-desa-blocked',
            mode: AppMode.operational,
            kind: HandoverKind.shiftChange,
            incomingRoleLabel: 'Koordinator Desa',
            incomingActorId: '10000000-0000-4000-8000-000000000011',
            siteOrAreaLabel: 'RT 01',
            outgoingPendingCount: 0,
            unresolvedCaseCount: 0,
            requiresDeviceRevoke: false,
          ),
        );
        expect(forbidden, isA<AppError<HandoverRecordView>>());

        await tester.pumpWidget(
          _wrap(
            controller: controller,
            builder: (_) => ShiftHandoverScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('handover-outgoing-actor')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('handover-role-ceiling-hint')),
          findsOneWidget,
        );
      },
    );
  });
}
