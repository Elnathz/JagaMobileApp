import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/jaga_app.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/maps/location_service.dart';
import 'package:jaga_mobile/core/maps/position_source.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:jaga_mobile/shared/widgets/jaga_widgets.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp(
  FakeJagaRepository repo, {
  LocationService? locationService,
  PasswordChangeHandler? passwordChangeHandler,
  ShareTextHandler? shareTextHandler,
  bool onlineTiles = false,
}) {
  return ProviderScope(
    child: JagaApp(
      repository: repo,
      locationService: locationService,
      passwordChangeHandler: passwordChangeHandler,
      shareTextHandler: shareTextHandler,
      skipSplash: true,
      enableOnlineMapTiles: onlineTiles,
    ),
  );
}

class _StubPositionSource implements PositionSource {
  _StubPositionSource({required this.permission});

  final GeoPermission permission;

  @override
  Future<bool> isServiceEnabled() async =>
      permission != GeoPermission.serviceDisabled;

  @override
  Future<GeoPermission> checkPermission() async => permission;

  @override
  Future<GeoPermission> requestPermission() async => permission;

  @override
  Future<GeoFix> currentFix({required Duration timeout}) async => GeoFix(
    latitude: -7.58,
    longitude: 110.44,
    accuracyMeters: 25,
    capturedAtUtc: DateTime.utc(2026, 12, 11, 1, 0),
  );
}

class _WireCapturingRepository extends FakeJagaRepository {
  final List<AckCommand> capturedAcks = <AckCommand>[];
  final List<TaskOutcomeCommand> capturedOutcomes = <TaskOutcomeCommand>[];
  final List<AdminCommand> capturedAdminCommands = <AdminCommand>[];

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) {
    capturedAcks.add(command);
    return super.enqueueAcknowledgement(command);
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) {
    capturedOutcomes.add(command);
    return super.enqueueTaskOutcome(command);
  }

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) {
    capturedAdminCommands.add(command);
    return super.executeAdmin(command);
  }
}

class _MapSitesRepository extends FakeJagaRepository {
  _MapSitesRepository(this.sites);

  final List<SiteView> sites;

  @override
  Stream<List<SiteView>> watchPublicSites() => Stream.value(sites);

  @override
  Stream<List<VolcanoView>> watchPublicVolcanoes() => Stream.value(const []);
}

SiteView _mapSite(String id, {bool verified = true, int? occupancy}) =>
    SiteView(
      id: id,
      name: 'Posko $id',
      kind: SiteKind.shelter,
      status: SiteStatus.unknown,
      sourceLabel: 'SIMULASI',
      dataMode: DataMode.fixture,
      latitude: -7.58,
      longitude: 110.44,
      coordsVerified: verified,
      observedOccupancy: occupancy,
    );

