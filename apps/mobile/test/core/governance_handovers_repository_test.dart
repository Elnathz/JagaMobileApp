import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

const _account = '00000000-0000-4000-8000-000000000001';
const _membership = '00000000-0000-4000-8000-000000000002';
const _community = '00000000-0000-4000-8000-000000000003';
const _device = '00000000-0000-4000-8000-000000000005';
const _lease = '00000000-0000-4000-8000-000000000006';
const _serverKey = '00000000-0000-4000-8000-000000000007';
const _operation = '00000000-0000-4000-8000-000000000014';
const _site = '00000000-0000-4000-8000-000000000015';
const _resident = '00000000-0000-4000-8000-000000000012';
const _incomingActor = '00000000-0000-4000-8000-000000000031';
const _reviewId = '00000000-0000-4000-8000-000000000041';
const _evidenceId = '00000000-0000-4000-8000-000000000042';
const _visitorId = '00000000-0000-4000-8000-000000000043';
const _matchId = '00000000-0000-4000-8000-000000000044';
const _followupId = '00000000-0000-4000-8000-000000000045';
const _journalId = '00000000-0000-4000-8000-000000000046';
const _mappingId = '00000000-0000-4000-8000-000000000047';
const _handoverId = '00000000-0000-4000-8000-000000000048';

String _utc(DateTime value) => value.toUtc().toIso8601String();

