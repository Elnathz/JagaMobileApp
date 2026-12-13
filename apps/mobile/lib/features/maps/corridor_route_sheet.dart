import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/maps/geo_math.dart';
import '../../core/maps/position_source.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../roads/road_report_screen.dart';

/// Explicit banner surfaced whenever a computed route is invalidated by a newer
/// graph snapshot, restriction change, destination closure, or expiry (`UI55`).
class RouteInvalidationBanner extends StatelessWidget {
  const RouteInvalidationBanner({
    super.key,
    required this.onRecompute,
    this.isBusy = false,
    this.reason,
    this.onDismiss,
    this.recomputeButtonKey = const ValueKey('route-recompute-button'),
  });

  final VoidCallback onRecompute;
  final VoidCallback? onDismiss;
  final bool isBusy;
  final String? reason;
  final Key recomputeButtonKey;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.warningTint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.warningText.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.route_outlined, size: 18, color: c.warningText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Rute sebelumnya tidak berlaku',
                  style: tt.titleSmall?.copyWith(color: c.warningText),
                ),
              ),
              if (onDismiss != null)
                IconButton(
                  tooltip: 'Tutup pemberitahuan rute',
                  onPressed: onDismiss,
                  icon: Icon(Icons.close, size: 18, color: c.warningText),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            reason ??
                'Status koridor atau tujuan berubah. Rute lama disembunyikan agar tidak dipakai sebagai acuan terkini.',
            style: tt.bodySmall?.copyWith(color: c.textPrimary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                key: recomputeButtonKey,
                onPressed: isBusy ? null : onRecompute,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(isBusy ? 'Menghitung...' : 'Hitung ulang rute'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shared corridor route card (`UI52` / `UI55`), matching D-001 Civic Cobalt and
/// enforcing no safety-guarantee or green-route claims.
class RouteCard extends StatelessWidget {
  const RouteCard({
    super.key,
    required this.route,
    required this.graph,
    this.invalidated = false,
  });

  final CorridorRouteView route;
  final RoadGraphSnapshotView? graph;
  final bool invalidated;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final currentSegments = <String, RoadSegmentView>{
      if (graph != null)
        for (final s in graph!.segments) s.segmentId: s,
    };
    final nodes = <String, RoadNodeView>{
      if (graph != null)
        for (final n in graph!.nodes) n.nodeId: n,
    };
    final destinations = <String, RoadDestinationView>{
      if (graph != null)
        for (final d in graph!.destinations) d.siteId: d,
    };

    final startLabel = nodes[route.startNodeId]?.label ?? route.startNodeId;
    final destLabel =
        destinations[route.destinationSiteId]?.label ?? route.destinationSiteId;

    final isAvailable =
        !invalidated && route.status == CorridorRouteStatus.available;
    final (
      IconData statusIcon,
      Color accent,
      Color tint,
      String statusTitle,
    ) = invalidated
        ? (
            Icons.history_toggle_off,
            c.warningText,
            c.warningTint,
            'Rute sebelumnya tidak berlaku',
          )
        : switch (route.status) {
            CorridorRouteStatus.available => (
              Icons.alt_route,
              c.primary,
              c.brandTint,
              route.status.label,
            ),
            CorridorRouteStatus.noRoute ||
            CorridorRouteStatus.outsideCoverage ||
            CorridorRouteStatus.destinationUnavailable => (
              Icons.directions_off_outlined,
              c.dangerText,
              c.dangerTint,
              route.status.label,
            ),
            CorridorRouteStatus.staleGraph ||
            CorridorRouteStatus.reviewRequired => (
              Icons.warning_amber_rounded,
              c.warningText,
              c.warningTint,
              route.status.label,
            ),
          };

    return JagaSectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.45)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, size: 16, color: accent),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    statusTitle,
                    softWrap: true,
                    style: tt.labelLarge?.copyWith(color: accent),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text('$startLabel ke $destLabel', style: tt.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Moda ${route.profile.label}'
            '${route.distanceMeters != null && isAvailable ? ' · Jarak koridor ${route.distanceMeters} m' : ''}',
            style: tt.bodyMedium,
          ),
          if (route.reason != null && route.reason!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(route.reason!, style: tt.bodySmall),
          ],
          if (!isAvailable) ...[
            const SizedBox(height: 8),
            Text(
              'Tidak ada rute yang memenuhi kondisi saat ini. Ikuti arahan petugas.',
              style: tt.bodySmall?.copyWith(color: c.dangerText),
            ),
          ] else if (route.edgeIds.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Tahapan ruas koridor terdaftar', style: tt.titleSmall),
            const SizedBox(height: 8),
            for (var i = 0; i < route.edgeIds.length; i++) ...[
              Builder(
                builder: (context) {
                  final segId = route.edgeIds[i];
                  final seg = currentSegments[segId];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.neutralTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.borderHairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}. ${seg?.label ?? 'Ruas terdaftar'}'
                            '${seg != null ? ' · ${seg.lengthM} m' : ''}',
                            style: tt.bodyMedium,
                          ),
                          const SizedBox(height: 4),
                          RoadStatusChip(status: seg?.status),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
          const SizedBox(height: 6),
          Text(
            'Pembaruan koridor ke-${route.graphVersion}, revisi ${route.routingRevision} · ${formatUtcTimestamp(route.computedAtUtc)} · ${displaySourceText(route.sourceRef)}',
            style: tt.bodySmall,
          ),
          if (route.validUntilUtc != null) ...[
            const SizedBox(height: 2),
            Text(
              'Berlaku s.d. ${formatUtcTimestamp(route.validUntilUtc!)}',
              style: tt.bodySmall,
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Rute berdasarkan koridor terdaftar, bukan jaminan keselamatan.',
            style: tt.bodySmall?.copyWith(color: c.warningText),
          ),
        ],
      ),
    );
  }
}

