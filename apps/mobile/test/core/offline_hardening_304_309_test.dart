import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

const _community = '10000000-0000-4000-8000-000000000001';
const _account = '10000000-0000-4000-8000-000000000011';
const _membership = '10000000-0000-4000-8000-000000000021';
const _device = '10000000-0000-4000-8000-000000000031';
const _lease = '10000000-0000-4000-8000-000000000041';

class _ProvisionAdapter implements HttpClientAdapter {
  _ProvisionAdapter({
    required this.issuedAtUtc,
    required this.expiresAtUtc,
    required this.serverKeyPair,
  });

  final DateTime issuedAtUtc;
  final DateTime expiresAtUtc;
  final SimpleKeyPair serverKeyPair;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final p = options.uri.path;
    if (p == '/api/v1/auth/login') {
      return ResponseBody.fromString(
        jsonEncode({
          'data': {
            'account_id': _account,
            'membership_id': _membership,
            'community_id': _community,
            'role': 'volunteer',
            'area_id': null,
            'household_id': null,
            'must_change_password': false,
            'device_registered': false,
            'access_token': 'acc-tok',
            'access_expires_in': 900,
            'refresh_token': 'ref-tok',
            'refresh_expires_in': 604800,
          },
          'meta': {
            'request_id': 'req-login',
            'server_time': issuedAtUtc.toIso8601String(),
            'mode': 'fixture',
            'scope_epoch': 3,
          },
        }),
        200,
        headers: const {
          'content-type': ['application/json'],
        },
      );
    }
    if (p == '/api/v1/devices/provision') {
      final rawBody = options.data is Map
          ? Map<String, dynamic>.from(options.data as Map)
          : jsonDecode(options.data as String) as Map<String, dynamic>;
      final keyId = rawBody['key_id'] as String;
      final claims = <String, Object?>{
        'v': 2,
        'actor_id': _account,
        'community_id': _community,
        'membership_id': _membership,
        'scope_epoch': 3,
        'key_id': keyId,
        'device_id': _device,
        'lease_id': _lease,
        'roster_version': 1,
        'server_key_id': 'srv-key-1',
        'issued_at': issuedAtUtc.toIso8601String(),
        'expires_at': expiresAtUtc.toIso8601String(),
      };
      final claimsBytes = utf8.encode(jsonEncode(claims));
      final sig = await Ed25519().sign(<int>[
        ...Jaga2Codec.leaseDomainPrefix,
        ...claimsBytes,
      ], keyPair: serverKeyPair);
      final pub = await serverKeyPair.extractPublicKey();
      return ResponseBody.fromString(
        jsonEncode({
          'data': {
            'device_id': _device,
            'key_id': keyId,
            'lease': {
              'lease_id': _lease,
              'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claimsBytes),
              'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(sig.bytes),
              'server_key_id': 'srv-key-1',
              'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(
                pub.bytes,
              ),
              'issued_at': issuedAtUtc.toIso8601String(),
              'expires_at': expiresAtUtc.toIso8601String(),
              'scope_epoch': 3,
              'roster_version': 1,
            },
          },
          'meta': {
            'request_id': 'req-prov',
            'server_time': issuedAtUtc.toIso8601String(),
            'mode': 'fixture',
            'scope_epoch': 3,
          },
        }),
        200,
        headers: const {
          'content-type': ['application/json'],
        },
      );
    }
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

class _DeniedPermissionSource implements PositionSource {
  @override
  Future<GeoPermission> checkPermission() async => GeoPermission.denied;

  @override
  Future<GeoFix> currentFix({required Duration timeout}) =>
      Future<GeoFix>.error(StateError('should not query GPS when denied'));

  @override
  Future<bool> isServiceEnabled() async => true;

  @override
  Future<GeoPermission> requestPermission() async => GeoPermission.denied;
}

