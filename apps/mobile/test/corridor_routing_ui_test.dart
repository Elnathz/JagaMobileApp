import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/maps/location_service.dart';
import 'package:jaga_mobile/core/maps/position_source.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:material_ui/material_ui.dart';

class _DeniedPositionSource implements PositionSource {
  @override
  Future<bool> isServiceEnabled() async => true;

  @override
  Future<GeoPermission> checkPermission() async => GeoPermission.denied;

  @override
  Future<GeoPermission> requestPermission() async => GeoPermission.denied;

  @override
  Future<GeoFix> currentFix({required Duration timeout}) {
    throw StateError('Permission denied');
  }
}

class _NearbyFixPositionSource implements PositionSource {
  _NearbyFixPositionSource(this.lat, this.lon);

  final double lat;
  final double lon;

  @override
  Future<bool> isServiceEnabled() async => true;

  @override
  Future<GeoPermission> checkPermission() async => GeoPermission.granted;

  @override
  Future<GeoPermission> requestPermission() async => GeoPermission.granted;

  @override
  Future<GeoFix> currentFix({required Duration timeout}) async => GeoFix(
    latitude: lat,
    longitude: lon,
    accuracyMeters: 18.0,
    capturedAtUtc: DateTime.now().toUtc(),
  );
}

class _StatusOverrideRoadRepository extends FakeJagaRepository {
  CorridorRouteStatus? overrideStatus;
  String? overrideReason;

  @override
  Future<AppResult<CorridorRouteView>> calculateCorridorRoute({
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
    AppMode? mode,
  }) async {
    if (overrideStatus != null) {
      final now = DateTime.now().toUtc();
      return AppSuccess(
        CorridorRouteView(
          status: overrideStatus!,
          startNodeId: startNodeId,
          destinationSiteId: destinationSiteId,
          profile: profile,
          reason: overrideReason,
          edgeIds: const <String>[],
          geometry: const <RoadPointView>[],
          graphVersion: 1,
          routingRevision: 1,
          computedAtUtc: now,
          serverTimeUtc: now,
          sourceRef: 'Koridor Sintetis Uji',
          mode: mode ?? AppMode.operational,
          dataMode: DataMode.fixture,
        ),
      );
    }
    return super.calculateCorridorRoute(
      startNodeId: startNodeId,
      destinationSiteId: destinationSiteId,
      profile: profile,
      mode: mode,
    );
  }
}

Widget _wrapMap({
  required AppController controller,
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
    home: Scaffold(
      body: VolcanoMapScreen(controller: controller, isOperational: true),
    ),
  );
}

