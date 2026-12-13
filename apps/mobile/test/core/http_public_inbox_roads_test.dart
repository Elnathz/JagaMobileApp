import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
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
            'request_id': 'req-test-1',
            'server_time': '2026-12-13T07:00:00Z',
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

Map<String, Object?> _emptyBootstrap({
  required String accountId,
  required String membershipId,
  required String communityId,
  required String role,
  String? areaId,
  required int scopeEpoch,
}) => {
  'mode': 'operational',
  'data_mode': 'fixture',
  'epoch': 1,
  'last_seq': 1,
  'cursor': 'cursor-boot-1',
  'server_time_utc': '2026-12-13T07:00:00Z',
  'active_cycle_id': null,
  'active_operation_id': null,
  'session': {
    'account_id': accountId,
    'membership_id': membershipId,
    'community_id': communityId,
    'role': role,
    'area_id': areaId,
    'household_id': null,
    'scope_epoch': scopeEpoch,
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
};

Map<String, Object?> _emptyPull(int scopeEpoch) => {
  'mode': 'operational',
  'epoch': 1,
  'scope_epoch': scopeEpoch,
  'last_seq': 1,
  'next_cursor': 'cursor-boot-1',
  'has_more': false,
  'items': const <Object?>[],
};

StoredSession _storedSession({
  String role = 'coordinator',
  String? areaId,
  int scopeEpoch = 2,
  bool expiredAccess = false,
}) => StoredSession(
  accountId: '10000000-0000-4000-8000-000000000071',
  role: role,
  dataMode: 'fixture',
  accessToken: expiredAccess ? 'stale-access' : 'valid-access',
  refreshToken: 'refresh-token-1',
  accessExpiresAtUtc: DateTime.now().toUtc().add(
    expiredAccess ? const Duration(minutes: -5) : const Duration(minutes: 15),
  ),
  refreshExpiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 7)),
  mustChangePassword: false,
  membershipId: '10000000-0000-4000-8000-000000000081',
  communityId: '10000000-0000-4000-8000-000000000001',
  areaId: areaId,
  householdId: null,
  scopeEpoch: scopeEpoch,
  leaseId: '10000000-0000-4000-8000-000000000091',
  leaseExpiresAtUtc: DateTime.now().toUtc().add(const Duration(hours: 24)),
  rosterVersion: 1,
);

