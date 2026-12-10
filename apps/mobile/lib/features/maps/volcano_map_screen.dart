import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// Interactive map foundation (WBS 3.14 & WBS 3.18 foundation) using `flutter_map`.
///
/// Safety invariants:
/// - Renders ONLY verified coordinates (`coordsVerified && lat/lon != null`).
/// - Never fabricates safe radius circles, hazard polygons, or GPS connectors.
/// - Degrades gracefully to neutral coordinate grid + accessible List Fallback
///   when tiles fail or offline mode is active (no bulk OSM tile caching).
/// - Preserves persistent `SIMULASI` badge, ODbL attribution when online tiles
///   are active, and `JAGA bukan kanal peringatan resmi PVMBG.`.
class VolcanoMapScreen extends StatefulWidget {
  const VolcanoMapScreen({
    super.key,
    required this.controller,
    this.isOperational = false,
  });

  final AppController controller;
  final bool isOperational;

  @override
  State<VolcanoMapScreen> createState() => _VolcanoMapScreenState();
}

class _VolcanoMapScreenState extends State<VolcanoMapScreen> {
  final MapController _mapController = MapController();

  bool _showListFallback = false;
  bool _tileLoadFailed = false;
  bool _showVolcanoLayer = true;
  bool _showShelterLayer = true;
  bool _showAssemblyLayer = true;
  String? _selectedSiteId;
  String? _selectedVolcanoId;

  static const LatLng _fallbackCenter = LatLng(-7.58, 110.44);

  String _capacityText(SiteView site) {
    if (site.capacity == null) return 'Kapasitas belum diketahui';
    return 'Kapasitas ${site.capacity} orang';
  }

  String _asOfText(SiteView site) {
    if (site.reviewedAtUtc == null) return 'Waktu tinjau belum tersedia';
    return 'Tinjau ${formatUtcTimestamp(site.reviewedAtUtc!)}';
  }

  LatLng _computeInitialCenter(
    List<VolcanoView> volcanoes,
    List<SiteView> sites,
  ) {
    for (final s in sites) {
      if (s.coordsVerified && s.latitude != null && s.longitude != null) {
        return LatLng(s.latitude!, s.longitude!);
      }
    }
    for (final v in volcanoes) {
      if (v.coordsVerified && v.latitude != null && v.longitude != null) {
        return LatLng(v.latitude!, v.longitude!);
      }
    }
    return _fallbackCenter;
  }

  void _zoomBy(double delta) {
    final camera = _mapController.camera;
    final nextZoom = (camera.zoom + delta).clamp(8.0, 17.0);
    _mapController.move(camera.center, nextZoom);
  }

  void _recenter(LatLng target) {
    _mapController.move(target, 11.8);
  }

