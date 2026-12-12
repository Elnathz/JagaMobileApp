import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/maps/krb_overlay_ui.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:material_ui/material_ui.dart';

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
  });
}
