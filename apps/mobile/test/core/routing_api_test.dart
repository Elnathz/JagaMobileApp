import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _TestMonotonicClock {
  Duration elapsed = Duration.zero;

  Duration read() => elapsed;

  void advance(Duration duration) => elapsed += duration;
}

class _RoutingAdapter implements HttpClientAdapter {
  _RoutingAdapter(this._responses, {List<String>? serverTimes})
    : _serverTimes = List<String>.of(serverTimes ?? const []);

  final List<Object?> _responses;
  final List<String> _serverTimes;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final data = _responses.removeAt(0);
    return ResponseBody.fromString(
      jsonEncode({
        'data': data,
        'meta': {
          'request_id': 'route-request',
          'server_time': _serverTimes.isEmpty
              ? '2026-12-12T09:00:00Z'
              : _serverTimes.removeAt(0),
          'mode': 'fixture',
        },
      }),
      200,
      headers: const {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _nodeId = '10000000-0000-4000-8000-000000000001';
const _siteId = '20000000-0000-4000-8000-000000000001';
const _edgeId = '30000000-0000-4000-8000-000000000001';

Map<String, Object?> _node({
  bool manualStartAllowed = true,
  Object? lat = -7.5,
}) => {
  'node_id': _nodeId,
  'label': 'Simpang Simulasi',
  'kind': 'JUNCTION',
  'lat': lat,
  'lon': 110.4,
  'site_id': null,
  'manual_start_allowed': manualStartAllowed,
};

Map<String, Object?> _destination({
  bool eligible = true,
  String nodeId = '10000000-0000-4000-8000-000000000002',
}) => {
  'site_id': _siteId,
  'node_id': nodeId,
  'label': 'Posko Simulasi',
  'kind': 'SHELTER',
  'state': 'open',
  'eligible': eligible,
};

Map<String, Object?> _point({Object? lat = -7.5, Object? lon = 110.4}) => {
  'lat': lat,
  'lon': lon,
};

Map<String, Object?> _snapshot({
  String mode = 'operational',
  String dataMode = 'fixture',
  bool manualStartAllowed = true,
  bool destinationEligible = true,
  Object? latitude = -7.5,
  Object? segmentStatus,
  int routingRevision = 8,
  String destinationNodeId = '10000000-0000-4000-8000-000000000002',
}) => {
  'graph_version': 3,
  'routing_revision': routingRevision,
  'as_of': '2026-12-12T08:59:00Z',
  'source_ref': 'SIMULASI:fixture-graph-v1',
  'mode': mode,
  'data_mode': dataMode,
  'nodes': [_node(manualStartAllowed: manualStartAllowed, lat: latitude)],
  'destinations': [
    _destination(eligible: destinationEligible, nodeId: destinationNodeId),
  ],
  'segments': [
    {
      'segment_id': _edgeId,
      'from_node_id': _nodeId,
      'to_node_id': '10000000-0000-4000-8000-000000000002',
      'geometry': [_point(), _point(lat: -7.51, lon: 110.41)],
      'length_m': 500,
      'direction': 'ONE_WAY',
      'travel_profiles': ['WALK', 'WHEELCHAIR'],
      'status': segmentStatus,
      'review_due': null,
      'source_ref': 'SIMULASI:fixture-edge-v1',
    },
  ],
};

Map<String, Object?> _route({
  String status = 'AVAILABLE',
  String mode = 'operational',
  String dataMode = 'fixture',
  int graphVersion = 3,
  int routingRevision = 8,
  bool safetyGuarantee = false,
  List<String>? edgeIds,
  List<Object?>? geometry,
  int? distanceMeters,
  String? validUntil = '2026-12-12T09:15:00Z',
}) => {
  'status': status,
  'reason': status == 'AVAILABLE' ? null : 'Tidak ada jalur pada graph ini.',
  'edge_ids': edgeIds ?? (status == 'AVAILABLE' ? [_edgeId] : <String>[]),
  'geometry':
      geometry ??
      (status == 'AVAILABLE'
          ? [_point(), _point(lat: -7.51, lon: 110.41)]
          : <Object?>[]),
  'distance_m': distanceMeters ?? (status == 'AVAILABLE' ? 500 : null),
  'graph_version': graphVersion,
  'routing_revision': routingRevision,
  'computed_at': '2026-12-12T09:00:00Z',
  'valid_until': validUntil,
  'source_ref': 'SIMULASI:fixture-graph-v1',
  'mode': mode,
  'data_mode': dataMode,
  'is_safety_guarantee': safetyGuarantee,
};

({RoutingApi api, _RoutingAdapter adapter}) _api(
  List<Object?> responses, {
  List<String>? serverTimes,
  _TestMonotonicClock? clock,
}) {
  final adapter = _RoutingAdapter(responses, serverTimes: serverTimes);
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  )..httpClientAdapter = adapter;
  return (
    api: RoutingApi(ApiClient(dio), monotonicElapsed: clock?.read),
    adapter: adapter,
  );
}

void main() {
  group('WBS 2.21 routing API', () {
    test(
      'loads a versioned snapshot in the requested operational mode',
      () async {
        final harness = _api(
          [_snapshot()],
          serverTimes: ['2026-12-12T11:00:00+02:00'],
        );

        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );

        expect(snapshot.community, 'sim-desa');
        expect(snapshot.serverTimeUtc, DateTime.utc(2026, 12, 12, 9));
        expect(snapshot.graphVersion, 3);
        expect(snapshot.routingRevision, 8);
        expect(snapshot.dataMode, DataMode.fixture);
        expect(snapshot.nodes.single.manualStartAllowed, isTrue);
        expect(snapshot.destinations.single.eligible, isTrue);
        expect(snapshot.segments.single.lengthMeters, 500);
        expect(harness.adapter.requests.single.path, '/api/v1/public/roads');
        expect(harness.adapter.requests.single.queryParameters, {
          'community': 'sim-desa',
          'mode': 'operational',
        });
      },
    );

    test('rejects a snapshot reused for another community', () async {
      final harness = _api([_snapshot()]);
      final snapshot = await harness.api.fetchSnapshot(
        community: 'sim-desa',
        mode: AppMode.operational,
        expectedDataMode: DataMode.fixture,
      );

      await expectLater(
        harness.api.calculateRoute(
          community: 'other-community',
          snapshot: snapshot,
          startNodeId: _nodeId,
          destinationSiteId: _siteId,
          profile: TravelProfile.walk,
        ),
        throwsA(
          isA<AppFailure>().having(
            (failure) => failure.code,
            'code',
            'ROUTE_COMMUNITY_CHANGED',
          ),
        ),
      );
      expect(harness.adapter.requests, hasLength(1));
    });

    test('calculates from a selected graph node without sending GPS', () async {
      final harness = _api(
        [_snapshot(), _route()],
        serverTimes: ['2026-12-12T09:00:00Z', '2026-12-12T09:05:00Z'],
      );
      final snapshot = await harness.api.fetchSnapshot(
        community: 'sim-desa',
        mode: AppMode.operational,
        expectedDataMode: DataMode.fixture,
      );

      final route = await harness.api.calculateRoute(
        community: 'sim-desa',
        snapshot: snapshot,
        startNodeId: _nodeId,
        destinationSiteId: _siteId,
        profile: TravelProfile.walk,
      );

      expect(route.status, RouteStatus.available);
      expect(route.serverTimeUtc, DateTime.utc(2026, 12, 12, 9, 5));
      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isTrue);
      expect(route.isSafetyGuarantee, isFalse);
      expect(route.matchesSnapshot(snapshot), isTrue);
      expect(harness.adapter.requests[1].data, {
        'community': 'sim-desa',
        'mode': 'operational',
        'graph_version': 3,
        'routing_revision': 8,
        'start_node_id': _nodeId,
        'destination_site_id': _siteId,
        'profile': 'WALK',
      });
    });

    test(
      'rejects a route already expired at the server response time',
      () async {
        final harness = _api(
          [_snapshot(), _route()],
          serverTimes: ['2026-12-12T09:00:00Z', '2026-12-12T09:16:00Z'],
        );
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );
        final route = await harness.api.calculateRoute(
          community: 'sim-desa',
          snapshot: snapshot,
          startNodeId: _nodeId,
          destinationSiteId: _siteId,
          profile: TravelProfile.walk,
        );

        expect(route.validUntilUtc, DateTime.utc(2026, 12, 12, 9, 15));
        expect(route.serverTimeUtc, DateTime.utc(2026, 12, 12, 9, 16));
        expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isFalse);
      },
    );

