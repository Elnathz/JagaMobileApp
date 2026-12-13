import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _MockRoutingAdapter implements HttpClientAdapter {
  _MockRoutingAdapter(this._responder);

  final FutureOr<ResponseBody> Function(RequestOptions options) _responder;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => _responder(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonEnvelope(Object? data) => ResponseBody.fromString(
  jsonEncode({
    'data': data,
    'meta': {
      'request_id': 'req-route-1',
      'server_time': '2026-12-13T08:00:00Z',
      'mode': 'fixture',
    },
  }),
  200,
  headers: const {
    'content-type': ['application/json'],
  },
);

void main() {
  const communityId = '10000000-0000-4000-8000-000000000001';
  const nodeA = '10000000-0000-4000-8000-000000000a01';
  const nodeB = '10000000-0000-4000-8000-000000000a02';
  const segAB = '10000000-0000-4000-8000-000000000b01';
  const siteId = '10000000-0000-4000-8000-000000000061';

  group('WBS 3.18 FakeJagaRepository Dijkstra & restriction rules', () {
    test(
      'selects shortest 500m route, reroutes 800m for car when A->B closed, and returns noRoute for wheelchair',
      () async {
        final fixedNow = DateTime.now().toUtc();
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final relLogin = await repo.login(
          username: 'relawan',
          password: 'demo-password',
          deviceLabel: 'Test',
        );
        expect(relLogin.failureOrNull, isNull);

        final initialGraph = (await repo
            .watchRoadGraph(AppMode.operational)
            .first)!;
        final startNode = initialGraph.nodes.first.nodeId;
        final destSite = initialGraph.destinations.single.siteId;

        final shortest = await repo.calculateCorridorRoute(
          startNodeId: startNode,
          destinationSiteId: destSite,
          profile: RoadTravelProfile.car,
        );
        expect(shortest.failureOrNull, isNull);
        final r1 = shortest.dataOrNull!;
        expect(r1.status, CorridorRouteStatus.available);
        expect(r1.distanceMeters, 500);
        expect(r1.canDisplayPolylineFor(initialGraph), isTrue);

        // Relawan submits & Koordinator Desa verifies CLOSED restriction on A -> B
        final report = await repo.submitRoadReport(
          CreateRoadReportCommand(
            idempotencyKey: 'idem-close-ab-1',
            mode: AppMode.operational,
            graphVersion: initialGraph.graphVersion,
            segmentId: initialGraph.segments.first.segmentId,
            category: RoadReportCategory.closed,
            observedAtUtc: fixedNow,
            note: 'Tertutup material longsor',
          ),
        );
        expect(report.failureOrNull, isNull);
        final koorLogin = await repo.login(
          username: 'koor_desa',
          password: 'demo-password',
          deviceLabel: 'Test',
        );
        expect(koorLogin.failureOrNull, isNull);
        final verified = await repo.verifyRoadReport(
          VerifyRoadReportCommand(
            reportId: report.dataOrNull!.reportId,
            idempotencyKey: 'idem-verify-ab-1',
            mode: AppMode.operational,
            decision: RoadVerifyDecision.closed,
            expectedVersion: report.dataOrNull!.version,
            expectedRoutingRevision: initialGraph.routingRevision,
            reason: 'Ditutup sementara oleh tim desa',
          ),
        );
        expect(verified.failureOrNull, isNull);

        final updatedGraph = (await repo
            .watchRoadGraph(AppMode.operational)
            .first)!;
        // Stale snapshot from before verification must NOT keep rendering old polyline!
        expect(r1.canDisplayPolylineFor(updatedGraph), isFalse);

        final reroutedCar = await repo.calculateCorridorRoute(
          startNodeId: startNode,
          destinationSiteId: destSite,
          profile: RoadTravelProfile.car,
        );
        expect(reroutedCar.dataOrNull?.status, CorridorRouteStatus.available);
        expect(reroutedCar.dataOrNull?.distanceMeters, 800);

        final wheelchair = await repo.calculateCorridorRoute(
          startNodeId: startNode,
          destinationSiteId: destSite,
          profile: RoadTravelProfile.wheelchair,
        );
        expect(wheelchair.dataOrNull?.status, CorridorRouteStatus.noRoute);
        expect(wheelchair.dataOrNull?.geometry, isEmpty);
      },
    );

    test(
      'degrades expired OPEN_REVIEWED corridor to reviewRequired without polyline',
      () {
        final now = DateTime.utc(2026, 12, 13, 8, 0, 0);
        final snapshot = RoadGraphSnapshotView(
          graphVersion: 1,
          routingRevision: 2,
          asOfUtc: now,
          sourceRef: 'SIMULASI',
          mode: AppMode.operational,
          dataMode: DataMode.fixture,
          destinations: const [
            RoadDestinationView(
              siteId: siteId,
              nodeId: nodeB,
              label: 'Posko B',
              kind: 'SHELTER',
              state: 'open',
              eligible: true,
            ),
          ],
          nodes: const [
            RoadNodeView(
              nodeId: nodeA,
              label: 'Simpul A',
              kind: 'JUNCTION',
              latitude: -7.58,
              longitude: 110.43,
            ),
            RoadNodeView(
              nodeId: nodeB,
              label: 'Posko B',
              kind: 'SHELTER',
              latitude: -7.59,
              longitude: 110.44,
              siteId: siteId,
              manualStartAllowed: false,
            ),
          ],
          segments: [
            RoadSegmentView(
              segmentId: segAB,
              fromNodeId: nodeA,
              toNodeId: nodeB,
              label: 'A -> B',
              geometry: const [
                RoadPointView(latitude: -7.58, longitude: 110.43),
                RoadPointView(latitude: -7.59, longitude: 110.44),
              ],
              lengthM: 300,
              direction: RoadDirection.twoWay,
              travelProfiles: const [RoadTravelProfile.walk],
              sourceRef: 'SIMULASI',
              status: RoadRestrictionStatus.openReviewed,
              reviewDueUtc: now.subtract(const Duration(minutes: 1)),
            ),
          ],
        );

        final res = CorridorRouter.calculate(
          snapshot: snapshot,
          sites: const [],
          startNodeId: nodeA,
          destinationSiteId: siteId,
          profile: RoadTravelProfile.walk,
          nowUtc: now,
        );
        expect(res.status, CorridorRouteStatus.reviewRequired);
        expect(res.geometry, isEmpty);
        expect(res.canDisplayPolylineFor(snapshot), isFalse);

        final outside = CorridorRouter.calculate(
          snapshot: snapshot,
          sites: const [],
          startNodeId: nodeB, // manualStartAllowed: false
          destinationSiteId: siteId,
          profile: RoadTravelProfile.walk,
          nowUtc: now,
        );
        expect(outside.status, CorridorRouteStatus.outsideCoverage);
      },
    );
  });

  group('WBS 3.18 HttpJagaRepository routing wiring', () {
    test(
      'routes via /public/routes/calculate, rejects drill mode, and refreshes graph on staleGraph',
      () async {
        var revision = 1;
        var graphFetches = 0;
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
        dio.httpClientAdapter = _MockRoutingAdapter((req) {
          if (req.uri.path == '/api/v1/public/roads') {
            graphFetches++;
            return _jsonEnvelope({
              'graph_version': 1,
              'routing_revision': revision,
              'as_of': '2026-12-13T08:00:00Z',
              'source_ref': 'BPBD Peta Evakuasi',
              'mode': 'operational',
              'data_mode': 'fixture',
              'nodes': [
                {
                  'node_id': nodeA,
                  'label': 'Simpang A',
                  'kind': 'JUNCTION',
                  'lat': -7.58,
                  'lon': 110.43,
                  'site_id': null,
                  'manual_start_allowed': true,
                },
                {
                  'node_id': nodeB,
                  'label': 'Posko B',
                  'kind': 'SHELTER',
                  'lat': -7.59,
                  'lon': 110.44,
                  'site_id': siteId,
                  'manual_start_allowed': false,
                },
              ],
              'destinations': [
                {
                  'site_id': siteId,
                  'node_id': nodeB,
                  'label': 'Posko B',
                  'kind': 'SHELTER',
                  'state': 'open',
                  'eligible': true,
                },
              ],
              'segments': [
                {
                  'segment_id': segAB,
                  'from_node_id': nodeA,
                  'to_node_id': nodeB,
                  'geometry': [
                    {'lat': -7.58, 'lon': 110.43},
                    {'lat': -7.59, 'lon': 110.44},
                  ],
                  'length_m': 450,
                  'direction': 'TWO_WAY',
                  'travel_profiles': ['WALK', 'CAR'],
                  'status': null,
                  'review_due': null,
                  'source_ref': 'BPBD',
                },
              ],
            });
          }
          if (req.uri.path == '/api/v1/public/routes/calculate') {
            final status = revision == 1 ? 'AVAILABLE' : 'STALE_GRAPH';
            return _jsonEnvelope({
              'status': status,
              'reason': status == 'STALE_GRAPH'
                  ? 'Revisi koridor berubah'
                  : null,
              'edge_ids': status == 'AVAILABLE' ? [segAB] : <String>[],
              'geometry': status == 'AVAILABLE'
                  ? [
                      {'lat': -7.58, 'lon': 110.43},
                      {'lat': -7.59, 'lon': 110.44},
                    ]
                  : <Object?>[],
              'distance_m': status == 'AVAILABLE' ? 450 : null,
              'graph_version': 1,
              'routing_revision': revision,
              'computed_at': '2026-12-13T08:00:00Z',
              'valid_until': null,
              'source_ref': 'BPBD Peta Evakuasi',
              'mode': 'operational',
              'data_mode': 'fixture',
              'is_safety_guarantee': false,
            });
          }
          throw StateError('Unhandled ${req.method} ${req.uri.path}');
        });

        final client = ApiClient(dio);
        final repo = HttpJagaRepository(
          client: client,
          database: db,
          projectionSecrets: InMemorySecretStore(),
          publicCommunity: communityId,
        );
        addTearDown(repo.dispose);

        final drillRes = await repo.calculateCorridorRoute(
          startNodeId: nodeA,
          destinationSiteId: siteId,
          profile: RoadTravelProfile.walk,
          mode: AppMode.drill,
        );
        expect(drillRes.isSuccess, isFalse);
        expect(drillRes.failureOrNull?.code, 'DRILL_ROUTING_UNAVAILABLE');

        final okRes = await repo.calculateCorridorRoute(
          startNodeId: nodeA,
          destinationSiteId: siteId,
          profile: RoadTravelProfile.walk,
          mode: AppMode.operational,
        );
        expect(okRes.failureOrNull, isNull);
        final route = okRes.dataOrNull!;
        expect(route.status, CorridorRouteStatus.available);
        expect(route.distanceMeters, 450);
        final snap = (await repo.watchRoadGraph(AppMode.operational).first)!;
        expect(route.canDisplayPolylineFor(snap), isTrue);

        revision = 2;
        final staleRes = await repo.calculateCorridorRoute(
          startNodeId: nodeA,
          destinationSiteId: siteId,
          profile: RoadTravelProfile.walk,
          mode: AppMode.operational,
        );
        expect(staleRes.failureOrNull, isNull);
        expect(staleRes.dataOrNull?.status, CorridorRouteStatus.staleGraph);
        expect(graphFetches, greaterThanOrEqualTo(2));
      },
    );
  });
}
