import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

const _account = '00000000-0000-4000-8000-000000000001';
const _membership = '00000000-0000-4000-8000-000000000002';
const _otherMembership = '00000000-0000-4000-8000-000000000099';
const _community = '00000000-0000-4000-8000-000000000003';
const _area = '00000000-0000-4000-8000-000000000004';
const _device = '00000000-0000-4000-8000-000000000005';
const _lease = '00000000-0000-4000-8000-000000000006';
const _serverKey = '00000000-0000-4000-8000-000000000007';
const _cycle = '00000000-0000-4000-8000-000000000008';
const _report = '00000000-0000-4000-8000-000000000009';
const _hh1 = '00000000-0000-4000-8000-000000000010';
const _hh2 = '00000000-0000-4000-8000-000000000011';
const _res1 = '00000000-0000-4000-8000-000000000012';
const _res2 = '00000000-0000-4000-8000-000000000013';
const _op = '00000000-0000-4000-8000-000000000014';
const _site = '00000000-0000-4000-8000-000000000015';
const _stay = '00000000-0000-4000-8000-000000000016';
const _pa = '00000000-0000-4000-8000-000000000017';
const _task1 = '00000000-0000-4000-8000-000000000018';
const _task2 = '00000000-0000-4000-8000-000000000019';
const _help1 = '00000000-0000-4000-8000-000000000020';
const _ack1 = '00000000-0000-4000-8000-000000000021';
const _ack2 = '00000000-0000-4000-8000-000000000022';

String _utc(DateTime value) => value.toUtc().toIso8601String();