/// Interactive sheet for WBS 3.18 (`UI51`, `UI52`, `UI55`):
/// select verified start node (manual or annotated via one-shot GPS),
/// choose destination & travel profile, inspect ordered corridor detail, or recompute.
class CorridorRouteSheet extends StatefulWidget {
  const CorridorRouteSheet({
    super.key,
    required this.controller,
    this.initialDestinationSiteId,
  });

  final AppController controller;
  final String? initialDestinationSiteId;

  @override
  State<CorridorRouteSheet> createState() => _CorridorRouteSheetState();
}

class _CorridorRouteSheetState extends State<CorridorRouteSheet> {
  String? _startNodeId;
  String? _destSiteId;
  RoadTravelProfile _profile = RoadTravelProfile.walk;
  bool _locating = false;
  GeoFixResult? _gpsResult;

  @override
  void initState() {
    super.initState();
    final graph = widget.controller.roadGraph;
    final active = widget.controller.activeRoute;
    if (graph != null) {
      final manualNodes = graph.nodes.where((n) => n.manualStartAllowed);
      _startNodeId = active?.startNodeId ?? manualNodes.firstOrNull?.nodeId;
      final preferredDest = widget.initialDestinationSiteId;
      final matchingDest = preferredDest == null
          ? null
          : graph.destinations
                .where((d) => d.siteId == preferredDest)
                .firstOrNull;
      _destSiteId =
          matchingDest?.siteId ??
          active?.destinationSiteId ??
          graph.destinations.firstOrNull?.siteId;
      if (active != null) {
        _profile = active.profile;
      }
    }
  }

