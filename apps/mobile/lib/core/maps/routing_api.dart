import '../errors/app_failure.dart';
import '../models/models.dart';
import '../network/api_client.dart';
import 'geo_math.dart';

/// Typed reader for the published, public road graph and route calculation API.
///
/// A GPS fix is intentionally not accepted here. The caller must ask the user
/// to select an explicitly permitted graph node; coordinates are never snapped
/// to a road or connected to the graph by this client.
class RoutingApi {
  RoutingApi(this._client, {Duration Function()? monotonicElapsed})
    : _monotonicElapsed = monotonicElapsed ?? _startMonotonicStopwatch();

  final ApiClient _client;
  final Duration Function() _monotonicElapsed;

  static Duration Function() _startMonotonicStopwatch() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  _TrustedServerClock _serverClockAt(DateTime serverTimeUtc) =>
      _TrustedServerClock(
        serverTimeUtc: serverTimeUtc,
        monotonicElapsed: _monotonicElapsed,
      );

  Future<RoadSnapshot> fetchSnapshot({
    required String community,
    required AppMode mode,
    required DataMode expectedDataMode,
  }) async {
    if (mode != AppMode.operational) {
      throw AppFailure.validation(
        userMessage: 'Mode drill memerlukan endpoint terautentikasi.',
      );
    }
    if (community.trim().isEmpty) {
      throw AppFailure.validation(
        userMessage: 'Pilih wilayah untuk memuat data koridor.',
      );
    }

    final envelope = await _client.get(
      '/api/v1/public/roads',
      query: {'community': community, 'mode': mode.wireName},
    );
    if (envelope.mode != expectedDataMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }

    final data = _asMap(envelope.data, envelope.requestId);
    final snapshot = RoadSnapshot._fromJson(
      data,
      community: community,
      serverTimeUtc: envelope.serverTimeUtc,
      requestId: envelope.requestId,
    );
    if (snapshot.mode != mode || snapshot.dataMode != expectedDataMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }
    return snapshot;
  }

  Future<RouteResult> calculateRoute({
    required String community,
    required RoadSnapshot snapshot,
    required String startNodeId,
    required String destinationSiteId,
    required TravelProfile profile,
  }) async {
    if (snapshot.mode != AppMode.operational) {
      throw AppFailure.validation(
        userMessage: 'Mode drill memerlukan endpoint terautentikasi.',
      );
    }
    if (community.trim().isEmpty) {
      throw AppFailure.validation(
        userMessage: 'Pilih wilayah untuk menghitung rute.',
      );
    }
    if (snapshot.community != community) {
      throw AppFailure.conflict(
        code: 'ROUTE_COMMUNITY_CHANGED',
        userMessage: 'Wilayah berubah. Muat ulang data koridor sebelum rute.',
      );
    }

    final start = snapshot.nodes.where((node) => node.id == startNodeId);
    if (start.length != 1 || !start.single.manualStartAllowed) {
      throw AppFailure.validation(
        userMessage:
            'Titik awal harus dipilih dari simpul koridor terverifikasi.',
      );
    }
    final destination = snapshot.destinations.where(
      (site) => site.siteId == destinationSiteId,
    );
    if (destination.length != 1 || !destination.single.eligible) {
      throw AppFailure.validation(
        userMessage: 'Tujuan tidak tersedia pada snapshot koridor ini.',
      );
    }

    final envelope = await _client.post(
      '/api/v1/public/routes/calculate',
      body: {
        'community': community,
        'mode': snapshot.mode.wireName,
        'graph_version': snapshot.graphVersion,
        'routing_revision': snapshot.routingRevision,
        'start_node_id': startNodeId,
        'destination_site_id': destinationSiteId,
        'profile': profile.wireName,
      },
    );
    if (envelope.mode != snapshot.dataMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }

    final result = RouteResult._fromJson(
      _asMap(envelope.data, envelope.requestId),
      community: community,
      serverTimeUtc: envelope.serverTimeUtc,
      trustedClock: _serverClockAt(envelope.serverTimeUtc),
      requestId: envelope.requestId,
    );
    if (result.mode != snapshot.mode || result.dataMode != snapshot.dataMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }
    if (result.status == RouteStatus.available &&
        result.edgeIds.isEmpty &&
        !_isValidZeroDistanceResult(
          result: result,
          startNode: start.single,
          destinationNodeId: destination.single.nodeId,
        )) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }
    if (result.status == RouteStatus.available &&
        !result.matchesSnapshot(snapshot)) {
      throw AppFailure.conflict(
        code: 'ROUTE_SNAPSHOT_CHANGED',
        userMessage: 'Data koridor berubah. Muat ulang sebelum melihat rute.',
        requestId: envelope.requestId,
      );
    }
    return result;
  }

  bool _isValidZeroDistanceResult({
    required RouteResult result,
    required RoadNode startNode,
    required String destinationNodeId,
  }) {
    if (startNode.id != destinationNodeId ||
        result.distanceMeters != 0 ||
        result.geometry.length != 1) {
      return false;
    }
    final point = result.geometry.single;
    return point.latitude == startNode.latitude &&
        point.longitude == startNode.longitude;
  }
}

