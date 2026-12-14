import 'dart:convert';
import 'dart:typed_data';

import '../errors/app_failure.dart';
import '../maps/routing_api.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

/// Typed HTTP client for corridor graph snapshots, road obstruction reports,
/// and authorized restriction verification (`/api/v1/public/roads`,
/// `/api/v1/road-reports`, `/api/v1/road-reports/{id}/verify`).
class RoadReportsApi {
  RoadReportsApi(this._client, {RoutingApi? routingApi})
    : _routingApi = routingApi ?? RoutingApi(_client);

  final ApiClient _client;
  final RoutingApi _routingApi;
  final Map<AppMode, ({String community, RoadSnapshot snapshot})> _snapshots =
      <AppMode, ({String community, RoadSnapshot snapshot})>{};

  Future<RoadGraphSnapshotView> fetchRoadGraph({
    required String community,
    required AppMode mode,
    required DataMode expectedDataMode,
  }) async {
    final snap = await _routingApi.fetchSnapshot(
      community: community,
      mode: mode,
      expectedDataMode: expectedDataMode,
    );
    final nodeLabels = <String, String>{
      for (final n in snap.nodes) n.id: n.label,
    };
    _snapshots[mode] = (community: community, snapshot: snap);
    return RoadGraphSnapshotView(
      graphVersion: snap.graphVersion,
      routingRevision: snap.routingRevision,
      asOfUtc: snap.asOfUtc,
      sourceRef: snap.sourceRef,
      mode: snap.mode,
      dataMode: snap.dataMode,
      observations: snap.observations,
      destinations: snap.destinations
          .map(
            (d) => RoadDestinationView(
              siteId: d.siteId,
              nodeId: d.nodeId,
              label: d.label,
              kind: d.kind,
              state: d.state,
              eligible: d.eligible,
            ),
          )
          .toList(growable: false),
      nodes: snap.nodes
          .map(
            (n) => RoadNodeView(
              nodeId: n.id,
              label: n.label,
              kind: n.kind,
              latitude: n.latitude,
              longitude: n.longitude,
              siteId: n.siteId,
              manualStartAllowed: n.manualStartAllowed,
            ),
          )
          .toList(growable: false),
      segments: snap.segments
          .map((seg) {
            final fromName = nodeLabels[seg.fromNodeId] ?? 'Simpul awal';
            final toName = nodeLabels[seg.toNodeId] ?? 'Simpul tujuan';
            return RoadSegmentView(
              segmentId: seg.id,
              fromNodeId: seg.fromNodeId,
              toNodeId: seg.toNodeId,
              label: '$fromName → $toName',
              geometry: seg.geometry
                  .map(
                    (p) => RoadPointView(
                      latitude: p.latitude,
                      longitude: p.longitude,
                    ),
                  )
                  .toList(growable: false),
              lengthM: seg.lengthMeters,
              direction: seg.direction,
              travelProfiles: seg.travelProfiles
                  .map(_mapTravelProfile)
                  .toList(growable: false),
              status: seg.status,
              reviewDueUtc: seg.reviewDueUtc,
              sourceRef: seg.sourceRef,
            );
          })
          .toList(growable: false),
    );
  }

  Future<CorridorRouteView> calculateRoute({
    required String community,
    required AppMode mode,
    required DataMode expectedDataMode,
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
  }) async {
    var cached = _snapshots[mode];
    if (cached == null ||
        cached.community != community ||
        cached.snapshot.dataMode != expectedDataMode) {
      await fetchRoadGraph(
        community: community,
        mode: mode,
        expectedDataMode: expectedDataMode,
      );
      cached = _snapshots[mode];
    }
    if (cached == null) {
      throw const AppFailure(
        kind: AppFailureKind.unavailable,
        code: 'GRAPH_UNAVAILABLE',
        userMessage: 'Data koridor jalan belum tersedia.',
        isRetryable: true,
      );
    }
    final rawSnapshot = cached.snapshot;
    final route = await _routingApi.calculateRoute(
      community: community,
      snapshot: rawSnapshot,
      startNodeId: startNodeId,
      destinationSiteId: destinationSiteId,
      profile: _toRoutingProfile(profile),
    );
    return CorridorRouteView(
      status: _mapRouteStatus(route.status),
      startNodeId: startNodeId,
      destinationSiteId: destinationSiteId,
      profile: profile,
      reason: route.reason,
      edgeIds: route.edgeIds,
      geometry: route.geometry
          .map(
            (p) => RoadPointView(latitude: p.latitude, longitude: p.longitude),
          )
          .toList(growable: false),
      distanceMeters: route.distanceMeters,
      graphVersion: route.graphVersion,
      routingRevision: route.routingRevision,
      computedAtUtc: route.computedAtUtc,
      serverTimeUtc: route.serverTimeUtc,
      validUntilUtc: route.validUntilUtc,
      sourceRef: route.sourceRef,
      mode: route.mode,
      dataMode: route.dataMode,
      canDisplayCheck: (current) =>
          current.graphVersion == rawSnapshot.graphVersion &&
          current.routingRevision == rawSnapshot.routingRevision &&
          route.canDisplayPolylineFor(currentSnapshot: rawSnapshot),
    );
  }