void main() {
  const communityId = '10000000-0000-4000-8000-000000000001';
  const nodeAId = '10000000-0000-4000-8000-000000000a01';
  const nodeBId = '10000000-0000-4000-8000-000000000a02';
  const segId = '10000000-0000-4000-8000-000000000b01';
  const siteId = '10000000-0000-4000-8000-000000000061';
  const reportId = '10000000-0000-4000-8000-000000000c01';
  const inboxId = '10000000-0000-4000-8000-000000000d01';

  group('PublicApi guides & sites + PublicCache', () {
    test(
      'parses /public/guides & /public/sites and preserves across same-mode snapshot refresh',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final cache = PublicCache(db);

        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
        dio.httpClientAdapter = _MockAdapter((req) {
          if (req.uri.path == '/api/v1/public/guides') {
            return _jsonResponse(200, [
              {
                'id': 'guide-tas-siaga-01',
                'title': 'Tas Siaga Keluarga',
                'summary': 'Perlengkapan darurat',
                'body': 'Siapkan air dan obat rutin.',
                'source_label': 'SIMULASI - Terkurasi',
                'verified_at': '2026-12-01T00:00:00Z',
                'data_mode': 'fixture',
                'public_contact_phone': null,
              },
            ]);
          }
          if (req.uri.path == '/api/v1/public/sites') {
            return _jsonResponse(200, [
              {
                'id': siteId,
                'kind': 'SHELTER',
                'label': 'Balai Desa Tanjungreka',
                'latitude': -7.61,
                'longitude': 110.42,
                'coords_verified': true,
                'state': 'open',
                'capacity': 120,
                'facilities': {
                  'accessible': true,
                  'water': true,
                  'toilet': true,
                  'health_post': true,
                },
                'source': 'BPBD Sleman',
                'reviewed_at': '2026-12-10T07:00:00Z',
                'version': 1,
                'mode': 'fixture',
              },
            ]);
          }
          throw StateError('Unexpected path ${req.uri.path}');
        });

        final api = PublicApi(ApiClient(dio));
        final guides = await api.fetchGuides();
        final sites = await api.fetchSites();
        expect(guides.single.id, 'guide-tas-siaga-01');
        expect(sites.single.capacity, 120);
        expect(sites.single.kind, SiteKind.shelter);

        await cache.replaceGuidesSnapshot(
          guides: guides,
          dataMode: DataMode.fixture,
        );
        await cache.replaceSitesSnapshot(
          sites: sites,
          dataMode: DataMode.fixture,
        );
        await cache.replaceSnapshot(
          volcanoes: const <VolcanoView>[],
          reports: const <ReportVersionView>[],
          dataMode: DataMode.fixture,
          cachedAtUtc: DateTime.utc(2026, 12, 13, 7),
        );

        expect(
          (await cache.watchGuides(dataMode: DataMode.fixture).first).single.id,
          'guide-tas-siaga-01',
        );
        expect(
          (await cache.watchSites(dataMode: DataMode.fixture).first).single.id,
          siteId,
        );

        // Switching to live wipes fixture guides & sites cleanly.
        await cache.replaceSnapshot(
          volcanoes: const <VolcanoView>[],
          reports: const <ReportVersionView>[],
          dataMode: DataMode.live,
          cachedAtUtc: DateTime.utc(2026, 12, 13, 8),
        );
        expect(
          await cache.watchGuides(dataMode: DataMode.fixture).first,
          isEmpty,
        );
        expect(
          await cache.watchSites(dataMode: DataMode.fixture).first,
          isEmpty,
        );
      },
    );

    test('rejects invalid coordinates or mode mismatch fail-closed', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
      dio.httpClientAdapter = _MockAdapter(
        (_) => _jsonResponse(200, [
          {
            'id': siteId,
            'kind': 'SHELTER',
            'label': 'Balai Rusak',
            'latitude': 99.0,
            'longitude': 110.0,
            'coords_verified': true,
            'state': 'open',
            'capacity': null,
            'source': 'BPBD',
            'reviewed_at': null,
            'version': 1,
            'mode': 'fixture',
          },
        ]),
      );
      final api = PublicApi(ApiClient(dio));
      await expectLater(
        api.fetchSites(),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.kind,
            'kind',
            AppFailureKind.malformedPayload,
          ),
        ),
      );
    });
  });

  group('HttpJagaRepository Inbox & RoadReports end-to-end wiring', () {
    test(
      'syncs guides, sites, inbox, road graph & reports; submits & verifies with Idempotency-Key + 401 refresh',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final store = SessionStore(InMemorySecretStore());
        await store.save(_storedSession());

        var refreshCalled = 0;
        var requireFreshTokenForMarkRead = true;
        String? capturedCreateIdem;
        String? capturedVerifyIdem;
        var currentReportState = 'PENDING';
        var currentReportVersion = 1;
        var currentRoutingRev = 1;

        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
        dio.httpClientAdapter = _MockAdapter((req) {
          final path = req.uri.path;
          if (path == '/api/v1/public/volcanoes') {
            return _jsonResponse(200, [
              {
                'id': '10000000-0000-4000-8000-000000000021',
                'source_key': 'merapi',
                'name': 'Gunung Merapi',
                'latitude': -7.54,
                'longitude': 110.44,
                'coords_verified': true,
                'mode': 'fixture',
              },
            ]);
          }
          if (path ==
              '/api/v1/public/volcanoes/10000000-0000-4000-8000-000000000021/reports') {
            return _jsonResponse(200, [
              {
                'id': '10000000-0000-4000-8000-000000000031',
                'volcano_id': '10000000-0000-4000-8000-000000000021',
                'version_seq': 1,
                'is_current': true,
                'freshness': 'partial',
                'source': 'SIMULASI',
                'mode': 'fixture',
              },
            ]);
          }
          if (path == '/api/v1/public/guides') {
            return _jsonResponse(200, [
              {
                'id': 'guide-tas-siaga-01',
                'title': 'Tas Siaga Keluarga',
                'summary': 'Perlengkapan darurat',
                'body': 'Siapkan air bersih.',
                'source_label': 'SIMULASI - Terkurasi',
                'verified_at': '2026-12-01T00:00:00Z',
                'data_mode': 'fixture',
                'public_contact_phone': null,
              },
            ]);
          }
          if (path == '/api/v1/public/sites') {
            return _jsonResponse(200, [
              {
                'id': siteId,
                'kind': 'SHELTER',
                'label': 'Posko Balai Desa',
                'latitude': -7.6,
                'longitude': 110.4,
                'coords_verified': true,
                'state': 'open',
                'capacity': 100,
                'source': 'BPBD Sleman',
                'reviewed_at': '2026-12-10T07:00:00Z',
                'version': 1,
                'mode': 'fixture',
              },
            ]);
          }
          if (path == '/api/v1/public/roads') {
            return _jsonResponse(200, {
              'graph_version': 1,
              'routing_revision': currentRoutingRev,
              'as_of': '2026-12-13T07:00:00Z',
              'source_ref': 'BPBD Peta Evakuasi',
              'mode': 'operational',
              'data_mode': 'fixture',
              'nodes': [
                {
                  'node_id': nodeAId,
                  'label': 'Simpang Krajan',
                  'kind': 'JUNCTION',
                  'lat': -7.61,
                  'lon': 110.41,
                  'site_id': null,
                  'manual_start_allowed': true,
                },
                {
                  'node_id': nodeBId,
                  'label': 'Balai Desa',
                  'kind': 'SHELTER',
                  'lat': -7.62,
                  'lon': 110.42,
                  'site_id': siteId,
                  'manual_start_allowed': true,
                },
              ],
              'destinations': [
                {
                  'site_id': siteId,
                  'node_id': nodeBId,
                  'label': 'Balai Desa',
                  'kind': 'SHELTER',
                  'state': 'open',
                  'eligible': true,
                },
              ],
              'segments': [
                {
                  'segment_id': segId,
                  'from_node_id': nodeAId,
                  'to_node_id': nodeBId,
                  'geometry': [
                    {'lat': -7.61, 'lon': 110.41},
                    {'lat': -7.62, 'lon': 110.42},
                  ],
                  'length_m': 450,
                  'direction': 'TWO_WAY',
                  'travel_profiles': ['WALK', 'CAR'],
                  'status': currentRoutingRev > 1 ? 'CLOSED' : null,
                  'review_due': currentRoutingRev > 1
                      ? '2026-12-13T13:00:00Z'
                      : null,
                  'source_ref': 'BPBD Peta Evakuasi',
                },
              ],
            });
          }
          if (path == '/api/v1/inbox') {
            return _jsonResponse(200, {
              'mode': 'operational',
              'unread_count': 1,
              'items': [
                {
                  'id': inboxId,
                  'mode': 'operational',
                  'kind': 'road_restriction',
                  'audience_role': 'coordinator',
                  'audience_area_id': null,
                  'ref_entity_kind': 'road_restriction',
                  'ref_entity_id': segId,
                  'change_seq': 5,
                  'is_read': false,
                  'read_at': null,
                  'created_at': '2026-12-13T06:50:00Z',
                },
              ],
            }, scopeEpoch: 2);
          }
          if (path == '/api/v1/auth/refresh') {
            refreshCalled++;
            return _jsonResponse(200, {
              'account_id': '10000000-0000-4000-8000-000000000071',
              'membership_id': '10000000-0000-4000-8000-000000000081',
              'community_id': communityId,
              'role': 'coordinator',
              'area_id': null,
              'household_id': null,
              'must_change_password': false,
              'device_registered': true,
              'access_token': 'refreshed-access',
              'access_expires_in': 900,
              'refresh_token': 'refresh-token-2',
              'refresh_expires_in': 604800,
            }, scopeEpoch: 2);
          }
          if (path == '/api/v1/inbox/$inboxId/read') {
            final auth = req.headers['Authorization'];
            if (requireFreshTokenForMarkRead && auth == 'Bearer valid-access') {
              requireFreshTokenForMarkRead = false;
              return _jsonResponse(401, {
                'error': {
                  'code': 'TOKEN_EXPIRED',
                  'message': 'Token kedaluwarsa',
                  'request_id': 'req-401',
                },
              });
            }
            expect(auth, 'Bearer refreshed-access');
            return _jsonResponse(200, {
              'id': inboxId,
              'is_read': true,
              'read_at': '2026-12-13T07:00:00Z',
              'persisted_server_side': true,
            }, scopeEpoch: 2);
          }
          if (path == '/api/v1/road-reports' && req.method == 'GET') {
            return _jsonResponse(200, {
              'items': [
                {
                  'report_id': reportId,
                  'graph_version': 1,
                  'segment_id': segId,
                  'category': 'CLOSED',
                  'direction': 'TWO_WAY',
                  'profile': 'CAR',
                  'observed_at': '2026-12-13T06:40:00Z',
                  'received_at': '2026-12-13T06:41:00Z',
                  'state': currentReportState,
                  'version': currentReportVersion,
                  'note': 'Pohon tumbang menutup jembatan',
                },
              ],
              'next_cursor': null,
            }, scopeEpoch: 2);
          }
          if (path == '/api/v1/road-reports' && req.method == 'POST') {
            capturedCreateIdem = req.headers['Idempotency-Key']?.toString();
            final newId = '10000000-0000-4000-8000-000000000c02';
            return _jsonResponse(200, {
              'report_id': newId,
              'graph_version': 1,
              'segment_id': segId,
              'category': 'HAZARD',
              'direction': null,
              'profile': 'WALK',
              'observed_at': '2026-12-13T07:00:00Z',
              'received_at': '2026-12-13T07:00:01Z',
              'state': 'PENDING',
              'version': 1,
              'note': 'Jalan licin abu tebal',
            }, scopeEpoch: 2);
          }
          if (path == '/api/v1/road-reports/$reportId/verify' &&
              req.method == 'POST') {
            capturedVerifyIdem = req.headers['Idempotency-Key']?.toString();
            currentReportState = 'VERIFIED';
            currentReportVersion = 2;
            currentRoutingRev = 2;
            return _jsonResponse(200, {
              'report_id': reportId,
              'report_state': 'VERIFIED',
              'report_version': 2,
              'routing_revision': 2,
              'restriction': {
                'restriction_id': '10000000-0000-4000-8000-000000000e01',
                'segment_id': segId,
                'direction': 'TWO_WAY',
                'profile': 'CAR',
                'state': 'CLOSED',
                'effective_from': '2026-12-13T07:01:00Z',
                'review_due': '2026-12-13T13:00:00Z',
                'version': 1,
                'reason': 'Jembatan tertutup pohon tumbang',
                'source_ref': 'Tim Gabungan Desa',
              },
            }, scopeEpoch: 2);
          }
          if (path == '/api/v1/bootstrap') {
            return _jsonResponse(
              200,
              _emptyBootstrap(
                accountId: '10000000-0000-4000-8000-000000000071',
                membershipId: '10000000-0000-4000-8000-000000000081',
                communityId: communityId,
                role: 'coordinator',
                scopeEpoch: 2,
              ),
              scopeEpoch: 2,
            );
          }
          if (path == '/api/v1/sync/pull') {
            return _jsonResponse(200, _emptyPull(2), scopeEpoch: 2);
          }
          throw StateError('Unhandled ${req.method} $path');
        });

        final client = ApiClient(dio);
        final sessionClient = AuthSessionClient(
          api: AuthApi(client),
          store: store,
          deviceKeys: DeviceKeyManager(InMemorySecretStore()),
        );
        final projectionSecrets = InMemorySecretStore();
        final repo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
          projectionSecrets: projectionSecrets,
          publicCommunity: communityId,
        );
        addTearDown(repo.dispose);

        expect(repo.supportsInbox, isTrue);
        expect(repo.supportsRoadReports, isTrue);

        // Watch session, restore stored session, and run sync.
        final restored = await repo.watchSession().first;
        expect(restored.isAuthenticated, isTrue);
        // Simulate fresh login state so lease is active.
        await store.save(_storedSession());
        final sync = await repo.syncNow();
        // Restored session stays clockUncertain (locked) until explicit online login; verify fail-closed!
        expect(sync.isSuccess, isTrue);
        expect(await repo.watchInbox().first, isEmpty);

        // Sign in cleanly via login() mock? Even better: test full login + inbox + road reports via repo with active lease:
        final loginAdapter = dio.httpClientAdapter;
        dio.httpClientAdapter = _MockAdapter((req) {
          if (req.uri.path == '/api/v1/auth/login') {
            return _jsonResponse(200, {
              'account_id': '10000000-0000-4000-8000-000000000071',
              'membership_id': '10000000-0000-4000-8000-000000000081',
              'community_id': communityId,
              'role': 'coordinator',
              'area_id': null,
              'household_id': null,
              'must_change_password': false,
              'device_registered': false,
              'access_token': 'valid-access',
              'access_expires_in': 900,
              'refresh_token': 'refresh-token-1',
              'refresh_expires_in': 604800,
            }, scopeEpoch: 2);
          }
          if (req.uri.path == '/api/v1/devices/provision') {
            return _jsonResponse(201, {
              'device_id': '10000000-0000-4000-8000-000000000062',
              'key_id': (req.data as Map)['key_id'],
              'lease': {
                'lease_id': '10000000-0000-4000-8000-000000000091',
                'claims_b64': 'e30',
                'signature_b64': 'AAAA',
                'server_key_id': '10000000-0000-4000-8000-000000000099',
                'server_public_key_b64': 'AAAA',
                'issued_at': '2026-12-13T07:00:00Z',
                'expires_at': '2026-12-15T07:00:00Z',
                'scope_epoch': 2,
                'roster_version': 1,
              },
            }, scopeEpoch: 2);
          }
          if (req.uri.path == '/api/v1/auth/logout') {
            return _jsonResponse(200, {'revoked': true}, scopeEpoch: 2);
          }
          return loginAdapter.fetch(req, null, null);
        });

        final loginRes = await repo.login(
          username: 'koor_desa',
          password: 'demo-password',
          deviceLabel: 'Pixel QA',
        );
        expect(loginRes.failureOrNull, isNull);
        await repo.syncNow();

        final guides = await repo.watchPublicGuides().first;
        final sites = await repo.watchPublicSites().first;
        expect(guides.single.title, 'Tas Siaga Keluarga');
        expect(sites.single.name, 'Posko Balai Desa');

        final inbox = await repo.watchInbox().first;
        expect(inbox.single.id, inboxId);
        expect(inbox.single.isRead, isFalse);
        expect(inbox.single.refEntityKind, 'road_restriction');

        // 401 triggers single-flight refresh and retries markInboxRead cleanly.
        final markRes = await repo.markInboxRead(inboxId);
        expect(markRes.isSuccess, isTrue);
        expect(refreshCalled, 1);
        expect((await repo.watchInbox().first).single.isRead, isTrue);

        // Road graph & reports populated with joined segment label.
        final graph = await repo.watchRoadGraph(AppMode.operational).first;
        expect(graph?.segments.single.label, 'Simpang Krajan → Balai Desa');
        final reports = await repo.watchRoadReports(AppMode.operational).first;
        expect(reports.single.reportId, reportId);
        expect(reports.single.segmentLabel, 'Simpang Krajan → Balai Desa');

        // Submit road report sends exact Idempotency-Key.
        final created = await repo.submitRoadReport(
          CreateRoadReportCommand(
            idempotencyKey: 'idem-create-1',
            mode: AppMode.operational,
            graphVersion: 1,
            segmentId: segId,
            category: RoadReportCategory.hazard,
            profile: RoadTravelProfile.walk,
            observedAtUtc: DateTime.utc(2026, 12, 13, 7),
            note: 'Jalan licin abu tebal',
          ),
        );
        expect(created.isSuccess, isTrue);
        expect(capturedCreateIdem, 'idem-create-1');
        expect(
          (await repo.watchRoadReports(AppMode.operational).first).length,
          2,
        );

        // Verify updates report + graph segment restriction + routing revision.
        final verified = await repo.verifyRoadReport(
          VerifyRoadReportCommand(
            reportId: reportId,
            idempotencyKey: 'idem-verify-1',
            mode: AppMode.operational,
            decision: RoadVerifyDecision.closed,
            expectedVersion: 1,
            expectedRoutingRevision: 1,
            reason: 'Jembatan tertutup pohon tumbang',
            reviewDueUtc: DateTime.utc(2026, 12, 13, 13),
            sourceRef: 'Tim Gabungan Desa',
          ),
        );
        expect(verified.isSuccess, isTrue);
        expect(capturedVerifyIdem, 'idem-verify-1');
        expect(verified.dataOrNull?.routingRevision, 2);
        expect(
          (await repo.watchRoadGraph(AppMode.operational).first)
              ?.segments
              .single
              .status,
          RoadRestrictionStatus.closed,
        );

        // Logout clears private inbox & road reports immediately.
        await repo.logout();
        expect(await repo.watchInbox().first, isEmpty);
        expect(await repo.watchRoadReports(AppMode.operational).first, isEmpty);
      },
    );

    test(
      '403 on GET /road-reports for non-verifier leaves verification queue empty without failing syncNow',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
        dio.httpClientAdapter = _MockAdapter((req) {
          final path = req.uri.path;
          if (path == '/api/v1/auth/login') {
            return _jsonResponse(200, {
              'account_id': '10000000-0000-4000-8000-000000000073',
              'membership_id': '10000000-0000-4000-8000-000000000083',
              'community_id': communityId,
              'role': 'resident',
              'area_id': '10000000-0000-4000-8000-000000000011',
              'household_id': null,
              'must_change_password': false,
              'device_registered': false,
              'access_token': 'resident-access',
              'access_expires_in': 900,
              'refresh_token': 'refresh-res',
              'refresh_expires_in': 604800,
            }, scopeEpoch: 1);
          }
          if (path == '/api/v1/devices/provision') {
            return _jsonResponse(201, {
              'device_id': '10000000-0000-4000-8000-000000000063',
              'key_id': (req.data as Map)['key_id'],
              'lease': {
                'lease_id': '10000000-0000-4000-8000-000000000092',
                'claims_b64': 'e30',
                'signature_b64': 'AAAA',
                'server_key_id': '10000000-0000-4000-8000-000000000099',
                'server_public_key_b64': 'AAAA',
                'issued_at': '2026-12-13T07:00:00Z',
                'expires_at': '2026-12-15T07:00:00Z',
                'scope_epoch': 1,
                'roster_version': 1,
              },
            }, scopeEpoch: 1);
          }
          if (path == '/api/v1/public/volcanoes') return _jsonResponse(200, []);
          if (path == '/api/v1/public/guides') return _jsonResponse(200, []);
          if (path == '/api/v1/public/sites') return _jsonResponse(200, []);
          if (path == '/api/v1/public/roads') {
            return _jsonResponse(404, {
              'error': {
                'code': 'NOT_FOUND',
                'message': 'Graph belum dipublikasikan',
                'request_id': 'req-404',
              },
            });
          }
          if (path == '/api/v1/inbox') {
            return _jsonResponse(200, {
              'mode': 'operational',
              'unread_count': 0,
              'items': [],
            }, scopeEpoch: 1);
          }
          if (path == '/api/v1/road-reports' && req.method == 'GET') {
            return _jsonResponse(403, {
              'error': {
                'code': 'FORBIDDEN',
                'message': 'Hanya untuk verifikator jalan.',
                'request_id': 'req-403',
              },
            });
          }
          if (path == '/api/v1/bootstrap') {
            return _jsonResponse(
              200,
              _emptyBootstrap(
                accountId: '10000000-0000-4000-8000-000000000073',
                membershipId: '10000000-0000-4000-8000-000000000083',
                communityId: communityId,
                role: 'resident',
                areaId: '10000000-0000-4000-8000-000000000011',
                scopeEpoch: 1,
              ),
              scopeEpoch: 1,
            );
          }
          if (path == '/api/v1/sync/pull') {
            return _jsonResponse(200, _emptyPull(1), scopeEpoch: 1);
          }
          throw StateError('Unhandled ${req.method} $path');
        });

        final client = ApiClient(dio);
        final sessionClient = AuthSessionClient(
          api: AuthApi(client),
          store: SessionStore(InMemorySecretStore()),
          deviceKeys: DeviceKeyManager(InMemorySecretStore()),
        );
        final repo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
          projectionSecrets: InMemorySecretStore(),
        );
        addTearDown(repo.dispose);

        final residentLogin = await repo.login(
          username: 'warga',
          password: 'demo-password',
          deviceLabel: 'Pixel',
        );
        expect(residentLogin.failureOrNull, isNull);
        final res = await repo.syncNow();
        expect(res.isSuccess, isTrue);
        expect(await repo.watchRoadReports(AppMode.operational).first, isEmpty);
      },
    );
  });
}
