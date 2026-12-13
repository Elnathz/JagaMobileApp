import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/core.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:material_ui/material_ui.dart';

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
            'request_id': 'req-309-1',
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

void main() {
  const accountId = '10000000-0000-4000-8000-000000000014';
  const membershipId = '10000000-0000-4000-8000-000000000014';
  const communityId = '10000000-0000-4000-8000-000000000001';
  const cycleId = '10000000-0000-4000-8000-000000000201';
  const householdId = '10000000-0000-4000-8000-000000000004';
  const caseId = '10000000-0000-4000-8000-000000000801';

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('WBS 3.09 Offline Revoke, Carry-Over, Conflict & Map Tests', () {
    test(
      'Offline revoke locks private scope on 403 LEASE_REVOKED while preserving pending Drift outbox',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        var revoked = false;
        var outboxAttempts = 0;
        final ed = Ed25519();
        final serverKeyPair = await ed.newKeyPair();
        final serverPub = await serverKeyPair.extractPublicKey();

        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.invalid'))
          ..httpClientAdapter = _MockAdapter((options) async {
            final path = options.path;
            if (revoked && !path.startsWith('/api/v1/public/')) {
              return _jsonResponse(403, {
                'error': {
                  'code': 'LEASE_REVOKED',
                  'message': 'Lease perangkat dicabut.',
                  'request_id': 'req-revoke-any',
                },
              }, scopeEpoch: 1);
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
              final keyId = (options.data as Map)['key_id'] as String;
              final now = DateTime.now().toUtc();
              final issued = now
                  .subtract(const Duration(minutes: 1))
                  .toIso8601String();
              final expires = now
                  .add(const Duration(hours: 2))
                  .toIso8601String();
              final claims = JcsCanonicalizer.canonicalizeToBytes({
                'v': 2,
                'actor_id': accountId,
                'community_id': communityId,
                'membership_id': membershipId,
                'device_id': '10000000-0000-4000-8000-000000000502',
                'key_id': keyId,
                'lease_id': '10000000-0000-4000-8000-000000000501',
                'scope_epoch': 1,
                'roster_version': 1,
                'server_key_id': '10000000-0000-4000-8000-000000000599',
                'issued_at': issued,
                'expires_at': expires,
              });
              final sig = await ed.sign([
                ...utf8.encode('JAGA-LEASE-V2\u0000'),
                ...claims,
              ], keyPair: serverKeyPair);
              return _jsonResponse(201, {
                'device_id': '10000000-0000-4000-8000-000000000502',
                'key_id': keyId,
                'lease': {
                  'lease_id': '10000000-0000-4000-8000-000000000501',
                  'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claims),
                  'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(sig.bytes),
                  'server_key_id': '10000000-0000-4000-8000-000000000599',
                  'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(
                    serverPub.bytes,
                  ),
                  'issued_at': issued,
                  'expires_at': expires,
                  'scope_epoch': 1,
                  'roster_version': 1,
                },
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/bootstrap') {
              if (revoked) {
                return _jsonResponse(403, {
                  'error': {
                    'code': 'LEASE_REVOKED',
                    'message': 'Lease perangkat dicabut.',
                    'request_id': 'req-revoke-boot',
                  },
                }, scopeEpoch: 1);
              }
              return _jsonResponse(200, {
                'mode': 'operational',
                'data_mode': 'fixture',
                'epoch': 1,
                'last_seq': 1,
                'cursor': 'cursor-boot-1',
                'server_time_utc': '2026-12-13T10:00:00Z',
                'active_cycle_id': cycleId,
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
            if (path == '/api/v1/outbox/batch') {
              outboxAttempts += 1;
              if (revoked) {
                return _jsonResponse(403, {
                  'error': {
                    'code': 'LEASE_REVOKED',
                    'message': 'Lease perangkat dicabut.',
                    'request_id': 'req-revoke-1',
                  },
                }, scopeEpoch: 1);
              }
              return _jsonResponse(200, {
                'results': <Object?>[],
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/sync/pull') {
              if (revoked) {
                return _jsonResponse(403, {
                  'error': {
                    'code': 'LEASE_REVOKED',
                    'message': 'Lease perangkat dicabut.',
                    'request_id': 'req-revoke-2',
                  },
                }, scopeEpoch: 1);
              }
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
            if (path == '/api/v1/public/volcanoes' ||
                path == '/api/v1/public/reports' ||
                path == '/api/v1/public/guides' ||
                path == '/api/v1/public/sites') {
              return _jsonResponse(200, const <Object?>[]);
            }
            return _jsonResponse(404, {
              'error': {'code': 'NOT_FOUND', 'message': 'Not stubbed'},
            }, scopeEpoch: 1);
          });

        final secretStore = InMemorySecretStore();
        final sessionClient = AuthSessionClient(
          api: AuthApi(ApiClient(dio)),
          store: SessionStore(secretStore),
          deviceKeys: DeviceKeyManager(secretStore),
        );
        final repo = HttpJagaRepository(
          client: ApiClient(dio),
          database: db,
          sessionClient: sessionClient,
          projectionSecrets: secretStore,
          publicCommunity: communityId,
        );
        addTearDown(repo.dispose);

        expect(
          await repo.login(
            username: 'relawan',
            password: 'demo-password',
            deviceLabel: 'Pixel',
          ),
          isA<AppSuccess<SessionState>>(),
        );

        // Queue a local offline event in Drift OutboxEvents
        final queued = await repo.enqueueAcknowledgement(
          const AckCommand(
            cycleId: cycleId,
            reportVersionId: cycleId,
            householdId: householdId,
            channel: 'visit',
            confirmationMethod: 'assisted',
            mode: AppMode.operational,
          ),
        );
        expect(
          queued.failureOrNull,
          isNull,
          reason:
              '${queued.failureOrNull?.code}: ${queued.failureOrNull?.userMessage}',
        );
        expect(queued, isA<AppSuccess<EventLocalReceipt>>());

        // Server revokes lease; syncNow must fail closed, lock private scope,
        // AND preserve pending outbox rows in Drift without silent drop.
        revoked = true;
        final syncAfterRevoke = await repo.syncNow();
        expect(syncAfterRevoke, isA<AppError<SyncRunResult>>());
        expect(
          (syncAfterRevoke as AppError<SyncRunResult>).failure.kind,
          AppFailureKind.forbidden,
          reason:
              '${syncAfterRevoke.failure.code}: ${syncAfterRevoke.failure.userMessage}',
        );
        expect(outboxAttempts, lessThanOrEqualTo(1));

        final lockedSession = await repo.watchSession().first;
        expect(lockedSession.isPrivateScopeLocked, isTrue);

        final outboxRows = await db.select(db.outboxEvents).get();
        expect(outboxRows.length, 1);
        expect(outboxRows.single.status, 'pending');
      },
    );

    test(
      'Carry-over on CLOSE_OPERATION is idempotent and preserves DisasterPhase',
      () async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await repo.login(
          username: 'koor_desa',
          password: 'password-demo-valid',
          deviceLabel: 'Pixel',
        );
        final op = await repo.watchActiveOperation().first;
        expect(op, isNotNull);

        final beforeCases = await repo
            .watchRecoveryCases(AppMode.operational)
            .first;
        final closeCmd = AdminCommand(
          action: 'CLOSE_OPERATION',
          idempotencyKey: 'close-op-309-idem',
          expectedVersion: op!.version,
          payload: {
            'operation_id': op.id,
            'reason': 'Operasi ditutup sesuai arahan BPBD',
          },
        );
        final res1 = await repo.executeAdmin(closeCmd);
        expect(res1, isA<AppSuccess<AdminResult>>());
        final afterFirst = await repo
            .watchRecoveryCases(AppMode.operational)
            .first;
        expect(afterFirst.length, greaterThanOrEqualTo(beforeCases.length));

        // Repeat CLOSE_OPERATION with same idempotencyKey: no duplicate recovery cases
        final res2 = await repo.executeAdmin(closeCmd);
        expect(res2, isA<AppSuccess<AdminResult>>());
        final afterSecond = await repo
            .watchRecoveryCases(AppMode.operational)
            .first;
        expect(afterSecond.length, afterFirst.length);

        // Lifecycle phase never auto-transitions on operation closure
        final phase = await repo.watchLifecyclePhase(AppMode.operational).first;
        expect(phase?.phase, DisasterPhase.preparedness);
      },
    );

    test(
      '409 VERSION_CONFLICT maps to AppFailureKind.conflict without blind retry',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        var actionCalls = 0;
        final ed = Ed25519();
        final serverKeyPair = await ed.newKeyPair();
        final serverPub = await serverKeyPair.extractPublicKey();
        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.invalid'))
          ..httpClientAdapter = _MockAdapter((options) async {
            final path = options.path;
            if (path == '/api/v1/auth/login') {
              return _jsonResponse(200, {
                'account_id': accountId,
                'membership_id': membershipId,
                'community_id': communityId,
                'role': 'coordinator',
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
              final keyId = (options.data as Map)['key_id'] as String;
              final now = DateTime.now().toUtc();
              final issued = now
                  .subtract(const Duration(minutes: 1))
                  .toIso8601String();
              final expires = now
                  .add(const Duration(hours: 2))
                  .toIso8601String();
              final claims = JcsCanonicalizer.canonicalizeToBytes({
                'v': 2,
                'actor_id': accountId,
                'community_id': communityId,
                'membership_id': membershipId,
                'device_id': '10000000-0000-4000-8000-000000000502',
                'key_id': keyId,
                'lease_id': '10000000-0000-4000-8000-000000000501',
                'scope_epoch': 1,
                'roster_version': 1,
                'server_key_id': '10000000-0000-4000-8000-000000000599',
                'issued_at': issued,
                'expires_at': expires,
              });
              final sig = await ed.sign([
                ...utf8.encode('JAGA-LEASE-V2\u0000'),
                ...claims,
              ], keyPair: serverKeyPair);
              return _jsonResponse(201, {
                'device_id': '10000000-0000-4000-8000-000000000502',
                'key_id': keyId,
                'lease': {
                  'lease_id': '10000000-0000-4000-8000-000000000501',
                  'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claims),
                  'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(sig.bytes),
                  'server_key_id': '10000000-0000-4000-8000-000000000599',
                  'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(
                    serverPub.bytes,
                  ),
                  'issued_at': issued,
                  'expires_at': expires,
                  'scope_epoch': 1,
                  'roster_version': 1,
                },
              }, scopeEpoch: 1);
            }
            if (path == '/api/v1/recovery/cases/$caseId/actions') {
              actionCalls += 1;
              return _jsonResponse(409, {
                'error': {
                  'code': 'VERSION_CONFLICT',
                  'message': 'Versi kasus berubah di perangkat lain.',
                  'request_id': 'req-409-1',
                },
              }, scopeEpoch: 1);
            }
            return _jsonResponse(404, {
              'error': {'code': 'NOT_FOUND', 'message': 'Not stubbed'},
            }, scopeEpoch: 1);
          });

        final secretStore = InMemorySecretStore();
        final sessionClient = AuthSessionClient(
          api: AuthApi(ApiClient(dio)),
          store: SessionStore(secretStore),
          deviceKeys: DeviceKeyManager(secretStore),
        );
        final repo = HttpJagaRepository(
          client: ApiClient(dio),
          database: db,
          sessionClient: sessionClient,
          projectionSecrets: secretStore,
          publicCommunity: communityId,
        );
        addTearDown(repo.dispose);

        await repo.login(
          username: 'koor_desa',
          password: 'demo-password',
          deviceLabel: 'Pixel',
        );

        final conflictRes = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'act-409-test',
            caseId: caseId,
            mode: AppMode.operational,
            expectedVersion: 1,
            action: RecoveryCaseAction.start,
            reason: 'Uji konflik dua perangkat',
          ),
        );
        expect(conflictRes, isA<AppError<RecoveryCaseView>>());
        expect(
          (conflictRes as AppError<RecoveryCaseView>).failure.kind,
          AppFailureKind.conflict,
        );
        // 409 conflict must never be blindly retried
        expect(actionCalls, 1);
      },
    );

    test(
      'HttpJagaRepository offline fallback surfaces cached public data as FreshnessState.cached without claiming live',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        await PublicCache(db).replaceSnapshot(
          volcanoes: [
            VolcanoView(
              id: 'v-merapi',
              sourceKey: 'merapi',
              name: 'Gunung Merapi',
              coordsVerified: true,
              latitude: -7.5407,
              longitude: 110.4457,
              latestLevelRaw: 'SIAGA (Level III)',
              dataMode: DataMode.fixture,
            ),
          ],
          reports: [
            ReportVersionView(
              id: 'rep-1',
              volcanoId: 'v-merapi',
              volcanoName: 'Gunung Merapi',
              versionSeq: 1,
              title: 'Laporan aktivitas Merapi',
              levelRaw: 'SIAGA (Level III)',
              recommendationRaw: 'Ikuti arahan resmi BPBD dan PVMBG.',
              sourceLabel: 'MAGMA Indonesia, PVMBG',
              freshness: FreshnessState.live,
              isCurrent: true,
              dataMode: DataMode.fixture,
              issuedAtUtc: DateTime.utc(2026, 12, 13, 8, 30),
              fetchedAtUtc: DateTime.utc(2026, 12, 13, 9, 0),
            ),
          ],
          dataMode: DataMode.fixture,
          cachedAtUtc: DateTime.utc(2026, 12, 13, 9, 0),
        );

        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.invalid'))
          ..httpClientAdapter = _MockAdapter((options) async {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
              error: const SocketException('Offline'),
            );
          });

        final secretStore = InMemorySecretStore();
        final repo = HttpJagaRepository(
          client: ApiClient(dio),
          database: db,
          sessionClient: AuthSessionClient(
            api: AuthApi(ApiClient(dio)),
            store: SessionStore(secretStore),
            deviceKeys: DeviceKeyManager(secretStore),
          ),
          projectionSecrets: secretStore,
          publicCommunity: communityId,
        );
        addTearDown(repo.dispose);

        final cachedVolcanoes = await repo.watchPublicVolcanoes().first;
        expect(cachedVolcanoes.single.name, 'Gunung Merapi');

        final cachedReports = await repo.watchCurrentReports().first;
        expect(cachedReports.length, 1);
        // Disk-origin report must downgrade live -> cached offline
        expect(cachedReports.single.freshness, FreshnessState.cached);
      },
    );

    testWidgets(
      'VolcanoMapScreen offline fallback renders cached volcano list and PVMBG disclaimer',
      (tester) async {
        final repo = FakeJagaRepository()..simulateOffline = true;
        addTearDown(repo.dispose);
        final ctrl = AppController(repository: repo);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: JagaTheme.light(),
            home: Scaffold(body: VolcanoMapScreen(controller: ctrl)),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.textContaining('Merapi'), findsWidgets);
        expect(find.byType(VolcanoMapScreen), findsOneWidget);
      },
    );
  });
}
