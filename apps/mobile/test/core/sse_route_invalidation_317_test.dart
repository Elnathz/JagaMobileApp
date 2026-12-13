import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/core/core.dart';

const _community = '10000000-0000-4000-8000-000000000001';
const _account = '10000000-0000-4000-8000-000000000011';
const _membership = '10000000-0000-4000-8000-000000000021';
const _nodeA = '10000000-0000-4000-8000-000000000a01';
const _nodeB = '10000000-0000-4000-8000-000000000a02';
const _segAB = '10000000-0000-4000-8000-000000000b01';
const _siteId = '10000000-0000-4000-8000-000000000061';

class _FakeSseTransport implements SseTransport {
  final List<StreamController<SseFrame>> connections =
      <StreamController<SseFrame>>[];

  @override
  Stream<SseFrame> connect({required String accessToken}) {
    final ctrl = StreamController<SseFrame>();
    connections.add(ctrl);
    return ctrl.stream;
  }

  void emitWake(int index, String seq) {
    connections[index].add(const SseFrame(heartbeat: true));
    connections[index].add(
      SseFrame(
        event: 'invalidate',
        id: seq,
        data: '{"kind":"changes_available","revision":$seq}',
      ),
    );
  }

  Future<void> dispose() async {
    for (final c in connections) {
      if (!c.isClosed) await c.close();
    }
  }
}

class _RoutingRevisionAdapter implements HttpClientAdapter {
  _RoutingRevisionAdapter(this.serverKeyPair);

  final SimpleKeyPair serverKeyPair;
  final List<String> calledPaths = <String>[];
  int routingRevision = 1;
  bool roadClosed = false;

