import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/jaga_tokens.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// Mandatory disclaimer for KRB hazard zone overlays (Issue #18 / PRD v0.6 FR25).
const String krbOfficialDisclaimer =
    'Peta ini tidak menunjukkan kondisi erupsi saat ini atau menjamin jalur evakuasi aman.';

/// Opacity shared between the map raster overlay and the legend swatches so
/// rendered map colors match the legend preview.
const double krbOverlayOpacity = 0.62;

/// Supported presentation states for the PVMBG KRB overlay layer.
enum KrbLayerState { unavailable, loading, ready, stale, error, offline }

/// Verified official KRB legend entry. Never fabricate synthetic KRB classes or
/// colors when the official PVMBG legend has not been verified (Gate G15).
@immutable
class KrbLegendItem {
  const KrbLegendItem({
    required this.label,
    required this.description,
    required this.swatchColor,
  });

  final String label;
  final String description;
  final Color swatchColor;
}

/// UI presentation configuration for the PVMBG KRB map overlay (`pmbgi:KRB_GA_2023_KSP`).
///
/// Architectural boundaries (Issue #18):
/// - Widgets never perform direct HTTP/WMS requests to MAGMA/PVMBG.
/// - Live raster rendering remains fail-closed until `deliveryContractVerified`
///   is true AND verified official `legendItems` are supplied.
/// - `publishedAtUtc` (source publication time) is kept distinct from
///   `fetchedAtUtc` (JAGA retrieval time).
@immutable
class KrbOverlayConfig {
  const KrbOverlayConfig({
    this.layerId = 'pmbgi:KRB_GA_2023_KSP',
    this.title = 'Kawasan Rawan Bencana Gunung Api',
    this.attribution = 'PVMBG',
    this.dataYear = '2023',
    this.state = KrbLayerState.unavailable,
    this.deliveryContractVerified = false,
    this.publishedAtUtc,
    this.fetchedAtUtc,
    this.legendItems = const <KrbLegendItem>[],
    this.legendGraphicBytes,
    this.overlayLayerBuilder,
    this.errorDetail,
  });

  /// Safe pre-G15 default: live tiles disabled, no fabricated polygons/legend.
  static const KrbOverlayConfig unverifiedDefault = KrbOverlayConfig();

  final String layerId;
  final String title;
  final String attribution;
  final String dataYear;
  final KrbLayerState state;
  final bool deliveryContractVerified;
  final DateTime? publishedAtUtc;
  final DateTime? fetchedAtUtc;
  final List<KrbLegendItem> legendItems;
  final Uint8List? legendGraphicBytes;

  /// Optional transparent raster layer builder supplied only after G15 and
  /// backend delivery contract approval. Rendered strictly above basemap and
  /// strictly below JAGA markers/polylines.
  final Widget Function(BuildContext context)? overlayLayerBuilder;
  final String? errorDetail;

  bool get hasVerifiedLegend =>
      legendItems.isNotEmpty ||
      (legendGraphicBytes != null && legendGraphicBytes!.isNotEmpty);

  /// Fail-closed check: never render raster overlay if delivery contract or
  /// official legend/metadata is missing, or when offline/error/unavailable.
  bool get canRenderOverlay =>
      deliveryContractVerified &&
      hasVerifiedLegend &&
      overlayLayerBuilder != null &&
      (state == KrbLayerState.ready || state == KrbLayerState.stale);

  String get attributionLine => 'Peta dari $attribution, tahun $dataYear';

  String get referenceLine =>
      'Mengacu pada peta KRB $attribution tahun $dataYear (belum ditampilkan)';

  String? get timestampLine {
    final parts = <String>[];
    if (publishedAtUtc != null) {
      assert(publishedAtUtc!.isUtc, 'publishedAtUtc must be UTC');
      parts.add('Terbit ${formatUtcTimestamp(publishedAtUtc!)}');
    }
    if (fetchedAtUtc != null) {
      assert(fetchedAtUtc!.isUtc, 'fetchedAtUtc must be UTC');
      parts.add('Diambil JAGA ${formatUtcTimestamp(fetchedAtUtc!)}');
    }
    if (parts.isEmpty) return null;
    return parts.join(' · ');
  }
}