  Future<void> _locateOnce() async {
    if (_locating) return;
    setState(() => _locating = true);
    final res = await widget.controller.requestOneShotLocation();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _gpsResult = res;
    });
  }

  String _gpsMessage(GeoFixResult result) {
    if (!result.hasFix) {
      return switch (result.status) {
        GeoFixStatus.permissionDenied || GeoFixStatus.permissionDeniedForever =>
          'Tidak ada izin lokasi. Pilih titik awal manual dari daftar.',
        GeoFixStatus.serviceDisabled =>
          'Layanan lokasi perangkat nonaktif. Pilih titik awal manual dari daftar.',
        GeoFixStatus.timeout =>
          'Lokasi tidak merespons tepat waktu. Pilih titik awal manual.',
        _ => 'Lokasi GPS belum dapat dibaca. Pilih titik awal manual.',
      };
    }
    final fix = result.fix!;
    return 'Lokasi sementara dibaca (akurasi ±${fix.accuracyMeters.round()} m). Pilih titik awal koridor secara manual.';
  }

  String _nodeLabelWithDistance(RoadNodeView node) {
    final fix = _gpsResult?.fix;
    if (fix == null) return node.label;
    final roundedM = haversineMeters(
      fromLatitude: fix.latitude,
      fromLongitude: fix.longitude,
      toLatitude: node.latitude,
      toLongitude: node.longitude,
    ).round();
    return '${node.label} (≈$roundedM m dari GPS)';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      child: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final graph = widget.controller.roadGraph;
          final nodes =
              graph?.nodes
                  .where((n) => n.manualStartAllowed)
                  .toList(growable: false) ??
              const <RoadNodeView>[];
          final destinations =
              graph?.destinations ?? const <RoadDestinationView>[];

          // Ensure selected values stay valid if graph refreshed while sheet open.
          final validStartId = nodes.any((n) => n.nodeId == _startNodeId)
              ? _startNodeId
              : nodes.firstOrNull?.nodeId;
          final validDestId = destinations.any((d) => d.siteId == _destSiteId)
              ? _destSiteId
              : destinations.firstOrNull?.siteId;

          final sortedNodes = List<RoadNodeView>.from(nodes);
          final fix = _gpsResult?.fix;
          if (fix != null) {
            sortedNodes.sort((a, b) {
              final da = haversineMeters(
                fromLatitude: fix.latitude,
                fromLongitude: fix.longitude,
                toLatitude: a.latitude,
                toLongitude: a.longitude,
              );
              final db = haversineMeters(
                fromLatitude: fix.latitude,
                fromLongitude: fix.longitude,
                toLatitude: b.latitude,
                toLongitude: b.longitude,
              );
              return da.compareTo(db);
            });
          }

          return Column(
            key: const ValueKey('corridor-route-sheet'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Rute Koridor ke Posko',
                        style: tt.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('route-sheet-close-button'),
                      tooltip: 'Tutup panel rute',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hitung jalur hanya di koridor terdaftar. Tidak membuat jalur pintas GPS otomatis dan bukan jaminan keselamatan.',
                        style: tt.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      if (widget.controller.isDrillMode) ...[
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: c.warningTint,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Mode latihan aktif: perhitungan rute koridor publik tidak tersedia pada mode latihan atau menggunakan data terisolasi.',
                            style: tt.bodySmall,
                          ),
                        ),
                      ],
                      if (graph == null ||
                          sortedNodes.isEmpty ||
                          destinations.isEmpty) ...[
                        JagaSectionCard(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            'Data koridor atau posko tujuan belum tersedia pada sesi ini.',
                            style: tt.bodyMedium,
                          ),
                        ),
                      ] else ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              key: const ValueKey('route-use-gps-button'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: _locating ? null : _locateOnce,
                              icon: const Icon(
                                Icons.my_location_outlined,
                                size: 18,
                              ),
                              label: Text(
                                _locating
                                    ? 'Membaca lokasi...'
                                    : 'Gunakan GPS (urutkan titik awal)',
                              ),
                            ),
                          ],
                        ),
                        if (_gpsResult != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            key: const ValueKey('route-gps-notice'),
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: _gpsResult!.hasFix
                                  ? c.infoTint
                                  : c.warningTint,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _gpsMessage(_gpsResult!),
                              style: tt.bodySmall,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('route-start-node-dropdown'),
                          initialValue: validStartId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Titik awal koridor terverifikasi',
                          ),
                          items: [
                            for (final node in sortedNodes)
                              DropdownMenuItem(
                                value: node.nodeId,
                                child: Text(
                                  _nodeLabelWithDistance(node),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _startNodeId = value),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('route-destination-dropdown'),
                          initialValue: validDestId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Posko / titik kumpul tujuan',
                          ),
                          items: [
                            for (final dest in destinations)
                              DropdownMenuItem(
                                value: dest.siteId,
                                child: Text(
                                  dest.eligible
                                      ? dest.label
                                      : '${dest.label} (tidak aktif)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _destSiteId = value),
                        ),
                        const SizedBox(height: 12),
                        Text('Moda perjalanan', style: tt.labelLarge),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final p in RoadTravelProfile.values)
                              ChoiceChip(
                                key: ValueKey('route-profile-${p.name}'),
                                label: Text(p.label),
                                selected: _profile == p,
                                onSelected: (_) => setState(() => _profile = p),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            key: const ValueKey('route-submit-button'),
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed:
                                widget.controller.isCalculatingRoute ||
                                    validStartId == null ||
                                    validDestId == null
                                ? null
                                : () =>
                                      widget.controller.calculateCorridorRoute(
                                        startNodeId: validStartId,
                                        destinationSiteId: validDestId,
                                        profile: _profile,
                                      ),
                            icon: const Icon(Icons.alt_route, size: 18),
                            label: Text(
                              widget.controller.isCalculatingRoute
                                  ? 'Menghitung rute...'
                                  : 'Hitung rute koridor',
                            ),
                          ),
                        ),
                      ],
                      if (widget.controller.lastError != null &&
                          widget.controller.lastError!.trim().isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          key: const ValueKey('route-error-banner'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.dangerTint,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            widget.controller.lastError!,
                            style: tt.bodySmall?.copyWith(color: c.dangerText),
                          ),
                        ),
                      ],
                      if (widget.controller.routeInvalidated) ...[
                        const SizedBox(height: 12),
                        RouteInvalidationBanner(
                          key: const ValueKey(
                            'sheet-route-invalidation-banner',
                          ),
                          recomputeButtonKey: const ValueKey(
                            'sheet-route-recompute-button',
                          ),
                          isBusy: widget.controller.isCalculatingRoute,
                          onRecompute: () =>
                              widget.controller.recomputeActiveRoute(),
                        ),
                      ],
                      if (widget.controller.activeRoute != null) ...[
                        const SizedBox(height: 12),
                        RouteCard(
                          key: const ValueKey('sheet-corridor-route-card'),
                          route: widget.controller.activeRoute!,
                          graph: graph,
                          invalidated: widget.controller.routeInvalidated,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