  void _openLegend(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Legenda Peta', style: tt.titleLarge),
                const SizedBox(height: 14),
                Text(
                  'Geologi',
                  style: tt.labelLarge?.copyWith(color: c.primary),
                ),
                const SizedBox(height: 8),
                _LegendRow(
                  icon: Icons.landscape_outlined,
                  color: c.primary,
                  title: 'Gunung api',
                  detail:
                      'Menampilkan status verbatim bila tersedia. Jarak garis lurus bukan radius aman.',
                ),
                const SizedBox(height: 6),
                Text(
                  'Fasilitas Terverifikasi',
                  style: tt.labelLarge?.copyWith(color: c.primary),
                ),
                const SizedBox(height: 8),
                _LegendRow(
                  icon: Icons.home_outlined,
                  color: c.primary,
                  title: 'Posko pengungsian',
                  detail:
                      'Fasilitas terverifikasi petugas. Kapasitas kosong tidak diasumsikan 0.',
                ),
                _LegendRow(
                  icon: Icons.groups_outlined,
                  color: c.infoText,
                  title: 'Titik kumpul',
                  detail:
                      'Lokasi berkumpul wilayah, bukan jaminan rute aman otomatis.',
                ),
                _LegendRow(
                  icon: Icons.monitor_heart_outlined,
                  color: c.textSecondary,
                  title: 'Fasilitas kesehatan & koordinasi',
                  detail: 'Ditampilkan hanya jika koordinat terverifikasi.',
                ),
                const SizedBox(height: 8),
                Text(jagaOfficialDisclaimer, style: tt.bodySmall),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final sites = widget.controller.publicSites;
    final volcanoes = widget.controller.publicVolcanoes;

    final verifiedVolcanoes = volcanoes
        .where(
          (v) => v.coordsVerified && v.latitude != null && v.longitude != null,
        )
        .toList(growable: false);
    final verifiedSites = sites
        .where(
          (s) => s.coordsVerified && s.latitude != null && s.longitude != null,
        )
        .toList(growable: false);
    final hasUnverifiedCoords =
        verifiedVolcanoes.length < volcanoes.length ||
        verifiedSites.length < sites.length;

    final selectedSite =
        sites.where((s) => s.id == _selectedSiteId).firstOrNull ??
        (_selectedVolcanoId == null && sites.isNotEmpty ? sites.first : null);
    final selectedVolcano = _selectedVolcanoId == null
        ? null
        : volcanoes.where((v) => v.id == _selectedVolcanoId).firstOrNull;
    final primaryVolcano = volcanoes.isNotEmpty ? volcanoes.first : null;
    final initialCenter = _computeInitialCenter(
      verifiedVolcanoes,
      verifiedSites,
    );
    final useOnlineTiles =
        widget.controller.enableOnlineMapTiles && !_tileLoadFailed;

    final markers = <Marker>[
      if (_showVolcanoLayer)
        for (final v in verifiedVolcanoes)
          Marker(
            point: LatLng(v.latitude!, v.longitude!),
            width: 170,
            height: 44,
            child: GestureDetector(
              key: ValueKey('map-volcano-marker-${v.id}'),
              onTap: () => setState(() {
                _selectedVolcanoId = v.id;
                _selectedSiteId = null;
              }),
              child: _MapPinChip(
                icon: Icons.landscape_outlined,
                label: v.name,
                selected: selectedVolcano?.id == v.id,
                accentColor: c.primary,
              ),
            ),
          ),
      for (final s in verifiedSites)
        if ((s.kind == SiteKind.shelter && _showShelterLayer) ||
            (s.kind == SiteKind.assembly && _showAssemblyLayer) ||
            (s.kind != SiteKind.shelter && s.kind != SiteKind.assembly))
          Marker(
            point: LatLng(s.latitude!, s.longitude!),
            width: 185,
            height: 44,
            child: GestureDetector(
              key: ValueKey('map-site-marker-${s.id}'),
              onTap: () => setState(() {
                _selectedSiteId = s.id;
                _selectedVolcanoId = null;
              }),
              child: _MapPinChip(
                icon: s.kind == SiteKind.shelter
                    ? Icons.home_outlined
                    : s.kind == SiteKind.assembly
                    ? Icons.groups_outlined
                    : Icons.location_on_outlined,
                label: s.name,
                selected: selectedSite?.id == s.id,
                accentColor: s.kind == SiteKind.assembly
                    ? c.infoText
                    : c.primary,
              ),
            ),
          ),
    ];

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 104),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.controller.isFixtureMode) ...[
              const JagaSimulationBanner(compact: true),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isOperational
                            ? 'Peta Operasional'
                            : 'Peta Gunung Api',
                        style: tt.headlineMedium,
                      ),
                      Text(
                        primaryVolcano?.name ?? 'Lokasi gunung api dan posko',
                        style: tt.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton.outlined(
                  key: const ValueKey('map-legend-button'),
                  tooltip: 'Legenda peta',
                  onPressed: () => _openLegend(context),
                  icon: const Icon(Icons.layers_outlined),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  key: const ValueKey('map-view-toggle'),
                  tooltip: _showListFallback
                      ? 'Tampilkan peta interaktif'
                      : 'Tampilkan daftar lokasi',
                  onPressed: () =>
                      setState(() => _showListFallback = !_showListFallback),
                  icon: Icon(
                    _showListFallback
                        ? Icons.map_outlined
                        : Icons.format_list_bulleted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!_showListFallback) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      key: const ValueKey('layer-volcano-chip'),
                      label: const Text('Gunung api'),
                      selected: _showVolcanoLayer,
                      onSelected: (v) => setState(() => _showVolcanoLayer = v),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      key: const ValueKey('layer-shelter-chip'),
                      label: const Text('Posko'),
                      selected: _showShelterLayer,
                      onSelected: (v) => setState(() => _showShelterLayer = v),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      key: const ValueKey('layer-assembly-chip'),
                      label: const Text('Titik kumpul'),
                      selected: _showAssemblyLayer,
                      onSelected: (v) => setState(() => _showAssemblyLayer = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (hasUnverifiedCoords) ...[
              Container(
                key: const ValueKey('map-unverified-coords-notice'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.neutralTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.borderHairline),
                ),
                child: Text(
                  'Sebagian lokasi belum memiliki koordinat terverifikasi. Buka tampilan daftar untuk melihat semua entri.',
                  style: tt.bodySmall,
                ),
              ),
            ],
            if (_showListFallback)
              Expanded(
                child: ListView.separated(
                  itemCount: sites.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final site = sites[index];
                    return JagaSectionCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              JagaStatusDot(
                                label: siteStatusLabel(site.status),
                                color: c.primary,
                              ),
                              Text(_asOfText(site), style: tt.bodySmall),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(site.name, style: tt.titleMedium),
                          const SizedBox(height: 2),
                          Text(siteKindLabel(site.kind), style: tt.bodyMedium),
                          const SizedBox(height: 8),
                          Text(
                            '${_capacityText(site)}. ${site.sourceLabel}.',
                            style: tt.bodySmall,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              )
            else ...[
              Expanded(
                child: Container(
                  key: const ValueKey('interactive-flutter-map-container'),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: c.borderHairline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCenter: initialCenter,
                          initialZoom: 11.8,
                          minZoom: 8.0,
                          maxZoom: 17.0,
                          backgroundColor: c.surfaceSecondary,
                        ),
                        children: [
                          if (useOnlineTiles)
                            TileLayer(
                              urlTemplate:
                                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'id.jaga.jaga_mobile',
                              maxNativeZoom: 17,
                              errorTileCallback: (_, _, _) {
                                if (!_tileLoadFailed && mounted) {
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted && !_tileLoadFailed) {
                                      setState(() => _tileLoadFailed = true);
                                    }
                                  });
                                }
                              },
                            ),
                          // v0.6 extension slot: verified corridor PolylineLayer
                          // (WBS 3.18) plugs directly underneath MarkerLayer.
                          MarkerLayer(markers: markers),
                        ],
                      ),
                      if (!useOnlineTiles)
                        Positioned(
                          top: 10,
                          left: 10,
                          right: 64,
                          child: Container(
                            key: const ValueKey('map-offline-fallback-badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: c.card.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: c.borderHairline),
                            ),
                            child: Text(
                              'Peta dasar offline · Menampilkan koordinat terverifikasi',
                              style: tt.bodySmall,
                            ),
                          ),
                        ),
                      Positioned(
                        right: 10,
                        top: 10,
                        child: Column(
                          children: [
                            _MapControlButton(
                              key: const ValueKey('map-zoom-in'),
                              tooltip: 'Perbesar peta',
                              icon: Icons.add,
                              onTap: () => _zoomBy(1.0),
                            ),
                            const SizedBox(height: 6),
                            _MapControlButton(
                              key: const ValueKey('map-zoom-out'),
                              tooltip: 'Perkecil peta',
                              icon: Icons.remove,
                              onTap: () => _zoomBy(-1.0),
                            ),
                            const SizedBox(height: 6),
                            _MapControlButton(
                              key: const ValueKey('map-recenter'),
                              tooltip: 'Pusatkan peta',
                              icon: Icons.my_location_outlined,
                              onTap: () => _recenter(initialCenter),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 10,
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: c.card.withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            useOnlineTiles
                                ? '© OpenStreetMap contributors · Titik terverifikasi'
                                : 'Koordinat terverifikasi · Tanpa radius aman buatan',
                            style: tt.bodySmall?.copyWith(fontSize: 11),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (selectedVolcano != null) ...[
                const SizedBox(height: 12),
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      JagaStatusDot(
                        label: selectedVolcano.dataMode == DataMode.fixture
                            ? 'Gunung api · SIMULASI'
                            : 'Gunung api',
                        color: c.primary,
                      ),
                      const SizedBox(height: 6),
                      Text(selectedVolcano.name, style: tt.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        'Status aktivitas: ${selectedVolcano.latestLevelRaw ?? "Tidak tersedia pada data ini"}',
                        style: tt.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(jagaOfficialDisclaimer, style: tt.bodySmall),
                    ],
                  ),
                ),
              ] else if (selectedSite != null) ...[
                const SizedBox(height: 12),
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          JagaStatusDot(
                            label: siteStatusLabel(selectedSite.status),
                            color: c.primary,
                          ),
                          Text(_asOfText(selectedSite), style: tt.bodySmall),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(selectedSite.name, style: tt.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        widget.isOperational
                            ? 'Terverifikasi ${selectedSite.observedOccupancy ?? 0} warga. ${_capacityText(selectedSite)}.'
                            : '${siteKindLabel(selectedSite.kind)}. ${_capacityText(selectedSite)}.',
                        style: tt.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(selectedSite.sourceLabel, style: tt.bodySmall),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _MapPinChip extends StatelessWidget {
  const _MapPinChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accentColor,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accentColor : c.card.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accentColor : c.borderControl,
            width: selected ? 1.5 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.14),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? c.primaryOnColor : accentColor,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelMedium?.copyWith(
                  color: selected ? c.primaryOnColor : c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapControlButton extends StatelessWidget {
  const _MapControlButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Material(
      color: c.card.withValues(alpha: 0.95),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.borderHairline),
      ),
      child: IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: onTap,
        icon: Icon(icon, size: 20, color: c.textPrimary),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: tt.labelLarge),
                Text(detail, style: tt.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