enum TravelProfile {
  walk('WALK'),
  wheelchair('WHEELCHAIR'),
  motorcycle('MOTORCYCLE'),
  car('CAR'),
  evacuationVehicle('EVAC_VEHICLE');

  const TravelProfile(this.wireName);
  final String wireName;
}

enum RoadDirection {
  oneWay('ONE_WAY'),
  twoWay('TWO_WAY');

  const RoadDirection(this.wireName);
  final String wireName;

  static RoadDirection _parse(String value, String? requestId) =>
      switch (value) {
        'ONE_WAY' => RoadDirection.oneWay,
        'TWO_WAY' => RoadDirection.twoWay,
        _ => throw AppFailure.malformedPayload(requestId: requestId),
      };
}

enum RoadRestrictionStatus {
  closed('CLOSED'),
  limited('LIMITED'),
  unknown('UNKNOWN'),
  openReviewed('OPEN_REVIEWED');

  const RoadRestrictionStatus(this.wireName);
  final String wireName;

  static RoadRestrictionStatus? _parse(Object? value, String? requestId) {
    if (value == null) return null;
    return switch (value) {
      'CLOSED' => RoadRestrictionStatus.closed,
      'LIMITED' => RoadRestrictionStatus.limited,
      'UNKNOWN' => RoadRestrictionStatus.unknown,
      'OPEN_REVIEWED' => RoadRestrictionStatus.openReviewed,
      _ => throw AppFailure.malformedPayload(requestId: requestId),
    };
  }
}

enum RouteStatus {
  available('AVAILABLE'),
  noRoute('NO_ROUTE'),
  outsideCoverage('OUTSIDE_COVERAGE'),
  staleGraph('STALE_GRAPH'),
  destinationUnavailable('DESTINATION_UNAVAILABLE'),
  reviewRequired('REVIEW_REQUIRED');

  const RouteStatus(this.wireName);
  final String wireName;

  static RouteStatus _parse(String value, String? requestId) => switch (value) {
    'AVAILABLE' => RouteStatus.available,
    'NO_ROUTE' => RouteStatus.noRoute,
    'OUTSIDE_COVERAGE' => RouteStatus.outsideCoverage,
    'STALE_GRAPH' => RouteStatus.staleGraph,
    'DESTINATION_UNAVAILABLE' => RouteStatus.destinationUnavailable,
    'REVIEW_REQUIRED' => RouteStatus.reviewRequired,
    _ => throw AppFailure.malformedPayload(requestId: requestId),
  };
}

class RoadSnapshot {
  const RoadSnapshot({
    required this.community,
    required this.graphVersion,
    required this.routingRevision,
    required this.asOfUtc,
    required this.serverTimeUtc,
    required this.sourceRef,
    required this.mode,
    required this.dataMode,
    required this.nodes,
    required this.destinations,
    required this.segments,
  });

  final String community;
  final int graphVersion;
  final int routingRevision;
  final DateTime asOfUtc;

  /// UTC server clock from the envelope that delivered this snapshot.
  final DateTime serverTimeUtc;
  final String sourceRef;
  final AppMode mode;
  final DataMode dataMode;
  final List<RoadNode> nodes;
  final List<RoutingDestination> destinations;
  final List<RoadSegment> segments;