Future<void> _pumpOperationalMap(
  WidgetTester tester,
  List<SiteView> sites, {
  bool onlineTiles = false,
  bool compactLargeText = false,
  bool darkMode = false,
}) async {
  if (compactLargeText) {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  final repo = _MapSitesRepository(sites);
  final controller = AppController(
    repository: repo,
    enableOnlineMapTiles: onlineTiles,
  );
  addTearDown(repo.dispose);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: darkMode ? JagaTheme.dark() : JagaTheme.light(),
      builder: (context, child) => compactLargeText
          ? MediaQuery.withClampedTextScaling(
              minScaleFactor: 2,
              maxScaleFactor: 2,
              child: child!,
            )
          : child!,
      home: Scaffold(
        body: ListenableBuilder(
          listenable: controller,
          builder: (_, _) =>
              VolcanoMapScreen(controller: controller, isOperational: true),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Peta: regresi review PR #7', () {
    testWidgets('okupansi belum diisi berbeda dari nol terverifikasi', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [
        _mapSite('A'),
        _mapSite('B', occupancy: 0),
      ]);
      await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Jumlah warga terverifikasi belum diisi'),
        findsOneWidget,
      );
      expect(find.textContaining('Terverifikasi 0 warga'), findsOneWidget);
    });

    testWidgets('tile tidak dimuat tanpa opt-in dari aplikasi', (tester) async {
      final repo = FakeJagaRepository();
      addTearDown(repo.dispose);
      expect(JagaApp(repository: repo).enableOnlineMapTiles, isFalse);
      final controller = AppController(repository: repo);
      addTearDown(controller.dispose);
      expect(controller.enableOnlineMapTiles, isFalse);
    });

    testWidgets('peta tanpa basemap tetap punya grid, pin dan kontrol zoom', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [_mapSite('A')]);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.byKey(const ValueKey('map-coordinate-grid')), findsOneWidget);
      expect(find.textContaining('Bukan untuk navigasi'), findsOneWidget);
      expect(find.byKey(const ValueKey('map-site-marker-A')), findsOneWidget);
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      final zoom = map.mapController!.camera.zoom;
      await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
      await tester.pumpAndSettle();
      expect(map.mapController!.camera.zoom, greaterThan(zoom));
    });

    for (final darkMode in [false, true]) {
      testWidgets('daftar peta 320dp/200%, dark=$darkMode', (tester) async {
        await _pumpOperationalMap(
          tester,
          [_mapSite('A', verified: false)],
          compactLargeText: true,
          darkMode: darkMode,
        );
        expect(find.byType(FlutterMap), findsNothing);
        await tester.scrollUntilVisible(find.text('Posko A'), 80);
        expect(find.text('Posko A'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('peta dan detail bisa dijangkau di 320dp pada teks 200%', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [
        _mapSite('Balai Desa Tanjungreka'),
      ], compactLargeText: true);
      final map = find.byType(FlutterMap);
      await tester.scrollUntilVisible(
        map,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.getSize(map).height, greaterThanOrEqualTo(280));
      expect(tester.takeException(), isNull);
    });

    testWidgets('detail peta tidak memilih posko tanpa pin terverifikasi', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [
        _mapSite('A', verified: false),
        _mapSite('B'),
      ], onlineTiles: true);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Posko A'), findsNothing);
      expect(find.byKey(const ValueKey('map-site-marker-B')), findsOneWidget);
    });

    testWidgets('kegagalan tile tidak otomatis membuang layer peta', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [_mapSite('A')], onlineTiles: true);
      final layer = tester.widget<TileLayer>(find.byType(TileLayer));
      final tile = TileImage(
        vsync: tester,
        coordinates: const TileCoordinates(0, 0, 0),
        imageProvider: const AssetImage('unused-test-tile'),
        onLoadComplete: (_) {},
        onLoadError: (_, _, _) {},
        tileDisplay: const TileDisplay.instantaneous(),
        errorImage: null,
        cancelLoading: Completer<void>(),
      );
      layer.errorTileCallback!(tile, StateError('fixture tile error'), null);
      await tester.pumpAndSettle();
      expect(find.byType(TileLayer), findsOneWidget);
      expect(
        find.textContaining('Sebagian peta dasar gagal dimuat'),
        findsOneWidget,
      );
    });
  });
  group('JAGA v0.5 Core Flows, JagaRepository Wiring & Safety Rules', () {
    testWidgets(
      'Welcome shows real JAGA logo, PVMBG disclaimer, no SIMULASI clutter, and no real village/resident names',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        expect(find.text('JAGA'), findsOneWidget);
        expect(find.text('Siaga Bencana Geologi'), findsOneWidget);
        expect(find.textContaining('SIMULASI'), findsNothing);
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
      'Guest mode shows clean source attribution, 3 tabs, no private roster, and map list fallback',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();

        expect(find.textContaining('SIMULASI'), findsNothing);
        expect(find.text('Gunung Merapi'), findsOneWidget);
        expect(
          find.textContaining('JAGA bukan kanal peringatan resmi PVMBG.'),
          findsOneWidget,
        );
        expect(find.text('Beranda'), findsOneWidget);
        expect(find.text('Peta'), findsOneWidget);
        expect(find.text('Panduan'), findsOneWidget);
        expect(find.text('Keluarga'), findsNothing);
        expect(find.text('Budi'), findsNothing);
        expect(find.text('Sari'), findsNothing);
        expect(find.text('Tidak tersedia pada data ini'), findsOneWidget);
        expect(find.textContaining('Level III'), findsNothing);

        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(TileLayer), findsNothing);
        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();
        expect(find.byType(FlutterMap), findsNothing);
        expect(find.text('Posko Balai Desa Tanjungreka'), findsOneWidget);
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

        expect(find.text('Desa Tanjungreka'), findsOneWidget);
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
            'bukan tanda sudah aman atau sudah tiba di posko',
          ),
          findsOneWidget,
        );

        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Tersimpan di HP'), findsOneWidget);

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

        await tester.tap(find.text('Teguh'));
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

        await tester.tap(find.text('Budi'));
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
      'Koordinator Desa sees operation counts, separate buckets, no SIMULASI clutter, and no Aman claim',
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

        expect(find.textContaining('SIMULASI'), findsNothing);
        expect(find.textContaining('OP-01'), findsNothing);
        expect(find.text('Ringkasan'), findsWidgets);
        expect(find.text('7/12'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Operasi Evakuasi'), 200);
        expect(find.text('Operasi Evakuasi'), findsOneWidget);
        expect(
          find.text('Referensi otoritas belum diverifikasi'),
          findsOneWidget,
        );
        expect(find.textContaining('Pemerintah Desa'), findsNothing);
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
        expect(find.text('Gunung Merapi'), findsOneWidget);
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
            communityLabel: 'Desa Tanjungreka',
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
      'WBS 1.08: FirstPasswordChangeScreen fails closed when offline via JagaRepository.changePassword and allows sign-out to Guest',
      (tester) async {
        final repo = FakeJagaRepository(
          simulateOffline: true,
          initialSession: SessionState(
            role: UserRole.relawan,
            dataMode: DataMode.fixture,
            appMode: AppMode.operational,
            accountId: '10000000-0000-4000-8000-000000000014',
            communityId: '10000000-0000-4000-8000-000000000001',
            communityLabel: 'Desa Tanjungreka',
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
        expect(find.text('Gunung Merapi'), findsOneWidget);
      },
    );

    testWidgets(
      'WBS 3.14: peta opt-in punya filter, legenda, dan daftar lokasi',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo, onlineTiles: true));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(TileLayer), findsOneWidget);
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
        expect(find.text('Posko Balai Desa Tanjungreka'), findsOneWidget);
        expect(
          find.textContaining('Kapasitas belum diketahui'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'WBS 2.04 & 2.05: Warga multichannel ack, sanitized public share (zero PII), help request list, and 112 card',
      (tester) async {
        final repo = _WireCapturingRepository();
        addTearDown(repo.dispose);
        String? sharedText;

        await tester.pumpWidget(
          _wrapApp(repo, shareTextHandler: (text) async => sharedText = text),
        );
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

        // WBS 2.05: emergency 112 card & existing scoped help request visible
        await tester.scrollUntilVisible(
          find.text('Panggilan Darurat Nasional: 112'),
          200,
        );
        expect(find.text('Panggilan Darurat Nasional: 112'), findsOneWidget);
        expect(find.text('Permintaan Pendampingan'), findsOneWidget);

        // Open report detail for WBS 2.04 public share & multichannel ack
        await tester.drag(find.byType(ListView).first, const Offset(0, 500));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Lihat detail laporan'));
        await tester.tap(find.text('Lihat detail laporan'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('share-public-report-button')),
        );
        await tester.pumpAndSettle();
        expect(sharedText, isNotNull);
        expect(sharedText, isNot(contains('SIMULASI')));
        expect(
          sharedText,
          contains('JAGA bukan kanal peringatan resmi PVMBG.'),
        );
        expect(sharedText, isNot(contains('RT02-HH08')));

        // Select WhatsApp explicit reply channel and confirm
        final waChip = find.byKey(const ValueKey('ack-channel-wa_reply'));
        await tester.scrollUntilVisible(
          waChip,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(waChip);
        await tester.pumpAndSettle();
        await tester.tap(waChip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(waChip).selected, isTrue);
        final ackBtn = find.byKey(const ValueKey('confirm-ack-button'));
        await tester.ensureVisible(ackBtn);
        await tester.pumpAndSettle();
        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Tersimpan di HP'), findsOneWidget);
        expect(repo.capturedAcks, hasLength(1));
        expect(repo.capturedAcks.single.channel, 'wa_reply');
        expect(repo.capturedAcks.single.confirmationMethod, 'self');
      },
    );

    testWidgets(
      'WBS 2.08: Relawan can start assigned task, record outcome, and submit assisted ack via JagaRepository',
      (tester) async {
        final repo = _WireCapturingRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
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

        const taskId = '10000000-0000-4000-8000-000000000091';
        final startBtn = find.byKey(const ValueKey('task-start-$taskId'));
        expect(startBtn, findsOneWidget);
        await tester.tap(startBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('volunteer-task-receipt')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('volunteer-task-error')),
          findsNothing,
        );

        // Record outcome via modal sheet
        final outcomeBtn = find.byKey(const ValueKey('task-outcome-$taskId'));
        expect(outcomeBtn, findsOneWidget);
        await tester.tap(outcomeBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('task-outcome-submit')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Informasi tersampaikan'), findsOneWidget);
        expect(find.textContaining('OUTREACH'), findsNothing);
        expect(find.textContaining('RT02-HH08'), findsNothing);
        expect(repo.capturedOutcomes, hasLength(1));
        expect(repo.capturedOutcomes.single.outcomeCode, 'DELIVERED');

        // Assisted household acknowledgement for OUTREACH task
        final assistedBtn = find.byKey(
          const ValueKey('task-assisted-ack-$taskId'),
        );
        expect(assistedBtn, findsOneWidget);
        await tester.tap(assistedBtn);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('volunteer-task-receipt')),
            matching: find.textContaining('Konfirmasi terbantu'),
          ),
          findsOneWidget,
        );
        expect(repo.capturedAcks, hasLength(1));
        expect(repo.capturedAcks.single.channel, 'visit');
        expect(repo.capturedAcks.single.confirmationMethod, 'assisted');
      },
    );

    testWidgets(
      'WBS 2.16 UI->GPS wiring: denied permission shows manual fallback notice and granted fix shows transient distance',
      (tester) async {
        final repoDenied = FakeJagaRepository();
        addTearDown(repoDenied.dispose);
        final deniedLoc = LocationService(
          source: _StubPositionSource(permission: GeoPermission.denied),
        );

        await tester.pumpWidget(
          KeyedSubtree(
            key: const ValueKey('gps-denied-app'),
            child: _wrapApp(repoDenied, locationService: deniedLoc),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('map-locate-once-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('map-gps-fallback-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Izin lokasi ditolak'), findsOneWidget);

        // Granted one-shot fix computes transient straight-line distance
        final repoOk = FakeJagaRepository();
        addTearDown(repoOk.dispose);
        final okLoc = LocationService(
          source: _StubPositionSource(permission: GeoPermission.granted),
        );
        await tester.pumpWidget(
          KeyedSubtree(
            key: const ValueKey('gps-granted-app'),
            child: _wrapApp(repoOk, locationService: okLoc),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('map-locate-once-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('map-gps-fix-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Jarak garis lurus'), findsOneWidget);
        expect(find.textContaining('lokasi tidak disimpan'), findsOneWidget);
      },
    );

    testWidgets(
      'WBS 2.11: Koordinator dashboard shows RT coverage, cycle management fails closed offline, and retries reuse idempotencyKey',
      (tester) async {
        final repo = _WireCapturingRepository();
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

        expect(find.text('RT 01, Desa Tanjungreka'), findsOneWidget);
        expect(find.text('RT 02, Desa Tanjungreka'), findsOneWidget);
        expect(find.text('Permintaan bantuan terbuka'), findsOneWidget);

        // Online supersede succeeds via executeAdmin
        final supersedeBtn = find.byKey(
          const ValueKey('cycle-supersede-button'),
        );
        await tester.scrollUntilVisible(supersedeBtn, 200);
        await tester.ensureVisible(supersedeBtn);
        await tester.pumpAndSettle();
        await tester.tap(supersedeBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('coordinator-cycle-receipt')),
          findsOneWidget,
        );
        expect(find.textContaining('pembaruan ke-2'), findsOneWidget);

        // Offline close cycle must fail closed and retain its idempotencyKey
        repo.simulateOffline = true;
        final closeBtn = find.byKey(const ValueKey('cycle-close-button'));
        await tester.ensureVisible(closeBtn);
        await tester.pumpAndSettle();
        await tester.tap(closeBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('coordinator-cycle-error')),
          findsOneWidget,
        );
        expect(find.textContaining('online'), findsWidgets);

        // Retry same logical close command once online -> MUST reuse exact key
        repo.simulateOffline = false;
        await tester.tap(closeBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('coordinator-cycle-receipt')),
          findsOneWidget,
        );

        // A new close call after success must generate a fresh key
        await tester.tap(closeBtn);
        await tester.pumpAndSettle();

        final closeCommands = repo.capturedAdminCommands
            .where((c) => c.action == 'CLOSE_CYCLE')
            .toList();
        expect(closeCommands, hasLength(3));
        expect(
          closeCommands[1].idempotencyKey,
          closeCommands[0].idempotencyKey,
        );
        expect(
          closeCommands[2].idempotencyKey,
          isNot(closeCommands[1].idempotencyKey),
        );
      },
    );

    testWidgets(
      'WBS 2.14: Koordinator roster preserves UNASSESSED filter and enforces priority override reason',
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

        await tester.tap(find.text('Warga'));
        await tester.pumpAndSettle();

        // UNASSESSED stays distinct and filterable directly in horizontal pill row
        expect(find.byKey(const ValueKey('roster-filter-row')), findsOneWidget);
        final unassessedChip = find.byKey(
          const ValueKey('roster-filter-unassessed'),
        );
        await tester.ensureVisible(unassessedChip);
        await tester.pumpAndSettle();
        await tester.tap(unassessedChip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(unassessedChip).selected, isTrue);
        expect(find.text('Profil belum dinilai'), findsWidgets);

        // Compact RT dropdown filters by area cleanly without a modal drawer
        final areaDropdown = find.byKey(const ValueKey('roster-area-dropdown'));
        expect(areaDropdown, findsOneWidget);
        await tester.tap(areaDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('RT 01, Desa Tanjungreka').last);
        await tester.pumpAndSettle();
        await tester.tap(areaDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Semua RT').last);
        await tester.pumpAndSettle();

        final allChip = find.byKey(const ValueKey('roster-filter-all'));
        await tester.ensureVisible(allChip);
        await tester.pumpAndSettle();
        await tester.tap(allChip);
        await tester.pumpAndSettle();

        final rosterScroll = find.byType(Scrollable).first;
        final rosterSearch = find.byKey(const ValueKey('roster-search-field'));
        await tester.scrollUntilVisible(
          rosterSearch,
          -200,
          scrollable: rosterScroll,
        );
        await tester.ensureVisible(rosterSearch);
        await tester.pumpAndSettle();
        await tester.enterText(rosterSearch, 'Budi');
        await tester.pumpAndSettle();

        const budiId = '10000000-0000-4000-8000-000000000601';
        final manageBtn = find.byKey(const ValueKey('roster-manage-$budiId'));
        await tester.scrollUntilVisible(
          manageBtn,
          200,
          scrollable: rosterScroll,
        );
        await tester.ensureVisible(manageBtn);
        await tester.pumpAndSettle();
        await tester.tap(manageBtn);
        await tester.pumpAndSettle();

        // Override without reason must be blocked
        final overrideSwitch = find.byKey(
          const ValueKey('roster-override-switch'),
        );
        await tester.ensureVisible(overrideSwitch);
        await tester.pumpAndSettle();
        await tester.tap(overrideSwitch);
        await tester.pumpAndSettle();

        final submitBtn = find.byKey(const ValueKey('roster-manage-submit'));
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('roster-modal-error')),
          findsOneWidget,
        );

        // Supply explicit reason and save online
        final reasonField = find.byKey(
          const ValueKey('roster-override-reason-field'),
        );
        await tester.ensureVisible(reasonField);
        await tester.pumpAndSettle();
        await tester.enterText(
          reasonField,
          'Keluarga melaporkan butuh kendaraan jemput segera',
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('coordinator-roster-receipt')),
          findsOneWidget,
        );
        expect(find.textContaining('Budi'), findsWidgets);
      },
    );

    testWidgets(
      'WBS 2.15: Operation authority gate rejects empty ref and rapid check-in/checkout records per person',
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

        await tester.tap(find.text('Operasi'));
        await tester.pumpAndSettle();

        // Fixture operation must never fabricate government authority claims
        expect(
          find.textContaining('Referensi otoritas belum diverifikasi'),
          findsOneWidget,
        );
        expect(find.textContaining('Pemerintah Desa'), findsNothing);
        expect(find.textContaining('OP-01'), findsNothing);

        // Opening operation without authority_ref must fail closed
        final openOpBtn = find.byKey(const ValueKey('operation-open-button'));
        await tester.ensureVisible(openOpBtn);
        await tester.pumpAndSettle();
        await tester.tap(openOpBtn);
        await tester.pumpAndSettle();

        final submitOpBtn = find.byKey(
          const ValueKey('operation-authority-submit'),
        );
        await tester.ensureVisible(submitOpBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitOpBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('operation-modal-error')),
          findsOneWidget,
        );

        // Provide authority ref and submit
        await tester.enterText(
          find.byKey(const ValueKey('operation-authority-ref-field')),
          'BPBD-SK-2026-04',
        );
        await tester.ensureVisible(submitOpBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitOpBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('coordinator-operation-receipt')),
          findsOneWidget,
        );

        // Individual rapid check-in & checkout via JAGA2 outbox
        final opScroll = find.byType(Scrollable).first;
        final searchField = find.byKey(
          const ValueKey('operation-checkin-search'),
        );
        await tester.scrollUntilVisible(searchField, 200, scrollable: opScroll);
        await tester.ensureVisible(searchField);
        await tester.pumpAndSettle();
        await tester.enterText(searchField, 'Budi');
        await tester.pumpAndSettle();

        const budiId = '10000000-0000-4000-8000-000000000601';
        final shelterBtn = find.byKey(
          const ValueKey('op-verify-shelter-$budiId'),
        );
        await tester.scrollUntilVisible(shelterBtn, 200, scrollable: opScroll);
        await tester.ensureVisible(shelterBtn);
        await tester.pumpAndSettle();
        await tester.tap(shelterBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('operation-checkin-receipt')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('operation-checkin-receipt')),
            matching: find.textContaining('tersimpan di HP'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('SIMULASI'), findsNothing);

        final checkoutBtn = find.byKey(
          const ValueKey('op-verify-departed-$budiId'),
        );
        await tester.ensureVisible(checkoutBtn);
        await tester.pumpAndSettle();
        await tester.tap(checkoutBtn);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('operation-checkin-receipt')),
            matching: find.textContaining('Checkout / Berangkat'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Fixture provenance never claims government authority or verified field site',
      (tester) async {
        expect(
          displaySourceText('SIMULASI. Lokasi fiktif.'),
          'Lokasi belum diverifikasi untuk penggunaan lapangan',
        );
        expect(
          displaySourceText('SIMULASI. Lokasi fiktif.'),
          isNot(contains('posko komunitas')),
        );
        expect(
          displayAuthoritySource('fixture'),
          'Belum diverifikasi otoritas',
        );
        expect(
          displayAuthoritySource('fixture'),
          isNot(contains('Pemerintah Desa')),
        );
        expect(displayOperationTitle('SIMULASI-OP-01'), 'Operasi Evakuasi');
        expect(
          displayOperationAuthorityLine('SIMULASI-OP-01', 'fixture'),
          'Referensi otoritas belum diverifikasi',
        );
        expect(
          displayOperationAuthorityLine('BPBD-SK-2026-04', 'BPBD Sleman'),
          'Arahan BPBD-SK-2026-04 (BPBD Sleman)',
        );

        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        expect(
          find.text('Lokasi belum diverifikasi untuk penggunaan lapangan'),
          findsWidgets,
        );
        expect(
          find.textContaining('Data lokasi posko komunitas'),
          findsNothing,
        );
        expect(find.textContaining('Pemerintah Desa'), findsNothing);
      },
    );
  });
}