class _ProjectionTransport implements HttpClientAdapter {
  bool emitPullDeltaOnNextSync = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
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
            'role': 'coordinator',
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
      case '/api/v1/bootstrap':
        final mode = options.queryParameters['mode'] ?? 'operational';
        if (mode == 'drill') {
          return (
            200,
            {
              'mode': 'drill',
              'data_mode': 'fixture',
              'epoch': 1,
              'last_seq': 1,
              'cursor': 'drill-cursor-1',
              'server_time_utc': _utc(now),
              'active_cycle_id': null,
              'active_operation_id': null,
              'session': {
                'account_id': _account,
                'membership_id': _membership,
                'community_id': _community,
                'role': 'coordinator',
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
        }
        return (
          200,
          {
            'mode': 'operational',
            'data_mode': 'fixture',
            'epoch': 1,
            'last_seq': 10,
            'cursor': 'op-cursor-1',
            'server_time_utc': _utc(now),
            'active_cycle_id': _cycle,
            'active_operation_id': _op,
            'session': {
              'account_id': _account,
              'membership_id': _membership,
              'community_id': _community,
              'role': 'coordinator',
              'area_id': null,
              'household_id': null,
              'scope_epoch': 3,
            },
            'counts': {
              'open_help_requests': 1,
              'unread_inbox_items': 0,
              'open_reviews': 0,
            },
            'snapshot': {
              'areas': [
                {
                  'id': _area,
                  'community_id': _community,
                  'parent_id': null,
                  'kind': 'RT',
                  'label': 'RT 02',
                  'active': true,
                  'version': 1,
                  'updated_at': _utc(now),
                },
              ],
              'households': [
                {
                  'id': _hh1,
                  'community_id': _community,
                  'area_id': _area,
                  'local_code': 'KK-01',
                  'active': true,
                  'version': 1,
                  'roster_source': 'Musyawarah RT',
                  'updated_at': _utc(now),
                },
                {
                  'id': _hh2,
                  'community_id': _community,
                  'area_id': _area,
                  'local_code': 'KK-02',
                  'active': true,
                  'version': 2,
                  'roster_source': 'Musyawarah RT',
                  'updated_at': _utc(now),
                },
              ],
              'cycles': [
                {
                  'id': _cycle,
                  'community_id': _community,
                  'mode': 'operational',
                  'report_version_id': _report,
                  'status': 'OPEN',
                  'version': 1,
                  'local_note': null,
                  'opened_at': _utc(now),
                  'closed_at': null,
                  'superseded_by': null,
                },
              ],
              'acknowledgements': [
                {
                  'id': _ack1,
                  'community_id': _community,
                  'cycle_id': _cycle,
                  'household_id': _hh1,
                  'report_version_id': _report,
                  'channel': 'app',
                  'confirmation_method': 'self',
                  'actor_id': _account,
                  'task_id': null,
                  'client_at': _utc(now),
                  'server_received_at': _utc(now),
                },
              ],
              'operations': [
                {
                  'id': _op,
                  'community_id': _community,
                  'mode': 'operational',
                  'volcano_id': 'merapi',
                  'authority_ref': 'SK-BPBD-01',
                  'status': 'OPEN',
                  'version': 1,
                  'opened_at': _utc(now),
                  'closed_at': null,
                },
              ],
              'operation_targets': [
                {
                  'community_id': _community,
                  'operation_id': _op,
                  'resident_id': _res1,
                  'household_id_snapshot': _hh1,
                  'area_id_snapshot': _area,
                  'in_initial_snapshot': true,
                  'excluded_at': null,
                },
                {
                  'community_id': _community,
                  'operation_id': _op,
                  'resident_id': _res2,
                  'household_id_snapshot': _hh2,
                  'area_id_snapshot': _area,
                  'in_initial_snapshot': true,
                  'excluded_at': null,
                },
              ],
              'sites': const <Object>[],
              'residents': [
                {
                  'id': _res1,
                  'community_id': _community,
                  'household_id': _hh1,
                  'area_id': _area,
                  'display_name': 'Budi',
                  'age_band': 'ELDERLY',
                  'active': true,
                  'assessed_at': _utc(now),
                  'version': 3,
                  'priority_band': 'ASSISTANCE_PRIORITY',
                  'updated_at': _utc(now),
                },
                {
                  'id': _res2,
                  'community_id': _community,
                  'household_id': _hh2,
                  'area_id': _area,
                  'display_name': 'Sari',
                  'age_band': 'ADULT',
                  'active': true,
                  'assessed_at': null,
                  'version': 1,
                  'priority_band': 'UNASSESSED',
                  'updated_at': _utc(now),
                },
              ],
              'priority_assessments': [
                {
                  'id': _pa,
                  'resident_id': _res1,
                  'rule_version': 'v1',
                  'band': 'ASSISTANCE_PRIORITY',
                  'computed_band': 'ASSISTANCE_PRIORITY',
                  'reason_codes': ['mobility'],
                  'is_override': false,
                  'override_reason': null,
                  'override_expires_at': null,
                  'assessed_at': _utc(now),
                },
              ],
              'person_operation_state': [
                {
                  'operation_id': _op,
                  'resident_id': _res1,
                  'status': 'VERIFIED_SHELTER',
                  'version': 2,
                  'conflict': false,
                  'last_verified_observation_id': null,
                  'latest_report_observation_id': null,
                  'as_of': _utc(now),
                },
                {
                  'operation_id': _op,
                  'resident_id': _res2,
                  'status': 'REPORTED_IN_TRANSIT',
                  'version': 1,
                  'conflict': true,
                  'last_verified_observation_id': null,
                  'latest_report_observation_id': null,
                  'as_of': _utc(now),
                },
              ],
              'stays': [
                {
                  'id': _stay,
                  'operation_id': _op,
                  'resident_id': _res1,
                  'site_id': _site,
                  'arrival_observation_id': null,
                  'checkout_observation_id': null,
                  'opened_at': _utc(now),
                  'checked_out_at': null,
                  'conflict': false,
                },
              ],
              'help_requests': [
                {
                  'id': _help1,
                  'community_id': _community,
                  'mode': 'operational',
                  'subject_kind': 'household',
                  'household_id': _hh2,
                  'resident_id': null,
                  'cycle_id': _cycle,
                  'operation_id': null,
                  'category': 'transport',
                  'status': 'OPEN',
                  'version': 1,
                  'close_reason': null,
                  'updated_at': _utc(now),
                },
              ],
              'tasks': [
                {
                  'id': _task1,
                  'community_id': _community,
                  'mode': 'operational',
                  'kind': 'OUTREACH',
                  'request_id': _help1,
                  'subject_kind': 'household',
                  'household_id': _hh2,
                  'resident_id': null,
                  'cycle_id': _cycle,
                  'operation_id': null,
                  'assignee_membership_id': _membership,
                  'status': 'ASSIGNED',
                  'outcome': null,
                  'version': 1,
                  'updated_at': _utc(now),
                },
                {
                  'id': _task2,
                  'community_id': _community,
                  'mode': 'operational',
                  'kind': 'OUTREACH',
                  'request_id': null,
                  'subject_kind': 'resident',
                  'household_id': null,
                  'resident_id': _res2,
                  'cycle_id': null,
                  'operation_id': _op,
                  'assignee_membership_id': _otherMembership,
                  'status': 'IN_PROGRESS',
                  'outcome': null,
                  'version': 2,
                  'updated_at': _utc(now),
                },
              ],
              'visitors': const <Object>[],
              'recovery_cases': const <Object>[],
              'contingency_journals': const <Object>[],
              'review_cases': const <Object>[],
              'inbox_items': const <Object>[],
            },
          },
        );
      case '/api/v1/sync/events':
        final events = (options.data as Map)['events'] as List;
        return (
          200,
          {
            'receipts': [
              for (final raw in events)
                {
                  'event_id':
                      (jsonDecode(
                            utf8.decode(
                              Jaga2Codec.decodeBase64UrlNoPad(
                                raw['body_b64'] as String,
                              ),
                            ),
                          )
                          as Map<String, dynamic>)['event_id'],
                  'body_sha256_hex': Jaga2Codec.sha256Hex(
                    Jaga2Codec.decodeBase64UrlNoPad(raw['body_b64'] as String),
                  ),
                  'result': 'accepted',
                  'applied': true,
                  'duplicate': false,
                  'code': 'APPLIED',
                  'server_received_at': _utc(now),
                  'change_seq': 15,
                  'resource_version': 2,
                },
            ],
          },
        );
      case '/api/v1/sync/pull':
        if (!emitPullDeltaOnNextSync) {
          return (
            200,
            {
              'mode': options.queryParameters['mode'] ?? 'operational',
              'epoch': 1,
              'scope_epoch': 3,
              'last_seq': 10,
              'next_cursor': 'op-cursor-1',
              'has_more': false,
              'items': const <Object>[],
            },
          );
        }
        emitPullDeltaOnNextSync = false;
        return (
          200,
          {
            'mode': 'operational',
            'epoch': 1,
            'scope_epoch': 3,
            'last_seq': 15,
            'next_cursor': 'op-cursor-2',
            'has_more': false,
            'items': [
              {
                'seq': 15,
                'entity_kind': 'acknowledgement',
                'entity_id': _ack2,
                'op': 'upsert',
                'entity_version': 1,
                'scope_area_id': _area,
                'scope_operation_id': null,
                'scope_site_id': null,
                'created_at': _utc(now),
                'entity': {
                  'id': _ack2,
                  'community_id': _community,
                  'cycle_id': _cycle,
                  'household_id': _hh2,
                  'report_version_id': _report,
                  'channel': 'app',
                  'confirmation_method': 'self',
                  'actor_id': _account,
                  'task_id': null,
                  'client_at': _utc(now),
                  'server_received_at': _utc(now),
                },
              },
            ],
          },
        );
      case '/api/v1/auth/logout':
        return (200, const <String, Object?>{});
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
    'ScopedProjectionReader maps decrypted projections, separates overlays, reconciles on pull, and clears on mode switch or lock',
    () async {
      final db = JagaDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final secrets = InMemorySecretStore();
      final transport = _ProjectionTransport();
      final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'));
      dio.httpClientAdapter = transport;
      final client = ApiClient(dio);
      final authApi = AuthApi(client);
      final sessionClient = AuthSessionClient(
        api: authApi,
        store: SessionStore(secrets),
        deviceKeys: DeviceKeyManager(secrets),
      );
      final repo = HttpJagaRepository(
        client: client,
        database: db,
        sessionClient: sessionClient,
        projectionSecrets: secrets,
        authApi: authApi,
      );
      addTearDown(repo.dispose);

      await repo.login(
        username: 'koordinator_desa',
        password: 'fixture-password-123',
        deviceLabel: 'Test Device',
      );
      final boot = await repo.bootstrap(mode: AppMode.operational);
      expect(boot, isA<AppSuccess<BootstrapSnapshot>>());

      final cycle = await repo.watchActiveCycle().first;
      expect(cycle?.id, _cycle);
      expect(cycle?.snapshotHouseholdCount, 2);
      expect(cycle?.confirmedHouseholdCount, 1);

      final op = await repo.watchActiveOperation().first;
      expect(op?.id, _op);
      expect(op?.targetPersonCount, 2);
      expect(op?.verifiedCount, 1);
      expect(op?.conflictCount, 1);

      final areas = await repo.watchAreas().first;
      expect(areas.single.name, 'RT 02');

      final households = await repo.watchHouseholds().first;
      expect(households.map((h) => h.localCode), ['KK-01', 'KK-02']);
      expect(households.first.acknowledgedCurrentCycle, isTrue);
      expect(households.last.acknowledgedCurrentCycle, isFalse);

      final residents = await repo.watchResidents().first;
      expect(residents.map((r) => r.displayName), ['Budi', 'Sari']);
      final budi = residents.firstWhere((r) => r.id == _res1);
      expect(budi.priorityBand, PriorityBand.assistancePriority);
      expect(budi.needCodes, ['mobility']);
      expect(budi.whereabouts, WhereaboutsStatus.verifiedShelter);
      expect(budi.verifiedSiteId, _site);

      final sari = residents.firstWhere((r) => r.id == _res2);
      expect(sari.priorityBand, PriorityBand.unassessed);
      expect(sari.whereabouts, WhereaboutsStatus.reportedInTransit);
      expect(sari.hasConflict, isTrue);

      final myTasks = await repo
          .watchTasks(const TaskFilter(onlyAssignedToMe: true))
          .first;
      expect(myTasks.map((t) => t.id), [_task1]);

      final allTasks = await repo
          .watchTasks(const TaskFilter(onlyAssignedToMe: false))
          .first;
      expect(allTasks.length, 2);

      // Queue offline ack for KK-02 & help request -> overlays set without mutating confirmed count.
      await repo.enqueueAcknowledgement(
        const AckCommand(
          cycleId: _cycle,
          reportVersionId: _report,
          householdId: _hh2,
          channel: 'app',
          confirmationMethod: 'self',
        ),
      );
      await repo.enqueueHelpRequest(
        const HelpRequestCommand(
          subjectKind: SubjectKind.resident,
          subjectId: _res2,
          category: 'escort',
          cycleId: _cycle,
        ),
      );

      final hhAfterQueue = await repo.watchHouseholds().first;
      final kk2AfterQueue = hhAfterQueue.firstWhere((h) => h.id == _hh2);
      expect(kk2AfterQueue.acknowledgedCurrentCycle, isFalse);
      expect(kk2AfterQueue.hasPendingLocalAck, isTrue);

      final helpAfterQueue = await repo.watchHelpRequests().first;
      expect(helpAfterQueue.where((r) => r.isLocalPending), hasLength(1));

      final dashBeforePull = await repo.watchDashboard().first;
      expect(dashBeforePull.confirmedHouseholds, 1);
      expect(dashBeforePull.openHelpRequests, 1);
      expect(dashBeforePull.localPendingEvents, 2);
      expect(dashBeforePull.asOfUtc, isNotNull);

      // Sync with pull delta ack2 clears overlay and increments confirmedHouseholds.
      transport.emitPullDeltaOnNextSync = true;
      final sync = await repo.syncNow();
      expect(sync, isA<AppSuccess<SyncRunResult>>());

      final hhAfterSync = await repo.watchHouseholds().first;
      final kk2AfterSync = hhAfterSync.firstWhere((h) => h.id == _hh2);
      expect(kk2AfterSync.acknowledgedCurrentCycle, isTrue);
      expect(kk2AfterSync.hasPendingLocalAck, isFalse);

      final dashAfterSync = await repo.watchDashboard().first;
      expect(dashAfterSync.confirmedHouseholds, 2);
      expect(dashAfterSync.localPendingEvents, 0);

      // Bootstrapping drill isolates operational data completely from drill snapshot.
      final drillBoot = await repo.bootstrap(mode: AppMode.drill);
      expect(drillBoot, isA<AppSuccess<BootstrapSnapshot>>());
      final reader = ScopedProjectionReader(db, ScopedSyncCache(db, secrets));
      final drillSession = (await repo.watchSession().first).withAppMode(
        AppMode.drill,
      );
      final drillBundle = await reader.watchBundle(drillSession).first;
      expect(drillBundle.activeCycle, isNull);
      expect(drillBundle.residents, isEmpty);
      expect(drillBundle.dashboard.confirmedHouseholds, 0);

      // Logout immediately hides operational projections.
      expect(await repo.watchResidents().first, hasLength(2));
      await repo.logout(discardPendingConfirmed: true);
      expect(await repo.watchResidents().first, isEmpty);
      expect((await repo.watchDashboard().first).asOfUtc, isNull);
    },
  );
}