  factory RoadSnapshot._fromJson(
    Map<String, dynamic> json, {
    required String community,
    required DateTime serverTimeUtc,
    required String? requestId,
  }) {
    final mode = _appMode(_requiredString(json, 'mode', requestId), requestId);
    final dataMode = _dataMode(
      _requiredString(json, 'data_mode', requestId),
      requestId,
    );
    return RoadSnapshot(
      community: community,
      graphVersion: _positiveInt(json, 'graph_version', requestId),
      routingRevision: _positiveInt(json, 'routing_revision', requestId),
      asOfUtc: _requiredDate(json, 'as_of', requestId),
      serverTimeUtc: serverTimeUtc,
      sourceRef: _requiredString(json, 'source_ref', requestId),
      mode: mode,
      dataMode: dataMode,
      nodes: _asList(json, 'nodes', requestId)
          .map((item) => RoadNode._fromJson(item, requestId))
          .toList(growable: false),
      destinations: _asList(json, 'destinations', requestId)
          .map((item) => RoutingDestination._fromJson(item, requestId))
          .toList(growable: false),
      segments: _asList(json, 'segments', requestId)
          .map((item) => RoadSegment._fromJson(item, requestId))
          .toList(growable: false),
    );
  }
}

class RoadNode {
  const RoadNode({
    required this.id,
    required this.label,
    required this.kind,
    required this.latitude,
    required this.longitude,
    required this.siteId,
    required this.manualStartAllowed,
  });

  final String id;
  final String label;
  final String kind;
  final double latitude;
  final double longitude;
  final String? siteId;
  final bool manualStartAllowed;

  factory RoadNode._fromJson(Map<String, dynamic> json, String? requestId) {
    final latitude = _coordinate(json, 'lat', -90, 90, requestId);
    final longitude = _coordinate(json, 'lon', -180, 180, requestId);
    if (!isValidWgs84(latitude: latitude, longitude: longitude)) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return RoadNode(
      id: _requiredString(json, 'node_id', requestId),
      label: _requiredString(json, 'label', requestId),
      kind: _requiredString(json, 'kind', requestId),
      latitude: latitude,
      longitude: longitude,
      siteId: _optionalString(json, 'site_id', requestId),
      manualStartAllowed: _requiredBool(
        json,
        'manual_start_allowed',
        requestId,
      ),
    );
  }
}

class RoutingDestination {
  const RoutingDestination({
    required this.siteId,
    required this.nodeId,
    required this.label,
    required this.kind,
    required this.state,
    required this.eligible,
  });

  final String siteId;
  final String nodeId;
  final String label;
  final String kind;
  final String state;
  final bool eligible;

  factory RoutingDestination._fromJson(
    Map<String, dynamic> json,
    String? requestId,
  ) {
    const kinds = {'SHELTER', 'ASSEMBLY', 'HEALTH', 'COORDINATION'};
    const states = {'unknown', 'open', 'limited', 'closed'};
    final kind = _requiredString(json, 'kind', requestId);
    final state = _requiredString(json, 'state', requestId);
    if (!kinds.contains(kind) || !states.contains(state)) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return RoutingDestination(
      siteId: _requiredString(json, 'site_id', requestId),
      nodeId: _requiredString(json, 'node_id', requestId),
      label: _requiredString(json, 'label', requestId),
      kind: kind,
      state: state,
      eligible: _requiredBool(json, 'eligible', requestId),
    );
  }
}

class RoadSegment {
  const RoadSegment({
    required this.id,
    required this.fromNodeId,
    required this.toNodeId,
    required this.geometry,
    required this.lengthMeters,
    required this.direction,
    required this.travelProfiles,
    required this.status,
    required this.reviewDueUtc,
    required this.sourceRef,
  });

  final String id;
  final String fromNodeId;
  final String toNodeId;
  final List<RoutePoint> geometry;
  final int lengthMeters;
  final RoadDirection direction;
  final List<TravelProfile> travelProfiles;
  final RoadRestrictionStatus? status;
  final DateTime? reviewDueUtc;
  final String sourceRef;

  factory RoadSegment._fromJson(Map<String, dynamic> json, String? requestId) {
    final profiles = _asStringList(json, 'travel_profiles', requestId)
        .map((wire) {
          for (final profile in TravelProfile.values) {
            if (profile.wireName == wire) return profile;
          }
          throw AppFailure.malformedPayload(requestId: requestId);
        })
        .toList(growable: false);
    final geometry = _asList(json, 'geometry', requestId)
        .map((point) => RoutePoint._fromJson(point, requestId))
        .toList(growable: false);
    if (geometry.length < 2) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return RoadSegment(
      id: _requiredString(json, 'segment_id', requestId),
      fromNodeId: _requiredString(json, 'from_node_id', requestId),
      toNodeId: _requiredString(json, 'to_node_id', requestId),
      geometry: geometry,
      lengthMeters: _positiveInt(json, 'length_m', requestId),
      direction: RoadDirection._parse(
        _requiredString(json, 'direction', requestId),
        requestId,
      ),
      travelProfiles: profiles,
      status: RoadRestrictionStatus._parse(json['status'], requestId),
      reviewDueUtc: _optionalDate(json, 'review_due', requestId),
      sourceRef: _requiredString(json, 'source_ref', requestId),
    );
  }
}

