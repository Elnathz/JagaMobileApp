import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

const _community = '10000000-0000-4000-8000-000000000001';
const _account = '10000000-0000-4000-8000-000000000011';
const _peerActor = '10000000-0000-4000-8000-000000000022';
const _peerDevice = '10000000-0000-4000-8000-000000000033';
const _peerKey = '10000000-0000-4000-8000-000000000044';
const _peerLease = '10000000-0000-4000-8000-000000000055';
const _subject = '10000000-0000-4000-8000-000000000066';

Future<String> _buildSignedQr({
  required SimpleKeyPair keyPair,
  required String eventId,
  required DateTime occurredAtUtc,
  Map<String, Object?> payload = const <String, Object?>{'channel': 'app'},
  bool tamperSignature = false,
}) async {
  final body = Uint8List.fromList(
    JcsCanonicalizer.canonicalizeToBytes({
      'schema_version': 2,
      'event_id': eventId,
      'type': 'ACK_RECEIVED',
      'community_id': _community,
      'mode': 'operational',
      'subject_kind': 'household',
      'subject_id': _subject,
      'actor_id': _peerActor,
      'device_id': _peerDevice,
      'key_id': _peerKey,
      'lease_id': _peerLease,
      'occurred_at': occurredAtUtc.toIso8601String(),
      'payload': payload,
    }),
  );
  final sig = await Jaga2Codec.signEventBytes(
    keyPair: keyPair,
    canonicalBodyBytes: body,
  );
  if (tamperSignature) {
    sig[0] ^= 0xFF;
  }
  return Jaga2Codec.encodeQr(canonicalBodyBytes: body, signatureBytes: sig);
}

void main() {
  group('WBS 3.05 & 4.07 QR relay persistence, no-PII & rapid scan stress', () {
    test(
      'processes 100 rapid QR scans: imports verified single-events, deduplicates replays, rejects PII/tamper, and persists in Drift',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final outbox = HttpOutbox(db);
        final peerKeyPair = await Ed25519().newKeyPair();
        final peerPub = await peerKeyPair.extractPublicKey();
        final now = DateTime.now().toUtc();

        await db.outboxDao.replaceTrustRoster(
          accountId: _account,
          communityId: _community,
          rosterVersion: 1,
          devices: [
            (
              deviceId: _peerDevice,
              keyId: _peerKey,
              accountId: _peerActor,
              role: 'volunteer',
              publicKeyB64: Jaga2Codec.encodeBase64UrlNoPad(peerPub.bytes),
              leaseExpiresAtUtc: now.add(const Duration(hours: 12)),
            ),
          ],
        );

        final session = SessionState(
          role: UserRole.relawan,
          dataMode: DataMode.fixture,
          appMode: AppMode.operational,
          accountId: _account,
          communityId: _community,
          scopeEpoch: 1,
          leaseStatus: LeaseStatus.active,
        );

        final envelopes = <String>[];
        final validQrs = <String>[];
        for (var i = 0; i < 60; i++) {
          final id = '20000000-0000-4000-8000-${i.toString().padLeft(12, '0')}';
          final qr = await _buildSignedQr(
            keyPair: peerKeyPair,
            eventId: id,
            occurredAtUtc: now,
          );
          expect(QrRelayBatchScanner.contractQrPattern.hasMatch(qr), isTrue);
          expect(qr.length, lessThanOrEqualTo(1600));
          validQrs.add(qr);
          envelopes.add(qr);
        }
        envelopes.addAll(validQrs.take(30)); // 30 duplicates
        for (var i = 0; i < 5; i++) {
          envelopes.add(
            await _buildSignedQr(
              keyPair: peerKeyPair,
              eventId:
                  '30000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
              occurredAtUtc: now,
              tamperSignature: true,
            ),
          );
        }
        for (var i = 0; i < 3; i++) {
          envelopes.add(
            await _buildSignedQr(
              keyPair: peerKeyPair,
              eventId:
                  '40000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
              occurredAtUtc: now,
              payload: const {'display_name': 'Budi', 'channel': 'app'},
            ),
          );
        }
        envelopes.add('JAGA2:${'A' * 1700}.${'B' * 86}');
        envelopes.add('INVALID-QR-FRAME');
        expect(envelopes, hasLength(100));

        final report = await QrRelayBatchScanner.processSequence(
          outbox: outbox,
          session: session,
          rawEnvelopes: envelopes,
          assertCurrent: () {},
        );

        expect(report.importedCount, 60);
        expect(report.duplicateCount, 30);
        expect(report.rejectedCount, 10);
        expect(
          report.items.where(
            (x) => x.reasonCode == 'QR_CONTAINS_FORBIDDEN_PII',
          ),
          hasLength(3),
        );

        final storedRows = await db.select(db.outboxEvents).get();
        expect(storedRows, hasLength(60));
        expect(storedRows.every((r) => r.origin == 'relay'), isTrue);

        // Re-scanning the same valid QR envelopes remains idempotent (0 new imports).
        final replayReport = await QrRelayBatchScanner.processSequence(
          outbox: outbox,
          session: session,
          rawEnvelopes: validQrs.take(10).toList(growable: false),
          assertCurrent: () {},
        );
        expect(replayReport.importedCount, 0);
        expect(replayReport.duplicateCount, 10);
        expect(replayReport.rejectedCount, 0);
        expect(await db.select(db.outboxEvents).get(), hasLength(60));
      },
    );

    test('validates JSON body size bounds cleanly', () async {
      final keyPair = await Ed25519().newKeyPair();
      final hugeNote = 'x' * 1100;
      await expectLater(
        _buildSignedQr(
          keyPair: keyPair,
          eventId: '50000000-0000-4000-8000-000000000001',
          occurredAtUtc: DateTime.now().toUtc(),
          payload: {'note': hugeNote},
        ),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.code,
            'code',
            'EVENT_BODY_SIZE_INVALID',
          ),
        ),
      );
      expect(jsonEncode({'ok': true}).length, greaterThan(0));
    });
  });
}
