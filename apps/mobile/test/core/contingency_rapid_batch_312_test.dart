import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/core/core.dart';

const _community = '00000000-0000-4000-8000-000000000003';
const _serverKey = '00000000-0000-4000-8000-000000000007';

const _volAccount = '10000000-0000-4000-8000-000000000011';
const _volMembership = '10000000-0000-4000-8000-000000000012';
const _volDevice = '10000000-0000-4000-8000-000000000015';
const _volLease = '10000000-0000-4000-8000-000000000016';

const _coordAccount = '20000000-0000-4000-8000-000000000021';
const _coordMembership = '20000000-0000-4000-8000-000000000022';
const _coordDevice = '20000000-0000-4000-8000-000000000025';
const _coordLease = '20000000-0000-4000-8000-000000000026';

const _wargaAccount = '30000000-0000-4000-8000-000000000031';
const _wargaMembership = '30000000-0000-4000-8000-000000000032';

const _areaId = '00000000-0000-4000-8000-000000000101';
const _householdId = '00000000-0000-4000-8000-000000000102';
const _operationId = '00000000-0000-4000-8000-000000000111';
const _siteId = '00000000-0000-4000-8000-000000000113';
const _journalId = '00000000-0000-4000-8000-000000000114';
const _visitorId = '00000000-0000-4000-8000-000000000115';
const _res1 = '00000000-0000-4000-8000-000000000121';
const _res2 = '00000000-0000-4000-8000-000000000122';
const _res3 = '00000000-0000-4000-8000-000000000123';

typedef _SubmittedEnvelope = ({
  Map<String, dynamic> body,
  List<int> bytes,
  List<int> signature,
});

String _utc(DateTime value) => value.toUtc().toIso8601String();

class _ContingencyTransport implements HttpClientAdapter {
  bool offline = false;
  bool includeActiveOperation = false;
  String role = 'volunteer';
  String accountId = _volAccount;
  String membershipId = _volMembership;
  String deviceId = _volDevice;
  String leaseId = _volLease;
  String? registeredPeerKeyId;
  String? registeredPeerPublicKeyB64;