void main() {
  group('WBS 3.04 & 3.09 Offline hardening, clock continuity, revoke & carry-over', () {
    test('enforces 72h lease boundary deterministically', () {
      final issued = DateTime.utc(2026, 12, 10, 12);
      expect(
        isValid72hLease(issued, issued.add(const Duration(hours: 72))),
        isTrue,
      );
      expect(
        isValid72hLease(
          issued,
          issued.add(const Duration(hours: 72, seconds: 1)),
        ),
        isFalse,
      );
      expect(isValid72hLease(issued, issued), isFalse);
    });

    test(
      'DeviceClockGuard & AuthSessionClient detect wall-clock rollback and lock signing fail-closed',
      () async {
        final serverKeyPair = await Ed25519().newKeyPair();
        final t0 = DateTime.now().toUtc();
        var simulatedNow = t0;

        final dio =
            Dio(
                BaseOptions(
                  baseUrl: 'https://jaga.test',
                  responseType: ResponseType.json,
                ),
              )
              ..httpClientAdapter = _ProvisionAdapter(
                issuedAtUtc: t0,
                expiresAtUtc: t0.add(const Duration(hours: 72)),
                serverKeyPair: serverKeyPair,
              );
        final secretStore = InMemorySecretStore();
        final clockGuard = DeviceClockGuard(secretStore);
        final auth = AuthSessionClient(
          api: AuthApi(ApiClient(dio)),
          store: SessionStore(secretStore),
          deviceKeys: DeviceKeyManager(secretStore),
          clockGuard: clockGuard,
          nowUtc: () => simulatedNow,
        );

        final login = await auth.login(username: 'rel', password: 'pw');
        expect(login.failureOrNull, isNull);
        final stored = login.dataOrNull!;
        final state = auth.toSessionState(stored, leaseVerifiedOnline: true);
        expect(state.leaseStatus, LeaseStatus.active);
        expect(state.isPrivateScopeLocked, isFalse);

        // Normal signing works before any rollback.
        final identity = await auth.signingIdentity(state);
        expect(identity.deviceId, _device);

        // Simulate wall clock advancing and then rolling back across restarts.
        await clockGuard.evaluateAndAdvance(
          t0.add(const Duration(hours: 2)),
          fromServer: false,
        );
        simulatedNow = t0.subtract(const Duration(minutes: 10));

        final restartedClockGuard = DeviceClockGuard(secretStore);
        final restartedAuth = AuthSessionClient(
          api: AuthApi(ApiClient(dio)),
          store: SessionStore(secretStore),
          deviceKeys: DeviceKeyManager(secretStore),
          clockGuard: restartedClockGuard,
          nowUtc: () => simulatedNow,
        );
        expect(
          await restartedAuth.evaluateClockContinuity(),
          ClockContinuityStatus.rolledBack,
        );
        // Restored session without online lease verification locks as clockUncertain.
        final restored = await restartedAuth.restore();
        expect(restored, isNotNull);
        final lockedState = restartedAuth.toSessionState(restored!);
        expect(lockedState.leaseStatus, LeaseStatus.clockUncertain);
        expect(lockedState.isPrivateScopeLocked, isTrue);

        // Same-boot rollback also throws CLOCK_UNCERTAIN before signing.
        await expectLater(
          auth.signingIdentity(state),
          throwsA(
            isA<AppFailure>().having((f) => f.code, 'code', 'CLOCK_UNCERTAIN'),
          ),
        );
      },
    );

    test(
      'revoked scope purges private Drift cache while preserving queued outbox events, and supports recovery carry-over isolation & map permission fallback',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final now = DateTime.now().toUtc();
        await db
            .into(db.scopedHouseholds)
            .insert(
              ScopedHouseholdsCompanion.insert(
                id: 'hh-1',
                accountId: _account,
                communityId: _community,
                mode: 'operational',
                areaId: 'area-1',
                areaLabel: 'RT 01',
                localCode: 'RT01-HH01',
                memberCount: 2,
                version: 1,
              ),
            );
        await db.outboxDao.enqueueEventAtomic(
          event: OutboxEventsCompanion.insert(
            eventId: 'ev-1',
            accountId: _account,
            communityId: _community,
            mode: 'operational',
            type: 'ACK_RECEIVED',
            subjectKind: 'household',
            subjectId: 'hh-1',
            actorId: _account,
            deviceId: _device,
            keyId: 'key-1',
            leaseId: _lease,
            origin: 'direct',
            canonicalBodyBytes: Uint8List.fromList([123, 125]),
            signatureBytes: Uint8List(64),
            bodySha256Hex: 'a' * 64,
            status: 'pending',
            localCreatedAtUtc: now,
          ),
          overlay: LocalOverlaysCompanion.insert(
            eventId: 'ev-1',
            accountId: _account,
            mode: 'operational',
            entityKind: 'household',
            entityId: 'hh-1',
            projectedStatus: 'PENDING',
            createdAtUtc: now,
          ),
        );

        await db.outboxDao.purgePrivateCachePreserveOutbox(_account);
        expect(await db.select(db.scopedHouseholds).get(), isEmpty);
        final preservedOutbox = await db.select(db.outboxEvents).get();
        expect(preservedOutbox, hasLength(1));
        expect(preservedOutbox.single.eventId, 'ev-1');

        // GPS denied fallback returns manual selection without throwing or saving fix.
        final locService = LocationService(source: _DeniedPermissionSource());
        final loc = await locService.requestFix();
        expect(loc.status, GeoFixStatus.permissionDenied);
        expect(loc.fallbackToManualSelection, isTrue);

        // Recovery phase transition & case creation stay isolated across AppMode.
        final fakeRepo = FakeJagaRepository();
        addTearDown(fakeRepo.dispose);
        await fakeRepo.login(
          username: 'koor_desa',
          password: 'demo-password',
          deviceLabel: 'QA',
        );
        final currentOpPhase = await fakeRepo
            .watchLifecyclePhase(AppMode.operational)
            .first;
        final beforeDrillCases = await fakeRepo
            .watchRecoveryCases(AppMode.drill)
            .first;
        final transRes = await fakeRepo.transitionLifecyclePhase(
          TransitionPhaseCommand(
            mode: AppMode.operational,
            phase: DisasterPhase.recovery,
            expectedVersion: currentOpPhase?.version,
            authorityRef: 'SK-42/BPBD',
            authoritySource: 'BPBD Sleman',
            authorityIssuedAtUtc: now,
            reason: 'Penetapan fase pemulihan resmi',
          ),
        );
        expect(transRes.failureOrNull, isNull);
        final opPhase = await fakeRepo
            .watchLifecyclePhase(AppMode.operational)
            .first;
        final drillPhase = await fakeRepo
            .watchLifecyclePhase(AppMode.drill)
            .first;
        final afterDrillCases = await fakeRepo
            .watchRecoveryCases(AppMode.drill)
            .first;
        expect(opPhase?.phase, DisasterPhase.recovery);
        expect(drillPhase?.phase, isNot(DisasterPhase.recovery));
        expect(afterDrillCases.length, beforeDrillCases.length);
      },
    );
  });
}