class RoutePoint {
  const RoutePoint({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  factory RoutePoint._fromJson(Map<String, dynamic> json, String? requestId) {
    final latitude = _coordinate(json, 'lat', -90, 90, requestId);
    final longitude = _coordinate(json, 'lon', -180, 180, requestId);
    if (!isValidWgs84(latitude: latitude, longitude: longitude)) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return RoutePoint(latitude: latitude, longitude: longitude);
  }
}

class RouteResult {
  RouteResult._({
    required this.community,
    required this.status,
    required this.reason,
    required this.edgeIds,
    required this.geometry,
    required this.distanceMeters,
    required this.graphVersion,
    required this.routingRevision,
    required this.computedAtUtc,
    required this.serverTimeUtc,
    required this.validUntilUtc,
    required this.sourceRef,
    required this.mode,
    required this.dataMode,
    required _TrustedServerClock trustedClock,
  }) : _trustedClock = trustedClock;

  final String community;
  final RouteStatus status;
  final String? reason;
  final List<String> edgeIds;
  final List<RoutePoint> geometry;
  final int? distanceMeters;
  final int graphVersion;
  final int routingRevision;
  final DateTime computedAtUtc;

  /// UTC server clock from the envelope that delivered this route result.
  final DateTime serverTimeUtc;
  final DateTime? validUntilUtc;
  final String sourceRef;
  final AppMode mode;
  final DataMode dataMode;
  final _TrustedServerClock _trustedClock;

  /// This contract explicitly forbids a safety guarantee.
  bool get isSafetyGuarantee => false;

  /// Uses server time advanced by a monotonic clock, never the device wall
  /// clock. [currentSnapshot] must be the latest snapshot fetched by the caller.
  bool canDisplayPolylineFor({required RoadSnapshot currentSnapshot}) {
    final serverNowUtc = _trustedClock.nowUtc;
    return serverNowUtc != null &&
        status == RouteStatus.available &&
        edgeIds.isNotEmpty &&
        geometry.length >= 2 &&
        !serverNowUtc.isBefore(serverTimeUtc) &&
        !serverNowUtc.isBefore(currentSnapshot.serverTimeUtc) &&
        !serverNowUtc.isBefore(currentSnapshot.asOfUtc) &&
        !serverNowUtc.isBefore(computedAtUtc) &&
        (validUntilUtc == null || serverNowUtc.isBefore(validUntilUtc!)) &&
        matchesSnapshot(currentSnapshot);
  }

  bool matchesSnapshot(RoadSnapshot snapshot) =>
      community == snapshot.community &&
      graphVersion == snapshot.graphVersion &&
      routingRevision == snapshot.routingRevision &&
      mode == snapshot.mode &&
      dataMode == snapshot.dataMode;

  factory RouteResult._fromJson(
    Map<String, dynamic> json, {
    required String community,
    required DateTime serverTimeUtc,
    required _TrustedServerClock trustedClock,
    required String? requestId,
  }) {
    if (_requiredBool(json, 'is_safety_guarantee', requestId)) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final status = RouteStatus._parse(
      _requiredString(json, 'status', requestId),
      requestId,
    );
    final edgeIds = _asStringList(json, 'edge_ids', requestId);
    final geometry = _asList(json, 'geometry', requestId)
        .map((point) => RoutePoint._fromJson(point, requestId))
        .toList(growable: false);
    final distance = _optionalInt(json, 'distance_m', requestId);
    if (distance != null && distance < 0) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final hasPathGeometry =
        edgeIds.isNotEmpty && geometry.length >= 2 && distance != 0;
    final isZeroDistanceShape =
        edgeIds.isEmpty && geometry.length == 1 && distance == 0;
    if (status == RouteStatus.available &&
        (distance == null || (!hasPathGeometry && !isZeroDistanceShape))) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return RouteResult._(
      community: community,
      status: status,
      reason: _optionalString(json, 'reason', requestId),
      edgeIds: edgeIds,
      geometry: geometry,
      distanceMeters: distance,
      graphVersion: _positiveInt(json, 'graph_version', requestId),
      routingRevision: _positiveInt(json, 'routing_revision', requestId),
      computedAtUtc: _requiredDate(json, 'computed_at', requestId),
      serverTimeUtc: serverTimeUtc,
      validUntilUtc: _optionalDate(json, 'valid_until', requestId),
      sourceRef: _requiredString(json, 'source_ref', requestId),
      mode: _appMode(_requiredString(json, 'mode', requestId), requestId),
      dataMode: _dataMode(
        _requiredString(json, 'data_mode', requestId),
        requestId,
      ),
      trustedClock: trustedClock,
    );
  }
}

class _TrustedServerClock {
  _TrustedServerClock({
    required this.serverTimeUtc,
    required Duration Function() monotonicElapsed,
  }) : _monotonicElapsed = monotonicElapsed,
       _elapsedAtAnchor = monotonicElapsed();

  final DateTime serverTimeUtc;
  final Duration Function() _monotonicElapsed;
  final Duration _elapsedAtAnchor;

  DateTime? get nowUtc {
    final elapsed = _monotonicElapsed() - _elapsedAtAnchor;
    if (elapsed.isNegative) return null;
    return serverTimeUtc.add(elapsed);
  }
}

Map<String, dynamic> _asMap(Object? value, String? requestId) {
  if (value is! Map) throw AppFailure.malformedPayload(requestId: requestId);
  return Map<String, dynamic>.from(value);
}

List<Map<String, dynamic>> _asList(
  Map<String, dynamic> json,
  String key,
  String? requestId,
) {
  final value = json[key];
  if (value is! List) throw AppFailure.malformedPayload(requestId: requestId);
  return value.map((item) => _asMap(item, requestId)).toList(growable: false);
}

List<String> _asStringList(
  Map<String, dynamic> json,
  String key,
  String? requestId,
) {
  final value = json[key];
  if (value is! List || value.any((item) => item is! String || item.isEmpty)) {
    throw AppFailure.malformedPayload(requestId: requestId);
  }
  return value.cast<String>().toList(growable: false);
}

String _requiredString(
  Map<String, dynamic> json,
  String key,
  String? requestId,
) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw AppFailure.malformedPayload(requestId: requestId);
  }
  return value;
}