  final List<String> requestedPaths = <String>[];
  final List<List<_SubmittedEnvelope>> submissions = [];
  Map<String, ({String result, bool applied, bool duplicate, String code})>
  receiptOverrides = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'offline',
      );
    }
    final (status, data) = await _route(options);
    return ResponseBody.fromString(
      jsonEncode(
        status >= 400
            ? data
            : {
                'data': data,
                'meta': {
                  'request_id': 'contingency-req',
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
    requestedPaths.add(options.path);
    switch (options.path) {
      case '/api/v1/auth/login':
        return (
          200,
          {
            'account_id': accountId,
            'membership_id': membershipId,
            'community_id': _community,
            'role': role,
            'area_id': _areaId,
            'household_id': role == 'resident' ? _householdId : null,
            'must_change_password': false,
            'device_registered': false,
            'access_token': 'fixture-access-$role',
            'access_expires_in': 900,
            'refresh_token': 'fixture-refresh-$role',
            'refresh_expires_in': 86400,
          },
        );
      case '/api/v1/devices/provision':
        final req = options.data as Map;
        final keyId = req['key_id'] as String;
        if (accountId == _volAccount) {
          registeredPeerKeyId = keyId;
          registeredPeerPublicKeyB64 = req['public_key_b64'] as String?;
        }
        final engine = Ed25519();
        final server = await engine.newKeyPair();
        final publicKey = await server.extractPublicKey();
        final now = DateTime.now().toUtc();
        final issued = _utc(now);
        final expires = _utc(now.add(const Duration(hours: 72)));
        final claims = JcsCanonicalizer.canonicalizeToBytes({
          'v': 2,
          'actor_id': accountId,
          'community_id': _community,
          'membership_id': membershipId,
          'device_id': deviceId,
          'key_id': keyId,
          'lease_id': leaseId,
          'scope_epoch': 3,
          'roster_version': 2,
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
            'device_id': deviceId,
            'key_id': keyId,
            'lease': {
              'lease_id': leaseId,
              'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claims),
              'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(signature.bytes),
              'server_key_id': _serverKey,
              'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(
                publicKey.bytes,
              ),
              'issued_at': issued,
              'expires_at': expires,
              'scope_epoch': 3,
              'roster_version': 2,
            },
          },
        );
      case '/api/v1/devices/trust':
        return (
          200,
          {
            'roster_version': 2,
            'server_keys': const <Object>[],
            'devices': [
              if (registeredPeerKeyId != null &&
                  registeredPeerPublicKeyB64 != null)
                {
                  'device_id': _volDevice,
                  'key_id': registeredPeerKeyId,
                  'membership_id': _volMembership,
                  'account_id': _volAccount,
                  'role': 'volunteer',
                  'public_key_b64': registeredPeerPublicKeyB64,
                  'area_id': _areaId,
                  'label': 'Perangkat Relawan',
                  'lease_id': _volLease,
                  'lease_expires_at': _utc(
                    DateTime.now().toUtc().add(const Duration(hours: 72)),
                  ),
                },
            ],
          },
        );
      case '/api/v1/bootstrap':
        return (
          200,
          {
            'mode': 'operational',
            'data_mode': 'fixture',
            'epoch': 1,
            'last_seq': 15,
            'cursor': 'cursor-312',
            'server_time_utc': _utc(DateTime.now()),
            'active_cycle_id': null,
            'active_operation_id': includeActiveOperation ? _operationId : null,
            'session': {
              'account_id': accountId,
              'membership_id': membershipId,
              'community_id': _community,
              'role': role,
              'area_id': _areaId,
              'household_id': role == 'resident' ? _householdId : null,
              'scope_epoch': 3,
            },
            'counts': {
              'open_help_requests': 0,
              'unread_inbox_items': 0,
              'open_reviews': 0,
            },
            'snapshot': {
              'areas': [
                {
                  'id': _areaId,
                  'community_id': _community,
                  'name': 'RT 01',
                  'sort_order': 1,
                },
              ],
              'households': [
                {
                  'id': _householdId,
                  'community_id': _community,
                  'area_id': _areaId,
                  'local_code': 'KK-01',
                  'version': 1,
                },
              ],
              'cycles': const <Object>[],
              'acknowledgements': const <Object>[],
              'operations': includeActiveOperation
                  ? [
                      {
                        'id': _operationId,
                        'community_id': _community,
                        'mode': 'operational',
                        'kind': 'EVACUATION',
                        'title': 'Evakuasi Merapi Sektor Utara',
                        'authority_ref': 'SK-BPBD-312',
                        'status': 'OPEN',
                        'version': 1,
                        'started_at': _utc(
                          DateTime.now().subtract(const Duration(minutes: 20)),
                        ),
                      },
                    ]
                  : const <Object>[],
              'operation_targets': const <Object>[],
              'sites': [
                {
                  'id': _siteId,
                  'community_id': _community,
                  'name': 'Posko Balai Desa',
                  'kind': 'SHELTER',
                  'lat': -7.54,
                  'lon': 110.45,
                  'capacity': 120,
                  'version': 1,
                },
              ],
              'residents': [
                for (final pair in [
                  (_res1, 'Budi Santoso'),
                  (_res2, 'Siti Aminah'),
                  (_res3, 'Joko Widodo'),
                ])
                  {
                    'id': pair.$1,
                    'community_id': _community,
                    'household_id': _householdId,
                    'area_id': _areaId,
                    'display_name': pair.$2,
                    'age_band': 'ADULT',
                    'version': 1,
                  },
              ],
              'priority_assessments': const <Object>[],
              'person_operation_state': const <Object>[],
              'visitors': const <Object>[],
              'help_requests': const <Object>[],
              'tasks': const <Object>[],
              'stays': const <Object>[],
              'recovery_cases': const <Object>[],
              'contingency_journals': const <Object>[],
              'review_cases': const <Object>[],
              'inbox_items': const <Object>[],
            },
          },
        );
      case '/api/v1/sync/events':
        final decoded = <_SubmittedEnvelope>[];
        for (final raw in (options.data as Map)['events'] as List) {
          final bytes = Jaga2Codec.decodeBase64UrlNoPad(
            raw['body_b64'] as String,
          );
          final signature = Jaga2Codec.decodeBase64UrlNoPad(
            raw['signature_b64'] as String,
          );
          decoded.add((
            body: jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
            bytes: bytes,
            signature: signature,
          ));
        }
        submissions.add(decoded);
        return (
          200,
          {
            'receipts': [
              for (final item in decoded)
                () {
                  final eventId = item.body['event_id'] as String;
                  final override = receiptOverrides[eventId];
                  final result = override?.result ?? 'accepted';
                  final applied = override?.applied ?? true;
                  final duplicate = override?.duplicate ?? false;
                  final code = override?.code ?? 'APPLIED';
                  return {
                    'event_id': eventId,
                    'body_sha256_hex': Jaga2Codec.sha256Hex(item.bytes),
                    'result': result,
                    'applied': applied,
                    'duplicate': duplicate,
                    'code': code,
                    'server_received_at': _utc(DateTime.now()),
                    'change_seq': applied ? 20 : null,
                    'resource_version': applied ? 2 : null,
                  };
                }(),
            ],
          },
        );
      case '/api/v1/sync/pull':
        return (
          200,
          {
            'mode': 'operational',
            'epoch': 1,
            'scope_epoch': 3,
            'last_seq': 15,
            'next_cursor': 'cursor-312',
            'has_more': false,
            'items': const <Object>[],
          },
        );
      case '/api/v1/public/volcanoes':
      case '/api/v1/public/guides':
        return (200, const <Object>[]);
      case '/api/v1/public/sites':
        return (
          200,
          [
            {
              'id': _siteId,
              'mode': 'fixture',
              'label': 'Posko Balai Desa',
              'kind': 'SHELTER',
              'state': 'open',
              'source': 'BPBD',
              'coords_verified': true,
              'latitude': -7.54,
              'longitude': 110.45,
              'capacity': 120,
            },
          ],
        );
      default:
        return (
          404,
          {
            'error': {
              'code': 'NOT_FOUND',
              'message': 'Not mocked: ${options.path}',
              'request_id': 'contingency-req',
            },
          },
        );
    }
  }

  @override
  void close({bool force = false}) {}
}

HttpJagaRepository _openRepo({
  required JagaDatabase db,
  required InMemorySecretStore secretStore,
  required _ContingencyTransport transport,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://fixture.local'))
    ..httpClientAdapter = transport;
  final client = ApiClient(dio);
  final authApi = AuthApi(client);
  final sessionClient = AuthSessionClient(
    api: authApi,
    store: SessionStore(secretStore),
    deviceKeys: DeviceKeyManager(secretStore),
  );
  return HttpJagaRepository(
    client: client,
    database: db,
    sessionClient: sessionClient,
    projectionSecrets: secretStore,
    authApi: authApi,
  );
}

void main() {
  group('WBS 3.12 contingency journal, visitor & rapid batch persistence', () {
    late Directory tempDir;
    late File dbFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('jaga_312_test_');
      dbFile = File('${tempDir.path}/jaga_312.sqlite');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      '3.12.1 records contingency journal & visitor offline pre-op with valid grant, enforces warga forbidden, and stores rapid per-person batch receipts across restart',
      () async {
        final secretStore = InMemorySecretStore();
        final transport = _ContingencyTransport()
          ..includeActiveOperation = false;

        final db1 = JagaDatabase(NativeDatabase(dbFile));
        var db1Closed = false;
        addTearDown(() async {
          if (!db1Closed) await db1.close();
        });
        final repo1 = _openRepo(
          db: db1,
          secretStore: secretStore,
          transport: transport,
        );
        var repo1Disposed = false;
        addTearDown(() {
          if (!repo1Disposed) repo1.dispose();
        });

        final login = await repo1.login(
          username: 'relawan1',
          password: 'password',
          deviceLabel: 'HP Relawan',
        );
        expect(login, isA<AppSuccess<SessionState>>());
        final boot = await repo1.bootstrap();
        expect(boot, isA<AppSuccess<BootstrapSnapshot>>());
        expect(await repo1.watchActiveOperation().first, isNull);

        // Enter airplane mode before any operation is opened.
        transport.offline = true;

        final journalRes = await repo1.enqueueContingencyObservation(
          const ContingencyObservationCommand(
            journalId: _journalId,
            authorityRef: 'SK-BPBD-42/2026',
            subjectKind: SubjectKind.journal,
            subjectId: _journalId,
            observedStatusCode: 'OPEN',
            siteId: _siteId,
          ),
        );
        expect(journalRes, isA<AppSuccess<EventLocalReceipt>>());
        final journalReceipt = journalRes.dataOrNull!;
        expect(journalReceipt.type, Jaga2EventType.contingencyObserved);
        expect(journalReceipt.status, OutboxStatus.pending);

        // Visitor tied to the pre-operation contingency journal_id (operationId null).
        final visitorRes = await repo1.enqueueVisitorObservation(
          const VisitorObservationCommand(
            visitorId: _visitorId,
            siteId: _siteId,
            observationCode: 'VISITOR_UNIDENTIFIED',
            journalId: _journalId,
          ),
        );
        expect(visitorRes, isA<AppSuccess<EventLocalReceipt>>());
        final visitorReceipt = visitorRes.dataOrNull!;
        expect(visitorReceipt.type, Jaga2EventType.visitorObserved);
        expect(visitorReceipt.status, OutboxStatus.pending);

        // Verify exported QR carries journal_id cleanly for server acceptance.
        final visitorQr = await repo1.exportQr(visitorReceipt.eventId);
        expect(visitorQr, isA<AppSuccess<String>>());
        final decodedVisitor = Jaga2Codec.decodeQr(visitorQr.dataOrNull!);
        final visitorBody =
            jsonDecode(utf8.decode(decodedVisitor.canonicalBodyBytes))
                as Map<String, dynamic>;
        expect(visitorBody['subject_kind'], 'visitor');
        expect(visitorBody['subject_id'], _visitorId);
        expect(visitorBody['journal_id'], _journalId);
        expect(visitorBody['operation_id'], isNull);
        expect(visitorBody['payload'], {
          'site_id': _siteId,
          'observation_code': 'VISITOR_UNIDENTIFIED',
        });

        // Rapid batch per-person check-in emits separate immutable receipt per person offline.
        final controller = AppController(repository: repo1);
        addTearDown(controller.dispose);
        // Seed active operation (bootstrap) & shelter sites (syncNow), then return to offline.
        transport.offline = false;
        transport.includeActiveOperation = true;
        final bootedOp = await controller.refreshBootstrap();
        expect(
          bootedOp,
          isTrue,
          reason: 'bootstrap error: ${controller.lastError}',
        );
        final initSync = await controller.syncNow();
        expect(
          initSync,
          isNotNull,
          reason: 'sync error: ${controller.lastError}',
        );
        // The 2 pre-op contingency/visitor events flushed on first reconnect.
        expect(initSync!.pushedAccepted, 2);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        transport.offline = true;

        final recorded = await controller.recordRapidCheckIn(
          siteId: _siteId,
          residentIds: const [_res1, _res2, _res3],
        );
        expect(recorded, 3, reason: 'rapid error: ${controller.lastError}');
        final batchReceipts = controller.recentReceipts
            .where((r) => r.type == Jaga2EventType.whereaboutsVerified)
            .toList(growable: false);
        expect(batchReceipts, hasLength(3));
        expect(batchReceipts.map((r) => r.eventId).toSet(), hasLength(3));
        expect(batchReceipts.map((r) => r.bodySha256Hex).toSet(), hasLength(3));
        expect(
          batchReceipts.map((r) => r.status),
          everyElement(OutboxStatus.pending),
        );

        repo1.dispose();
        repo1Disposed = true;
        await db1.close();
        db1Closed = true;

        // Simulate full app restart while STILL offline.
        final db2 = JagaDatabase(NativeDatabase(dbFile));
        final repo2 = _openRepo(
          db: db2,
          secretStore: secretStore,
          transport: transport,
        );
        addTearDown(() async {
          repo2.dispose();
          await db2.close();
        });

        final restored = await repo2.watchSession().firstWhere(
          (s) => s.isAuthenticated,
        );
        expect(restored.accountId, _volAccount);
        // Security invariant: cold restart without online validation stays locked (clockUncertain),
        // while pending local events remain durably intact in SQLite for sync upon reconnect.
        expect(restored.isPrivateScopeLocked, isTrue);
        expect(restored.leaseStatus, LeaseStatus.clockUncertain);

        final persistedPending = await db2.outboxDao.listPendingForAccount(
          _volAccount,
          mode: AppMode.operational.wireName,
        );
        expect(persistedPending, hasLength(3));
        expect(
          persistedPending.map((r) => r.eventId),
          containsAll(batchReceipts.map((r) => r.eventId)),
        );

        // Mode isolation: drill mode must never see operational contingency or batch events.
        final drillPending = await db2.outboxDao.listPendingForAccount(
          _volAccount,
          mode: AppMode.drill.wireName,
        );
        expect(drillPending, isEmpty);

        // Reconnect online after restart: syncNow flushes all 3 persisted batch events,
        // and explicit re-login unlocks private stream access to read all 5 synced receipts.
        transport.offline = false;
        final syncAfterRestart = await repo2.syncNow();
        expect(syncAfterRestart, isA<AppSuccess<SyncRunResult>>());
        expect(syncAfterRestart.dataOrNull!.pushedAccepted, 3);
        final relogin = await repo2.login(
          username: 'relawan1',
          password: 'password',
          deviceLabel: 'HP Relawan',
        );
        expect(relogin, isA<AppSuccess<SessionState>>());
        final postSession = await repo2.watchSession().firstWhere(
          (s) => s.isAuthenticated && !s.isPrivateScopeLocked,
        );
        expect(postSession.isPrivateScopeLocked, isFalse);
        final syncedReceipts = await repo2
            .watchOutboxReceipts(AppMode.operational)
            .firstWhere((list) => list.length == 5);
        expect(syncedReceipts, hasLength(5));
        expect(
          syncedReceipts.map((r) => r.eventId),
          containsAll([
            journalReceipt.eventId,
            visitorReceipt.eventId,
            ...batchReceipts.map((r) => r.eventId),
          ]),
        );
        expect(
          syncedReceipts.map((r) => r.status),
          everyElement(OutboxStatus.synced),
        );

        // Warga role fails closed on contingency & visitor event enqueue.
        final wargaTransport = _ContingencyTransport()
          ..role = 'resident'
          ..accountId = _wargaAccount
          ..membershipId = _wargaMembership;
        final wargaDb = JagaDatabase(NativeDatabase.memory());
        final wargaRepo = _openRepo(
          db: wargaDb,
          secretStore: InMemorySecretStore(),
          transport: wargaTransport,
        );
        addTearDown(() async {
          wargaRepo.dispose();
          await wargaDb.close();
        });
        expect(
          await wargaRepo.login(
            username: 'warga1',
            password: 'password',
            deviceLabel: 'HP Warga',
          ),
          isA<AppSuccess<SessionState>>(),
        );
        final wargaDenied = await wargaRepo.enqueueVisitorObservation(
          const VisitorObservationCommand(
            visitorId: _visitorId,
            siteId: _siteId,
            observationCode: 'VISITOR_PRESENT',
            journalId: _journalId,
          ),
        );
        expect(wargaDenied, isA<AppError<EventLocalReceipt>>());
        expect(
          (wargaDenied as AppError<EventLocalReceipt>).failure.code,
          'FORBIDDEN',
        );
      },
    );

    test(
      '3.12.2 relays contingency journal, visitor & rapid batch via offline QR and applies mixed partial receipts per person',
      () async {
        final sharedTransport = _ContingencyTransport()
          ..includeActiveOperation = true;

        // Device A (Volunteer) creates events offline & exports QR envelopes.
        final volDb = JagaDatabase(NativeDatabase.memory());
        final volRepo = _openRepo(
          db: volDb,
          secretStore: InMemorySecretStore(),
          transport: sharedTransport,
        );
        addTearDown(() async {
          volRepo.dispose();
          await volDb.close();
        });

        expect(
          await volRepo.login(
            username: 'relawan1',
            password: 'password',
            deviceLabel: 'HP Relawan',
          ),
          isA<AppSuccess<SessionState>>(),
        );
        expect(await volRepo.bootstrap(), isA<AppSuccess<BootstrapSnapshot>>());

        // Coordinator device B logs in & caches trust roster containing Volunteer's key.
        final coordTransport = _ContingencyTransport()
          ..role = 'coordinator'
          ..accountId = _coordAccount
          ..membershipId = _coordMembership
          ..deviceId = _coordDevice
          ..leaseId = _coordLease
          ..registeredPeerKeyId = sharedTransport.registeredPeerKeyId
          ..registeredPeerPublicKeyB64 =
              sharedTransport.registeredPeerPublicKeyB64
          ..includeActiveOperation = true;
        final coordDb = JagaDatabase(NativeDatabase.memory());
        final coordRepo = _openRepo(
          db: coordDb,
          secretStore: InMemorySecretStore(),
          transport: coordTransport,
        );
        addTearDown(() async {
          coordRepo.dispose();
          await coordDb.close();
        });

        expect(
          await coordRepo.login(
            username: 'koord1',
            password: 'password',
            deviceLabel: 'Tablet Koordinator',
          ),
          isA<AppSuccess<SessionState>>(),
        );
        final coordInitSync = await coordRepo.syncNow();
        expect(
          coordInitSync,
          isA<AppSuccess<SyncRunResult>>(),
          reason:
              'coordInitSync failed: ${(coordInitSync is AppError<SyncRunResult>) ? "${coordInitSync.failure.kind}:${coordInitSync.failure.code}:${coordInitSync.failure.userMessage}" : ""}; paths=${coordTransport.requestedPaths}',
        );
        expect(
          coordTransport.requestedPaths,
          contains('/api/v1/devices/trust'),
        );

        // Both devices enter airplane mode.
        sharedTransport.offline = true;
        coordTransport.offline = true;

        final rJournal = (await volRepo.enqueueContingencyObservation(
          const ContingencyObservationCommand(
            journalId: _journalId,
            authorityRef: 'SK-42/BPBD',
            subjectKind: SubjectKind.journal,
            subjectId: _journalId,
            observedStatusCode: 'OPEN',
            siteId: _siteId,
          ),
        )).dataOrNull!;
        final rVisitor = (await volRepo.enqueueVisitorObservation(
          const VisitorObservationCommand(
            visitorId: _visitorId,
            siteId: _siteId,
            observationCode: 'VISITOR_UNIDENTIFIED',
            journalId: _journalId,
          ),
        )).dataOrNull!;
        final rP1 = (await volRepo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: _operationId,
            residentId: _res1,
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'officer_physical',
            siteId: _siteId,
          ),
        )).dataOrNull!;
        final rP2 = (await volRepo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: _operationId,
            residentId: _res2,
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'officer_physical',
            siteId: _siteId,
          ),
        )).dataOrNull!;
        final rP3 = (await volRepo.enqueueWhereaboutsVerification(
          const WhereaboutsVerifyCommand(
            operationId: _operationId,
            residentId: _res3,
            expectedVersion: 1,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'officer_physical',
            siteId: _siteId,
          ),
        )).dataOrNull!;

        for (final localReceipt in [rJournal, rVisitor, rP1, rP2, rP3]) {
          final qr = await volRepo.exportQr(localReceipt.eventId);
          expect(qr, isA<AppSuccess<String>>());
          final preview = await coordRepo.inspectQr(qr.dataOrNull!);
          expect(preview, isA<AppSuccess<QrPreview>>());
          expect(preview.dataOrNull!.signatureVerifiedLocally, isTrue);
          final imported = await coordRepo.importQr(preview.dataOrNull!);
          expect(imported, isA<AppSuccess<RelayReceipt>>());
          expect(imported.dataOrNull!.status, OutboxStatus.relayed);
        }

        // Coordinator reconnects and pushes batch with mixed per-item outcomes:
        // journal accepted, visitor rejected, person 1 accepted, person 2 conflict, person 3 duplicate.
        coordTransport.receiptOverrides = {
          rJournal.eventId: (
            result: 'accepted',
            applied: true,
            duplicate: false,
            code: 'APPLIED',
          ),
          rVisitor.eventId: (
            result: 'rejected',
            applied: false,
            duplicate: false,
            code: 'SITE_NOT_FOUND',
          ),
          rP1.eventId: (
            result: 'accepted',
            applied: true,
            duplicate: false,
            code: 'APPLIED',
          ),
          rP2.eventId: (
            result: 'conflict',
            applied: false,
            duplicate: false,
            code: 'VERSION_CONFLICT',
          ),
          rP3.eventId: (
            result: 'accepted',
            applied: true,
            duplicate: true,
            code: 'DUPLICATE',
          ),
        };
        coordTransport.offline = false;

        final syncRes = await coordRepo.syncNow();
        expect(syncRes, isA<AppSuccess<SyncRunResult>>());
        final run = syncRes.dataOrNull!;
        expect(run.pushedAccepted, 2);
        expect(run.pushedDuplicate, 1);
        expect(run.pushedConflict, 1);
        expect(run.pushedRejected, 1);

        final coordReceipts = await coordRepo
            .watchOutboxReceipts(AppMode.operational)
            .first;
        final byId = {for (final r in coordReceipts) r.eventId: r};
        expect(byId[rJournal.eventId]!.status, OutboxStatus.synced);
        expect(byId[rVisitor.eventId]!.status, OutboxStatus.rejected);
        expect(byId[rP1.eventId]!.status, OutboxStatus.synced);
        expect(byId[rP2.eventId]!.status, OutboxStatus.conflict);
        expect(byId[rP3.eventId]!.status, OutboxStatus.synced);

        // Conflict count & rejected count remain visible for coordinator reconciliation.
        final syncState = await coordRepo.watchSync().first;
        expect(syncState.conflictCount, 1);
        expect(syncState.rejectedCount, 1);
        expect(syncState.pendingCount, 0);
        expect(syncState.relayedCount, 0);
      },
    );
  });
}