    test('advances route expiry using monotonic elapsed time', () async {
      final clock = _TestMonotonicClock();
      final harness = _api(
        [_snapshot(), _route()],
        serverTimes: ['2026-12-12T09:00:00Z', '2026-12-12T09:05:00Z'],
        clock: clock,
      );
      final snapshot = await harness.api.fetchSnapshot(
        community: 'sim-desa',
        mode: AppMode.operational,
        expectedDataMode: DataMode.fixture,
      );
      final route = await harness.api.calculateRoute(
        community: 'sim-desa',
        snapshot: snapshot,
        startNodeId: _nodeId,
        destinationSiteId: _siteId,
        profile: TravelProfile.walk,
      );

      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isTrue);
      clock.advance(const Duration(minutes: 9, seconds: 59));
      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isTrue);
      clock.advance(const Duration(seconds: 1));
      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isFalse);
    });

    test('fails closed if the monotonic clock regresses', () async {
      final clock = _TestMonotonicClock();
      final harness = _api([_snapshot(), _route()], clock: clock);
      clock.advance(const Duration(seconds: 1));
      final snapshot = await harness.api.fetchSnapshot(
        community: 'sim-desa',
        mode: AppMode.operational,
        expectedDataMode: DataMode.fixture,
      );
      final route = await harness.api.calculateRoute(
        community: 'sim-desa',
        snapshot: snapshot,
        startNodeId: _nodeId,
        destinationSiteId: _siteId,
        profile: TravelProfile.walk,
      );

      clock.advance(const Duration(seconds: 1));
      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isTrue);
      clock.elapsed = Duration.zero;
      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isFalse);
    });

    test('allows an AVAILABLE path when valid_until is null', () async {
      final harness = _api([_snapshot(), _route(validUntil: null)]);
      final snapshot = await harness.api.fetchSnapshot(
        community: 'sim-desa',
        mode: AppMode.operational,
        expectedDataMode: DataMode.fixture,
      );
      final route = await harness.api.calculateRoute(
        community: 'sim-desa',
        snapshot: snapshot,
        startNodeId: _nodeId,
        destinationSiteId: _siteId,
        profile: TravelProfile.walk,
      );

      expect(route.validUntilUtc, isNull);
      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isTrue);
      expect(route.matchesSnapshot(snapshot), isTrue);
    });

    test(
      'accepts a zero-distance route only at the selected destination node',
      () async {
        final harness = _api([
          _snapshot(destinationNodeId: _nodeId),
          _route(
            edgeIds: const [],
            geometry: [_point()],
            distanceMeters: 0,
            validUntil: null,
          ),
        ]);
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );

        final route = await harness.api.calculateRoute(
          community: 'sim-desa',
          snapshot: snapshot,
          startNodeId: _nodeId,
          destinationSiteId: _siteId,
          profile: TravelProfile.walk,
        );

        expect(route.status, RouteStatus.available);
        expect(route.edgeIds, isEmpty);
        expect(route.geometry, hasLength(1));
        expect(route.distanceMeters, 0);
        expect(route.validUntilUtc, isNull);
        expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isFalse);
      },
    );

    test(
      'rejects a zero-distance result unless start equals destination',
      () async {
        final harness = _api([
          _snapshot(),
          _route(
            edgeIds: const [],
            geometry: [_point()],
            distanceMeters: 0,
            validUntil: null,
          ),
        ]);
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );

        await expectLater(
          harness.api.calculateRoute(
            community: 'sim-desa',
            snapshot: snapshot,
            startNodeId: _nodeId,
            destinationSiteId: _siteId,
            profile: TravelProfile.walk,
          ),
          throwsA(isA<AppFailure>()),
        );
      },
    );

    test('rejects nontrivial routes without edges or path geometry', () async {
      final invalidRoutes = [
        _route(
          edgeIds: const [],
          geometry: [_point(), _point(lat: -7.51, lon: 110.41)],
          distanceMeters: 500,
        ),
        _route(geometry: const [], distanceMeters: 500),
      ];

      for (final routeData in invalidRoutes) {
        final harness = _api([_snapshot(), routeData]);
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );

        await expectLater(
          harness.api.calculateRoute(
            community: 'sim-desa',
            snapshot: snapshot,
            startNodeId: _nodeId,
            destinationSiteId: _siteId,
            profile: TravelProfile.walk,
          ),
          throwsA(isA<AppFailure>()),
        );
      }
    });

    test(
      'zero-distance geometry must identify the selected start node',
      () async {
        final harness = _api([
          _snapshot(destinationNodeId: _nodeId),
          _route(
            edgeIds: const [],
            geometry: [_point(lat: -7.51, lon: 110.41)],
            distanceMeters: 0,
            validUntil: null,
          ),
        ]);
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );

        await expectLater(
          harness.api.calculateRoute(
            community: 'sim-desa',
            snapshot: snapshot,
            startNodeId: _nodeId,
            destinationSiteId: _siteId,
            profile: TravelProfile.walk,
          ),
          throwsA(isA<AppFailure>()),
        );
      },
    );

    test(
      'does not display a route from an old revision or after expiry',
      () async {
        final clock = _TestMonotonicClock();
        final harness = _api([_snapshot(), _route()], clock: clock);
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );
        final route = await harness.api.calculateRoute(
          community: 'sim-desa',
          snapshot: snapshot,
          startNodeId: _nodeId,
          destinationSiteId: _siteId,
          profile: TravelProfile.walk,
        );
        final newerSnapshot = await _api([_snapshot(routingRevision: 9)]).api
            .fetchSnapshot(
              community: 'sim-desa',
              mode: AppMode.operational,
              expectedDataMode: DataMode.fixture,
            );

        expect(
          route.canDisplayPolylineFor(currentSnapshot: newerSnapshot),
          isFalse,
        );
        clock.advance(const Duration(minutes: 15));
        expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isFalse);
      },
    );

    test('represents no-route as a result, not a fabricated path', () async {
      final harness = _api([_snapshot(), _route(status: 'NO_ROUTE')]);
      final snapshot = await harness.api.fetchSnapshot(
        community: 'sim-desa',
        mode: AppMode.operational,
        expectedDataMode: DataMode.fixture,
      );

      final route = await harness.api.calculateRoute(
        community: 'sim-desa',
        snapshot: snapshot,
        startNodeId: _nodeId,
        destinationSiteId: _siteId,
        profile: TravelProfile.walk,
      );

      expect(route.status, RouteStatus.noRoute);
      expect(route.canDisplayPolylineFor(currentSnapshot: snapshot), isFalse);
      expect(route.geometry, isEmpty);
      expect(route.distanceMeters, isNull);
    });

    test('rejects mode and fixture/live mismatches', () async {
      final wrongMode = _api([_snapshot(mode: 'drill')]);
      await expectLater(
        wrongMode.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        ),
        throwsA(isA<AppFailure>()),
      );

      final wrongDataMode = _api([_snapshot(dataMode: 'live')]);
      await expectLater(
        wrongDataMode.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        ),
        throwsA(isA<AppFailure>()),
      );
    });

    test('rejects drill requests locally on public endpoints', () async {
      final harness = _api([]);

      await expectLater(
        harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.drill,
          expectedDataMode: DataMode.fixture,
        ),
        throwsA(isA<AppFailure>()),
      );

      final drillSnapshot = RoadSnapshot(
        community: 'sim-desa',
        graphVersion: 1,
        routingRevision: 1,
        asOfUtc: DateTime.utc(2026, 12, 12),
        serverTimeUtc: DateTime.utc(2026, 12, 12),
        sourceRef: 'SIMULASI:fixture-graph-v1',
        mode: AppMode.drill,
        dataMode: DataMode.fixture,
        nodes: const <RoadNode>[],
        destinations: const <RoutingDestination>[],
        segments: const <RoadSegment>[],
      );
      await expectLater(
        harness.api.calculateRoute(
          community: 'sim-desa',
          snapshot: drillSnapshot,
          startNodeId: _nodeId,
          destinationSiteId: _siteId,
          profile: TravelProfile.walk,
        ),
        throwsA(isA<AppFailure>()),
      );
      expect(harness.adapter.requests, isEmpty);
    });

    test('parses each published road restriction state', () async {
      const statuses = <String, RoadRestrictionStatus>{
        'CLOSED': RoadRestrictionStatus.closed,
        'LIMITED': RoadRestrictionStatus.limited,
        'UNKNOWN': RoadRestrictionStatus.unknown,
        'OPEN_REVIEWED': RoadRestrictionStatus.openReviewed,
      };

      for (final entry in statuses.entries) {
        final harness = _api([_snapshot(segmentStatus: entry.key)]);
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );

        expect(snapshot.segments.single.status, entry.value);
      }
    });

    test(
      'denies unconfirmed start nodes and ineligible destinations',
      () async {
        final noManualStart = _api([_snapshot(manualStartAllowed: false)]);
        final startSnapshot = await noManualStart.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );
        await expectLater(
          noManualStart.api.calculateRoute(
            community: 'sim-desa',
            snapshot: startSnapshot,
            startNodeId: _nodeId,
            destinationSiteId: _siteId,
            profile: TravelProfile.walk,
          ),
          throwsA(
            isA<AppFailure>().having(
              (failure) => failure.kind,
              'kind',
              AppFailureKind.validation,
            ),
          ),
        );
        expect(noManualStart.adapter.requests, hasLength(1));

        final unavailable = _api([_snapshot(destinationEligible: false)]);
        final destinationSnapshot = await unavailable.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );
        await expectLater(
          unavailable.api.calculateRoute(
            community: 'sim-desa',
            snapshot: destinationSnapshot,
            startNodeId: _nodeId,
            destinationSiteId: _siteId,
            profile: TravelProfile.walk,
          ),
          throwsA(isA<AppFailure>()),
        );
        expect(unavailable.adapter.requests, hasLength(1));
      },
    );

    test(
      'does not accept an available route from another snapshot revision',
      () async {
        final harness = _api([_snapshot(), _route(routingRevision: 9)]);
        final snapshot = await harness.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        );

        await expectLater(
          harness.api.calculateRoute(
            community: 'sim-desa',
            snapshot: snapshot,
            startNodeId: _nodeId,
            destinationSiteId: _siteId,
            profile: TravelProfile.walk,
          ),
          throwsA(
            isA<AppFailure>().having(
              (failure) => failure.code,
              'code',
              'ROUTE_SNAPSHOT_CHANGED',
            ),
          ),
        );
      },
    );

    test('fails closed on invalid geometry and safety claims', () async {
      final invalidGeometry = _api([_snapshot(latitude: 95)]);
      await expectLater(
        invalidGeometry.api.fetchSnapshot(
          community: 'sim-desa',
          mode: AppMode.operational,
          expectedDataMode: DataMode.fixture,
        ),
        throwsA(isA<AppFailure>()),
      );

      final safetyClaim = _api([_snapshot(), _route(safetyGuarantee: true)]);
      final snapshot = await safetyClaim.api.fetchSnapshot(
        community: 'sim-desa',
        mode: AppMode.operational,
        expectedDataMode: DataMode.fixture,
      );
      await expectLater(
        safetyClaim.api.calculateRoute(
          community: 'sim-desa',
          snapshot: snapshot,
          startNodeId: _nodeId,
          destinationSiteId: _siteId,
          profile: TravelProfile.walk,
        ),
        throwsA(isA<AppFailure>()),
      );
    });
  });
}
