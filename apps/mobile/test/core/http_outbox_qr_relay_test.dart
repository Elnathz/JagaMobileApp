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
const _community = '00000000-0000-4000-8000-000000000003';
const _device = '00000000-0000-4000-8000-000000000005';
const _lease = '00000000-0000-4000-8000-000000000006';
const _serverKey = '00000000-0000-4000-8000-000000000007';
const _operation = '00000000-0000-4000-8000-000000000011';
const _resident = '00000000-0000-4000-8000-000000000012';
const _site = '00000000-0000-4000-8000-000000000013';
const _journal = '00000000-0000-4000-8000-000000000014';

const _peerActor = '10000000-0000-4000-8000-000000000021';
const _peerMembership = '10000000-0000-4000-8000-000000000022';
const _peerDevice = '10000000-0000-4000-8000-000000000023';
const _peerKey = '10000000-0000-4000-8000-000000000024';
const _peerLease = '10000000-0000-4000-8000-000000000025';
const _peerEvent = '10000000-0000-4000-8000-000000000026';

typedef _SignedBody = ({
  Map<String, dynamic> body,
  List<int> bytes,
  List<int> signature,
});

String _utc(DateTime value) => value.toUtc().toIso8601String();

class _QrFixtureTransport implements HttpClientAdapter {
  final List<List<_SignedBody>> submissions = [];
  bool offline = false;
  late String peerPublicKeyB64;
  DateTime? peerLeaseExpiresAtUtc;
  int rosterVersion = 1;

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
        final now = DateTime.now().toUtc();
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
      case '/api/v1/devices/trust':
        return (
          200,
          {
            'roster_version': rosterVersion,
            'server_keys': const <Object>[],
            'devices': [
              {
                'device_id': _peerDevice,
                'key_id': _peerKey,
                'membership_id': _peerMembership,
                'account_id': _peerActor,
                'role': 'volunteer',
                'public_key_b64': peerPublicKeyB64,
                'area_id': null,
                'label': 'Peer Tablet',
                'lease_id': _peerLease,
                'lease_expires_at': _utc(
                  peerLeaseExpiresAtUtc ??
                      DateTime.now().toUtc().add(const Duration(hours: 1)),
                ),
              },
            ],
          },
        );
      case '/api/v1/sync/events':
        final decoded = <_SignedBody>[];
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
                {
                  'event_id': item.body['event_id'],
                  'body_sha256_hex': Jaga2Codec.sha256Hex(item.bytes),
                  'result': 'accepted',
                  'applied': true,
                  'duplicate': false,
                  'code': 'APPLIED',
                  'server_received_at': _utc(DateTime.now()),
                  'change_seq': 1,
                  'resource_version': 1,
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
            'last_seq': 10,
            'cursor': 'fixture-cursor',
            'server_time_utc': _utc(DateTime.now()),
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
                name: [],
            },
          },
        );
      case '/api/v1/sync/pull':
        return (
          200,
          {
            'mode': 'operational',
            'epoch': 1,
            'scope_epoch': 3,
            'last_seq': 10,
            'next_cursor': 'fixture-cursor',
            'has_more': false,
            'items': const <Object>[],
          },
        );
      case '/api/v1/public/volcanoes':
      case '/api/v1/public/guides':
      case '/api/v1/public/sites':
        return (200, const <Object>[]);
      case '/api/v1/public/roads':
      case '/api/v1/inbox':
      case '/api/v1/road-reports':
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
      default:
        return (
          404,
          {
            'error': {
              'code': 'NOT_FOUND',
              'message': 'Not mocked: ${options.path}',
              'request_id': 'fixture-request',
            },
          },
        );
    }
  }

  @override
  void close({bool force = false}) {}
}