Future<void> _scrollToAndTap(
  WidgetTester tester,
  Finder finder, {
  bool inModal = false,
}) async {
  if (inModal) {
    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('corridor-route-sheet')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      finder,
      180,
      scrollable: scrollable.evaluate().isNotEmpty
          ? scrollable.first
          : find.byType(Scrollable).last,
    );
  } else {
    // Drag along the outer margin so FlutterMap's pan gesture doesn't capture it.
    for (var i = 0; i < 10 && finder.evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(10, 100), const Offset(0, -350));
      await tester.pumpAndSettle();
    }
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

  group('WBS 3.18 / UI51-52, UI55: Corridor Routing & Invalidation UI', () {
    testWidgets(
      'UI51 & UI52: Guest computes manual start corridor route (500m), draws polyline, and shows disclaimer without safety guarantee',
      (tester) async {
        final repo = FakeJagaRepository();
        final controller = AppController(
          repository: repo,
          locationService: LocationService(source: _DeniedPositionSource()),
          enableOnlineMapTiles: false,
        );
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);
        controller.enterGuestMode();

        await tester.pumpWidget(_wrapMap(controller: controller));
        await tester.pumpAndSettle();

        final baselinePolylines = tester
            .widget<PolylineLayer>(find.byType(PolylineLayer))
            .polylines
            .length;

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('map-open-route-planner-button')),
        );

        expect(
          find.byKey(const ValueKey('corridor-route-sheet')),
          findsOneWidget,
        );

        // Selecting GPS on denied permission falls back gracefully without fabricating connector.
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('route-use-gps-button')),
          inModal: true,
        );
        expect(find.textContaining('izin lokasi'), findsOneWidget);

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('route-profile-car')),
          inModal: true,
        );
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('route-submit-button')),
          inModal: true,
        );

        expect(
          find.byKey(const ValueKey('sheet-corridor-route-card')),
          findsOneWidget,
        );
        expect(find.textContaining('500 m'), findsWidgets);
        expect(
          find.textContaining('Simpang Kali Kuning - Posko Balai Desa'),
          findsWidgets,
        );
        expect(
          find.textContaining(
            'Rute berdasarkan koridor terdaftar, bukan jaminan keselamatan',
          ),
          findsWidgets,
        );

        await tester.tap(
          find.byKey(const ValueKey('route-sheet-close-button')),
        );
        await tester.pumpAndSettle();

        for (
          var i = 0;
          i < 6 && find.byType(PolylineLayer).evaluate().isEmpty;
          i++
        ) {
          await tester.dragFrom(const Offset(10, 120), const Offset(0, 350));
          await tester.pumpAndSettle();
        }
        final activePolylines = tester
            .widget<PolylineLayer>(find.byType(PolylineLayer))
            .polylines
            .length;
        expect(activePolylines, greaterThan(baselinePolylines));
      },
    );

    testWidgets(
      'UI51 non-route states: NO_ROUTE and OUTSIDE_COVERAGE display explicit operator guidance without polyline',
      (tester) async {
        final repo = _StatusOverrideRoadRepository();
        final controller = AppController(
          repository: repo,
          locationService: LocationService(
            source: _NearbyFixPositionSource(-7.58, 110.44),
          ),
          enableOnlineMapTiles: false,
        );
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);
        controller.enterGuestMode();

        await tester.pumpWidget(_wrapMap(controller: controller));
        await tester.pumpAndSettle();

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('map-open-route-planner-button')),
        );

        repo.overrideStatus = CorridorRouteStatus.outsideCoverage;
        repo.overrideReason = 'Titik berada di luar jaringan koridor desa.';
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('route-submit-button')),
          inModal: true,
        );

        expect(
          find.textContaining('Titik awal di luar cakupan koridor'),
          findsWidgets,
        );
        expect(find.textContaining('Ikuti arahan petugas'), findsWidgets);
        expect(controller.hasDisplayableRoute, isFalse);

        repo.overrideStatus = CorridorRouteStatus.noRoute;
        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('route-submit-button')),
          inModal: true,
        );
        expect(find.textContaining('Tidak ada rute tersedia'), findsWidgets);
      },
    );

    testWidgets(
      'UI55: Closing segment invalidates prior 500m route with banner and recomputes 800m alternative',
      (tester) async {
        final repo = FakeJagaRepository();
        final controller = AppController(
          repository: repo,
          enableOnlineMapTiles: false,
        );
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);

        expect(
          await controller.signIn(
            username: 'relawan',
            password: 'demo-password',
          ),
          isTrue,
        );
        await tester.pumpWidget(_wrapMap(controller: controller));
        await tester.pumpAndSettle();

        // Relawan submits closed report; Koordinator Desa computes 500m route,
        // then verifies CLOSED -> routingRevision increments and invalidates route.
        final graph = controller.roadGraph!;
        final submitted = await controller.submitRoadReport(
          segment: graph.segments.first,
          category: RoadReportCategory.closed,
          observedAtUtc: DateTime.now().toUtc(),
          note: 'Longsor menutup segmen pertama',
        );
        expect(submitted, isNotNull);
        expect(
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          ),
          isTrue,
        );
        await controller.calculateCorridorRoute(
          startNodeId: graph.nodes.first.nodeId,
          destinationSiteId: graph.destinations.single.siteId,
          profile: RoadTravelProfile.car,
        );
        await tester.pumpAndSettle();
        expect(controller.hasDisplayableRoute, isTrue);
        expect(controller.activeRoute!.distanceMeters, 500);

        final verified = await controller.verifyRoadReport(
          report: submitted!,
          decision: RoadVerifyDecision.closed,
          reason: 'Ditutup petugas sesuai observasi',
        );
        expect(verified, isNotNull);
        await tester.pumpAndSettle();

        expect(controller.routeInvalidated, isTrue);
        expect(controller.hasDisplayableRoute, isFalse);
        expect(
          find.byKey(const ValueKey('route-invalidation-banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Rute sebelumnya tidak berlaku'),
          findsWidgets,
        );

        await _scrollToAndTap(
          tester,
          find.byKey(const ValueKey('route-recompute-button')),
        );

        expect(controller.routeInvalidated, isFalse);
        expect(controller.hasDisplayableRoute, isTrue);
        expect(controller.activeRoute!.distanceMeters, 800);
        expect(
          find.byKey(const ValueKey('route-invalidation-banner')),
          findsNothing,
        );
      },
    );

    for (final dark in [false, true]) {
      testWidgets(
        'Responsive QA at 320dp 200% text scaling for corridor route sheet (dark=$dark) has zero overflow',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 640));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final repo = FakeJagaRepository();
          final controller = AppController(
            repository: repo,
            enableOnlineMapTiles: false,
          );
          addTearDown(controller.dispose);
          addTearDown(repo.dispose);
          controller.enterGuestMode();

          await tester.pumpWidget(
            _wrapMap(
              controller: controller,
              theme: dark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();

          await _scrollToAndTap(
            tester,
            find.byKey(const ValueKey('map-open-route-planner-button')),
          );

          await _scrollToAndTap(
            tester,
            find.byKey(const ValueKey('route-submit-button')),
            inModal: true,
          );

          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('sheet-corridor-route-card')),
            findsOneWidget,
          );
        },
      );
    }
  });
}