String? _optionalString(
  Map<String, dynamic> json,
  String key,
  String? requestId,
) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw AppFailure.malformedPayload(requestId: requestId);
  return value;
}

bool _requiredBool(Map<String, dynamic> json, String key, String? requestId) {
  final value = json[key];
  if (value is! bool) throw AppFailure.malformedPayload(requestId: requestId);
  return value;
}

int _positiveInt(Map<String, dynamic> json, String key, String? requestId) {
  final value = json[key];
  if (value is! int || value < 1) {
    throw AppFailure.malformedPayload(requestId: requestId);
  }
  return value;
}

int? _optionalInt(Map<String, dynamic> json, String key, String? requestId) {
  final value = json[key];
  if (value == null) return null;
  if (value is! int) throw AppFailure.malformedPayload(requestId: requestId);
  return value;
}

double _coordinate(
  Map<String, dynamic> json,
  String key,
  double min,
  double max,
  String? requestId,
) {
  final value = json[key];
  if (value is! num || !value.isFinite || value < min || value > max) {
    throw AppFailure.malformedPayload(requestId: requestId);
  }
  return value.toDouble();
}

DateTime _requiredDate(
  Map<String, dynamic> json,
  String key,
  String? requestId,
) {
  final value = _optionalDate(json, key, requestId);
  if (value == null) throw AppFailure.malformedPayload(requestId: requestId);
  return value;
}

DateTime? _optionalDate(
  Map<String, dynamic> json,
  String key,
  String? requestId,
) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw AppFailure.malformedPayload(requestId: requestId);
  final parsed = DateTime.tryParse(value);
  if (parsed == null) throw AppFailure.malformedPayload(requestId: requestId);
  return parsed.toUtc();
}

AppMode _appMode(String value, String? requestId) => switch (value) {
  'operational' => AppMode.operational,
  'drill' => AppMode.drill,
  _ => throw AppFailure.malformedPayload(requestId: requestId),
};

DataMode _dataMode(String value, String? requestId) => switch (value) {
  'live' => DataMode.live,
  'fixture' => DataMode.fixture,
  _ => throw AppFailure.malformedPayload(requestId: requestId),
};
