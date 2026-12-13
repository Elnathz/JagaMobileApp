import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:jaga_mobile/features/koordinator/roster_accounts_screen.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap({
  required AppController controller,
  required Widget child,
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
    home: child,
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group(
    'WBS 3.03 / UI29, UI30, UI36: Roster CRUD, No-Account Inclusion, Duplicate Warning & Account/Grant Lifecycle',
    () {
      testWidgets(
        'UI29 & UI36: Koordinator Desa adds resident without account (stays unassessed), triggers duplicate warning, and enforces snapshot & active-target deactivation guards',
        (tester) async {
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
              child: KoordinatorShell(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          // Open Warga tab -> Kelola Roster & Akun
          await tester.tap(find.text('Warga'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('open-roster-accounts-button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('Roster & Akun'), findsOneWidget);

          // Open Tambah warga ke roster
          await tester.tap(
            find.byKey(const ValueKey('ra-add-resident-button')),
          );
          await tester.pumpAndSettle();

          // Duplicate warning appears when typing an existing resident name
          await tester.enterText(
            find.byKey(const ValueKey('ra-res-name-field')),
            'Budi',
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('ra-duplicate-warning')),
            findsOneWidget,
          );

          // Offline rejects roster creation cleanly
          repo.simulateOffline = true;
          await tester.enterText(
            find.byKey(const ValueKey('ra-res-name-field')),
            'Pak Slamet',
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('ra-duplicate-warning')),
            findsNothing,
          );
          final resSubmit = find.byKey(const ValueKey('ra-res-submit'));
          await tester.ensureVisible(resSubmit);
          await tester.pumpAndSettle();
          await tester.tap(resSubmit);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('ra-res-error')), findsOneWidget);

          // Recover online -> resident saved without account, stays UNASSESSED
          repo.simulateOffline = false;
          await tester.ensureVisible(resSubmit);
          await tester.pumpAndSettle();
          await tester.tap(resSubmit);
          await tester.pumpAndSettle();

          final created = controller.scopedResidents.firstWhere(
            (r) => r.displayName == 'Pak Slamet',
          );
          expect(created.hasLinkedAccount, isFalse);
          expect(created.priorityBand, PriorityBand.unassessed);

          // Active operation target ('Budi', ...0601) cannot be deactivated
          const budiId = '10000000-0000-4000-8000-000000000601';
          final deactivateBudi = find.byKey(
            const ValueKey('ra-deactivate-res-$budiId'),
          );
          await tester.scrollUntilVisible(
            deactivateBudi,
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(deactivateBudi);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-deactivate-reason-field')),
            'Uji coba nonaktif target operasi aktif',
          );
          await tester.tap(find.byKey(const ValueKey('ra-deactivate-submit')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('ra-deactivate-error')),
            findsOneWidget,
          );
          // Dismiss deactivate modal
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();

          // Non-operation-target Pak Slamet CAN be softly deactivated with reason
          final deactivateSlamet = find.byKey(
            ValueKey('ra-deactivate-res-${created.id}'),
          );
          await tester.scrollUntilVisible(
            deactivateSlamet,
            -250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(deactivateSlamet);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-deactivate-reason-field')),
            'Salah pendataan ganda saat pendaftaran awal.',
          );
          await tester.tap(find.byKey(const ValueKey('ra-deactivate-submit')));
          await tester.pumpAndSettle();
          expect(
            controller.scopedResidents
                .firstWhere((r) => r.id == created.id)
                .active,
            isFalse,
          );
        },
      );

      testWidgets(
        'UI29 & UI30: Household/Area creation, one-time temporary password provisioning, scoped staff grant issue/revoke, password reset, and account disable',
        (tester) async {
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
              child: CoordinatorRosterAndAccountsScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          // Switch to Wilayah RT -> add RT03
          final areasTab = find.byKey(const ValueKey('ra-tab-areas'));
          await tester.ensureVisible(areasTab);
          await tester.tap(areasTab);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('ra-add-area-button')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-area-name-field')),
            'RT 03, Desa Tanjungreka',
          );
          await tester.enterText(
            find.byKey(const ValueKey('ra-area-code-field')),
            'RT03',
          );
          final areaSubmit = find.byKey(const ValueKey('ra-area-submit'));
          await tester.ensureVisible(areaSubmit);
          await tester.tap(areaSubmit);
          await tester.pumpAndSettle();
          expect(controller.scopedAreas.any((a) => a.code == 'RT03'), isTrue);

          // Switch to Keluarga -> add RT02-HH13
          final householdsTab = find.byKey(const ValueKey('ra-tab-households'));
          await tester.ensureVisible(householdsTab);
          await tester.tap(householdsTab);
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('ra-add-household-button')),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-hh-code-field')),
            'RT02-HH13',
          );
          final hhSubmit = find.byKey(const ValueKey('ra-hh-submit'));
          await tester.ensureVisible(hhSubmit);
          await tester.tap(hhSubmit);
          await tester.pumpAndSettle();
          final hh13 = controller.households.firstWhere(
            (h) => h.localCode == 'RT02-HH13',
          );
          expect(hh13.active, isTrue);

          // Cycle snapshot household RT01-HH01 cannot be deactivated
          const hh1Id = '10000000-0000-4000-8000-000000000501';
          final deactivateHh1 = find.byKey(
            const ValueKey('ra-deactivate-hh-$hh1Id'),
          );
          await tester.ensureVisible(deactivateHh1);
          await tester.tap(deactivateHh1);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-deactivate-reason-field')),
            'Coba hapus snapshot aktif',
          );
          await tester.tap(find.byKey(const ValueKey('ra-deactivate-submit')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('ra-deactivate-error')),
            findsOneWidget,
          );
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();

          // Switch to Akun & Izin -> provision a volunteer account with one-time password
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, 600),
          );
          await tester.pumpAndSettle();
          final accountsTab = find.byKey(const ValueKey('ra-tab-accounts'));
          await tester.ensureVisible(accountsTab);
          await tester.tap(accountsTab);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('ra-add-account-button')));
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const ValueKey('ra-acc-role-volunteer')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-acc-username-field')),
            'relawan_baru_03',
          );
          await tester.enterText(
            find.byKey(const ValueKey('ra-acc-password-field')),
            'SandiSementara123!',
          );
          final accSubmit = find.byKey(const ValueKey('ra-acc-submit'));
          await tester.ensureVisible(accSubmit);
          await tester.tap(accSubmit);
          await tester.pumpAndSettle();

          // One-time temporary password notice is shown once, never stored
          expect(
            find.byKey(const ValueKey('ra-one-time-password-box')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('ra-acc-done-button')));
          await tester.pumpAndSettle();

          final relawanAcc = controller.managedAccounts.firstWhere(
            (a) => a.username == 'relawan_baru_03',
          );
          expect(relawanAcc.mustChangePassword, isTrue);
          expect(relawanAcc.scopeEpoch, 1);

          // Issue scoped staff grant -> bumps scopeEpoch & creates Chip
          final issueGrantBtn = find.byKey(
            ValueKey('ra-issue-grant-${relawanAcc.accountId}'),
          );
          await tester.ensureVisible(issueGrantBtn);
          await tester.tap(issueGrantBtn);
          await tester.pumpAndSettle();
          final grantSubmit = find.byKey(const ValueKey('ra-grant-submit'));
          await tester.ensureVisible(grantSubmit);
          await tester.tap(grantSubmit);
          await tester.pumpAndSettle();
          final grantedAcc = controller.managedAccounts.firstWhere(
            (a) => a.accountId == relawanAcc.accountId,
          );
          expect(grantedAcc.activeGrants.length, 1);
          expect(grantedAcc.scopeEpoch, 2);

          // Reset password -> bumps scopeEpoch, shows one-time box
          final resetBtn = find.byKey(
            ValueKey('ra-reset-pw-${relawanAcc.accountId}'),
          );
          await tester.ensureVisible(resetBtn);
          await tester.tap(resetBtn);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-reset-pw-field')),
            'ResetBaruSementara99!',
          );
          await tester.tap(find.byKey(const ValueKey('ra-reset-submit')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('ra-reset-one-time-box')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('ra-reset-done-button')));
          await tester.pumpAndSettle();
          expect(
            controller.managedAccounts
                .firstWhere((a) => a.accountId == relawanAcc.accountId)
                .scopeEpoch,
            3,
          );

          // Disable account -> requires reason, revokes grants & bumps scopeEpoch
          final disableBtn = find.byKey(
            ValueKey('ra-disable-${relawanAcc.accountId}'),
          );
          await tester.ensureVisible(disableBtn);
          await tester.tap(disableBtn);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-deactivate-reason-field')),
            'Tugas lapangan telah selesai.',
          );
          await tester.tap(find.byKey(const ValueKey('ra-deactivate-submit')));
          await tester.pumpAndSettle();
          final disabledAcc = controller.managedAccounts.firstWhere(
            (a) => a.accountId == relawanAcc.accountId,
          );
          expect(disabledAcc.disabled, isTrue);
          expect(disabledAcc.activeGrants, isEmpty);
          expect(disabledAcc.scopeEpoch, 4);
        },
      );

      test(
        'Scope & security guards: Koordinator RT cannot create area/coordinator/cross-RT account or issue_grants, and residents cannot receive staff grants',
        () async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          await repo.login(
            username: 'koor_rt',
            password: 'demo-password',
            deviceLabel: 'Test-Device',
          );

          // RT coordinator cannot create new area
          final createAreaRes = await repo.executeAdmin(
            const AdminCommand(
              action: 'CREATE_AREA',
              idempotencyKey: 'rt-area-test',
              payload: <String, dynamic>{'name': 'RT 99', 'code': 'RT99'},
            ),
          );
          expect(createAreaRes, isA<AppError<AdminResult>>());

          // RT coordinator cannot create coordinator account
          final createCoordRes = await repo.executeAdmin(
            const AdminCommand(
              action: 'CREATE_ACCOUNT',
              idempotencyKey: 'rt-coord-test',
              payload: <String, dynamic>{
                'username': 'koor_rt_illegal',
                'initial_password': 'PasswordPanjang12!',
                'role': 'coordinator',
                'area_id': '10000000-0000-4000-8000-0000000000a1',
              },
            ),
          );
          expect(createCoordRes, isA<AppError<AdminResult>>());

          // Desa coordinator cannot grant staff privilege to resident membership
          await repo.login(
            username: 'koor_desa',
            password: 'demo-password',
            deviceLabel: 'Test-Device',
          );
          final grantResidentRes = await repo.executeAdmin(
            const AdminCommand(
              action: 'ISSUE_GRANT',
              idempotencyKey: 'grant-resident-test',
              payload: <String, dynamic>{
                'membership_id': '10000000-0000-4000-8000-000000000015',
                'capability': 'verify_whereabouts',
                'mode': 'operational',
                'expiry_hours': 24,
              },
            ),
          );
          expect(grantResidentRes, isA<AppError<AdminResult>>());

          // Desa coordinator cannot grant self
          final grantSelfRes = await repo.executeAdmin(
            const AdminCommand(
              action: 'ISSUE_GRANT',
              idempotencyKey: 'grant-self-test',
              payload: <String, dynamic>{
                'membership_id': '10000000-0000-4000-8000-000000000011',
                'capability': 'verify_whereabouts',
                'mode': 'operational',
                'expiry_hours': 24,
              },
            ),
          );
          expect(grantSelfRes, isA<AppError<AdminResult>>());
        },
      );

      testWidgets(
        'UI30 regression: Resident account links to specific ResidentView, blocks duplicate resident link, and expired grants render separately from active grants',
        (tester) async {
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
              child: CoordinatorRosterAndAccountsScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          // Switch to Akun & Izin tab and create resident-scoped account linked to Budi (...0601)
          final accountsTab = find.byKey(const ValueKey('ra-tab-accounts'));
          await tester.ensureVisible(accountsTab);
          await tester.tap(accountsTab);
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const ValueKey('ra-add-account-button')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('ra-acc-username-field')),
            'warga_budi_01',
          );
          await tester.enterText(
            find.byKey(const ValueKey('ra-acc-password-field')),
            'SandiWargaAman123!',
          );
          await tester.tap(
            find.byKey(const ValueKey('ra-acc-resident-dropdown')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Budi').last);
          await tester.pumpAndSettle();
          final accSubmit = find.byKey(const ValueKey('ra-acc-submit'));
          await tester.ensureVisible(accSubmit);
          await tester.tap(accSubmit);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('ra-acc-done-button')));
          await tester.pumpAndSettle();

          const budiId = '10000000-0000-4000-8000-000000000601';
          const hh1Id = '10000000-0000-4000-8000-000000000501';
          final linkedAcc = controller.managedAccounts.firstWhere(
            (a) => a.username == 'warga_budi_01',
          );
          expect(linkedAcc.residentId, budiId);
          expect(linkedAcc.residentName, 'Budi');
          expect(
            controller.scopedResidents
                .firstWhere((r) => r.id == budiId)
                .hasLinkedAccount,
            isTrue,
          );

          // Same resident cannot be linked to a second active account
          final dupLink = await repo.executeAdmin(
            const AdminCommand(
              action: 'CREATE_ACCOUNT',
              idempotencyKey: 'dup-resident-link-test',
              payload: <String, dynamic>{
                'username': 'warga_budi_dup',
                'initial_password': 'SandiWargaAman123!',
                'role': 'resident',
                'household_id': hh1Id,
                'resident_id': budiId,
              },
            ),
          );
          expect(dupLink, isA<AppError<AdminResult>>());
          expect(
            (dupLink as AppError<AdminResult>).failure.code,
            'RESIDENT_ALREADY_LINKED',
          );

          // Issue grant to relawan (...0014), then expire it -> isActive == false & UI shows Kedaluwarsa
          final relawan = controller.managedAccounts.firstWhere(
            (a) => a.username == 'relawan',
          );
          final grantRes = await controller.issueStaffGrant(
            account: relawan,
            capability: 'verify_whereabouts',
            mode: AppMode.operational,
            areaId: relawan.areaId,
          );
          expect(grantRes, isNotNull);
          repo.expireGrantForTesting(grantRes!.resourceId);
          await tester.pumpAndSettle();

          final updatedRelawan = controller.managedAccounts.firstWhere(
            (a) => a.username == 'relawan',
          );
          expect(updatedRelawan.activeGrants.single.isActive, isFalse);
          expect(updatedRelawan.activeGrants.single.isExpired, isTrue);
          expect(
            find.byKey(ValueKey('ra-expired-grant-${grantRes.resourceId}')),
            findsOneWidget,
          );
          expect(
            find.byKey(ValueKey('ra-grant-${grantRes.resourceId}')),
            findsNothing,
          );
        },
      );

      for (final isDark in [false, true]) {
        testWidgets(
          'Responsive QA at 320dp with 200% text scaling (dark=$isDark) for Roster & Akun has zero overflow',
          (tester) async {
            tester.view.physicalSize = const Size(320, 640);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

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
                theme: isDark ? JagaTheme.dark() : JagaTheme.light(),
                textScale: 2.0,
                child: CoordinatorRosterAndAccountsScreen(
                  controller: controller,
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    },
  );
}