  Future<List<RoadReportView>> fetchRoadReports({
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
    Map<String, String> segmentLabels = const <String, String>{},
  }) async {
    final envelope = await _client.get(
      '/api/v1/road-reports',
      query: {'mode': mode.wireName, 'limit': 100},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );

    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final items = WireJson.asMapList(data['items'], requestId: reqId);
    return items
        .map(
          (row) => _toRoadReportView(
            row,
            mode: mode,
            segmentLabels: segmentLabels,
            requestId: reqId,
          ),
        )
        .toList(growable: false);
  }

  Future<void> corroborate({
    required String reportId,
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    required int expectedScopeEpoch,
  }) async {
    final envelope = await _client.post(
      '/api/v1/road-reports/$reportId/corroborate',
      body: {'mode': mode.wireName},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
  }

  Future<Uint8List> fetchObservationPhoto({
    required String reportId,
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    required int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/road-reports/$reportId/photo',
      query: {'mode': mode.wireName},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final data = WireJson.asMap(envelope.data, requestId: envelope.requestId);
    return base64Decode(
      WireJson.requiredString(
        data,
        'photo_base64',
        requestId: envelope.requestId,
      ),
    );
  }

  Future<List<RoadReportView>> fetchCommunityRoadReports({
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
    Map<String, String> segmentLabels = const <String, String>{},
  }) async {
    final envelope = await _client.get(
      '/api/v1/road-reports/community',
      query: {'mode': mode.wireName, 'limit': 100},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );

    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final items = WireJson.asMapList(data['items'], requestId: reqId);
    return items
        .map(
          (row) => _toRoadReportView(
            row,
            mode: mode,
            segmentLabels: segmentLabels,
            requestId: reqId,
          ),
        )
        .toList(growable: false);
  }

  Future<RoadReportView> submitRoadReport({
    required CreateRoadReportCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
    Map<String, String> segmentLabels = const <String, String>{},
  }) async {
    final trimmedNote = command.note?.trim();
    final trimmedPhoto = command.photoDataUrl?.trim();
    final envelope = await _client.post(
      '/api/v1/road-reports',
      accessToken: accessToken,
      headers: {'Idempotency-Key': command.idempotencyKey},
      body: <String, Object?>{
        'mode': command.mode.wireName,
        'graph_version': command.graphVersion,
        'segment_id': command.segmentId,
        'proposed_pin': null,
        'category': command.category.wireName,
        if (command.direction != null) 'direction': command.direction!.wireName,
        if (command.profile != null) 'profile': command.profile!.wireName,
        'observed_at': command.observedAtUtc.toUtc().toIso8601String(),
        if (trimmedNote != null && trimmedNote.isNotEmpty) 'note': trimmedNote,
        if (command.photoBase64 != null) 'photo_base64': command.photoBase64,
        if (trimmedPhoto != null && trimmedPhoto.isNotEmpty)
          'photo_data_url': trimmedPhoto,
      },
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    return _toRoadReportView(
      data,
      mode: command.mode,
      segmentLabels: segmentLabels,
      isOwnReport: true,
      requestId: reqId,
    );
  }

  Future<EndorseRoadReportResult> endorseRoadReport({
    required String reportId,
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
    Map<String, String> segmentLabels = const <String, String>{},
  }) async {
    final envelope = await _client.post(
      '/api/v1/road-reports/$reportId/endorse',
      accessToken: accessToken,
      body: <String, Object?>{'mode': mode.wireName},
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final reportMap = WireJson.asMap(data['report'], requestId: reqId);
    final routingRevision = WireJson.requiredInt(
      data,
      'routing_revision',
      requestId: reqId,
    );
    final rawRestriction = data['restriction'];
    RoadRestrictionStatus? restrictionStatus;
    String? reason;
    if (rawRestriction != null) {
      final resMap = WireJson.asMap(rawRestriction, requestId: reqId);
      restrictionStatus = _parseRestrictionStatus(
        WireJson.requiredString(resMap, 'state', requestId: reqId),
        requestId: reqId,
      );
      reason = WireJson.optionalString(resMap, 'reason', requestId: reqId);
    }
    return EndorseRoadReportResult(
      report: _toRoadReportView(
        reportMap,
        mode: mode,
        segmentLabels: segmentLabels,
        requestId: reqId,
      ),
      routingRevision: routingRevision,
      restrictionStatus: restrictionStatus,
      reason: reason,
    );
  }

  Future<VerifyRoadReportResult> verifyRoadReport({
    required VerifyRoadReportCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final trimmedSource = command.sourceRef?.trim();
    final envelope = await _client.post(
      '/api/v1/road-reports/${command.reportId}/verify',
      accessToken: accessToken,
      headers: {'Idempotency-Key': command.idempotencyKey},
      body: <String, Object?>{
        'decision': command.decision.wireName,
        'expected_version': command.expectedVersion,
        'expected_routing_revision': command.expectedRoutingRevision,
        'reason': command.reason.trim(),
        if (command.reviewDueUtc != null)
          'review_due': command.reviewDueUtc!.toUtc().toIso8601String(),
        if (trimmedSource != null && trimmedSource.isNotEmpty)
          'source_ref': trimmedSource,
      },
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );

    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final reportId = WireJson.requiredUuid(data, 'report_id', requestId: reqId);
    final reportState = _parseReportState(
      WireJson.requiredString(data, 'report_state', requestId: reqId),
      requestId: reqId,
    );
    final reportVersion = WireJson.requiredInt(
      data,
      'report_version',
      requestId: reqId,
    );
    final routingRevision = WireJson.requiredInt(
      data,
      'routing_revision',
      requestId: reqId,
    );
    final rawRestriction = data['restriction'];
    RoadRestrictionStatus? restrictionStatus;
    DateTime? reviewDueUtc;
    String? reason;
    String? sourceRef;
    if (rawRestriction != null) {
      final resMap = WireJson.asMap(rawRestriction, requestId: reqId);
      restrictionStatus = _parseRestrictionStatus(
        WireJson.requiredString(resMap, 'state', requestId: reqId),
        requestId: reqId,
      );
      reviewDueUtc = WireJson.optionalRfc3339(
        resMap,
        'review_due',
        requestId: reqId,
      );
      reason = WireJson.requiredString(resMap, 'reason', requestId: reqId);
      sourceRef = WireJson.optionalString(
        resMap,
        'source_ref',
        requestId: reqId,
      );
    }

    return VerifyRoadReportResult(
      reportId: reportId,
      reportState: reportState,
      reportVersion: reportVersion,
      routingRevision: routingRevision,
      restrictionStatus: restrictionStatus,
      reviewDueUtc: reviewDueUtc,
      reason: reason,
      sourceRef: sourceRef,
    );
  }

  RoadReportView _toRoadReportView(
    Map<String, dynamic> row, {
    required AppMode mode,
    required Map<String, String> segmentLabels,
    required String requestId,
    bool isOwnReport = false,
  }) {
    final reportId = WireJson.requiredUuid(
      row,
      'report_id',
      requestId: requestId,
    );
    final graphVersion = WireJson.requiredInt(
      row,
      'graph_version',
      requestId: requestId,
    );
    final segmentId = WireJson.requiredUuid(
      row,
      'segment_id',
      requestId: requestId,
    );
    final category = _parseCategory(
      WireJson.requiredString(row, 'category', requestId: requestId),
      requestId: requestId,
    );
    final dirRaw = WireJson.optionalString(
      row,
      'direction',
      requestId: requestId,
    );
    final profileRaw = WireJson.optionalString(
      row,
      'profile',
      requestId: requestId,
    );
    final observedAt = WireJson.requiredRfc3339(
      row,
      'observed_at',
      requestId: requestId,
    );
    final receivedAt = WireJson.requiredRfc3339(
      row,
      'received_at',
      requestId: requestId,
    );
    final state = _parseReportState(
      WireJson.requiredString(row, 'state', requestId: requestId),
      requestId: requestId,
    );
    final version = WireJson.requiredInt(row, 'version', requestId: requestId);
    final note = WireJson.optionalString(row, 'note', requestId: requestId);
    final photoDataUrl = WireJson.optionalString(
      row,
      'photo_data_url',
      requestId: requestId,
    );
    final endorsementCount =
        (row['endorsement_count'] as num?)?.toInt() ?? 0;
    final requiredEndorsements =
        (row['required_endorsements'] as num?)?.toInt() ?? 2;
    final hasOwnEndorsement = row['has_own_endorsement'] == true;
    final rowIsOwn = row['is_own_report'] == true;

    return RoadReportView(
      reportId: reportId,
      graphVersion: graphVersion,
      segmentId: segmentId,
      segmentLabel: segmentLabels[segmentId] ?? 'Segmen koridor',
      category: category,
      direction: dirRaw == null
          ? null
          : _parseDirection(dirRaw, requestId: requestId),
      profile: profileRaw == null
          ? null
          : _parseProfileWire(profileRaw, requestId: requestId),
      observedAtUtc: observedAt,
      receivedAtUtc: receivedAt,
      state: state,
      version: version,
      mode: mode,
      note: note,
      photoDataUrl: photoDataUrl,
      endorsementCount: endorsementCount,
      requiredEndorsements: requiredEndorsements,
      hasOwnEndorsement: hasOwnEndorsement,
      isOwnReport: isOwnReport || rowIsOwn,
    );
  }

  RoadTravelProfile _mapTravelProfile(TravelProfile profile) =>
      _parseProfileWire(profile.wireName);

  TravelProfile _toRoutingProfile(RoadTravelProfile profile) =>
      switch (profile) {
        RoadTravelProfile.walk => TravelProfile.walk,
        RoadTravelProfile.wheelchair => TravelProfile.wheelchair,
        RoadTravelProfile.motorcycle => TravelProfile.motorcycle,
        RoadTravelProfile.car => TravelProfile.car,
        RoadTravelProfile.evacVehicle => TravelProfile.evacuationVehicle,
      };

  CorridorRouteStatus _mapRouteStatus(RouteStatus status) => switch (status) {
    RouteStatus.available => CorridorRouteStatus.available,
    RouteStatus.noRoute => CorridorRouteStatus.noRoute,
    RouteStatus.outsideCoverage => CorridorRouteStatus.outsideCoverage,
    RouteStatus.staleGraph => CorridorRouteStatus.staleGraph,
    RouteStatus.destinationUnavailable =>
      CorridorRouteStatus.destinationUnavailable,
    RouteStatus.reviewRequired => CorridorRouteStatus.reviewRequired,
  };

  RoadTravelProfile _parseProfileWire(String wire, {String? requestId}) {
    for (final p in RoadTravelProfile.values) {
      if (p.wireName == wire) return p;
    }
    throw AppFailure.malformedPayload(requestId: requestId);
  }

  RoadDirection _parseDirection(String wire, {String? requestId}) {
    for (final d in RoadDirection.values) {
      if (d.wireName == wire) return d;
    }
    throw AppFailure.malformedPayload(requestId: requestId);
  }

  RoadReportCategory _parseCategory(String wire, {String? requestId}) {
    for (final c in RoadReportCategory.values) {
      if (c.wireName == wire) return c;
    }
    throw AppFailure.malformedPayload(requestId: requestId);
  }

  RoadReportState _parseReportState(String wire, {String? requestId}) {
    for (final s in RoadReportState.values) {
      if (s.wireName == wire) return s;
    }
    throw AppFailure.malformedPayload(requestId: requestId);
  }

  RoadRestrictionStatus _parseRestrictionStatus(
    String wire, {
    String? requestId,
  }) {
    for (final s in RoadRestrictionStatus.values) {
      if (s.wireName == wire) return s;
    }
    throw AppFailure.malformedPayload(requestId: requestId);
  }
}
