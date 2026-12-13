import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/core/core.dart';

typedef _Responder = FutureOr<ResponseBody> Function(RequestOptions options);

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._responder);

  final _Responder _responder;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => _responder(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  int statusCode,
  Object? body, {
  String mode = 'fixture',
  int? scopeEpoch,
}) {
  final payload = statusCode >= 400
      ? body
      : <String, Object?>{
          'data': body,
          'meta': <String, Object?>{
            'request_id': 'req-317-1',
            'server_time': '2026-12-13T10:00:00Z',
            'mode': mode,
            'scope_epoch': ?scopeEpoch,
          },
        };
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: const {
      'content-type': ['application/json'],
    },
  );
}

const _nodeA = '10000000-0000-4000-8000-000000000a01';
const _nodeB = '10000000-0000-4000-8000-000000000a02';
const _segAB = '10000000-0000-4000-8000-000000000b01';

Map<String, Object?> _roadGraphJson({
  required int routingRevision,
  String? segmentStatus,
}) => {
  'graph_version': 1,
  'routing_revision': routingRevision,
  'as_of': '2026-12-13T10:00:00Z',
  'source_ref': 'SIMULASI_GRAPH_V1',
  'mode': 'operational',
  'data_mode': 'fixture',
  'nodes': [
    {
      'node_id': _nodeA,
      'label': 'Simpang A',
      'kind': 'JUNCTION',
      'lat': -7.54,
      'lon': 110.44,
      'site_id': null,
      'manual_start_allowed': true,
    },
    {
      'node_id': _nodeB,
      'label': 'Posko Balai',
      'kind': 'SHELTER',
      'lat': -7.55,
      'lon': 110.45,
      'site_id': '10000000-0000-4000-8000-000000000301',
      'manual_start_allowed': true,
    },
  ],
  'segments': [
    {
      'segment_id': _segAB,
      'from_node_id': _nodeA,
      'to_node_id': _nodeB,
      'label': 'Jalan Merapi 1',
      'geometry': [
        {'lat': -7.54, 'lon': 110.44},
        {'lat': -7.55, 'lon': 110.45},
      ],
      'length_m': 500,
      'direction': 'TWO_WAY',
      'travel_profiles': ['WALK', 'CAR'],
      'status': segmentStatus,
      'review_due': null,
      'source_ref': 'SIMULASI_GRAPH_V1',
      'restriction_reason': segmentStatus == 'CLOSED'
          ? 'Tertutup material vulkanik'
          : null,
    },
  ],
  'destinations': [
    {
      'site_id': '10000000-0000-4000-8000-000000000301',
      'node_id': _nodeB,
      'label': 'Posko Balai',
      'kind': 'SHELTER',
      'state': 'open',
      'eligible': true,
    },
  ],
};

