import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 1.09 — Cross-language Dart <-> Rust JAGA2 Ed25519 golden vector tests.
/// Exact expected values match `contracts/examples/jaga2-golden.json` from
/// Iqbal's commit `0053b54` (PR #1).
void main() {
  // TEST_ONLY_NOT_REAL_SECRET — 32 bytes of 0x11 matching Rust golden_jaga2.rs
  final testSeed = Uint8List.fromList(List<int>.filled(32, 0x11));

  const expectedPublicKeyB64 = '0EqyMnQrtKs6E2i9RhXk5tAiSrcaAWuvhSCjMsl3hzc';
  const expectedSha256Hex =
      '965e1b04f11d2dbbd0f0f9ab8d1d9a32868032871a0aa9a5472d650450588071';
  const expectedBodyB64 =
      'eyJhY3Rvcl9pZCI6IjEwMDAwMDAwLTAwMDAtNDAwMC04MDAwLTAwMDAwMDAwMDAxMSIsImNvbW11bml0eV9pZCI6IjEwMDAwMDAwLTAwMDAtNDAwMC04MDAwLTAwMDAwMDAwMDAwMSIsImN5Y2xlX2lkIjoiMTAwMDAwMDAtMDAwMC00MDAwLTgwMDAtMDAwMDAwMDAwMDQxIiwiZGV2aWNlX2lkIjoiMTAwMDAwMDAtMDAwMC00MDAwLTgwMDAtMDAwMDAwMDAwMDYxIiwiZXZlbnRfaWQiOiIxMDAwMDAwMC0wMDAwLTQwMDAtODAwMC0wMDAwMDAwMDAxMDEiLCJleHBlY3RlZF92ZXJzaW9uIjpudWxsLCJqb3VybmFsX2lkIjpudWxsLCJrZXlfaWQiOiIxMDAwMDAwMC0wMDAwLTQwMDAtODAwMC0wMDAwMDAwMDAwNzEiLCJsZWFzZV9pZCI6IjEwMDAwMDAwLTAwMDAtNDAwMC04MDAwLTAwMDAwMDAwMDA4MSIsIm1vZGUiOiJvcGVyYXRpb25hbCIsIm9jY3VycmVkX2F0IjoiMjAyNi0xMi0xMVQwMzoxMDowMFoiLCJvcGVyYXRpb25faWQiOm51bGwsInBheWxvYWQiOnsiY2hhbm5lbCI6InZpc2l0IiwiY29uZmlybWF0aW9uX21ldGhvZCI6ImFzc2lzdGVkIiwidGFza19pZCI6IjEwMDAwMDAwLTAwMDAtNDAwMC04MDAwLTAwMDAwMDAwMDA5MSJ9LCJyZXBvcnRfdmVyc2lvbl9pZCI6IjEwMDAwMDAwLTAwMDAtNDAwMC04MDAwLTAwMDAwMDAwMDAzMSIsInNjaGVtYV92ZXJzaW9uIjoyLCJzdWJqZWN0X2lkIjoiMTAwMDAwMDAtMDAwMC00MDAwLTgwMDAtMDAwMDAwMDAwMDUxIiwic3ViamVjdF9raW5kIjoiaG91c2Vob2xkIiwidHlwZSI6IkFDS19SRUNFSVZFRCJ9';
  const expectedSignatureB64 =
      'uSRI-F7ZFaZFj7La0Koh-ZW5Ta4ieqf5hNZ5dV5JoAl-01GrqHa-ZWtH0FcCPTqjjQG5fLfX4mW-g303_YTNBg';
  const expectedQr = 'JAGA2:$expectedBodyB64.$expectedSignatureB64';

  // Intentionally unsorted keys to prove JCS canonicalization produces exact Rust bytes.
  final unsortedGoldenBody = <String, dynamic>{
    'type': 'ACK_RECEIVED',
    'schema_version': 2,
    'subject_kind': 'household',
    'subject_id': '10000000-0000-4000-8000-000000000051',
    'report_version_id': '10000000-0000-4000-8000-000000000031',
    'payload': <String, dynamic>{
      'task_id': '10000000-0000-4000-8000-000000000091',
      'confirmation_method': 'assisted',
      'channel': 'visit',
    },
    'operation_id': null,
    'occurred_at': '2026-12-11T03:10:00Z',
    'mode': 'operational',
    'lease_id': '10000000-0000-4000-8000-000000000081',
    'key_id': '10000000-0000-4000-8000-000000000071',
    'journal_id': null,
    'expected_version': null,
    'event_id': '10000000-0000-4000-8000-000000000101',
    'device_id': '10000000-0000-4000-8000-000000000061',
    'cycle_id': '10000000-0000-4000-8000-000000000041',
    'community_id': '10000000-0000-4000-8000-000000000001',
    'actor_id': '10000000-0000-4000-8000-000000000011',
  };

  group('WBS 1.09 JAGA2 Dart <-> Rust golden vector', () {
    test(
      'produces byte-identical JCS, SHA-256, Ed25519 signature, and QR string as Rust',
      () async {
        final keyPair = await Ed25519().newKeyPairFromSeed(testSeed);
        final pubKey = await keyPair.extractPublicKey();
        expect(
          Jaga2Codec.encodeBase64UrlNoPad(pubKey.bytes),
          expectedPublicKeyB64,
        );

        final canonicalBytes = JcsCanonicalizer.canonicalizeToBytes(
          unsortedGoldenBody,
        );
        expect(
          Jaga2Codec.encodeBase64UrlNoPad(canonicalBytes),
          expectedBodyB64,
        );
        expect(Jaga2Codec.sha256Hex(canonicalBytes), expectedSha256Hex);

        final sigBytes = await Jaga2Codec.signEventBytes(
          keyPair: keyPair,
          canonicalBodyBytes: canonicalBytes,
        );
        expect(Jaga2Codec.encodeBase64UrlNoPad(sigBytes), expectedSignatureB64);

        final qr = Jaga2Codec.encodeQr(
          canonicalBodyBytes: canonicalBytes,
          signatureBytes: sigBytes,
        );
        expect(qr, expectedQr);

        final decoded = Jaga2Codec.decodeQr(qr);
        expect(decoded.bodySha256Hex, expectedSha256Hex);
        expect(
          await Jaga2Codec.verifyEventSignature(
            publicKeyBytes: pubKey.bytes,
            canonicalBodyBytes: decoded.canonicalBodyBytes,
            signatureBytes: decoded.signatureBytes,
          ),
          isTrue,
        );
      },
    );

    test(
      'rejects 1-byte tamper, cross-domain lease reuse, JAGA1 prefix, empty body, and duplicate JSON keys',
      () async {
        final pubBytes = Jaga2Codec.decodeBase64UrlNoPad(expectedPublicKeyB64);
        final decoded = Jaga2Codec.decodeQr(expectedQr);

        // 1-byte tamper fails verification
        final tampered = Uint8List.fromList(decoded.canonicalBodyBytes);
        tampered[0] ^= 0x01;
        expect(
          await Jaga2Codec.verifyEventSignature(
            publicKeyBytes: pubBytes,
            canonicalBodyBytes: tampered,
            signatureBytes: decoded.signatureBytes,
          ),
          isFalse,
        );

        // Event signature must NEVER verify under lease domain prefix
        expect(
          await Jaga2Codec.verifyLeaseSignature(
            publicKeyBytes: pubBytes,
            canonicalBodyBytes: decoded.canonicalBodyBytes,
            signatureBytes: decoded.signatureBytes,
          ),
          isFalse,
        );

        // Legacy JAGA1 prefix rejected
        expect(
          () =>
              Jaga2Codec.decodeQr(expectedQr.replaceFirst('JAGA2:', 'JAGA1:')),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'UNSUPPORTED_PROTOCOL',
            ),
          ),
        );

        // Empty body rejected
        expect(
          () => Jaga2Codec.decodeQr('JAGA2:.$expectedSignatureB64'),
          throwsA(
            isA<AppFailure>().having((f) => f.code, 'code', 'EMPTY_BODY'),
          ),
        );

        // Duplicate JSON keys rejected before parsing
        final dupJson = utf8.encode('{"a":1,"a":2}');
        expect(
          () => JcsCanonicalizer.decodeStrictCanonicalObject(dupJson),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'DUPLICATE_JSON_KEY',
            ),
          ),
        );

        // Non-canonical key order rejected even if valid JSON
        final nonCanonical = utf8.encode('{"b":1,"a":2}');
        expect(
          () => JcsCanonicalizer.decodeStrictCanonicalObject(nonCanonical),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'NON_CANONICAL_JSON',
            ),
          ),
        );
      },
    );

    test(
      'DeviceKeyManager persists keypair once and issues new key_id on rotation',
      () async {
        final store = InMemorySecretStore();
        final manager = DeviceKeyManager(store);

        final first = await manager.loadOrCreate();
        final second = await manager.loadOrCreate();
        expect(second.keyId, first.keyId);
        expect(second.publicKeyBase64Url, first.publicKeyBase64Url);

        final rotated = await manager.rotate();
        expect(rotated.keyId, isNot(first.keyId));
        expect(rotated.publicKeyBase64Url, isNot(first.publicKeyBase64Url));
      },
    );
  });
}
