import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/jaga_app.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp(
  FakeJagaRepository repo, {
  PasswordChangeHandler? passwordChangeHandler,
}) {
  return ProviderScope(
    child: JagaApp(
      repository: repo,
      passwordChangeHandler: passwordChangeHandler,
      skipSplash: true,
      enableOnlineMapTiles: false,
    ),
  );
}

void main() {
  group('JAGA v0.5 Core Flows, JagaRepository Wiring & Safety Rules', () {
    testWidgets(
      'Welcome shows real JAGA logo, SIMULASI banner, PVMBG disclaimer, and no real village/resident names',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        expect(find.text('JAGA'), findsOneWidget);
        expect(find.text('Siaga Bencana Geologi'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('simulasi-mode-banner')),
          findsOneWidget,
        );
        expect(
          find.text('JAGA bukan kanal peringatan resmi PVMBG.'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('jaga-logo-mark')), findsOneWidget);
        expect(find.textContaining('Umbulharjo'), findsNothing);
        expect(find.textContaining('Budi Santoso'), findsNothing);
        expect(find.textContaining('BPBD Sleman'), findsNothing);
      },
    );

    testWidgets(
      'Guest mode shows SIMULASI fixture attribution, 3 tabs, no private roster, and map list fallback',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('simulasi-mode-banner')),
          findsOneWidget,
        );
        expect(find.text('Gunung Simulasi Merapi'), findsOneWidget);
        expect(
          find.textContaining('SIMULASI – bukan data resmi PVMBG'),
          findsOneWidget,
        );
        expect(find.text('Beranda'), findsOneWidget);
        expect(find.text('Peta'), findsOneWidget);
        expect(find.text('Panduan'), findsOneWidget);
        expect(find.text('Keluarga'), findsNothing);
        expect(find.textContaining('Warga Simulasi'), findsNothing);

        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-view-toggle')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('Posko Balai Desa Simulasi'), findsOneWidget);
      },
    );

    testWidgets(
      'Warga login binds to JagaRepository, enqueues ack, and runs manual syncNow from SyncCenterScreen',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'warga',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        expect(find.text('Desa Simulasi Merapi'), findsOneWidget);
        expect(find.text('Beranda'), findsWidgets);
        expect(find.text('Peta'), findsOneWidget);
        expect(find.text('Keluarga'), findsOneWidget);
        expect(find.text('Profil'), findsOneWidget);

        // Open Report Detail and confirm information receipt
        await tester.ensureVisible(find.text('Lihat detail laporan'));
        await tester.tap(find.text('Lihat detail laporan'));
        await tester.pumpAndSettle();
        final ackBtn = find.byKey(const ValueKey('confirm-ack-button'));
        await tester.scrollUntilVisible(ackBtn, 200);
        await tester.ensureVisible(ackBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Penerimaan informasi bukan verifikasi keberadaan atau keselamatan',
          ),
          findsOneWidget,
        );

        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Tersimpan di perangkat'), findsOneWidget);

        // Return to home and open SyncCenterScreen to trigger manual syncNow()
        Navigator.of(tester.element(find.text('Detail Laporan'))).pop();
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).first, const Offset(0, 400));
        await tester.pumpAndSettle();
        final openSyncBtn = find.byKey(
          const ValueKey('open-sync-center-button'),
        );
        expect(openSyncBtn, findsOneWidget);
        await tester.tap(openSyncBtn);
        await tester.pumpAndSettle();

        expect(find.text('1 catatan tersimpan di perangkat'), findsOneWidget);
        final syncBtn = find.byKey(const ValueKey('sync-now-button'));
        expect(syncBtn, findsOneWidget);
        await tester.tap(syncBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('sync-now-feedback')), findsOneWidget);
        expect(find.textContaining('1 diterima'), findsOneWidget);
        expect(find.text('0 catatan tersimpan di perangkat'), findsOneWidget);
      },
    );

    testWidgets(
      'Rapid Check-In never shows false success on failure and preserves selection',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        // relawan does not hold verify_whereabouts capability in FakeJagaRepository
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'relawan',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Posko'));
        await tester.pumpAndSettle();

        final checkButton = find.byKey(const ValueKey('rapid-checkin-submit'));
        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNull);

        await tester.tap(find.text('Warga Simulasi 15'));
        await tester.pumpAndSettle();
        await tester.tap(checkButton);
        await tester.pumpAndSettle();

        // Must NOT show false success ("0 individu tercatat") and MUST keep selection
        expect(
          find.byKey(const ValueKey('rapid-checkin-receipt')),
          findsNothing,
        );
        expect(find.textContaining('0 individu tercatat'), findsNothing);
        expect(
          find.byKey(const ValueKey('rapid-checkin-error')),
          findsOneWidget,
        );
        expect(find.text('Verifikasi kedatangan 1 individu'), findsOneWidget);
      },
    );

    testWidgets(
      'Authorized posko Rapid Check-In starts unchecked and records per individual via JagaRepository',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'posko',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        // Petugas posko lands directly on Posko Rapid Check-In tab
        final checkButton = find.byKey(const ValueKey('rapid-checkin-submit'));
        expect(checkButton, findsOneWidget);
        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNull);

        await tester.tap(find.text('Warga Simulasi 01'));
        await tester.pumpAndSettle();

        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNotNull);
        await tester.tap(checkButton);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('rapid-checkin-error')), findsNothing);
        expect(
          find.byKey(const ValueKey('rapid-checkin-receipt')),
          findsOneWidget,
        );
        expect(
          find.textContaining('1 individu tercatat di perangkat'),
          findsOneWidget,
        );
        // Selection cleared only after confirmed local save
        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNull);
      },
    );

    testWidgets(
      'Koordinator Desa sees synthetic SIMULASI-OP-01 counts, separate buckets, and no Aman claim',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'koor_desa',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('simulasi-mode-banner')),
          findsOneWidget,
        );
        expect(find.text('Ringkasan'), findsWidgets);
        expect(find.text('7/12'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Operasi Evakuasi SIMULASI-OP-01'),
          200,
        );
        expect(find.text('Operasi Evakuasi SIMULASI-OP-01'), findsOneWidget);
        expect(find.text('Belum diketahui'), findsOneWidget);
        expect(find.text('Pengunjung luar daftar'), findsOneWidget);
        expect(find.text('Aman'), findsNothing);
      },
    );

    testWidgets(
      'Expired offline lease locks private scope UI while keeping public report readable',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'warga',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        // Simulate expired lease
        repo.setLeaseStatusForTesting(LeaseStatus.expired);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('private-scope-locked-banner')),
          findsOneWidget,
        );
        // Public volcano report remains readable
        expect(find.text('Gunung Simulasi Merapi'), findsOneWidget);
        // Private assistance action hidden while locked
        expect(find.text('Ajukan Pendampingan'), findsNothing);
      },
    );

    testWidgets(
      'Welcome renders cleanly on 320dp at 200% text scale without overflow',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 740),
              textScaler: TextScaler.linear(2.0),
            ),
            child: _wrapApp(repo),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WBS 1.08: mustChangePassword blocks private role shell until valid password change completes',
      (tester) async {
        final repo = FakeJagaRepository(
          initialSession: SessionState(
            role: UserRole.warga,
            dataMode: DataMode.fixture,
            appMode: AppMode.operational,
            accountId: '10000000-0000-4000-8000-000000000015',
            communityId: '10000000-0000-4000-8000-000000000001',
            communityLabel: 'Desa Simulasi Merapi',
            mustChangePassword: true,
            leaseStatus: LeaseStatus.active,
          ),
        );
        addTearDown(repo.dispose);

        var called = false;
        await tester.pumpWidget(
          _wrapApp(
            repo,
            passwordChangeHandler:
                ({required currentPassword, required newPassword}) async {
                  called = true;
                  return const AppSuccess<void>(null);
                },
          ),
        );
        await tester.pumpAndSettle();

        // Hard gate: must show FirstPasswordChangeScreen, NOT WargaShell
        expect(find.text('Ganti Kata Sandi Awal'), findsOneWidget);
        expect(find.text('Keluarga'), findsNothing);

        // Short password rejected client-side without calling handler
        await tester.enterText(
          find.byKey(const ValueKey('fpc-current-password')),
          'temp-password-123',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-new-password')),
          'pendek',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-confirm-password')),
          'pendek',
        );
        final submitBtn = find.byKey(const ValueKey('fpc-submit-button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(called, isFalse);
        expect(find.byKey(const ValueKey('fpc-error-banner')), findsOneWidget);
        expect(find.textContaining('minimal 12 karakter'), findsOneWidget);

        // Valid 12+ char distinct password unlocks WargaShell
        await tester.enterText(
          find.byKey(const ValueKey('fpc-new-password')),
          'sandi-baru-aman-2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-confirm-password')),
          'sandi-baru-aman-2026',
        );
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(called, isTrue);
        expect(find.text('Ganti Kata Sandi Awal'), findsNothing);
        expect(find.text('Keluarga'), findsOneWidget);
      },
    );

    testWidgets(
      'WBS 1.08: FirstPasswordChangeScreen fails closed when no live handler and allows sign-out to Guest',
      (tester) async {
        final repo = FakeJagaRepository(
          initialSession: SessionState(
            role: UserRole.relawan,
            dataMode: DataMode.fixture,
            appMode: AppMode.operational,
            accountId: '10000000-0000-4000-8000-000000000014',
            communityId: '10000000-0000-4000-8000-000000000001',
            communityLabel: 'Desa Simulasi Merapi',
            mustChangePassword: true,
            leaseStatus: LeaseStatus.active,
          ),
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('fpc-current-password')),
          'temp-password-123',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-new-password')),
          'sandi-baru-aman-2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-confirm-password')),
          'sandi-baru-aman-2026',
        );
        final submitBtn = find.byKey(const ValueKey('fpc-submit-button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        // Still blocked (fail-closed) with explicit error message
        expect(find.text('Ganti Kata Sandi Awal'), findsOneWidget);
        expect(find.byKey(const ValueKey('fpc-error-banner')), findsOneWidget);

        // User can always escape to Guest public mode
        final signOutBtn = find.byKey(const ValueKey('fpc-signout-button'));
        await tester.ensureVisible(signOutBtn);
        await tester.tap(signOutBtn);
        await tester.pumpAndSettle();

        expect(find.text('Akses Publik'), findsOneWidget);
        expect(find.text('Gunung Simulasi Merapi'), findsOneWidget);
      },
    );

    testWidgets(
      'WBS 3.14/3.18 foundation: VolcanoMapScreen renders interactive FlutterMap, offline badge, layer chips, legend, and list fallback',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        expect(find.byType(FlutterMap), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-offline-fallback-badge')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('map-zoom-in')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-zoom-out')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-recenter')), findsOneWidget);

        // Toggle layer filter chips cleanly without crash
        await tester.tap(find.byKey(const ValueKey('layer-volcano-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('layer-volcano-chip')));
        await tester.pumpAndSettle();

        // Open legend sheet
        await tester.tap(find.byKey(const ValueKey('map-legend-button')));
        await tester.pumpAndSettle();
        expect(find.text('Legenda Peta'), findsOneWidget);
        expect(find.text('Fasilitas Terverifikasi'), findsOneWidget);
        Navigator.of(tester.element(find.text('Legenda Peta'))).pop();
        await tester.pumpAndSettle();

        // Toggle to accessible List Fallback showing unknown capacity honestly
        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('Posko Balai Desa Simulasi'), findsOneWidget);
        expect(
          find.textContaining('Kapasitas belum diketahui'),
          findsOneWidget,
        );
      },
    );
  });
}
