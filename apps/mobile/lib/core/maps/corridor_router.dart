import '../models/models.dart';

/// Deterministic multi-tier Dijkstra router for fixture/offline corridor graphs
/// matching backend `routing.rs` tier ordering (`clean/OPEN_REVIEWED < LIMITED <
/// REVIEW_REQUIRED`, `CLOSED` impassable).
class CorridorRouter {
  const CorridorRouter._();

  static CorridorRouteView calculate({
    required RoadGraphSnapshotView snapshot,
    required List<SiteView> sites,
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
    DateTime? nowUtc,
  }) {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final stopwatch = Stopwatch()..start();
    final elapsedStart = now;

    CorridorRouteView empty(
      CorridorRouteStatus status,
      String reason, {
      List<RoadPointView> geometry = const <RoadPointView>[],
      int? distanceMeters,
    }) => CorridorRouteView(
      status: status,
      startNodeId: startNodeId,
      destinationSiteId: destinationSiteId,
      profile: profile,
      reason: reason,
      edgeIds: const <String>[],
      geometry: geometry,
      distanceMeters: distanceMeters,
      graphVersion: snapshot.graphVersion,
      routingRevision: snapshot.routingRevision,
      computedAtUtc: now,
      serverTimeUtc: now,
      sourceRef: snapshot.sourceRef,
      mode: snapshot.mode,
      dataMode: snapshot.dataMode,
    );

    final startNode = snapshot.nodes
        .where((n) => n.nodeId == startNodeId)
        .firstOrNull;
    if (startNode == null || !startNode.manualStartAllowed) {
      return empty(
        CorridorRouteStatus.outsideCoverage,
        'Titik awal berada di luar cakupan koridor evakuasi atau tidak diizinkan sebagai titik awal manual.',
      );
    }

    final dest = snapshot.destinations
        .where((d) => d.siteId == destinationSiteId)
        .firstOrNull;
    final matchingSite = sites
        .where((s) => s.id == destinationSiteId)
        .firstOrNull;
    final siteOpen = matchingSite == null
        ? (dest?.eligible ?? false)
        : (matchingSite.status == SiteStatus.open ||
              matchingSite.status == SiteStatus.limited);
    if (dest == null || !dest.eligible || !siteOpen) {
      return empty(
        CorridorRouteStatus.destinationUnavailable,
        'Posko tujuan sedang tutup atau belum terkonfirmasi terbuka.',
      );
    }

    if (startNode.nodeId == dest.nodeId) {
      return empty(
        CorridorRouteStatus.available,
        'Anda sudah berada di simpul posko tujuan.',
        geometry: <RoadPointView>[
          RoadPointView(
            latitude: startNode.latitude,
            longitude: startNode.longitude,
          ),
        ],
        distanceMeters: 0,
      );
    }

    final adj = <String, List<_DirectedEdge>>{};
    for (final seg in snapshot.segments) {
      if (!seg.travelProfiles.contains(profile)) continue;
      final tier = _edgeTier(seg, now);
      if (tier == null) continue; // CLOSED -> impassable

      adj
          .putIfAbsent(seg.fromNodeId, () => <_DirectedEdge>[])
          .add(
            _DirectedEdge(
              segmentId: seg.segmentId,
              toNodeId: seg.toNodeId,
              lengthM: seg.lengthM,
              geometry: seg.geometry,
              tier: tier,
              reviewDueUtc: seg.reviewDueUtc?.toUtc(),
            ),
          );
      if (seg.direction == RoadDirection.twoWay) {
        adj
            .putIfAbsent(seg.toNodeId, () => <_DirectedEdge>[])
            .add(
              _DirectedEdge(
                segmentId: seg.segmentId,
                toNodeId: seg.fromNodeId,
                lengthM: seg.lengthM,
                geometry: seg.geometry.reversed.toList(growable: false),
                tier: tier,
                reviewDueUtc: seg.reviewDueUtc?.toUtc(),
              ),
            );
      }
    }

    final bestCost = <String, (int tier, int dist)>{startNode.nodeId: (0, 0)};
    final prevEdge = <String, ({String fromNodeId, _DirectedEdge edge})>{};
    final unvisited = <String>{startNode.nodeId};

    while (unvisited.isNotEmpty) {
      String? current;
      (int, int)? currentCost;
      for (final node in unvisited) {
        final cost = bestCost[node];
        if (cost == null) continue;
        if (currentCost == null || _compareCost(cost, currentCost) < 0) {
          current = node;
          currentCost = cost;
        }
      }
      if (current == null || currentCost == null) break;
      unvisited.remove(current);
      if (current == dest.nodeId) break;

      final edges = adj[current] ?? const <_DirectedEdge>[];
      final sortedEdges = List<_DirectedEdge>.from(edges)
        ..sort((a, b) => a.segmentId.compareTo(b.segmentId));
      for (final edge in sortedEdges) {
        final nextCost = (
          edge.tier > currentCost.$1 ? edge.tier : currentCost.$1,
          currentCost.$2 + edge.lengthM,
        );
        final prior = bestCost[edge.toNodeId];
        if (prior == null || _compareCost(nextCost, prior) < 0) {
          bestCost[edge.toNodeId] = nextCost;
          prevEdge[edge.toNodeId] = (fromNodeId: current, edge: edge);
          unvisited.add(edge.toNodeId);
        }
      }
    }

    final goalCost = bestCost[dest.nodeId];
    if (goalCost == null) {
      return empty(
        CorridorRouteStatus.noRoute,
        'Rute tidak tersedia: tidak ada koridor terbuka yang memenuhi profil perjalanan saat ini.',
      );
    }

    final usedEdges = <_DirectedEdge>[];
    var cursor = dest.nodeId;
    while (cursor != startNode.nodeId) {
      final step = prevEdge[cursor];
      if (step == null) break;
      usedEdges.add(step.edge);
      cursor = step.fromNodeId;
    }
    final ordered = usedEdges.reversed.toList(growable: false);

    DateTime? validUntil;
    final edgeIds = <String>[];
    final geometry = <RoadPointView>[];
    for (final edge in ordered) {
      edgeIds.add(edge.segmentId);
      for (final pt in edge.geometry) {
        if (geometry.isEmpty ||
            geometry.last.latitude != pt.latitude ||
            geometry.last.longitude != pt.longitude) {
          geometry.add(pt);
        }
      }
      final due = edge.reviewDueUtc;
      if (due != null && (validUntil == null || due.isBefore(validUntil))) {
        validUntil = due;
      }
    }

    if (goalCost.$1 >= 2 || (validUntil != null && !validUntil.isAfter(now))) {
      return empty(
        CorridorRouteStatus.reviewRequired,
        'Rute melewati ruas belum terverifikasi ulang atau melewati batas tinjau petugas.',
      );
    }

    final reason = goalCost.$1 == 1
        ? 'Rute melewati ruas dengan akses terbatas; ikuti arahan petugas lapangan.'
        : null;

    return CorridorRouteView(
      status: CorridorRouteStatus.available,
      startNodeId: startNodeId,
      destinationSiteId: destinationSiteId,
      profile: profile,
      reason: reason,
      edgeIds: List<String>.unmodifiable(edgeIds),
      geometry: List<RoadPointView>.unmodifiable(geometry),
      distanceMeters: goalCost.$2,
      graphVersion: snapshot.graphVersion,
      routingRevision: snapshot.routingRevision,
      computedAtUtc: now,
      serverTimeUtc: now,
      validUntilUtc: validUntil,
      sourceRef: snapshot.sourceRef,
      mode: snapshot.mode,
      dataMode: snapshot.dataMode,
      canDisplayCheck: (_) {
        if (validUntil == null) return true;
        final advancedNow = elapsedStart.add(stopwatch.elapsed);
        return advancedNow.isBefore(validUntil);
      },
    );
  }

  static int _compareCost((int tier, int dist) a, (int tier, int dist) b) {
    final tierCmp = a.$1.compareTo(b.$1);
    return tierCmp != 0 ? tierCmp : a.$2.compareTo(b.$2);
  }

  static int? _edgeTier(RoadSegmentView seg, DateTime now) {
    final due = seg.reviewDueUtc?.toUtc();
    final expired = due != null && !due.isAfter(now);
    return switch (seg.status) {
      RoadRestrictionStatus.closed => null,
      RoadRestrictionStatus.openReviewed => (due == null || expired) ? 2 : 0,
      RoadRestrictionStatus.unknown => 2,
      RoadRestrictionStatus.limited => expired ? 2 : 1,
      null => 0,
    };
  }
}

class _DirectedEdge {
  const _DirectedEdge({
    required this.segmentId,
    required this.toNodeId,
    required this.lengthM,
    required this.geometry,
    required this.tier,
    required this.reviewDueUtc,
  });

  final String segmentId;
  final String toNodeId;
  final int lengthM;
  final List<RoadPointView> geometry;
  final int tier;
  final DateTime? reviewDueUtc;
}