Future<({String envelope, List<int> bodyBytes, List<int> sigBytes})>
_buildPeerQr({
  required SimpleKeyPair peerKeyPair,
  required DateTime occurredAtUtc,
  bool tamperSignature = false,
}) async {
  final bodyBytes = JcsCanonicalizer.canonicalizeToBytes({
    'schema_version': 2,
    'event_id': _peerEvent,
    'type': 'WHEREABOUTS_REPORTED',
    'community_id': _community,
    'mode': 'operational',
    'operation_id': _operation,
    'subject_kind': 'resident',
    'subject_id': _resident,
    'actor_id': _peerActor,
    'device_id': _peerDevice,
    'key_id': _peerKey,
    'lease_id': _peerLease,
    'occurred_at': occurredAtUtc.toUtc().toIso8601String(),
    'payload': {
      'status': 'REPORTED_ELSEWHERE',
      'site_id': _site,
      'report_method': 'posko_note',
    },
  });
  final signed = await Jaga2Codec.signEventBytes(
    keyPair: peerKeyPair,
    canonicalBodyBytes: bodyBytes,
  );
  final sigBytes = List<int>.from(signed);
  if (tamperSignature) {
    sigBytes[0] = sigBytes[0] ^ 0xFF;
  }
  return (
    envelope: Jaga2Codec.encodeQr(
      canonicalBodyBytes: bodyBytes,
      signatureBytes: sigBytes,
    ),
    bodyBytes: bodyBytes,
    sigBytes: sigBytes,
  );
}