class _GovernanceTransport implements HttpClientAdapter {
  final List<({String method, String path, Object? data, String? idempotency})>
  calls = [];
  String role = 'coordinator';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add((
      method: options.method,
      path: options.path,
      data: options.data,
      idempotency: options.headers['Idempotency-Key'] as String?,
    ));
    final (status, data) = await _route(options);
    return ResponseBody.fromString(
      jsonEncode(
        status >= 400
            ? data
            : {
                'data': data,
                'meta': {
                  'request_id': 'fixture-request',
                  'server_time': _utc(DateTime.now()),
                  'mode': 'fixture',
                  'scope_epoch': 3,
                },
              },
      ),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  Future<(int, Object)> _route(RequestOptions options) async {
    final now = DateTime.now().toUtc();
    switch (options.path) {
      case '/api/v1/auth/login':
        return (
          200,
          {
            'account_id': _account,
            'membership_id': _membership,
            'community_id': _community,
            'role': role,
            'area_id': null,
            'household_id': null,
            'must_change_password': false,
            'device_registered': false,
            'access_token': 'fixture-access',
            'access_expires_in': 900,
            'refresh_token': 'fixture-refresh',
            'refresh_expires_in': 86400,
          },
        );
      case '/api/v1/auth/logout':
        return (200, const <String, Object?>{});
      case '/api/v1/devices/provision':
        final keyId = (options.data as Map)['key_id'];
        final engine = Ed25519();
        final server = await engine.newKeyPair();
        final publicKey = await server.extractPublicKey();
        final issued = _utc(now);
        final expires = _utc(now.add(const Duration(hours: 1)));
        final claims = JcsCanonicalizer.canonicalizeToBytes({
          'v': 2,
          'actor_id': _account,
          'community_id': _community,
          'membership_id': _membership,
          'device_id': _device,
          'key_id': keyId,
          'lease_id': _lease,
          'scope_epoch': 3,
          'roster_version': 1,
          'server_key_id': _serverKey,
          'issued_at': issued,
          'expires_at': expires,
        });
        final signature = await engine.sign([
          ...utf8.encode('JAGA-LEASE-V2\u0000'),
          ...claims,
        ], keyPair: server);
        return (
          201,
          {
            'device_id': _device,
            'key_id': keyId,
            'lease': {
              'lease_id': _lease,
              'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claims),
              'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(signature.bytes),
              'server_key_id': _serverKey,
              'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(
                publicKey.bytes,
              ),
              'issued_at': issued,
              'expires_at': expires,
              'scope_epoch': 3,
              'roster_version': 1,
            },
          },
        );
      case '/api/v1/reviews':
        final mode = options.queryParameters['mode'] ?? 'operational';
        if (mode == 'drill') return (200, const <Object>[]);
        return (
          200,
          [
            {
              'id': _reviewId,
              'community_id': _community,
              'mode': 'operational',
              'kind': 'whereabouts_conflict',
              'subject_kind': 'resident',
              'subject_id': _resident,
              'expected_version': 1,
              'status': 'OPEN',
              'assigned_reviewer_id': null,
              'disposition': null,
              'disposition_reason': null,
              'correction_event_id': null,
              'version': 1,
              'created_at': _utc(now),
              'resolved_at': null,
              'evidence': [
                {
                  'review_id': _reviewId,
                  'evidence_kind': 'observation',
                  'evidence_id': _evidenceId,
                  'selected': false,
                },
              ],
            },
          ],
        );
      case '/api/v1/reviews/$_reviewId/resolve':
        final body = options.data as Map<String, dynamic>;
        return (
          200,
          {
            'id': _reviewId,
            'community_id': _community,
            'mode': 'operational',
            'kind': 'whereabouts_conflict',
            'subject_kind': 'resident',
            'subject_id': _resident,
            'expected_version': 1,
            'status': 'RESOLVED',
            'assigned_reviewer_id': _account,
            'disposition': body['disposition'],
            'disposition_reason': body['reason'],
            'correction_event_id': null,
            'version': 2,
            'created_at': _utc(now.subtract(const Duration(minutes: 5))),
            'resolved_at': _utc(now),
            'evidence': [
              {
                'review_id': _reviewId,
                'evidence_kind': 'observation',
                'evidence_id': _evidenceId,
                'selected': true,
              },
            ],
          },
        );
      case '/api/v1/visitors':
        return (
          200,
          [
            {
              'id': _visitorId,
              'community_id': _community,
              'operation_id': _operation,
              'journal_id': null,
              'site_id': _site,
              'minimal_label': 'Tamu Posko A',
              'observation_code': 'VISITOR_UNIDENTIFIED',
              'observer_id': _account,
              'event_id': null,
              'observed_at': _utc(now),
              'status': 'PENDING_MATCH',
            },
          ],
        );
      case '/api/v1/visitors/$_visitorId/match':
        final body = options.data as Map<String, dynamic>;
        return (
          200,
          {
            'id': _matchId,
            'visitor_id': _visitorId,
            'status': 'MATCHED',
            'decision': body['decision'],
            'resident_id': body['resident_id'],
            'target_amendment_id': null,
            'reason': body['reason'],
            'decided_at': _utc(now),
          },
        );
      case '/api/v1/followups':
        return (
          200,
          [
            {
              'id': _followupId,
              'community_id': _community,
              'mode': 'operational',
              'context_id': _operation,
              'subject_kind': 'resident',
              'subject_id': _resident,
              'reason_kind': 'unreachable',
              'status': 'OPEN',
              'pic_membership_id': _membership,
              'due_at': _utc(now.add(const Duration(hours: 2))),
              'task_id': null,
              'close_reason': null,
              'version': 1,
              'created_at': _utc(now),
            },
          ],
        );
      case '/api/v1/contingency':
        return (
          200,
          [
            {
              'id': _journalId,
              'community_id': _community,
              'mode': 'operational',
              'authority_ref': 'SK-BPBD-99',
              'authority_source': 'BPBD',
              'authority_observed_at': _utc(now),
              'actor_id': _account,
              'status': 'PROVISIONAL',
              'created_at': _utc(now),
              'mapping': null,
            },
          ],
        );
      case '/api/v1/contingency/$_journalId/map':
        final body = options.data as Map<String, dynamic>;
        return (
          200,
          {
            'id': _journalId,
            'community_id': _community,
            'mode': 'operational',
            'authority_ref': 'SK-BPBD-99',
            'authority_source': 'BPBD',
            'authority_observed_at': _utc(now),
            'actor_id': _account,
            'status': 'MAPPED',
            'created_at': _utc(now.subtract(const Duration(minutes: 10))),
            'mapping': {
              'id': _mappingId,
              'operation_id': body['operation_id'],
              'approved_by': _account,
              'reason': body['reason'],
              'approved_at': _utc(now),
            },
          },
        );
      case '/api/v1/handovers':
        if (options.method == 'POST') {
          final body = options.data as Map<String, dynamic>;
          return (
            201,
            {
              'id': _handoverId,
              'community_id': _community,
              'operation_id': body['operation_id'],
              'site_id': body['site_id'],
              'outgoing_actor_id': _account,
              'incoming_actor_id': body['incoming_actor_id'],
              'pending_manifest': body['pending_manifest'],
              'unresolved_case_ids': body['unresolved_case_ids'],
              'status': 'PENDING',
              'created_at': _utc(now),
              'acknowledged_at': null,
            },
          );
        }
        return (200, const <Object>[]);
      case '/api/v1/handovers/$_handoverId/ack':
        return (
          200,
          {
            'id': _handoverId,
            'community_id': _community,
            'operation_id': _operation,
            'site_id': _site,
            'outgoing_actor_id': _account,
            'incoming_actor_id': _incomingActor,
            'pending_manifest': const <Object>[],
            'unresolved_case_ids': const <Object>[],
            'status': 'ACKNOWLEDGED',
            'created_at': _utc(now.subtract(const Duration(minutes: 2))),
            'acknowledged_at': _utc(now),
          },
        );
      case '/api/v1/bootstrap':
        return (
          200,
          {
            'mode': options.queryParameters['mode'] ?? 'operational',
            'data_mode': 'fixture',
            'epoch': 1,
            'last_seq': 1,
            'cursor': 'c-1',
            'server_time_utc': _utc(now),
            'active_cycle_id': null,
            'active_operation_id': null,
            'session': {
              'account_id': _account,
              'membership_id': _membership,
              'community_id': _community,
              'role': role,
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
              for (final name in [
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
                name: const <Object>[],
            },
          },
        );
      case '/api/v1/sync/pull':
        return (
          200,
          {
            'mode': options.queryParameters['mode'] ?? 'operational',
            'epoch': 1,
            'scope_epoch': 3,
            'last_seq': 1,
            'next_cursor': 'c-1',
            'has_more': false,
            'items': const <Object>[],
          },
        );
      case '/api/v1/public/volcanoes':
      case '/api/v1/public/guides':
      case '/api/v1/public/sites':
        return (200, const <Object>[]);
      default:
        return (
          404,
          {
            'error': {
              'code': 'NOT_FOUND',
              'message': 'Not mocked',
              'request_id': 'fixture-request',
            },
          },
        );
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'HttpJagaRepository Governance (WBS 3.13) & Handovers (WBS 3.15) match backend contracts and clear on logout',
    () async {
      final db = JagaDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final secrets = InMemorySecretStore();
      final transport = _GovernanceTransport();
      final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
      dio.httpClientAdapter = transport;
      final client = ApiClient(dio);
      final authApi = AuthApi(client);
      final repo = HttpJagaRepository(
        client: client,
        database: db,
        sessionClient: AuthSessionClient(
          api: authApi,
          store: SessionStore(secrets),
          deviceKeys: DeviceKeyManager(secrets),
        ),
        projectionSecrets: secrets,
        authApi: authApi,
      );
      addTearDown(repo.dispose);

      expect(repo.supportsGovernance, isTrue);
      expect(repo.supportsHandovers, isTrue);

      await repo.login(
        username: 'koordinator_desa',
        password: 'fixture-password-123',
        deviceLabel: 'Test Device',
      );
      final sync = await repo.syncNow();
      expect(sync, isA<AppSuccess<SyncRunResult>>());

      final reviews = await repo.watchReviews(AppMode.operational).first;
      expect(reviews, hasLength(1));
      expect(reviews.single.evidence.single.evidenceId, _evidenceId);

      // Drill mode reviews stay isolated.
      expect(await repo.watchReviews(AppMode.drill).first, isEmpty);

      final resolved = await repo.resolveReview(
        const ResolveReviewCommand(
          reviewId: _reviewId,
          disposition: 'CONFIRM_LATEST',
          reason: 'Verifikasi langsung di posko',
          selectedEvidenceIds: [_evidenceId],
          version: 1,
        ),
      );
      expect(resolved, isA<AppSuccess<ReviewCaseView>>());
      expect(resolved.dataOrNull!.status, 'RESOLVED');
      expect(
        (await repo.watchReviews(AppMode.operational).first).single.status,
        'RESOLVED',
      );

      final visitors = await repo.watchVisitors(AppMode.operational).first;
      expect(visitors.single.status, 'PENDING_MATCH');
      final matched = await repo.matchVisitor(
        const MatchVisitorCommand(
          visitorId: _visitorId,
          decision: VisitorMatchDecision.match,
          residentId: _resident,
          reason: 'Cocok dengan daftar warga RT 02',
        ),
      );
      expect(matched, isA<AppSuccess<VisitorMatchResult>>());
      expect(
        (await repo.watchVisitors(AppMode.operational).first).single.status,
        'MATCHED',
      );

      final followups = await repo.watchFollowups(AppMode.operational).first;
      expect(followups.single.id, _followupId);

      final journals = await repo
          .watchContingencyJournals(AppMode.operational)
          .first;
      expect(journals.single.status, 'PROVISIONAL');
      final mapped = await repo.mapContingencyJournal(
        const MapContingencyCommand(
          journalId: _journalId,
          operationId: _operation,
          reason: 'Dipetakan ke SK operasi aktif',
        ),
      );
      expect(mapped, isA<AppSuccess<ContingencyJournalView>>());
      expect(mapped.dataOrNull!.status, 'MAPPED');
      expect(mapped.dataOrNull!.mapping?.operationId, _operation);

      // Handover rejects missing incomingActorId cleanly before network call.
      final invalidHandover = await repo.createHandover(
        const CreateHandoverCommand(
          idempotencyKey: 'idem-bad',
          mode: AppMode.operational,
          kind: HandoverKind.shiftChange,
          incomingRoleLabel: 'Koordinator RT',
          siteOrAreaLabel: 'Posko',
          outgoingPendingCount: 0,
          unresolvedCaseCount: 0,
          requiresDeviceRevoke: false,
        ),
      );
      expect(invalidHandover, isA<AppError<HandoverRecordView>>());

      // Valid handover sends Idempotency-Key + typed manifest and updates watchHandovers.
      final created = await repo.createHandover(
        const CreateHandoverCommand(
          idempotencyKey: 'idem-handover-1',
          mode: AppMode.operational,
          kind: HandoverKind.shiftChange,
          incomingRoleLabel: 'Koordinator RT',
          siteOrAreaLabel: 'Posko Utama',
          outgoingPendingCount: 1,
          unresolvedCaseCount: 1,
          requiresDeviceRevoke: false,
          operationId: _operation,
          siteId: _site,
          incomingActorId: _incomingActor,
          pendingManifestItems: [
            HandoverManifestItem(
              kind: 'visitor',
              id: _visitorId,
              note: 'Cek ulang posko',
            ),
          ],
          unresolvedCaseIds: [_followupId],
        ),
      );
      expect(created, isA<AppSuccess<HandoverRecordView>>());
      expect(created.dataOrNull!.status, HandoverStatus.waitingAck);
      final postHandoverCall = transport.calls.singleWhere(
        (c) => c.method == 'POST' && c.path == '/api/v1/handovers',
      );
      expect(postHandoverCall.idempotency, 'idem-handover-1');

      final acked = await repo.acknowledgeHandover(
        const AckHandoverCommand(
          idempotencyKey: 'idem-ack-1',
          mode: AppMode.operational,
          handoverId: _handoverId,
        ),
      );
      expect(acked, isA<AppSuccess<HandoverRecordView>>());
      expect(acked.dataOrNull!.status, HandoverStatus.acknowledged);

      // Logout clears all in-memory governance & handover state.
      await repo.logout(discardPendingConfirmed: true);
      expect(await repo.watchReviews(AppMode.operational).first, isEmpty);
      expect(await repo.watchVisitors(AppMode.operational).first, isEmpty);
      expect(await repo.watchFollowups(AppMode.operational).first, isEmpty);
      expect(
        await repo.watchContingencyJournals(AppMode.operational).first,
        isEmpty,
      );
      expect(await repo.watchHandovers(AppMode.operational).first, isEmpty);
    },
  );

  test(
    'FakeJagaRepository supports Governance WBS 3.13 mutations cleanly',
    () async {
      final repo = FakeJagaRepository();
      addTearDown(repo.dispose);
      expect(repo.supportsGovernance, isTrue);

      await repo.login(
        username: 'koor_desa',
        password: 'demo-password',
        deviceLabel: 'Test',
      );

      final reviews = await repo.watchReviews(AppMode.operational).first;
      expect(reviews, isNotEmpty);
      final resolved = await repo.resolveReview(
        ResolveReviewCommand(
          reviewId: reviews.first.id,
          disposition: 'CONFIRM',
          reason: 'Selesai',
        ),
      );
      expect(resolved, isA<AppSuccess<ReviewCaseView>>());
      expect(resolved.dataOrNull!.status, 'RESOLVED');

      final visitors = await repo.watchVisitors(AppMode.operational).first;
      final residents = await repo.watchResidents().first;
      final matched = await repo.matchVisitor(
        MatchVisitorCommand(
          visitorId: visitors.first.id,
          decision: VisitorMatchDecision.match,
          residentId: residents.first.id,
          reason: 'Cocok',
        ),
      );
      expect(matched, isA<AppSuccess<VisitorMatchResult>>());

      final journals = await repo
          .watchContingencyJournals(AppMode.operational)
          .first;
      final op = await repo.watchActiveOperation().first;
      final mapped = await repo.mapContingencyJournal(
        MapContingencyCommand(
          journalId: journals.first.id,
          operationId: op!.id,
          reason: 'Mapped',
        ),
      );
      expect(mapped, isA<AppSuccess<ContingencyJournalView>>());
      expect(mapped.dataOrNull!.status, 'MAPPED');
    },
  );

  final fixturePort = int.tryParse(
    Platform.environment['JAGA_TEST_FIXTURE_PORT'] ?? '',
  );
  final fixtureEnabled =
      fixturePort != null &&
      Platform.environment['JAGA_TEST_OUTBOX_WRITES'] == '1';

  test(
    'Axum fixture loopback smoke test verifies projections, governance, and handovers end-to-end',
    () async {
      final password =
          Platform.environment['JAGA_TEST_FIXTURE_PASSWORD'] ??
          'JagaDemo2026!Simulasi';
      final client = ApiClient.forBaseUrl(
        baseUrl: 'http://127.0.0.1:$fixturePort',
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 10),
      );
      final db = JagaDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final secrets = InMemorySecretStore();
      final authApi = AuthApi(client);
      final repo = HttpJagaRepository(
        client: client,
        database: db,
        sessionClient: AuthSessionClient(
          api: authApi,
          store: SessionStore(secrets),
          deviceKeys: DeviceKeyManager(secrets),
        ),
        projectionSecrets: secrets,
        authApi: authApi,
        publicCommunity: '10000000-0000-4000-8000-000000000001',
      );
      addTearDown(repo.dispose);

      final login = await repo.login(
        username: 'koordinator_demo',
        password: password,
        deviceLabel: 'Loopback Jalur B Check',
      );
      expect(login.failureOrNull, isNull, reason: '${login.failureOrNull}');

      final sync = await repo.syncNow();
      expect(sync.failureOrNull, isNull, reason: '${sync.failureOrNull}');

      final areas = await repo.watchAreas().first;
      expect(areas, isNotEmpty);
      final households = await repo.watchHouseholds().first;
      expect(households, isNotEmpty);
      final residents = await repo.watchResidents().first;
      expect(residents, isNotEmpty);
      final cycle = await repo.watchActiveCycle().first;
      expect(cycle, isNotNull);
      final operation = await repo.watchActiveOperation().first;
      expect(operation, isNotNull);
      final dash = await repo.watchDashboard().first;
      expect(dash.asOfUtc, isNotNull);

      // Verify Routing & Corridor Route Calculation against real Axum.
      final roadGraph = await repo
          .watchRoadGraph(AppMode.operational)
          .firstWhere((g) => g != null)
          .timeout(const Duration(seconds: 5));
      expect(roadGraph!.nodes, isNotEmpty);
      final route = await repo.calculateCorridorRoute(
        startNodeId: '10000000-0000-4000-8000-0a0000000002',
        destinationSiteId: '10000000-0000-4000-8000-000000000061',
        profile: RoadTravelProfile.wheelchair,
      );
      expect(
        route.failureOrNull,
        isNull,
        reason:
            '${route.failureOrNull?.code}: ${route.failureOrNull?.userMessage}',
      );
      expect(route.dataOrNull!.status, CorridorRouteStatus.available);

      // Verify Governance & Handovers GET endpoints succeed against real Axum.
      expect(
        await repo.watchReviews(AppMode.operational).first,
        isA<List<ReviewCaseView>>(),
      );
      final visitors = await repo.watchVisitors(AppMode.operational).first;
      expect(visitors, isNotEmpty);
      expect(
        await repo.watchFollowups(AppMode.operational).first,
        isA<List<FollowupCaseView>>(),
      );
      expect(
        await repo.watchContingencyJournals(AppMode.operational).first,
        isA<List<ContingencyJournalView>>(),
      );
      expect(
        await repo.watchHandovers(AppMode.operational).first,
        isA<List<HandoverRecordView>>(),
      );

      // Verify real visitor match mutation against seeded unlisted visitor.
      final visitorMatch = await repo.matchVisitor(
        MatchVisitorCommand(
          visitorId: visitors.first.id,
          decision: VisitorMatchDecision.noMatch,
          reason: 'Verifikasi loopback pengunjung tidak tercatat',
        ),
      );
      expect(
        visitorMatch.failureOrNull,
        isNull,
        reason:
            '${visitorMatch.failureOrNull?.code}: ${visitorMatch.failureOrNull?.userMessage}',
      );
      expect(visitorMatch.dataOrNull!.status, 'NO_MATCH');

      // Verify handover rejects incoming volunteer without shift grant (fail-closed server guard).
      final forbiddenHandover = await repo.createHandover(
        CreateHandoverCommand(
          idempotencyKey: 'loopback-handover-check',
          mode: AppMode.operational,
          kind: HandoverKind.shiftChange,
          incomingRoleLabel: 'Relawan',
          siteOrAreaLabel: 'Posko A',
          outgoingPendingCount: 0,
          unresolvedCaseCount: 0,
          requiresDeviceRevoke: false,
          operationId: operation!.id,
          siteId: '10000000-0000-4000-8000-000000000061',
          incomingActorId: '10000000-0000-4000-8000-000000000072',
        ),
      );
      expect(forbiddenHandover.failureOrNull?.kind, AppFailureKind.forbidden);
    },
    skip: fixtureEnabled
        ? false
        : 'Requires a seeded fixture Axum instance on loopback',
  );
}