  ResponseBody _json(Object? data, {int? scopeEpoch}) =>
      ResponseBody.fromString(
        jsonEncode({
          'data': data,
          'meta': {
            'request_id': 'req-317',
            'server_time': '2026-12-13T12:00:00Z',
            'mode': 'fixture',
            'scope_epoch': ?scopeEpoch,
          },
        }),
        200,
        headers: const {
          'content-type': ['application/json'],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final p = options.uri.path;
    calledPaths.add(p);
    if (p == '/api/v1/auth/login') {
      return _json({
        'account_id': _account,
        'membership_id': _membership,
        'community_id': _community,
        'role': 'volunteer',
        'area_id': null,
        'household_id': null,
        'must_change_password': false,
        'device_registered': false,
        'access_token': 'access-1',
        'access_expires_in': 900,
        'refresh_token': 'refresh-1',
        'refresh_expires_in': 604800,
      }, scopeEpoch: 3);
    }
    if (p == '/api/v1/devices/provision') {
      final rawBody = options.data is Map
          ? Map<String, dynamic>.from(options.data as Map)
          : jsonDecode(options.data as String) as Map<String, dynamic>;
      final now = DateTime.now().toUtc();
      final expires = now.add(const Duration(hours: 24));
      final keyId = rawBody['key_id'] as String;
      final claims = <String, Object?>{
        'v': 2,
        'actor_id': _account,
        'community_id': _community,
        'membership_id': _membership,
        'scope_epoch': 3,
        'key_id': keyId,
        'device_id': '10000000-0000-4000-8000-000000000031',
        'lease_id': '10000000-0000-4000-8000-000000000041',
        'roster_version': 1,
        'server_key_id': 'srv-key-1',
        'issued_at': now.toIso8601String(),
        'expires_at': expires.toIso8601String(),
      };
      final claimsBytes = utf8.encode(jsonEncode(claims));
      final sig = await Ed25519().sign(<int>[
        ...Jaga2Codec.leaseDomainPrefix,
        ...claimsBytes,
      ], keyPair: serverKeyPair);
      final pub = await serverKeyPair.extractPublicKey();
      return _json({
        'device_id': '10000000-0000-4000-8000-000000000031',
        'key_id': keyId,
        'lease': {
          'lease_id': '10000000-0000-4000-8000-000000000041',
          'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claimsBytes),
          'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(sig.bytes),
          'server_key_id': 'srv-key-1',
          'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(pub.bytes),
          'issued_at': now.toIso8601String(),
          'expires_at': expires.toIso8601String(),
          'scope_epoch': 3,
          'roster_version': 1,
        },
      }, scopeEpoch: 3);
    }
    if (p == '/api/v1/public/volcanoes' ||
        p == '/api/v1/public/guides' ||
        p == '/api/v1/public/sites') {
      return _json(const <Object?>[], scopeEpoch: 3);
    }
    if (p == '/api/v1/bootstrap') {
      return _json({
        'mode': 'operational',
        'data_mode': 'fixture',
        'epoch': 2,
        'last_seq': 10,
        'cursor': 'c-10',
        'server_time_utc': '2026-12-13T12:00:00Z',
        'active_cycle_id': null,
        'active_operation_id': null,
        'session': {
          'account_id': _account,
          'membership_id': _membership,
          'community_id': _community,
          'role': 'volunteer',
          'area_id': null,
          'household_id': null,
          'scope_epoch': 3,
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
      }, scopeEpoch: 3);
    }
    if (p == '/api/v1/sync/pull') {
      return _json({
        'mode': 'operational',
        'epoch': 2,
        'scope_epoch': 3,
        'last_seq': 10,
        'next_cursor': 'c-10',
        'has_more': false,
        'items': const <Object?>[],
      }, scopeEpoch: 3);
    }
    if (p == '/api/v1/public/roads') {
      return _json({
        'graph_version': 1,
        'routing_revision': routingRevision,
        'as_of': '2026-12-13T12:00:00Z',
        'source_ref': 'BPBD Sleman',
        'mode': 'operational',
        'data_mode': 'fixture',
        'nodes': [
          {
            'node_id': _nodeA,
            'label': 'Titik A',
            'kind': 'JUNCTION',
            'lat': -7.6,
            'lon': 110.4,
            'site_id': null,
            'manual_start_allowed': true,
          },
          {
            'node_id': _nodeB,
            'label': 'Posko',
            'kind': 'SHELTER',
            'lat': -7.61,
            'lon': 110.41,
            'site_id': _siteId,
            'manual_start_allowed': false,
          },
        ],
        'destinations': [
          {
            'site_id': _siteId,
            'node_id': _nodeB,
            'label': 'Posko A',
            'kind': 'SHELTER',
            'state': 'open',
            'eligible': true,
          },
        ],
        'segments': [
          {
            'segment_id': _segAB,
            'from_node_id': _nodeA,
            'to_node_id': _nodeB,
            'length_m': 500,
            'direction': 'TWO_WAY',
            'source_ref': 'BPBD Sleman',
            'travel_profiles': ['CAR', 'WALK'],
            'geometry': [
              {'lat': -7.6, 'lon': 110.4},
              {'lat': -7.61, 'lon': 110.41},
            ],
            'status': roadClosed ? 'CLOSED' : 'OPEN_REVIEWED',
            'review_due': null,
          },
        ],
      });
    }
    if (p == '/api/v1/public/routes/calculate') {
      return _json({
        'status': 'AVAILABLE',
        'reason': null,
        'edge_ids': [_segAB],
        'geometry': [
          {'lat': -7.6, 'lon': 110.4},
          {'lat': -7.61, 'lon': 110.41},
        ],
        'distance_m': 500,
        'graph_version': 1,
        'routing_revision': routingRevision,
        'computed_at': '2026-12-13T12:00:00Z',
        'valid_until': '2099-01-01T00:00:00Z',
        'source_ref': 'BPBD Sleman',
        'mode': 'operational',
        'data_mode': 'fixture',
        'is_safety_guarantee': false,
      });
    }
    return ResponseBody.fromString(
      jsonEncode({
        'error': {
          'code': 'NOT_FOUND',
          'message': 'Not mocked',
          'request_id': 'req-317',
        },
      }),
      404,
      headers: const {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _waitUntil(bool Function() condition, String label) async {
  for (var i = 0; i < 200; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for: $label');
}

void main() {
  group('WBS 3.17 SSE hint, revision pull, route expiry & draft durability', () {
    test(
      'CorridorRouteView validUntilUtc expiry invalidates route cache offline',
      () {
        final now = DateTime.utc(2026, 12, 13, 12, 0);
        final snapshot = RoadGraphSnapshotView(
          mode: AppMode.operational,
          dataMode: DataMode.fixture,
          graphVersion: 1,
          routingRevision: 1,
          asOfUtc: now,
          sourceRef: 'BPBD Sleman',
          segments: <RoadSegmentView>[
            RoadSegmentView(
              segmentId: _segAB,
              label: 'Ruas AB',
              fromNodeId: _nodeA,
              toNodeId: _nodeB,
              lengthM: 500,
              direction: RoadDirection.twoWay,
              sourceRef: 'BPBD Sleman',
              travelProfiles: [RoadTravelProfile.car],
              geometry: [
                RoadPointView(latitude: -7.6, longitude: 110.4),
                RoadPointView(latitude: -7.61, longitude: 110.41),
              ],
            ),
          ],
          nodes: const <RoadNodeView>[],
          destinations: const <RoadDestinationView>[],
        );

        final route = CorridorRouteView(
          status: CorridorRouteStatus.available,
          startNodeId: _nodeA,
          destinationSiteId: _siteId,
          profile: RoadTravelProfile.car,
          reason: 'Tersedia',
          edgeIds: const [_segAB],
          geometry: const [
            RoadPointView(latitude: -7.6, longitude: 110.4),
            RoadPointView(latitude: -7.61, longitude: 110.41),
          ],
          distanceMeters: 500,
          graphVersion: 1,
          routingRevision: 1,
          computedAtUtc: now.subtract(const Duration(minutes: 20)),
          validUntilUtc: now.add(const Duration(minutes: 5)),
          serverTimeUtc: now,
          sourceRef: 'BPBD Sleman',
          mode: AppMode.operational,
          dataMode: DataMode.fixture,
        );

        expect(route.isExpiredAt(now), isFalse);
        expect(route.canDisplayPolylineFor(snapshot, nowUtc: now), isTrue);

        final afterExpiry = now.add(const Duration(minutes: 6));
        expect(route.isExpiredAt(afterExpiry), isTrue);
        expect(
          route.canDisplayPolylineFor(snapshot, nowUtc: afterExpiry),
          isFalse,
        );
      },
    );

    test(
      'SSE wake hint pulls bumped routingRevision and invalidates active route on AppController',
      () async {
        final serverKeyPair = await Ed25519().newKeyPair();
        final adapter = _RoutingRevisionAdapter(serverKeyPair);
        final dio = Dio(
          BaseOptions(
            baseUrl: 'https://jaga.test',
            responseType: ResponseType.json,
          ),
        )..httpClientAdapter = adapter;
        final client = ApiClient(dio);
        final db = JagaDatabase(NativeDatabase.memory());
        final secrets = InMemorySecretStore();
        final sessionStore = SessionStore(secrets);
        final sse = _FakeSseTransport();
        final repo = HttpJagaRepository(
          client: client,
          database: db,
          projectionSecrets: secrets,
          publicCommunity: _community,
          sessionClient: AuthSessionClient(
            api: AuthApi(client),
            store: sessionStore,
            deviceKeys: DeviceKeyManager(secrets),
          ),
          realtimeTransport: sse,
          initialForeground: false,
        );
        final controller = AppController(repository: repo);
        addTearDown(() async {
          controller.dispose();
          repo.dispose();
          await sse.dispose();
          await db.close();
        });

        final loginRes = await repo.login(
          username: 'relawan',
          password: 'pw',
          deviceLabel: 'QA',
        );
        expect(loginRes.failureOrNull, isNull);
        repo.setForeground(true);
        final syncRes = await repo.syncNow();
        expect(
          syncRes.failureOrNull,
          isNull,
          reason:
              'msg=${syncRes.failureOrNull?.userMessage} paths=${adapter.calledPaths}',
        );
        await _waitUntil(
          () => controller.roadGraph != null,
          'initial roadGraph (mode=${controller.activeAppMode}, hasSession=${controller.session.isAuthenticated})',
        );

        final calculated = await controller.calculateCorridorRoute(
          startNodeId: _nodeA,
          destinationSiteId: _siteId,
          profile: RoadTravelProfile.car,
        );
        expect(calculated, isNotNull);
        expect(controller.hasDisplayableRoute, isTrue);
        expect(controller.routeInvalidated, isFalse);

        // Simulate server road verification closing segment & bumping routingRevision,
        // then arriving via an SSE wake hint.
        adapter.routingRevision = 2;
        adapter.roadClosed = true;
        await _waitUntil(
          () => sse.connections.isNotEmpty,
          'sse connection established',
        );
        sse.emitWake(0, '2');

        await _waitUntil(
          () => controller.roadGraph?.routingRevision == 2,
          'roadGraph routingRevision == 2 (curr=${controller.roadGraph?.routingRevision})',
        );
        expect(controller.routeInvalidated, isTrue);
        expect(controller.hasDisplayableRoute, isFalse);
      },
    );

    test(
      'RoadReportDraftStore persists draft across store restart and isolates by account & mode',
      () async {
        final store = InMemorySecretStore();
        final draftStoreA = RoadReportDraftStore(store);

        const opNs = 'fixture:operational:$_account:$_community';
        const drillNs = 'fixture:drill:$_account:$_community';
        const otherNs = 'fixture:operational:other-account:$_community';

        await draftStoreA.upsertDraft(
          opNs,
          RoadReportView(
            reportId: 'draft-1',
            graphVersion: 1,
            segmentId: _segAB,
            segmentLabel: 'Jalan Utama',
            category: RoadReportCategory.closed,
            observedAtUtc: DateTime.utc(2026, 12, 13, 12),
            receivedAtUtc: DateTime.utc(2026, 12, 13, 12),
            state: RoadReportState.pending,
            version: 1,
            mode: AppMode.operational,
            note: 'Tertutup material vulkanik',
            isOwnReport: true,
            isLocalDraft: true,
            pendingIdempotencyKey: '11111111-1111-4111-8111-111111111111',
          ),
        );

        // Simulate restart with a new RoadReportDraftStore instance reading the same store.
        final draftStoreB = RoadReportDraftStore(store);
        final restored = await draftStoreB.loadForNamespace(opNs);
        expect(restored, hasLength(1));
        expect(restored.single.segmentId, _segAB);
        expect(
          restored.single.pendingIdempotencyKey,
          '11111111-1111-4111-8111-111111111111',
        );

        // Drill mode & different account stay completely isolated.
        expect(await draftStoreB.loadForNamespace(drillNs), isEmpty);
        expect(await draftStoreB.loadForNamespace(otherNs), isEmpty);
      },
    );
  });
}
