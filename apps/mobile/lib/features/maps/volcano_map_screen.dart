import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/app_result.dart';
import '../../core/maps/geo_math.dart';
import '../../core/maps/position_source.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../roads/road_report_screen.dart';
import 'corridor_route_sheet.dart';
import 'krb_overlay_ui.dart';

/// Interactive map foundation (WBS 3.14 & WBS 3.18 foundation) using `flutter_map`.
///
/// Safety invariants:
/// - Renders ONLY verified coordinates (`coordsVerified && lat/lon != null`).
/// - Never fabricates safe radius circles, hazard polygons, or GPS connectors.
/// - Shows a neutral coordinate grid without tiles, or a list without verified points.
/// - Keeps loaded tiles on partial failure and offers the location list.
/// - Preserves persistent `SIMULASI` badge, ODbL attribution when online tiles
///   are active, and `JAGA bukan kanal peringatan resmi PVMBG.`.
class VolcanoMapScreen extends StatefulWidget {
  const VolcanoMapScreen({
    super.key,
    required this.controller,
    this.isOperational = false,
    this.krbOverlayConfig = KrbOverlayConfig.unverifiedDefault,
  });

  final AppController controller;
  final bool isOperational;
  final KrbOverlayConfig krbOverlayConfig;

  @override
  State<VolcanoMapScreen> createState() => _VolcanoMapScreenState();
}

class _VolcanoMapScreenState extends State<VolcanoMapScreen> {
  final MapController _mapController = MapController();

  bool _showListFallback = false;
  bool _hasTileError = false;
  bool _tileErrorScheduled = false;
  bool _showVolcanoLayer = true;
  bool _showShelterLayer = true;
  bool _showAssemblyLayer = true;
  bool _showKrbLayer = false;
  bool _isLoadingKrb = false;
  KrbOverlayConfig? _liveKrbConfig;
  String? _liveKrbProxyUrl;
  bool _isLocating = false;
  bool _mapReady = false;
  GeoFixResult? _lastLocationResult;
  String? _selectedSiteId;
  String? _selectedVolcanoId;

  static const LatLng _fallbackCenter = LatLng(-7.58, 110.44);

  @override
  void initState() {
    super.initState();
    _selectedVolcanoId = widget.controller.preferredVolcanoId;
  }