/// Status, attribution, and disclaimer panel shown when the user enables the
/// KRB overlay toggle on [VolcanoMapScreen].
class KrbOverlayStatusBanner extends StatelessWidget {
  const KrbOverlayStatusBanner({
    super.key,
    required this.config,
    required this.onOpenLegend,
  });

  final KrbOverlayConfig config;
  final VoidCallback onOpenLegend;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    final ({String title, String message, Color accent, Color background})
    status = _resolveStatus(c);

    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('map-krb-status-banner'),
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: status.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: status.accent.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (config.state == KrbLayerState.loading) ...[
                  if (MediaQuery.disableAnimationsOf(context))
                    Icon(
                      Icons.hourglass_top_outlined,
                      size: 16,
                      color: status.accent,
                    )
                  else
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: status.accent,
                      ),
                    ),
                  const SizedBox(width: 8),
                ] else ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: status.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    status.title,
                    style: tt.labelLarge?.copyWith(color: status.accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              status.message,
              style: tt.bodySmall?.copyWith(color: c.textPrimary),
            ),
            if (config.canRenderOverlay) ...[
              const SizedBox(height: 6),
              Text(
                'Lapisan: ${config.title}',
                style: tt.bodySmall?.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(config.attributionLine, style: tt.bodySmall),
              if (config.timestampLine case final time?)
                Text(time, style: tt.bodySmall),
              Text(krbOfficialDisclaimer, style: tt.bodySmall),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('map-krb-open-legend-button'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onOpenLegend,
                icon: const Icon(Icons.info_outline, size: 16),
                label: const Text('Lihat legenda'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  ({String title, String message, Color accent, Color background})
  _resolveStatus(JagaColors c) {
    if (config.state == KrbLayerState.loading) {
      return (
        title: 'Memuat peta KRB',
        message: 'Lokasi gunung api dan posko tetap bisa dilihat.',
        accent: c.infoText,
        background: c.infoTint,
      );
    }
    if (config.state == KrbLayerState.offline) {
      return (
        title: 'Tidak ada koneksi internet',
        message: 'Peta KRB belum bisa dibuka. Daftar lokasi tetap tersedia.',
        accent: c.warningText,
        background: c.warningTint,
      );
    }
    if (config.state == KrbLayerState.error) {
      final detail = config.errorDetail?.trim();
      final fallback = 'Kamu masih bisa melihat lokasi di peta atau daftar.';
      return (
        title: 'Peta KRB gagal dimuat',
        message: (detail != null && detail.isNotEmpty)
            ? '$detail $fallback'
            : fallback,
        accent: c.dangerText,
        background: c.dangerTint,
      );
    }
    if (!config.deliveryContractVerified ||
        config.state == KrbLayerState.unavailable) {
      return (
        title: 'Peta area rawan belum tersedia',
        message:
            'Area di sekitar gunung api yang bisa terdampak abu, lahar, atau bahaya lain.',
        accent: c.neutralText,
        background: c.neutralTint,
      );
    }
    if (!config.hasVerifiedLegend) {
      return (
        title: 'Legenda KRB belum tersedia',
        message: 'Peta KRB belum bisa ditampilkan tanpa legenda resmi.',
        accent: c.warningText,
        background: c.warningTint,
      );
    }
    if (config.overlayLayerBuilder == null) {
      return (
        title: 'Peta KRB belum bisa ditampilkan',
        message:
            'Kontrak dan legenda sudah tersedia, tetapi lapisan peta belum siap.',
        accent: c.warningText,
        background: c.warningTint,
      );
    }
    if (config.state == KrbLayerState.stale) {
      return (
        title: 'Peta KRB dari data tersimpan',
        message: 'Pembaruan belum diterima. Periksa tanggal terbitnya.',
        accent: c.warningText,
        background: c.warningTint,
      );
    }
    return (
      title: 'Peta KRB ditampilkan',
      message: 'Lihat legenda untuk memahami warna pada peta.',
      accent: c.infoText,
      background: c.infoTint,
    );
  }
}

/// Section rendered inside the Map Legend bottom sheet for the PVMBG KRB layer.
class KrbLegendSection extends StatelessWidget {
  const KrbLegendSection({super.key, required this.config});

  final KrbOverlayConfig config;

  String _inactiveNote() {
    return switch (config.state) {
      KrbLayerState.loading =>
        'Peta KRB sedang dimuat. Kelas warna tampil setelah lapisan siap.',
      KrbLayerState.offline =>
        'Tidak ada koneksi internet, sehingga peta dan kelas KRB belum ditampilkan.',
      KrbLayerState.error =>
        'Peta KRB gagal dimuat, sehingga kelas KRB tidak ditampilkan.',
      _ =>
        'Lapisan peta KRB belum siap ditampilkan meski data rujukan tersedia.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return Column(
      key: const ValueKey('legend-krb-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Text(
          'Kawasan Rawan Bencana (KRB)',
          style: tt.labelLarge?.copyWith(color: c.primary),
        ),
        const SizedBox(height: 6),
        Text(
          'Area di sekitar gunung api yang bisa terdampak abu, lahar, atau bahaya lain saat gunung beraktivitas.',
          style: tt.bodySmall,
        ),
        const SizedBox(height: 4),
        if (config.canRenderOverlay) ...[
          Text(
            'Lapisan: ${config.title}',
            style: tt.bodySmall?.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(config.attributionLine, style: tt.bodySmall),
          if (config.timestampLine != null) ...[
            const SizedBox(height: 2),
            Text(config.timestampLine!, style: tt.bodySmall),
          ],
        ] else
          Text(config.referenceLine, style: tt.bodySmall),
        const SizedBox(height: 8),
        if (!config.deliveryContractVerified || !config.hasVerifiedLegend)
          Container(
            key: const ValueKey('legend-krb-unverified-note'),
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.neutralTint,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderHairline),
            ),
            child: Text(
              'Legenda resmi belum tersedia di JAGA.',
              style: tt.bodySmall?.copyWith(color: c.textPrimary),
            ),
          )
        else if (!config.canRenderOverlay)
          Container(
            key: const ValueKey('legend-krb-inactive-note'),
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.neutralTint,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderHairline),
            ),
            child: Text(
              _inactiveNote(),
              style: tt.bodySmall?.copyWith(color: c.textPrimary),
            ),
          )
        else ...[
          if (config.legendGraphicBytes != null &&
              config.legendGraphicBytes!.isNotEmpty)
            Container(
              key: const ValueKey('legend-krb-graphic'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.neutralTint,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.borderHairline),
              ),
              child: Image.memory(
                config.legendGraphicBytes!,
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
                errorBuilder: (context, error, stackTrace) => Text(
                  'Gambar legenda KRB tidak dapat ditampilkan.',
                  style: tt.bodySmall,
                ),
              ),
            ),
          for (var i = 0; i < config.legendItems.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    key: ValueKey('legend-krb-swatch-$i'),
                    width: 18,
                    height: 18,
                    margin: const EdgeInsets.only(top: 2),
                    decoration: BoxDecoration(
                      color: config.legendItems[i].swatchColor.withValues(
                        alpha: krbOverlayOpacity,
                      ),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: config.legendItems[i].swatchColor,
                        width: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(config.legendItems[i].label, style: tt.labelLarge),
                        Text(
                          config.legendItems[i].description,
                          style: tt.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 6),
        Text(
          krbOfficialDisclaimer,
          style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}