void main() {
  test(
    'Whereabouts & contingency events use canonical JAGA2 shapes, exportQr works, and QR relay preserves peer signature',
    () async {
      final db = JagaDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final secrets = InMemorySecretStore();
      final transport = _QrFixtureTransport();
      final peerEngine = Ed25519();
      final peerKeyPair = await peerEngine.newKeyPair();
      final peerPub = await peerKeyPair.extractPublicKey();
      transport.peerPublicKeyB64 = Jaga2Codec.encodeBase64UrlNoPad(
        peerPub.bytes,
      );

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

      final receipts = <List<EventLocalReceipt>>[];
      final sub = repo
          .watchOutboxReceipts(AppMode.operational)
          .listen(receipts.add);
      addTearDown(sub.cancel);

      final login = await repo.login(
        username: 'koordinator_desa',
        password: 'fixture-password-123',
        deviceLabel: 'Test Device',
      );
      expect(login, isA<AppSuccess<SessionState>>());

      // 1. Enqueue WHEREABOUTS_REPORTED, WHEREABOUTS_VERIFIED, and CONTINGENCY_OBSERVED.
      final r1 = await repo.enqueueWhereaboutsReport(
        const WhereaboutsReportCommand(
          operationId: _operation,
          residentId: _resident,
          statusCode: 'REPORTED_ELSEWHERE',
          reportMethod: 'sms',
          siteId: _site,
        ),
      );
      expect(r1, isA<AppSuccess<EventLocalReceipt>>());

      final r2 = await repo.enqueueWhereaboutsVerification(
        const WhereaboutsVerifyCommand(
          operationId: _operation,
          residentId: _resident,
          expectedVersion: 1,
          verifiedKind: 'VERIFIED_SHELTER',
          methodCode: 'officer_physical',
          siteId: _site,
          evidenceRef: 'posko-a',
        ),
      );
      expect(r2, isA<AppSuccess<EventLocalReceipt>>());

      final r3 = await repo.enqueueContingencyObservation(
        const ContingencyObservationCommand(
          journalId: _journal,
          authorityRef: 'SK-42/BPBD',
          subjectKind: SubjectKind.resident,
          subjectId: _resident,
          observedStatusCode: 'OPEN',
          siteId: _site,
        ),
      );
      expect(r3, isA<AppSuccess<EventLocalReceipt>>());

      // Validation rejects VERIFIED_SHELTER without siteId.
      final invalidVerify = await repo.enqueueWhereaboutsVerification(
        const WhereaboutsVerifyCommand(
          operationId: _operation,
          residentId: _resident,
          expectedVersion: 1,
          verifiedKind: 'VERIFIED_SHELTER',
          methodCode: 'officer_physical',
        ),
      );
      expect(invalidVerify, isA<AppError<EventLocalReceipt>>());

      // 2. exportQr exports a local pending event.
      final exported = await repo.exportQr(r1.dataOrNull!.eventId);
      expect(exported, isA<AppSuccess<String>>());
      final decodedExport = Jaga2Codec.decodeQr(exported.dataOrNull!);
      final exportedJson =
          jsonDecode(utf8.decode(decodedExport.canonicalBodyBytes))
              as Map<String, dynamic>;
      expect(exportedJson['type'], 'WHEREABOUTS_REPORTED');

      // 3. inspectQr verifies valid peer QR and populates TrustRosters.
      final now = DateTime.now().toUtc();
      final validQr = await _buildPeerQr(
        peerKeyPair: peerKeyPair,
        occurredAtUtc: now,
      );
      final preview = await repo.inspectQr(validQr.envelope);
      expect(preview, isA<AppSuccess<QrPreview>>());
      expect(preview.dataOrNull!.signatureVerifiedLocally, isTrue);
      expect(preview.dataOrNull!.eventId, _peerEvent);
      expect(preview.dataOrNull!.actorId, _peerActor);

      // Works offline via cached TrustRosters.
      transport.offline = true;
      final offlinePreview = await repo.inspectQr(validQr.envelope);
      expect(offlinePreview, isA<AppSuccess<QrPreview>>());
      expect(offlinePreview.dataOrNull!.signatureVerifiedLocally, isTrue);

      // Rejects tampered signature locally.
      final tamperedQr = await _buildPeerQr(
        peerKeyPair: peerKeyPair,
        occurredAtUtc: now,
        tamperSignature: true,
      );
      final tamperedPreview = await repo.inspectQr(tamperedQr.envelope);
      expect(tamperedPreview, isA<AppSuccess<QrPreview>>());
      expect(tamperedPreview.dataOrNull!.signatureVerifiedLocally, isFalse);
      final rejectedImport = await repo.importQr(tamperedPreview.dataOrNull!);
      expect(rejectedImport, isA<AppError<RelayReceipt>>());

      // Rejects expired peer lease once trust roster is refreshed.
      transport.offline = false;
      transport.peerLeaseExpiresAtUtc = now.subtract(
        const Duration(minutes: 5),
      );
      final expiredPreview = await repo.inspectQr(validQr.envelope);
      expect(expiredPreview, isA<AppSuccess<QrPreview>>());
      expect(expiredPreview.dataOrNull!.signatureVerifiedLocally, isFalse);

      // Restore valid lease and import the verified QR envelope.
      transport.peerLeaseExpiresAtUtc = now.add(const Duration(hours: 1));
      final goodPreview = await repo.inspectQr(validQr.envelope);
      final imported = await repo.importQr(goodPreview.dataOrNull!);
      expect(imported, isA<AppSuccess<RelayReceipt>>());
      expect(imported.dataOrNull!.status, OutboxStatus.relayed);

      // Sync pushes all 3 direct events + 1 relayed event preserving original peer bytes/sig.
      final sync = await repo.syncNow();
      expect(sync, isA<AppSuccess<SyncRunResult>>());
      expect(sync.dataOrNull!.pushedAccepted, 4);

      final pushedBodies = [
        for (final batch in transport.submissions) ...batch,
      ];
      expect(pushedBodies, hasLength(4));

      final contingencyBody = pushedBodies.singleWhere(
        (e) => e.body['type'] == 'CONTINGENCY_OBSERVED',
      );
      expect(contingencyBody.body['subject_kind'], 'journal');
      expect(contingencyBody.body['subject_id'], _journal);
      expect(contingencyBody.body['payload'], {
        'authority_ref': 'SK-42/BPBD',
        'site_id': _site,
        'kind': 'OPEN',
      });

      final relayedBody = pushedBodies.singleWhere(
        (e) => e.body['event_id'] == _peerEvent,
      );
      expect(relayedBody.body['actor_id'], _peerActor);
      expect(relayedBody.bytes, validQr.bodyBytes);
      expect(relayedBody.signature, validQr.sigBytes);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        receipts.last.map((r) => r.status),
        everyElement(OutboxStatus.synced),
      );
      expect(receipts.last, hasLength(4));
    },
  );
}