  @override
  void didUpdateWidget(covariant VolcanoMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.krbOverlayConfig != widget.krbOverlayConfig) {
      _liveKrbConfig = null;
      _liveKrbProxyUrl = null;
      _isLoadingKrb = false;
    }
  }

  bool get _hasCustomKrbConfig =>
      !identical(widget.krbOverlayConfig, KrbOverlayConfig.unverifiedDefault);

  KrbOverlayConfig get _effectiveKrbConfig {
    if (_hasCustomKrbConfig) return widget.krbOverlayConfig;
    final proxyUrl = widget.controller.krbWmsProxyBaseUrl;
    if (proxyUrl == null) return widget.krbOverlayConfig;
    if (_liveKrbProxyUrl != proxyUrl) return widget.krbOverlayConfig;
    return _liveKrbConfig ?? widget.krbOverlayConfig;
  }

  Future<void> _loadLiveKrbOverlay() async {
    final proxyUrl = widget.controller.krbWmsProxyBaseUrl;
    if (_isLoadingKrb || proxyUrl == null || _hasCustomKrbConfig) return;
    setState(() {
      _isLoadingKrb = true;
      _liveKrbProxyUrl = proxyUrl;
      _liveKrbConfig = const KrbOverlayConfig(
        attribution: 'Badan Geologi, PVMBG',
        state: KrbLayerState.loading,
      );
    });
    final res = await widget.controller.fetchKrbLegendGraphic();
    if (!mounted) return;
    setState(() {
      _isLoadingKrb = false;
      _liveKrbProxyUrl = proxyUrl;
      switch (res) {
        case AppSuccess<Uint8List>(:final data):
          _liveKrbConfig = KrbOverlayConfig(
            attribution: 'Badan Geologi, PVMBG',
            state: KrbLayerState.ready,
            deliveryContractVerified: true,
            fetchedAtUtc: DateTime.now().toUtc(),
            legendGraphicBytes: data,
            overlayLayerBuilder: (_) => _KrbWmsOverlayLayer(baseUrl: proxyUrl),
          );
        case AppError<Uint8List>(:final failure):
          _liveKrbConfig = KrbOverlayConfig(
            attribution: 'Badan Geologi, PVMBG',
            state: failure.kind == AppFailureKind.offline
                ? KrbLayerState.offline
                : KrbLayerState.error,
            errorDetail: failure.userMessage,
          );
      }
    });
  }

  String _capacityText(SiteView site) {
    if (site.capacity == null) return 'Kapasitas belum diketahui';
    return 'Kapasitas ${site.capacity} orang';
  }

  String _siteDetail(SiteView site) {
    final occupancy = site.observedOccupancy;
    if (!widget.isOperational) return _capacityText(site);
    final detail = occupancy == null
        ? 'Jumlah warga terverifikasi belum diisi'
        : 'Terverifikasi $occupancy warga';
    return '$detail\n${_capacityText(site)}';
  }

  void _onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (_hasTileError || _tileErrorScheduled) return;
    _tileErrorScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tileErrorScheduled = false;
      if (mounted && !_showListFallback) setState(() => _hasTileError = true);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _toggleView() {
    setState(() {
      _showListFallback = !_showListFallback;
      _hasTileError = false;
    });
  }

  Future<void> _requestLocationOnce() async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      final result = await widget.controller.requestOneShotLocation();
      if (!mounted) return;
      final nearest = widget.controller.selectNearestVolcano(result);
      setState(() {
        _lastLocationResult = result;
        if (nearest != null) {
          _selectedVolcanoId = nearest.id;
          _selectedSiteId = null;
        }
      });
      if (nearest != null && !_showListFallback && _mapReady) {
        _mapController.move(
          LatLng(nearest.latitude!, nearest.longitude!),
          11.8,
        );
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  String _locationFallbackMessage(GeoFixStatus status) => switch (status) {
    GeoFixStatus.permissionDenied || GeoFixStatus.permissionDeniedForever =>
      'Izin lokasi ditolak. Pilih titik posko atau wilayah secara manual pada daftar/peta.',
    GeoFixStatus.serviceDisabled =>
      'Layanan GPS perangkat nonaktif. Gunakan pemilihan titik manual.',
    GeoFixStatus.timeout =>
      'Waktu pencarian lokasi habis. Gunakan pemilihan titik manual.',
    GeoFixStatus.failed =>
      'Lokasi sementara tidak tersedia. Gunakan pemilihan titik manual.',
    GeoFixStatus.available => '',
  };

  String? _transientDistanceLine(double? targetLat, double? targetLon) {
    final res = _lastLocationResult;
    if (res == null || !res.hasFix || targetLat == null || targetLon == null) {
      return null;
    }
    final fix = res.fix!;
    final meters = haversineMeters(
      fromLatitude: fix.latitude,
      fromLongitude: fix.longitude,
      toLatitude: targetLat,
      toLongitude: targetLon,
    );
    return 'Jarak garis lurus ~${formatDistanceMeters(meters)} '
        '· akurasi ±${fix.accuracyMeters.round()} m '
        '· ${formatUtcTimestamp(fix.capturedAtUtc)} '
        '(bukan radius aman · lokasi tidak disimpan)';
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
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
    final nextZoom = (camera.zoom + delta).clamp(4.5, 17.0);
    _mapController.move(camera.center, nextZoom);
  }

  void _recenter(LatLng target) {
    _mapController.move(target, 11.8);
  }

  VolcanoView? _resolveFocusVolcano(
    List<VolcanoView> verifiedVolcanoes,
    List<SiteView> verifiedSites,
  ) {
    if (verifiedVolcanoes.isEmpty) return null;
    final preferred = verifiedVolcanoes
        .where((v) => v.id == widget.controller.preferredVolcanoId)
        .firstOrNull;
    if (preferred != null) return preferred;
    final fix = _lastLocationResult?.fix;
    if (fix != null) {
      VolcanoView? nearest;
      double bestMeters = double.infinity;
      for (final v in verifiedVolcanoes) {
        final m = haversineMeters(
          fromLatitude: fix.latitude,
          fromLongitude: fix.longitude,
          toLatitude: v.latitude!,
          toLongitude: v.longitude!,
        );
        if (m < bestMeters) {
          bestMeters = m;
          nearest = v;
        }
      }
      if (nearest != null) return nearest;
    }
    final activeOpVolcanoId = widget.controller.activeOperation?.volcanoId;
    if (activeOpVolcanoId != null) {
      for (final v in verifiedVolcanoes) {
        if (v.id == activeOpVolcanoId) return v;
      }
    }
    if (verifiedSites.isNotEmpty) {
      final anchor = verifiedSites.first;
      VolcanoView? nearest;
      double bestMeters = double.infinity;
      for (final v in verifiedVolcanoes) {
        final m = haversineMeters(
          fromLatitude: anchor.latitude!,
          fromLongitude: anchor.longitude!,
          toLatitude: v.latitude!,
          toLongitude: v.longitude!,
        );
        if (m < bestMeters) {
          bestMeters = m;
          nearest = v;
        }
      }
      if (nearest != null) return nearest;
    }
    return verifiedVolcanoes.first;
  }

  Future<void> _openCreateSiteSheet(
    BuildContext context,
    LatLng defaultCoord,
  ) async {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final labelCtrl = TextEditingController();
    final capCtrl = TextEditingController(text: '50');
    final latCtrl = TextEditingController(
      text: defaultCoord.latitude.toStringAsFixed(5),
    );
    final lonCtrl = TextEditingController(
      text: defaultCoord.longitude.toStringAsFixed(5),
    );
    var kind = SiteKind.shelter;
    var status = SiteStatus.open;
    var publicVisible = true;
    String? modalError;
    var submitting = false;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tambah Posko atau Titik Kumpul',
                      style: tt.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Titik baru akan langsung tampil di peta operasional dan daftar posko setelah disimpan.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey('create-site-label-input'),
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama lokasi',
                        hintText: 'Contoh: Posko SDN 02 Tanjungreka',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Jenis lokasi', style: tt.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in const [
                          (SiteKind.shelter, 'Posko pengungsian'),
                          (SiteKind.assembly, 'Titik kumpul'),
                          (SiteKind.health, 'Fasilitas kesehatan'),
                          (SiteKind.coordination, 'Pos koordinasi'),
                        ])
                          ChoiceChip(
                            label: Text(item.$2),
                            selected: kind == item.$1,
                            onSelected: (_) =>
                                setModalState(() => kind = item.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('Status operasional', style: tt.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in const [
                          (SiteStatus.open, 'Terbuka'),
                          (SiteStatus.limited, 'Terbatas'),
                          (SiteStatus.closed, 'Tutup'),
                        ])
                          ChoiceChip(
                            label: Text(item.$2),
                            selected: status == item.$1,
                            onSelected: (_) =>
                                setModalState(() => status = item.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('create-site-capacity-input'),
                      controller: capCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Perkiraan kapasitas (orang, opsional)',
                        hintText: 'Contoh: 80',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: latCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Lintang (Lat)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: lonCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Bujur (Lon)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Tampilkan di peta publik'),
                      subtitle: const Text(
                        'Warga dan pengunjung bisa melihat posisi posko ini di peta.',
                      ),
                      value: publicVisible,
                      onChanged: (v) => setModalState(() => publicVisible = v),
                    ),
                    if (modalError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        modalError!,
                        style: tt.bodySmall?.copyWith(color: c.dangerText),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const ValueKey('create-site-submit-button'),
                        onPressed: submitting
                            ? null
                            : () async {
                                final lat = double.tryParse(
                                  latCtrl.text.trim(),
                                );
                                final lon = double.tryParse(
                                  lonCtrl.text.trim(),
                                );
                                if (lat == null || lon == null) {
                                  setModalState(
                                    () => modalError =
                                        'Koordinat lintang dan bujur harus berupa angka yang valid.',
                                  );
                                  return;
                                }
                                final capText = capCtrl.text.trim();
                                final cap = capText.isEmpty
                                    ? null
                                    : int.tryParse(capText);
                                setModalState(() {
                                  submitting = true;
                                  modalError = null;
                                });
                                final res = await widget.controller.createSite(
                                  label: labelCtrl.text,
                                  kind: kind,
                                  status: status,
                                  capacity: cap,
                                  latitude: lat,
                                  longitude: lon,
                                  coordsVerified: true,
                                  publicVisible: publicVisible,
                                );
                                if (!sheetCtx.mounted) return;
                                if (res == null) {
                                  setModalState(() {
                                    submitting = false;
                                    modalError =
                                        widget.controller.lastError ??
                                        'Gagal menyimpan posko baru.';
                                  });
                                  return;
                                }
                                Navigator.of(sheetCtx).pop(true);
                              },
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: Text(
                          submitting ? 'Menyimpan...' : 'Simpan posko di peta',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    labelCtrl.dispose();
    capCtrl.dispose();
    latCtrl.dispose();
    lonCtrl.dispose();
    if (created == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Posko baru tersimpan dan tampil di peta.'),
        ),
      );
    }
  }

  void _openRoutePlanner(BuildContext context, {String? destinationSiteId}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.9,
        child: CorridorRouteSheet(
          controller: widget.controller,
          initialDestinationSiteId: destinationSiteId,
        ),
      ),
    );
  }

  Future<void> _checkAreaAtMapCenter() async {
    final center = _mapController.camera.center;
    final result = widget.controller.checkVolcanicPoint(
      center.latitude,
      center.longitude,
    );
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(24),
        child: FutureBuilder(
          future: result,
          builder: (context, snapshot) {
            final point = snapshot.data;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kawasan rawan gunung api',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                if (snapshot.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Memeriksa data PVMBG',
                  )
                else if (point == null)
                  const Text(
                    'Data untuk titik ini belum bisa diambil. Coba lagi saat tersambung.',
                  )
                else ...[
                  if (point.area case final area?) Text(area),
                  if (point.volcano case final volcano?) Text(volcano),
                  Text(
                    point.advice ??
                        'Data kawasan gunung api tidak tercantum untuk titik ini.',
                  ),
                  const Text('Sumber: MAGMA Indonesia, PVMBG'),
                ],
                const SizedBox(height: 10),
                const Text(jagaOfficialDisclaimer),
              ],
            );
          },
        ),
      ),
    );
  }

  String? _levelFor(VolcanoView v) {
    if (v.latestLevelRaw != null && v.latestLevelRaw!.isNotEmpty) {
      return v.latestLevelRaw;
    }
    for (final r in widget.controller.currentReports) {
      if (r.volcanoId == v.id) return r.levelRaw;
    }
    return null;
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
            child: SizedBox(
              width: double.infinity,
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
                        'Lihat status resmi jika tersedia. Jarak ke gunung bukan ukuran keamanan.',
                  ),
                  for (final lvl in const [
                    'Level I (Normal)',
                    'Level II (Waspada)',
                    'Level III (Siaga)',
                    'Level IV (Awas)',
                    'Status belum tersedia',
                  ])
                    _LegendRow(
                      icon: Icons.landscape_outlined,
                      color: volcanoLevelPalette(c, lvl).$2,
                      title: lvl,
                      detail:
                          'Warna ikon gunung mengikuti tingkat aktivitas resmi.',
                    ),
                  KrbLegendSection(config: _effectiveKrbConfig),
                  const SizedBox(height: 10),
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
                  _LegendRow(
                    icon: Icons.route_outlined,
                    color: c.primary,
                    title: 'Koridor akses jalan terdaftar',
                    detail:
                        'Biru ditinjau dapat dilalui, kuning terbatas/perlu tinjau, merah ditutup petugas. Bukan jaminan keselamatan.',
                  ),
                  const SizedBox(height: 8),
                  Text(jagaOfficialDisclaimer, style: tt.bodySmall),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = context.jaga;
        final tt = Theme.of(context).textTheme;
        final sites = widget.controller.publicSites;
        final volcanoes = widget.controller.publicVolcanoes;
        final roadGraph = widget.controller.roadGraph;
        final pendingRoadCount =
            roadGraph?.observations
                .where((report) => report.state == RoadReportState.pending)
                .length ??
            0;

        Widget buildRoadAccessCard() {
          final segments = roadGraph?.segments ?? const <RoadSegmentView>[];
          return JagaSectionCard(
            key: const ValueKey('map-road-conditions-card'),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Kondisi Akses Jalan Koridor', style: tt.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Rute berdasarkan koridor terdaftar, bukan jaminan keselamatan.',
                  style: tt.bodySmall,
                ),
                if (segments.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (final seg in segments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${seg.label} (${seg.lengthM} m)',
                            style: tt.bodyMedium,
                          ),
                          const SizedBox(height: 4),
                          RoadStatusChip(status: seg.status),
                        ],
                      ),
                    ),
                ] else ...[
                  const SizedBox(height: 6),
                  Text(
                    'Data koridor akses jalan belum dimuat pada sesi ini.',
                    style: tt.bodySmall,
                  ),
                ],
                if (pendingRoadCount > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    '$pendingRoadCount laporan jalan menunggu verifikasi petugas.',
                    style: tt.bodySmall?.copyWith(color: c.warningText),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      key: const ValueKey('map-open-route-planner-button'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _openRoutePlanner(
                        context,
                        destinationSiteId: _selectedSiteId,
                      ),
                      icon: const Icon(Icons.alt_route, size: 18),
                      label: const Text('Rute koridor ke posko'),
                    ),
                    OutlinedButton(
                      key: const ValueKey('map-open-road-reports-button'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        jagaPageRoute<void>(
                          context,
                          RoadConditionsScreen(controller: widget.controller),
                        ),
                      ),
                      child: Text(
                        widget.controller.canVerifyRoadReports
                            ? 'Verifikasi akses jalan'
                            : widget.controller.isAuthenticated
                            ? 'Laporkan & pantau jalan'
                            : 'Lihat status jalan',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        final verifiedVolcanoes = volcanoes
            .where(
              (v) =>
                  v.coordsVerified && v.latitude != null && v.longitude != null,
            )
            .toList(growable: false);
        final verifiedSites = sites
            .where(
              (s) =>
                  s.coordsVerified && s.latitude != null && s.longitude != null,
            )
            .toList(growable: false);
        final hasUnverifiedCoords =
            verifiedVolcanoes.length < volcanoes.length ||
            verifiedSites.length < sites.length;

        final visibleSites = verifiedSites.where(
          (site) => switch (site.kind) {
            SiteKind.shelter => _showShelterLayer,
            SiteKind.assembly => _showAssemblyLayer,
            _ => true,
          },
        );
        final selectedVolcano = _showVolcanoLayer
            ? verifiedVolcanoes
                  .where((v) => v.id == _selectedVolcanoId)
                  .firstOrNull
            : null;
        final selectedSite = selectedVolcano == null
            ? visibleSites.where((s) => s.id == _selectedSiteId).firstOrNull ??
                  visibleSites.firstOrNull
            : null;
        final focusVolcano = _resolveFocusVolcano(
          verifiedVolcanoes,
          verifiedSites,
        );
        final primaryVolcano =
            focusVolcano ?? (volcanoes.isNotEmpty ? volcanoes.first : null);
        final initialCenter = _computeInitialCenter(
          focusVolcano != null ? [focusVolcano] : verifiedVolcanoes,
          verifiedSites,
        );
        final points = [
          for (final site in verifiedSites)
            LatLng(site.latitude!, site.longitude!),
          for (final volcano in verifiedVolcanoes)
            LatLng(volcano.latitude!, volcano.longitude!),
        ];
        // Build local focus bounds so 69 Indonesia-wide volcanoes never pull
        // the map camera into the geographic center of Kalimantan.
        final focusPoints = <LatLng>[
          for (final site in verifiedSites)
            LatLng(site.latitude!, site.longitude!),
          if (verifiedSites.isNotEmpty)
            for (final volcano in verifiedVolcanoes)
              if (haversineMeters(
                    fromLatitude: verifiedSites.first.latitude!,
                    fromLongitude: verifiedSites.first.longitude!,
                    toLatitude: volcano.latitude!,
                    toLongitude: volcano.longitude!,
                  ) <=
                  80000)
                LatLng(volcano.latitude!, volcano.longitude!)
              else if (focusVolcano != null)
                LatLng(focusVolcano.latitude!, focusVolcano.longitude!),
        ];
        final useOnlineTiles = widget.controller.enableOnlineMapTiles;
        final canRenderRemoteOverlayCanvas =
            useOnlineTiles && widget.controller.krbWmsProxyBaseUrl != null;
        final canShowMap = points.isNotEmpty || canRenderRemoteOverlayCanvas;
        final showList = !canShowMap || _showListFallback;
        final cameraFit = focusPoints.length > 1
            ? CameraFit.bounds(
                bounds: LatLngBounds.fromPoints(focusPoints),
                padding: const EdgeInsets.fromLTRB(56, 44, 64, 48),
                maxZoom: 12.2,
              )
            : null;

        final roadPolylines = <Polyline>[
          if (roadGraph != null)
            for (final seg in roadGraph.segments)
              Polyline(
                points: [
                  for (final pt in seg.geometry)
                    LatLng(pt.latitude, pt.longitude),
                ],
                strokeWidth: seg.status == RoadRestrictionStatus.closed
                    ? 4.5
                    : 3.5,
                color: switch (seg.status) {
                  RoadRestrictionStatus.closed => c.dangerText,
                  RoadRestrictionStatus.limited ||
                  RoadRestrictionStatus.unknown => c.warningText,
                  RoadRestrictionStatus.openReviewed => c.primary,
                  null => c.neutralText,
                },
                pattern:
                    (seg.status == RoadRestrictionStatus.limited ||
                        seg.status == RoadRestrictionStatus.unknown)
                    ? StrokePattern.dashed(segments: const <double>[8, 6])
                    : const StrokePattern.solid(),
              ),
          if (widget.controller.hasDisplayableRoute)
            Polyline(
              points: [
                for (final pt in widget.controller.activeRoute!.geometry)
                  LatLng(pt.latitude, pt.longitude),
              ],
              strokeWidth: 6.5,
              color: c.primary,
              borderStrokeWidth: 2.0,
              borderColor: c.card,
            )
          else if (widget.controller.routeInvalidated &&
              widget.controller.activeRoute != null &&
              widget.controller.activeRoute!.geometry.length >= 2)
            Polyline(
              points: [
                for (final pt in widget.controller.activeRoute!.geometry)
                  LatLng(pt.latitude, pt.longitude),
              ],
              strokeWidth: 4.5,
              color: c.warningText,
              borderStrokeWidth: 1.5,
              borderColor: c.card,
              pattern: StrokePattern.dashed(segments: const <double>[8, 6]),
            ),
        ];

        final markers = <Marker>[
          if (roadGraph != null)
            for (final segment in roadGraph.segments)
              if (segment.geometry.isNotEmpty &&
                  roadGraph.observations.any(
                    (report) => report.segmentId == segment.segmentId,
                  ))
                Marker(
                  point: LatLng(
                    segment.geometry[segment.geometry.length ~/ 2].latitude,
                    segment.geometry[segment.geometry.length ~/ 2].longitude,
                  ),
                  width: 48,
                  height: 48,
                  child: IconButton.filledTonal(
                    tooltip: 'Laporan jalan di ${segment.label}',
                    icon: Icon(Icons.report_outlined, color: c.warningText),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      useSafeArea: true,
                      builder: (sheetContext) => ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(20),
                        children: [
                          Text(segment.label, style: tt.titleLarge),
                          for (final report in roadGraph.observations.where(
                            (report) => report.segmentId == segment.segmentId,
                          ))
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'Dilaporkan: ${report.category.label}',
                              ),
                              subtitle: Text(
                                '${roadReportStateLabel(report.state)} · ${formatUtcTimestamp(report.observedAtUtc)}',
                              ),
                            ),
                          TextButton(
                            onPressed: () {
                              Navigator.pop(sheetContext);
                              Navigator.of(context).push(
                                jagaPageRoute<void>(
                                  context,
                                  RoadConditionsScreen(
                                    controller: widget.controller,
                                  ),
                                ),
                              );
                            },
                            child: const Text('Buka laporan jalan'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          if (_showVolcanoLayer)
            for (final v in verifiedVolcanoes)
              Marker(
                point: LatLng(v.latitude!, v.longitude!),
                width: 170,
                height: 44,
                child: GestureDetector(
                  key: ValueKey('map-volcano-marker-${v.id}'),
                  onTap: () {
                    widget.controller.selectVolcano(v.id);
                    setState(() {
                      _selectedVolcanoId = v.id;
                      _selectedSiteId = null;
                    });
                  },
                  child: _MapPinChip(
                    icon: Icons.landscape_outlined,
                    label: switch (volcanoLevelRank(_levelFor(v))) {
                      1 => '${v.name} · I',
                      2 => '${v.name} · II',
                      3 => '${v.name} · III',
                      4 => '${v.name} · IV',
                      _ => v.name,
                    },
                    selected: selectedVolcano?.id == v.id,
                    accentColor: volcanoLevelPalette(c, _levelFor(v)).$2,
                  ),
                ),
              ),
          for (final s in visibleSites)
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
                  label: displaySiteName(s.name),
                  selected: selectedSite?.id == s.id,
                  accentColor: s.kind == SiteKind.assembly
                      ? c.infoText
                      : c.primary,
                ),
              ),
            ),
          if (_lastLocationResult?.hasFix == true)
            Marker(
              point: LatLng(
                _lastLocationResult!.fix!.latitude,
                _lastLocationResult!.fix!.longitude,
              ),
              width: 120,
              height: 40,
              child: _MapPinChip(
                icon: Icons.my_location,
                label: 'Lokasi Anda',
                selected: true,
                accentColor: c.infoText,
              ),
            ),
        ];

        final header = <Widget>[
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
                key: const ValueKey('map-locate-once-button'),
                tooltip: 'Gunakan lokasi sekali',
                onPressed: _isLocating ? null : _requestLocationOnce,
                icon: const Icon(Icons.gps_fixed_outlined),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                key: const ValueKey('map-legend-button'),
                tooltip: 'Legenda peta',
                onPressed: () => _openLegend(context),
                icon: const Icon(Icons.layers_outlined),
              ),
              if (canShowMap) ...[
                const SizedBox(width: 8),
                IconButton.outlined(
                  key: const ValueKey('map-view-toggle'),
                  tooltip: showList
                      ? 'Tampilkan peta interaktif'
                      : 'Tampilkan daftar lokasi',
                  onPressed: _toggleView,
                  icon: Icon(
                    showList ? Icons.map_outlined : Icons.format_list_bulleted,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (!canShowMap) ...[
            Text(
              'Belum ada koordinat terverifikasi untuk ditampilkan di peta.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 10),
          ] else if (points.isEmpty) ...[
            Text(
              'Data gunung api resmi dan koordinat posko belum tersedia. Peta dasar dan area rawan tetap dapat dibuka.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 10),
          ],
          if (!showList) ...[
            Text('Lapisan Peta', style: tt.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  key: const ValueKey('layer-volcano-chip'),
                  label: const Text('Gunung api'),
                  selected: _showVolcanoLayer,
                  onSelected: (v) => setState(() => _showVolcanoLayer = v),
                ),
                FilterChip(
                  key: const ValueKey('layer-shelter-chip'),
                  label: const Text('Posko'),
                  selected: _showShelterLayer,
                  onSelected: (v) => setState(() => _showShelterLayer = v),
                ),
                FilterChip(
                  key: const ValueKey('layer-assembly-chip'),
                  label: const Text('Titik kumpul'),
                  selected: _showAssemblyLayer,
                  onSelected: (v) => setState(() => _showAssemblyLayer = v),
                ),
                FilterChip(
                  key: const ValueKey('layer-krb-chip'),
                  avatar: Icon(
                    Icons.layers_outlined,
                    size: 16,
                    color: _showKrbLayer ? c.primary : c.textSecondary,
                  ),
                  tooltip: 'Area yang bisa terdampak aktivitas gunung api',
                  label: const Text('Area rawan'),
                  selected: _showKrbLayer,
                  onSelected: (v) {
                    setState(() => _showKrbLayer = v);
                    if (v &&
                        !_hasCustomKrbConfig &&
                        widget.controller.krbWmsProxyBaseUrl != null) {
                      unawaited(_loadLiveKrbOverlay());
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            key: const ValueKey('map-krb-banner-slot'),
            width: double.infinity,
            child: JagaAnimatedSwitcher(
              child: _showKrbLayer
                  ? KrbOverlayStatusBanner(
                      key: ValueKey(
                        'map-krb-banner-${_effectiveKrbConfig.state.name}',
                      ),
                      config: _effectiveKrbConfig,
                      onOpenLegend: () => _openLegend(context),
                    )
                  : const SizedBox.shrink(
                      key: ValueKey('map-krb-banner-empty'),
                    ),
            ),
          ),
          if (_showKrbLayer &&
              !_showListFallback &&
              _mapReady &&
              widget.controller.canCheckVolcanicPoint)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _checkAreaAtMapCenter,
                icon: const Icon(Icons.location_searching),
                label: const Text('Cek kawasan di tengah peta'),
              ),
            ),
          if (_lastLocationResult != null) ...[
            if (_lastLocationResult!.fallbackToManualSelection)
              Container(
                key: const ValueKey('map-gps-fallback-banner'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.warningTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.warningText.withValues(alpha: 0.4),
                  ),
                ),
                child: JagaStatusDot(
                  label: _locationFallbackMessage(_lastLocationResult!.status),
                  color: c.warningText,
                ),
              )
            else
              Container(
                key: const ValueKey('map-gps-fix-banner'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.infoTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.infoText.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    JagaStatusDot(
                      label:
                          _transientDistanceLine(
                            selectedSite?.latitude ?? primaryVolcano?.latitude,
                            selectedSite?.longitude ??
                                primaryVolcano?.longitude,
                          ) ??
                          'Lokasi sementara dibaca sekali '
                              '· akurasi ±${_lastLocationResult!.fix!.accuracyMeters.round()} m '
                              '· ${formatUtcTimestamp(_lastLocationResult!.fix!.capturedAtUtc)} '
                              '(tidak disimpan atau dilacak).',
                      color: c.infoText,
                    ),
                    if (focusVolcano != null &&
                        focusVolcano.latitude != null &&
                        focusVolcano.longitude != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Gunung terdekat: ${focusVolcano.name} (~${(haversineMeters(fromLatitude: _lastLocationResult!.fix!.latitude, fromLongitude: _lastLocationResult!.fix!.longitude, toLatitude: focusVolcano.latitude!, toLongitude: focusVolcano.longitude!) / 1000).toStringAsFixed(1)} km)',
                            style: tt.labelSmall?.copyWith(
                              color: c.infoText,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          ActionChip(
                            label: const Text('Arahkan ke gunung'),
                            onPressed: () {
                              setState(() {
                                _selectedVolcanoId = focusVolcano.id;
                                _selectedSiteId = null;
                              });
                              _mapController.move(
                                LatLng(
                                  focusVolcano.latitude!,
                                  focusVolcano.longitude!,
                                ),
                                11.2,
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
          ],
          if (hasUnverifiedCoords) ...[
            Container(
              key: const ValueKey('map-unverified-coords-notice'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: c.neutralTint,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.borderHairline),
              ),
              child: Text(
                showList
                    ? 'Sebagian lokasi belum memiliki koordinat terverifikasi.'
                    : 'Sebagian lokasi belum memiliki koordinat terverifikasi. Buka tampilan daftar untuk melihat semua entri.',
                style: tt.bodySmall,
              ),
            ),
          ],
        ];
        const padding = EdgeInsets.fromLTRB(20, 12, 20, 28);
        if (showList) {
          return SafeArea(
            bottom: false,
            child: ListView.separated(
              padding: padding,
              itemCount: volcanoes.length + sites.length + 3,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, listIndex) {
                if (listIndex == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: header,
                  );
                }
                final index = listIndex - 1;
                if (index == volcanoes.length + sites.length) {
                  return buildRoadAccessCard();
                }
                if (index == volcanoes.length + sites.length + 1) {
                  return Text(jagaOfficialDisclaimer, style: tt.bodySmall);
                }
                if (index < volcanoes.length) {
                  final volcano = volcanoes[index];
                  return JagaSectionCard(
                    padding: const EdgeInsets.all(16),
                    child: Text(volcano.name, style: tt.titleMedium),
                  );
                }
                final site = sites[index - volcanoes.length];
                return JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      JagaStatusDot(
                        label: siteStatusLabel(site.status),
                        color: c.primary,
                      ),
                      Text(_asOfText(site), style: tt.bodySmall),
                      const SizedBox(height: 8),
                      Text(displaySiteName(site.name), style: tt.titleMedium),
                      const SizedBox(height: 2),
                      Text(siteKindLabel(site.kind), style: tt.bodyMedium),
                      const SizedBox(height: 8),
                      Text(_siteDetail(site), style: tt.bodyMedium),
                      const SizedBox(height: 6),
                      Text(
                        displaySourceText(site.sourceLabel),
                        style: tt.bodySmall,
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        }
        return SafeArea(
          bottom: false,
          child: ListView(
            padding: padding,
            children: [
              ...header,
              SizedBox(
                key: const ValueKey('map-canvas-slot'),
                height: 300,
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
                          onMapReady: () => setState(() => _mapReady = true),
                          initialCameraFit: cameraFit,
                          interactionOptions: const InteractionOptions(
                            flags:
                                InteractiveFlag.all & ~InteractiveFlag.rotate,
                          ),
                          minZoom: 4.5,
                          maxZoom: 17.0,
                          backgroundColor: c.surfaceSecondary,
                        ),
                        children: [
                          if (!useOnlineTiles || _hasTileError)
                            _CoordinateGrid(color: c.borderControl),
                          if (useOnlineTiles)
                            _OnlineBasemap(onTileError: _onTileError),
                          if (_showKrbLayer &&
                              _effectiveKrbConfig.canRenderOverlay)
                            Opacity(
                              key: const ValueKey('map-krb-overlay-layer'),
                              opacity: krbOverlayOpacity,
                              child: _effectiveKrbConfig.overlayLayerBuilder!(
                                context,
                              ),
                            ),
                          // v0.6 extension slot: verified corridor PolylineLayer
                          // plugs directly underneath MarkerLayer.
                          if (roadPolylines.isNotEmpty)
                            PolylineLayer(polylines: roadPolylines),
                          MarkerLayer(markers: markers),
                        ],
                      ),
                      if (_hasTileError)
                        Positioned(
                          top: 10,
                          left: 10,
                          right: 64,
                          child: Container(
                            key: const ValueKey('map-partial-tiles-notice'),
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
                              'Sebagian peta dasar gagal dimuat. Gunakan daftar lokasi bila peta tidak terbaca.',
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
                              onTap: () {
                                if (cameraFit != null) {
                                  _mapController.fitCamera(cameraFit);
                                } else {
                                  _recenter(initialCenter);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 10,
                        bottom: 10,
                        right: 10,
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
                                ? (_hasTileError
                                      ? '© OpenStreetMap contributors · Grid cadangan'
                                      : '© OpenStreetMap contributors')
                                : 'Tanpa peta dasar. Bukan untuk navigasi.',
                            style: tt.bodySmall?.copyWith(
                              fontSize: 11,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.controller.routeInvalidated) ...[
                const SizedBox(height: 12),
                RouteInvalidationBanner(
                  key: const ValueKey('route-invalidation-banner'),
                  isBusy: widget.controller.isCalculatingRoute,
                  onRecompute: () => widget.controller.recomputeActiveRoute(),
                ),
              ],
              if (widget.controller.activeRoute != null) ...[
                const SizedBox(height: 12),
                RouteCard(
                  key: const ValueKey('corridor-route-card'),
                  route: widget.controller.activeRoute!,
                  graph: roadGraph,
                  invalidated: widget.controller.routeInvalidated,
                ),
              ],
              if (widget.controller.canManageOperation) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('map-create-site-button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () {
                      LatLng center = initialCenter;
                      try {
                        center = _mapController.camera.center;
                      } catch (_) {}
                      _openCreateSiteSheet(context, center);
                    },
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: const Text('Tambah posko atau titik kumpul'),
                  ),
                ),
              ],
              if (visibleSites.length > 1) ...[
                const SizedBox(height: 12),
                Text('Daftar posko & titik kumpul', style: tt.labelLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final site in visibleSites)
                      ChoiceChip(
                        label: Text(displaySiteName(site.name)),
                        selected:
                            selectedVolcano == null &&
                            selectedSite?.id == site.id,
                        onSelected: (_) {
                          setState(() {
                            _selectedSiteId = site.id;
                            _selectedVolcanoId = null;
                          });
                          if (site.latitude != null && site.longitude != null) {
                            _mapController.move(
                              LatLng(site.latitude!, site.longitude!),
                              13.5,
                            );
                          }
                        },
                      ),
                  ],
                ),
              ],
              if (selectedVolcano != null) ...[
                const SizedBox(height: 12),
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      JagaStatusDot(
                        label:
                            _levelFor(selectedVolcano) ??
                            'Status belum tersedia',
                        color: volcanoLevelPalette(
                          c,
                          _levelFor(selectedVolcano),
                        ).$2,
                      ),
                      const SizedBox(height: 6),
                      Text(selectedVolcano.name, style: tt.titleMedium),
                      const SizedBox(height: 4),
                      if (selectedVolcano.dataMode == DataMode.live)
                        Text(
                          'Sumber: MAGMA Indonesia, PVMBG',
                          style: tt.bodySmall,
                        ),
                      if (selectedVolcano.activitySinceUtc case final since?)
                        Text(
                          'Status berlaku sejak ${formatUtcDateOnly(since)}',
                          style: tt.bodySmall,
                        ),
                      if (selectedVolcano.activityCheckedAtUtc != null)
                        Text(
                          volcanoActivityTime(selectedVolcano),
                          style: tt.bodySmall,
                        ),
                      if (widget.controller.currentReports
                              .where((r) => r.volcanoId == selectedVolcano.id)
                              .firstOrNull
                          case final report?) ...[
                        if (report.issuedAtUtc case final issued?)
                          Text(
                            'Laporan ${formatUtcDateOnly(issued)}',
                            style: tt.bodySmall,
                          ),
                        if (report.fetchedAtUtc case final fetched?)
                          Text(
                            'Data diambil ${formatUtcTimestamp(fetched)}',
                            style: tt.bodySmall,
                          ),
                        Text(
                          freshnessLabel(report.freshness),
                          style: tt.bodySmall,
                        ),
                      ],
                      if (_transientDistanceLine(
                            selectedVolcano.latitude,
                            selectedVolcano.longitude,
                          )
                          case final distLine?) ...[
                        const SizedBox(height: 4),
                        Text(
                          distLine,
                          style: tt.bodySmall?.copyWith(color: c.primary),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(jagaOfficialDisclaimer, style: tt.bodySmall),
                    ],
                  ),
                ),
              ] else if (selectedSite != null) ...[
                const SizedBox(height: 12),
                JagaSectionCard(
                  key: const ValueKey('map-selected-site-preview'),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: c.brandTint,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              selectedSite.kind == SiteKind.shelter
                                  ? Icons.home_work_outlined
                                  : selectedSite.kind == SiteKind.assembly
                                  ? Icons.groups_outlined
                                  : Icons.local_hospital_outlined,
                              color: c.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displaySiteName(selectedSite.name),
                                  style: tt.titleMedium,
                                ),
                                Text(
                                  siteKindLabel(selectedSite.kind),
                                  style: tt.bodySmall?.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: selectedSite.status == SiteStatus.open
                                  ? c.successTint
                                  : selectedSite.status == SiteStatus.limited
                                  ? c.warningTint
                                  : c.neutralTint,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              siteStatusLabel(selectedSite.status),
                              style: tt.labelSmall?.copyWith(
                                color: selectedSite.status == SiteStatus.open
                                    ? c.successText
                                    : selectedSite.status == SiteStatus.limited
                                    ? c.warningText
                                    : c.textSecondary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (selectedSite.capacity != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: c.neutralTint,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Kapasitas ${selectedSite.capacity} orang',
                                style: tt.labelSmall,
                              ),
                            ),
                          if (selectedSite.coordsVerified)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: c.infoTint,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Titik peta terverifikasi',
                                style: tt.labelSmall?.copyWith(
                                  color: c.infoText,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(_siteDetail(selectedSite), style: tt.bodyMedium),
                      if (_transientDistanceLine(
                            selectedSite.latitude,
                            selectedSite.longitude,
                          )
                          case final distLine?) ...[
                        const SizedBox(height: 4),
                        Text(
                          distLine,
                          style: tt.bodySmall?.copyWith(color: c.primary),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        displaySourceText(selectedSite.sourceLabel),
                        style: tt.bodySmall,
                      ),
                      Text(_asOfText(selectedSite), style: tt.bodySmall),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (roadGraph?.destinations.any(
                                (destination) =>
                                    destination.siteId == selectedSite.id &&
                                    destination.eligible,
                              ) ==
                              true)
                            FilledButton.icon(
                              key: const ValueKey('map-site-route-button'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(48, 44),
                              ),
                              onPressed: () => _openRoutePlanner(
                                context,
                                destinationSiteId: selectedSite.id,
                              ),
                              icon: const Icon(Icons.alt_route, size: 18),
                              label: const Text('Lihat rute'),
                            )
                          else
                            const Text(
                              'Rute menuju lokasi ini belum tersedia.',
                            ),
                          if (selectedSite.latitude != null &&
                              selectedSite.longitude != null)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 44),
                              ),
                              onPressed: () => _mapController.move(
                                LatLng(
                                  selectedSite.latitude!,
                                  selectedSite.longitude!,
                                ),
                                14.0,
                              ),
                              icon: const Icon(
                                Icons.center_focus_strong,
                                size: 18,
                              ),
                              label: const Text('Fokus di peta'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              buildRoadAccessCard(),
            ],
          ),
        );
      },
    );
  }
}

/// A latitude/longitude grid, not a depiction of terrain or access routes.
class _CoordinateGrid extends StatelessWidget {
  const _CoordinateGrid({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return IgnorePointer(
      child: CustomPaint(
        key: const ValueKey('map-coordinate-grid'),
        painter: _CoordinateGridPainter(camera, color),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CoordinateGridPainter extends CustomPainter {
  const _CoordinateGridPainter(this.camera, this.color);

  final MapCamera camera;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = camera.visibleBounds;
    final paint = Paint()..color = color.withValues(alpha: 0.45);
    final step = switch (camera.zoom) {
      < 10 => 0.5,
      < 12 => 0.1,
      < 14 => 0.02,
      < 16 => 0.005,
      _ => 0.001,
    };
    final west = bounds.west;
    final east = bounds.east < west ? bounds.east + 360 : bounds.east;
    for (var i = (west / step).ceil(); i <= (east / step).floor(); i++) {
      final x = camera.getOffsetFromOrigin(LatLng(0, i * step)).dx;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (
      var i = (bounds.south / step).ceil();
      i <= (bounds.north / step).floor();
      i++
    ) {
      final y = camera.getOffsetFromOrigin(LatLng(i * step, 0)).dy;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_CoordinateGridPainter oldDelegate) =>
      oldDelegate.camera != camera || oldDelegate.color != color;
}

class _OnlineBasemap extends StatefulWidget {
  const _OnlineBasemap({required this.onTileError});

  final ErrorTileCallBack onTileError;

  @override
  State<_OnlineBasemap> createState() => _OnlineBasemapState();
}

class _OnlineBasemapState extends State<_OnlineBasemap> {
  // Keep the provider stable across parent rebuilds. TileLayer owns disposal.
  late final _provider = NetworkTileProvider(
    cachingProvider: const DisabledMapCachingProvider(),
  );

  @override
  Widget build(BuildContext context) => TileLayer(
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    userAgentPackageName: 'id.jaga.jaga_mobile',
    maxNativeZoom: 17,
    tileProvider: _provider,
    errorTileCallback: widget.onTileError,
  );
}

class _KrbWmsOverlayLayer extends StatefulWidget {
  const _KrbWmsOverlayLayer({required this.baseUrl});

  final String baseUrl;

  @override
  State<_KrbWmsOverlayLayer> createState() => _KrbWmsOverlayLayerState();
}

class _KrbWmsOverlayLayerState extends State<_KrbWmsOverlayLayer> {
  late final _provider = NetworkTileProvider(
    cachingProvider: const DisabledMapCachingProvider(),
  );

  @override
  Widget build(BuildContext context) => TileLayer(
    wmsOptions: WMSTileLayerOptions(
      baseUrl: widget.baseUrl,
      layers: const ['pmbgi:KRB_GA_2023_KSP'],
      version: '1.1.1',
      format: 'image/png',
      transparent: true,
      otherParameters: const {'tiled': 'true'},
    ),
    retinaMode: false,
    userAgentPackageName: 'id.jaga.jaga_mobile',
    tileProvider: _provider,
  );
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