void main() {
  const accountId = '10000000-0000-4000-8000-000000000014';
  const membershipId = '10000000-0000-4000-8000-000000000014';
  const communityId = '10000000-0000-4000-8000-000000000001';

  group('WBS 3.17 Corridor Cache, Offline Draft & SSE Invalidation', () {
    test(
      'PublicCache persists RoadGraphSnapshotView across DB restart and isolates fixture vs live',
      () async {
        final dir = await Directory.systemTemp.createTemp('jaga_317_cache_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final dbFile = File('${dir.path}/jaga.sqlite');

        final graphFixture = RoadGraphSnapshotView(
          graphVersion: 1,
          routingRevision: 3,
          asOfUtc: DateTime.utc(2026, 12, 13, 10, 0),
          sourceRef: 'SIMULASI_GRAPH_V1',
          mode: AppMode.operational,
          dataMode: DataMode.fixture,
          nodes: const [
            RoadNodeView(
              nodeId: 'node-a',
              label: 'Simpang A',
              kind: 'INTERSECTION',
              latitude: -7.54,
              longitude: 110.44,
            ),
          ],
          segments: const [
            RoadSegmentView(
              segmentId: _segAB,
              fromNodeId: 'node-a',
              toNodeId: 'node-b',
              label: 'Jalan Merapi 1',
              geometry: [
                RoadPointView(latitude: -7.54, longitude: 110.44),
                RoadPointView(latitude: -7.55, longitude: 110.45),
              ],
              lengthM: 500,
              direction: RoadDirection.twoWay,
              travelProfiles: [RoadTravelProfile.walk],
              sourceRef: 'SIMULASI_GRAPH_V1',
              status: RoadRestrictionStatus.openReviewed,
            ),
          ],
        );

        final db1 = JagaDatabase(NativeDatabase(dbFile));
        await PublicCache(db1).replaceRoadGraphSnapshot(
          communityId: communityId,
          graph: graphFixture,
          cachedAtUtc: DateTime.utc(2026, 12, 13, 10, 1),
        );
        await db1.close();

        final db2 = JagaDatabase(NativeDatabase(dbFile));
        addTearDown(db2.close);
        final cache2 = PublicCache(db2);
        final restored = await cache2.readRoadGraphSnapshot(
          mode: AppMode.operational,
          dataMode: DataMode.fixture,
        );
        expect(restored, isNotNull);
        expect(restored!.routingRevision, 3);
        expect(
          restored.segments.single.status,
          RoadRestrictionStatus.openReviewed,
        );

        // Live mode must never read fixture graph
        expect(
          await cache2.readRoadGraphSnapshot(
            mode: AppMode.operational,
            dataMode: DataMode.live,
          ),
          isNull,
        );
      },
    );

    test(
      'HttpJagaRepository hydrates cached road graph offline, preserves failed road report as local draft, flushes on syncNow, and invalidates active route on SSE graph bump',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        var offline = false;
        var currentRevision = 1;
        var postedReportCount = 0;
        String? lastPostedIdem;
        final calls = <String>[];

        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.invalid'))
          ..httpClientAdapter = _MockAdapter((options) async {
            calls.add('${options.method} ${options.path}');
            if (offline) {
              throw DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
                error: const SocketException('Offline'),
              );
            }
            final path = options.path;
            if (path == '/api/v1/public/volcanoes' ||
                path == '/api/v1/public/reports' ||
                path == '/api/v1/public/guides' ||
                path == '/api/v1/public/sites') {
              return _jsonResponse(200, const <Object?>[]);
            }
            if (path == '/api/v1/public/roads') {
              return _jsonResponse(
                200,
                _roadGraphJson(
                  routingRevision: currentRevision,
                  segmentStatus: currentRevision > 1 ? 'CLOSED' : null,
                ),
              );
            }
            if (path == '/api/v1/public/routes/calculate') {
              return _jsonResponse(200, {
                'status': 'AVAILABLE',
                'reason': null,
                'edge_ids': [_segAB],
                'geometry': [
                  {'lat': -7.54, 'lon': 110.44},
                  {'lat': -7.55, 'lon': 110.45},
                ],
                'distance_m': 500,
                'graph_version': 1,
                'routing_revision': currentRevision,
                'computed_at': '2026-12-13T10:00:00Z',
                'valid_until': null,
                'source_ref': 'SIMULASI_GRAPH_V1',
                'mode': 'operational',
                'data_mode': 'fixture',
                'is_safety_guarantee': false,
              });
            }
            if (path == '/api/v1/auth/login') {
              return _jsonResponse(200, {
                'account_id': accountId,
                'membership_id': membershipId,
                'community_id': communityId,
                'role': 'volunteer',
                'area_id': null,
                'household_id': null,
                'must_change_password': false,
                'device_registered': false,
                'access_token': 'tok-1',
                'access_expires_in': 900,
                'refresh_token': 'ref-1',
                'refresh_expires_in': 604800,
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/devices/provision') {
              return _jsonResponse(201, {
                'device_id': '10000000-0000-4000-8000-000000000502',
                'key_id': (options.data as Map)['key_id'],
                'lease': {
                  'lease_id': '10000000-0000-4000-8000-000000000501',
                  'claims_b64': 'e30',
                  'signature_b64': 'AAAA',
                  'server_key_id': '10000000-0000-4000-8000-000000000599',
                  'server_public_key_b64': 'AAAA',
                  'issued_at': '2026-12-13T09:00:00Z',
                  'expires_at': '2026-12-15T09:00:00Z',
                  'scope_epoch': 1,
                  'roster_version': 1,
                },
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/bootstrap') {
              return _jsonResponse(200, {
                'mode': 'operational',
                'data_mode': 'fixture',
                'epoch': 1,
                'last_seq': 1,
                'cursor': 'cursor-boot-1',
                'server_time_utc': '2026-12-13T10:00:00Z',
                'active_cycle_id': null,
                'active_operation_id': null,
                'session': {
                  'account_id': accountId,
                  'membership_id': membershipId,
                  'community_id': communityId,
                  'role': 'volunteer',
                  'area_id': null,
                  'household_id': null,
                  'scope_epoch': 1,
                },
                'counts': {
                  'open_help_requests': 0,
                  'unread_inbox_items': 0,
                  'open_reviews': 0,
                },
                'snapshot': {
                  for (final key in [
                    'areas',
                    'households',
                    'cycles',
                    'acknowledgements',
                    'operations',
                    'operation_targets',
                    'sites',
                    'residents',
                    'priority_assessments',
                    'person_operation_state',
                    'visitors',
                    'help_requests',
                    'tasks',
                    'stays',
                    'recovery_cases',
                    'contingency_journals',
                    'review_cases',
                    'inbox_items',
                  ])
                    key: const <Object?>[],
                },
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/sync/pull') {
              return _jsonResponse(200, {
                'mode': 'operational',
                'epoch': 1,
                'scope_epoch': 1,
                'last_seq': 1,
                'next_cursor': 'cursor-boot-1',
                'has_more': false,
                'items': const <Object?>[],
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/inbox') {
              return _jsonResponse(200, {
                'mode': 'operational',
                'unread_count': 0,
                'items': <Object?>[],
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/road-reports' && options.method == 'GET') {
              return _jsonResponse(200, {
                'items': <Object?>[],
                'next_cursor': null,
              }, scopeEpoch: 1);
            }
            if (options.method == 'GET') {
              return _jsonResponse(404, {
                'error': {'code': 'NOT_FOUND', 'message': 'Not stubbed'},
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/road-reports' && options.method == 'POST') {
              postedReportCount += 1;
              lastPostedIdem =
                  options.headers['Idempotency-Key'] as String? ??
                  (options.data as Map<String, dynamic>)['idempotency_key']
                      as String?;
              return _jsonResponse(201, {
                'report_id': '10000000-0000-4000-8000-000000000777',
                'graph_version': 1,
                'segment_id': _segAB,
                'category': 'CLOSED',
                'direction': 'TWO_WAY',
                'profile': 'WALK',
                'observed_at': '2026-12-13T10:02:00Z',
                'received_at': '2026-12-13T10:03:00Z',
                'state': 'PENDING',
                'version': 1,
                'mode': 'operational',
                'note': 'Batu jatuh di jalan',
                'is_own_report': true,
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/outbox/batch') {
              return _jsonResponse(200, {
                'results': <Object?>[],
              }, scopeEpoch: 1);
            }
            if (options.method == 'GET') {
              return _jsonResponse(200, const <Object?>[], scopeEpoch: 1);
            }
            throw StateError('Unexpected ${options.method} $path');
          });

        final secretStore = InMemorySecretStore();
        final sessionStore = SessionStore(secretStore);
        final client = ApiClient(dio);
        final sessionClient = AuthSessionClient(
          api: AuthApi(client),
          store: sessionStore,
          deviceKeys: DeviceKeyManager(secretStore),
        );

        final repo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
          projectionSecrets: secretStore,
          publicCommunity: communityId,
        );
        addTearDown(repo.dispose);

        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        final loginRes = await repo.login(
          username: 'relawan',
          password: 'demo-password',
          deviceLabel: 'Pixel',
        );
        expect(loginRes, isA<AppSuccess<SessionState>>());
        // Online sync populates road graph v1 rev 1 into cache
        final sync1 = await repo.syncNow();
        expect(
          sync1.failureOrNull,
          isNull,
          reason:
              '${sync1.failureOrNull?.code}: ${sync1.failureOrNull?.userMessage} | calls=$calls',
        );
        expect(sync1, isA<AppSuccess<SyncRunResult>>());
        final graph1 = await repo.watchRoadGraph(AppMode.operational).first;
        expect(graph1?.routingRevision, 1);

        // Calculate route on rev 1
        final routeRes = await ctrl.calculateCorridorRoute(
          startNodeId: _nodeA,
          destinationSiteId: '10000000-0000-4000-8000-000000000301',
          profile: RoadTravelProfile.walk,
        );
        expect(
          routeRes,
          isNotNull,
          reason: '${ctrl.lastFailureCode}: ${ctrl.lastError}',
        );
        expect(ctrl.activeRoute?.routingRevision, 1);
        expect(ctrl.routeInvalidated, isFalse);

        // Go offline: submitRoadReport must fail (no false accepted) AND persist local draft
        offline = true;
        final offlineSubmit = await repo.submitRoadReport(
          CreateRoadReportCommand(
            idempotencyKey: 'draft-idem-317',
            mode: AppMode.operational,
            graphVersion: 1,
            segmentId: _segAB,
            category: RoadReportCategory.closed,
            direction: RoadDirection.twoWay,
            profile: RoadTravelProfile.walk,
            observedAtUtc: DateTime.utc(2026, 12, 13, 10, 2),
            note: 'Batu jatuh di jalan',
          ),
        );
        expect(offlineSubmit, isA<AppError<RoadReportView>>());
        expect(
          (offlineSubmit as AppError<RoadReportView>).failure.kind,
          AppFailureKind.offline,
        );

        final reportsWithDraft = await repo
            .watchRoadReports(AppMode.operational)
            .first;
        expect(reportsWithDraft.length, 1);
        expect(reportsWithDraft.single.isLocalDraft, isTrue);
        expect(reportsWithDraft.single.pendingIdempotencyKey, 'draft-idem-317');

        // Also verify a fresh HttpJagaRepository instance offline hydrates road graph + draft from Drift
        final repoOfflineRestart = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
          projectionSecrets: secretStore,
          publicCommunity: communityId,
        );
        addTearDown(repoOfflineRestart.dispose);
        await repoOfflineRestart.watchSession().firstWhere(
          (s) => s.isAuthenticated,
        );
        final cachedGraph = await repoOfflineRestart
            .watchRoadGraph(AppMode.operational)
            .first;
        expect(cachedGraph, isNotNull);
        expect(cachedGraph!.routingRevision, 1);
        final cachedDrafts = await repoOfflineRestart
            .watchRoadReports(AppMode.operational)
            .first;
        expect(cachedDrafts.single.isLocalDraft, isTrue);

        // Come back online with backend revision bumped to 2 (SSE/sync pull):
        // draft flushes once, road graph updates to rev 2, and AppController invalidates stale route!
        offline = false;
        currentRevision = 2;
        await repo.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(postedReportCount, 1);
        expect(lastPostedIdem, 'draft-idem-317');

        final reportsAfterFlush = await repo
            .watchRoadReports(AppMode.operational)
            .first;
        expect(reportsAfterFlush.any((r) => r.isLocalDraft), isFalse);

        final graph2 = await repo.watchRoadGraph(AppMode.operational).first;
        expect(graph2?.routingRevision, 2);
        expect(ctrl.routeInvalidated, isTrue);
      },
    );
  });
}
