import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/config/app_config.dart';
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
import 'package:jaga_mobile/features/maps/krb_overlay_ui.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:jaga_mobile/shared/widgets/jaga_widgets.dart';
import 'package:material_ui/material_ui.dart';

final Uint8List _valid1x1Png = Uint8List.fromList(const <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

class _WmsMockAdapter implements HttpClientAdapter {
  _WmsMockAdapter({this.failUpstream = false});

  final bool failUpstream;
  final List<Uri> requestedUris = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUris.add(options.uri);
    if (failUpstream) {
      return ResponseBody.fromString(
        jsonEncode({
          'error': {
            'code': 'NOT_READY',
            'message': 'Layanan lapisan KRB PVMBG belum merespons.',
            'request_id': 'req-wms-503',
          },
        }),
        503,
        headers: const {
          'content-type': ['application/json'],
        },
      );
    }
    return ResponseBody.fromBytes(
      _valid1x1Png,
      200,
      headers: const {
        'content-type': ['image/png'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _LiveKrbProxyStubRepo extends FakeJagaRepository {
  _LiveKrbProxyStubRepo({
    this.legendResult,
    this.emptyUnverifiedPublic = false,
  });

  final AppResult<Uint8List>? legendResult;
  final bool emptyUnverifiedPublic;

  @override
  Stream<List<VolcanoView>> watchPublicVolcanoes() => emptyUnverifiedPublic
      ? Stream<List<VolcanoView>>.value(const <VolcanoView>[])
      : super.watchPublicVolcanoes();

  @override
  Stream<List<SiteView>> watchPublicSites() => emptyUnverifiedPublic
      ? Stream<List<SiteView>>.value(const <SiteView>[
          SiteView(
            id: 'site-1',
            kind: SiteKind.shelter,
            name: 'Posko A (Simulasi)',
            coordsVerified: false,
            status: SiteStatus.open,
            capacity: 50,
            sourceLabel: 'synthetic_fixture',
            dataMode: DataMode.live,
          ),
        ])
      : super.watchPublicSites();

  @override
  String? get krbWmsProxyBaseUrl =>
      'http://127.0.0.1:18081/api/v1/public/geohazard/map-layer/wms?';

  @override
  Future<AppResult<Uint8List>> fetchKrbLegendGraphic({
    String layer = 'pmbgi:KRB_GA_2023_KSP',
  }) async {
    return legendResult ?? AppSuccess<Uint8List>(_valid1x1Png);
  }
}

Widget _wrapMap({
  required AppController controller,
  KrbOverlayConfig krbConfig = KrbOverlayConfig.unverifiedDefault,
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
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => VolcanoMapScreen(
          controller: controller,
          krbOverlayConfig: krbConfig,
        ),
      ),
    ),
  );
}

void main() {
  group('Issue #18 / WBS 3.14: PVMBG KRB Map Overlay UI', () {
    testWidgets(
      'Default pre-G15 toggle stays fail-closed without fake polygons, shows attribution/disclaimer, and preserves JAGA markers',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        await tester.pumpWidget(_wrapMap(controller: controller));
        await tester.pumpAndSettle();

        expect(find.text('Lapisan Peta'), findsOneWidget);
        final krbChip = find.byKey(const ValueKey('layer-krb-chip'));
        expect(krbChip, findsOneWidget);
        expect(tester.widget<FilterChip>(krbChip).selected, isFalse);
        expect(
          find.byKey(const ValueKey('map-krb-status-banner')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
          findsNothing,
        );

        // Toggle ON -> shows explicit non-live unavailable status & disclaimer
        await tester.tap(krbChip);
        await tester.pumpAndSettle();

        expect(tester.widget<FilterChip>(krbChip).selected, isTrue);
        expect(
          find.byKey(const ValueKey('map-krb-status-banner')),
          findsOneWidget,
        );
        expect(find.text('Area rawan'), findsOneWidget);
        expect(find.text('Peta area rawan belum tersedia'), findsOneWidget);
        expect(
          find.text(
            'Area di sekitar gunung api yang bisa terdampak abu, lahar, atau bahaya lain.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('pmbgi:KRB_GA_2023_KSP'), findsNothing);
        expect(find.textContaining('2023'), findsNothing);
        expect(find.text('Lihat legenda'), findsOneWidget);
        expect(find.textContaining('ga_rek'), findsNothing);
        expect(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
          findsNothing,
        );

        // JAGA markers remain intact and rendered
        expect(find.byType(MarkerLayer), findsOneWidget);
        expect(find.text('Gunung Merapi'), findsWidgets);

        // Open legend sheet from KRB banner -> shows unverified note, no fake classes,
        // and does not claim official map is displayed
        await tester.tap(
          find.byKey(const ValueKey('map-krb-open-legend-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('legend-krb-section')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('legend-krb-unverified-note')),
          findsOneWidget,
        );
        expect(find.text('Kawasan Rawan Bencana (KRB)'), findsOneWidget);
        expect(find.text('Peta dari PVMBG, tahun 2023'), findsNothing);
        expect(
          find.text(
            'Mengacu pada peta KRB PVMBG tahun 2023 (belum ditampilkan)',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('pmbgi:KRB_GA_2023_KSP'), findsNothing);
        expect(find.text(krbOfficialDisclaimer), findsOneWidget);

        // Close sheet and toggle OFF -> banner disappears cleanly
        Navigator.of(tester.element(find.text('Legenda Peta'))).pop();
        await tester.pumpAndSettle();
        await tester.tap(krbChip);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('map-krb-status-banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Fail-closed when deliveryContractVerified is true but official legend is missing',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        final config = KrbOverlayConfig(
          state: KrbLayerState.ready,
          deliveryContractVerified: true,
          legendItems: const [],
          overlayLayerBuilder: (_) => const SizedBox.expand(),
        );
        expect(config.canRenderOverlay, isFalse);

        await tester.pumpWidget(
          _wrapMap(controller: controller, krbConfig: config),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('layer-krb-chip')));
        await tester.pumpAndSettle();

        expect(find.text('Legenda KRB belum tersedia'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Fail-closed when ready with verified contract and legend but overlayLayerBuilder is null',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        final config = KrbOverlayConfig(
          title: 'KRB Gunung Api 2023',
          state: KrbLayerState.ready,
          deliveryContractVerified: true,
          legendItems: const [
            KrbLegendItem(
              label: 'KRB III',
              description: 'Zona uji',
              swatchColor: Color(0xFFB91C1C),
            ),
          ],
          overlayLayerBuilder: null,
        );
        expect(config.canRenderOverlay, isFalse);

        await tester.pumpWidget(
          _wrapMap(controller: controller, krbConfig: config),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('layer-krb-chip')));
        await tester.pumpAndSettle();

        expect(find.text('Peta KRB ditampilkan'), findsNothing);
        expect(find.text('Peta KRB belum bisa ditampilkan'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey('map-krb-open-legend-button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Peta dari PVMBG, tahun 2023'), findsNothing);
        expect(
          find.byKey(const ValueKey('legend-krb-inactive-note')),
          findsOneWidget,
        );
        expect(find.text('KRB III'), findsNothing);
      },
    );

    testWidgets(
      'Controlled ready state renders overlay strictly underneath MarkerLayer and displays layer name, matching swatch alpha, and timestamps',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        const swatch = Color(0xFFB91C1C);
        final config = KrbOverlayConfig(
          title: 'KRB Gunung Api 2023',
          state: KrbLayerState.ready,
          deliveryContractVerified: true,
          publishedAtUtc: DateTime.utc(2023, 6, 1, 0, 0),
          fetchedAtUtc: DateTime.utc(2026, 12, 11, 7, 30),
          legendItems: const [
            KrbLegendItem(
              label: 'KRB III (Terverifikasi uji)',
              description: 'Kawasan berpotensi tinggi terlanda awan panas.',
              swatchColor: swatch,
            ),
          ],
          overlayLayerBuilder: (_) =>
              const SizedBox.expand(key: ValueKey('controlled-krb-raster')),
        );

        await tester.pumpWidget(
          _wrapMap(controller: controller, krbConfig: config),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('layer-krb-chip')));
        await tester.pumpAndSettle();

        expect(find.text('Peta KRB ditampilkan'), findsOneWidget);
        expect(find.textContaining('KRB Gunung Api 2023'), findsOneWidget);
        expect(find.text('Peta dari PVMBG, tahun 2023'), findsOneWidget);
        expect(find.textContaining('Terbit'), findsOneWidget);
        expect(find.textContaining('Diambil JAGA'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('controlled-krb-raster')),
          findsOneWidget,
        );

        // Verify layer ordering: KRB overlay appears BEFORE MarkerLayer in FlutterMap.children
        final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
        final krbIndex = map.children.indexWhere(
          (w) => w.key == const ValueKey('map-krb-overlay-layer'),
        );
        final markerIndex = map.children.indexWhere((w) => w is MarkerLayer);
        expect(krbIndex, greaterThanOrEqualTo(0));
        expect(markerIndex, greaterThan(krbIndex));

        final overlayOpacity = tester.widget<Opacity>(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
        );
        expect(overlayOpacity.opacity, krbOverlayOpacity);

        // Legend sheet renders layer name, active attribution, and verified legend item
        await tester.tap(
          find.byKey(const ValueKey('map-krb-open-legend-button')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('KRB Gunung Api 2023'), findsWidgets);
        expect(find.text('Peta dari PVMBG, tahun 2023'), findsWidgets);
        expect(find.text('KRB III (Terverifikasi uji)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('legend-krb-unverified-note')),
          findsNothing,
        );
        final swatchBox = tester.widget<Container>(
          find.byKey(const ValueKey('legend-krb-swatch-0')),
        );
        final decoration = swatchBox.decoration! as BoxDecoration;
        expect(decoration.color, swatch.withValues(alpha: krbOverlayOpacity));
      },
    );

    testWidgets(
      'Loading, stale, error, and offline states fail soft without breaking markers, preserve status in list mode, and hide active swatches on failure',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        // 1. Loading
        await tester.pumpWidget(
          _wrapMap(
            controller: controller,
            krbConfig: const KrbOverlayConfig(state: KrbLayerState.loading),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('layer-krb-chip')));
        await tester.pump();
        expect(find.text('Memuat peta KRB'), findsOneWidget);
        expect(find.byType(MarkerLayer), findsOneWidget);

        // 2. Stale
        await tester.pumpWidget(
          _wrapMap(
            controller: controller,
            krbConfig: KrbOverlayConfig(
              state: KrbLayerState.stale,
              deliveryContractVerified: true,
              publishedAtUtc: DateTime.utc(2023, 6, 1, 0, 0),
              fetchedAtUtc: DateTime.utc(2026, 12, 10, 2, 0),
              legendItems: const [
                KrbLegendItem(
                  label: 'KRB II',
                  description: 'Zona uji',
                  swatchColor: Color(0xFFD97706),
                ),
              ],
              overlayLayerBuilder: (_) => const SizedBox.expand(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Peta KRB dari data tersimpan'), findsOneWidget);
        expect(find.textContaining('Terbit'), findsOneWidget);
        expect(find.textContaining('Diambil JAGA'), findsOneWidget);

        // 3. Error with verified legend still hides active legend classes and surfaces errorDetail
        await tester.pumpWidget(
          _wrapMap(
            controller: controller,
            krbConfig: KrbOverlayConfig(
              state: KrbLayerState.error,
              deliveryContractVerified: true,
              legendItems: const [
                KrbLegendItem(
                  label: 'KRB III',
                  description: 'Zona uji',
                  swatchColor: Color(0xFFB91C1C),
                ),
              ],
              overlayLayerBuilder: (_) => const SizedBox.expand(),
              errorDetail: 'Layanan peta sedang bermasalah.',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Peta KRB gagal dimuat'), findsOneWidget);
        expect(
          find.textContaining('Layanan peta sedang bermasalah.'),
          findsOneWidget,
        );
        expect(find.byType(MarkerLayer), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey('map-krb-open-legend-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('legend-krb-inactive-note')),
          findsOneWidget,
        );
        expect(find.text('Peta dari PVMBG, tahun 2023'), findsNothing);
        expect(find.text('KRB III'), findsNothing);
        Navigator.of(tester.element(find.text('Legenda Peta'))).pop();
        await tester.pumpAndSettle();

        // 4. Offline + switch to location list fallback preserves KRB banner and list
        await tester.pumpWidget(
          _wrapMap(
            controller: controller,
            krbConfig: const KrbOverlayConfig(state: KrbLayerState.offline),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tidak ada koneksi internet'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('map-krb-status-banner')),
          findsOneWidget,
        );
        expect(find.text('Tidak ada koneksi internet'), findsOneWidget);
        expect(
          find.text('Lokasi belum diverifikasi untuk penggunaan lapangan'),
          findsWidgets,
        );
      },
    );

    test('timestampLine rejects non-UTC DateTime inputs in debug/test', () {
      final nonUtc = KrbOverlayConfig(
        publishedAtUtc: DateTime(2026, 12, 11, 7, 0),
      );
      expect(() => nonUtc.timestampLine, throwsAssertionError);
    });

    for (final isDark in [false, true]) {
      testWidgets(
        'Responsive QA at 320dp with 200% text scaling (dark=$isDark) has zero overflow',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            _wrapMap(
              controller: controller,
              theme: isDark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();

          final mapListScroll = find.byType(Scrollable).first;
          final krbChip = find.byKey(const ValueKey('layer-krb-chip'));
          await tester.scrollUntilVisible(
            krbChip,
            120,
            scrollable: mapListScroll,
          );
          await tester.ensureVisible(krbChip);
          await tester.pumpAndSettle();
          await tester.tap(krbChip);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final legendBtn = find.byKey(
            const ValueKey('map-krb-open-legend-button'),
          );
          await tester.scrollUntilVisible(
            legendBtn,
            120,
            scrollable: mapListScroll,
          );
          await tester.ensureVisible(legendBtn);
          await tester.pumpAndSettle();
          await tester.tap(legendBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('legend-krb-section')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    test(
      'AppConfig.fromEnvironment defaults OSM tiles ON while HttpJagaRepository fetches KRB legend PNG from backend WMS proxy',
      () async {
        FlutterSecureStorage.setMockInitialValues(<String, String>{});
        final envCfg = AppConfig.fromEnvironment();
        expect(envCfg.enableOnlineMapTiles, isTrue);

        final okAdapter = _WmsMockAdapter();
        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.test/'))
          ..httpClientAdapter = okAdapter;
        final client = ApiClient(dio);
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final repo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: AuthSessionClient(
            api: AuthApi(client),
            store: SessionStore(InMemorySecretStore()),
            deviceKeys: DeviceKeyManager(InMemorySecretStore()),
          ),
        );
        addTearDown(repo.dispose);

        expect(
          repo.krbWmsProxyBaseUrl,
          'https://jaga.example.test/api/v1/public/geohazard/map-layer/wms?',
        );
        final res = await repo.fetchKrbLegendGraphic();
        expect(res, isA<AppSuccess<Uint8List>>());
        expect((res as AppSuccess<Uint8List>).data, _valid1x1Png);
        expect(
          okAdapter.requestedUris.single.queryParameters['request'],
          'GetLegendGraphic',
        );
        expect(
          okAdapter.requestedUris.single.queryParameters['layer'],
          'pmbgi:KRB_GA_2023_KSP',
        );

        final failDio = Dio(BaseOptions(baseUrl: 'https://jaga.example.test'))
          ..httpClientAdapter = _WmsMockAdapter(failUpstream: true);
        final failClient = ApiClient(failDio);
        final failDb = JagaDatabase(NativeDatabase.memory());
        addTearDown(failDb.close);
        final failRepo = HttpJagaRepository(
          client: failClient,
          database: failDb,
          sessionClient: AuthSessionClient(
            api: AuthApi(failClient),
            store: SessionStore(InMemorySecretStore()),
            deviceKeys: DeviceKeyManager(InMemorySecretStore()),
          ),
        );
        addTearDown(failRepo.dispose);
        final errRes = await failRepo.fetchKrbLegendGraphic();
        expect(errRes, isA<AppError<Uint8List>>());
        expect(errRes.failureOrNull?.kind, AppFailureKind.unavailable);
      },
    );

    testWidgets(
      'Backend WMS proxy KRB layer mounts WMSTileLayerOptions and genuine GetLegendGraphic PNG when available, and fails closed on 503',
      (tester) async {
        // 1. Live proxy available -> renders WMS TileLayer + real GetLegendGraphic PNG
        final okRepo = _LiveKrbProxyStubRepo();
        addTearDown(okRepo.dispose);
        final okCtrl = AppController(repository: okRepo);
        addTearDown(okCtrl.dispose);

        await tester.pumpWidget(_wrapMap(controller: okCtrl));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('layer-krb-chip')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('map-krb-banner-ready')),
          findsOneWidget,
        );
        expect(find.text('Peta KRB ditampilkan'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
          findsOneWidget,
        );
        final tileLayer = tester.widget<TileLayer>(
          find.descendant(
            of: find.byKey(const ValueKey('map-krb-overlay-layer')),
            matching: find.byType(TileLayer),
          ),
        );
        expect(tileLayer.wmsOptions, isNotNull);
        expect(
          tileLayer.wmsOptions!.baseUrl,
          'http://127.0.0.1:18081/api/v1/public/geohazard/map-layer/wms?',
        );
        expect(tileLayer.wmsOptions!.layers, const ['pmbgi:KRB_GA_2023_KSP']);
        expect(tileLayer.wmsOptions!.version, '1.1.1');
        expect(tileLayer.wmsOptions!.otherParameters['tiled'], 'true');

        await tester.tap(
          find.byKey(const ValueKey('map-krb-open-legend-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('legend-krb-graphic')),
          findsOneWidget,
        );

        // Close bottom sheet before testing 503 failure case
        Navigator.of(
          tester.element(find.byKey(const ValueKey('legend-krb-graphic'))),
        ).pop();
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 2. Backend returns 503 -> fail-closed error banner, no overlay, markers intact
        final errRepo = _LiveKrbProxyStubRepo(
          legendResult: AppError<Uint8List>(
            const AppFailure(
              kind: AppFailureKind.unavailable,
              code: 'NOT_READY',
              userMessage: 'Layanan lapisan KRB PVMBG belum merespons.',
            ),
          ),
        );
        addTearDown(errRepo.dispose);
        final errCtrl = AppController(repository: errRepo);
        addTearDown(errCtrl.dispose);

        await tester.pumpWidget(_wrapMap(controller: errCtrl));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('layer-krb-chip')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('map-krb-banner-error')),
          findsOneWidget,
        );
        expect(find.text('Peta KRB gagal dimuat'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-krb-overlay-layer')),
          findsNothing,
        );
        expect(find.byType(MarkerLayer), findsOneWidget);
      },
    );

    testWidgets(
      'Plain-language sanitization cleans synthetic_fixture & (Simulasi), and keeps map + KRB layer usable when online tiles + WMS proxy are active without volcano coords yet',
      (tester) async {
        expect(displaySiteName('Posko A (Simulasi)'), 'Posko A');
        expect(
          displaySourceText('synthetic_fixture'),
          'Data belum diverifikasi',
        );

        final repo = _LiveKrbProxyStubRepo(emptyUnverifiedPublic: true);
        addTearDown(repo.dispose);
        final controller = AppController(
          repository: repo,
          enableOnlineMapTiles: true,
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(_wrapMap(controller: controller));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('interactive-flutter-map-container')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('layer-krb-chip')), findsOneWidget);
        expect(
          find.text(
            'Data gunung api resmi dan koordinat posko belum tersedia. Peta dasar dan area rawan tetap dapat dibuka.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();

        expect(find.text('Posko A'), findsOneWidget);
        expect(find.textContaining('(Simulasi)'), findsNothing);
        expect(find.textContaining('synthetic_fixture'), findsNothing);
        expect(find.text('Data belum diverifikasi'), findsOneWidget);
      },
    );
  });
}
