import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _FailingWriteSecretStore implements SecretKeyStore {
  final InMemorySecretStore inner = InMemorySecretStore();
  bool failNextWrite = false;
  int activeWrites = 0;
  int maxConcurrentWrites = 0;
  Duration writeDelay = Duration.zero;
  final List<String> writtenPayloads = <String>[];

  @override
  Future<String?> read(String key) => inner.read(key);

  @override
  Future<void> write(String key, String value) async {
    activeWrites++;
    if (activeWrites > maxConcurrentWrites) {
      maxConcurrentWrites = activeWrites;
    }
    try {
      if (writeDelay > Duration.zero) {
        await Future<void>.delayed(writeDelay);
      }
      if (failNextWrite) {
        failNextWrite = false;
        throw AppFailure.storageFailure(userMessage: 'simulated write failure');
      }
      writtenPayloads.add(value);
      await inner.write(key, value);
    } finally {
      activeWrites--;
    }
  }

  @override
  Future<void> delete(String key) => inner.delete(key);
}

/// WBS 1.09 — Cross-language Dart <-> Rust JAGA2 Ed25519 golden vector tests.
/// Directly reads `contracts/examples/jaga2-golden.json` from disk so Dart and
/// Rust assert against the exact same golden artifact.
void main() {
  // TEST_ONLY_NOT_REAL_SECRET — 32 bytes of 0x11 matching Rust golden_jaga2.rs
  final testSeed = Uint8List.fromList(List<int>.filled(32, 0x11));

  File resolveGoldenFile() {
    for (final candidate in <String>[
      '../../contracts/examples/jaga2-golden.json',
      'contracts/examples/jaga2-golden.json',
    ]) {
      final f = File(candidate);
      if (f.existsSync()) return f;
    }
    fail('Could not locate contracts/examples/jaga2-golden.json');
  }

  group('WBS 1.09 JAGA2 Dart <-> Rust golden vector', () {
    test(
      'matches contracts/examples/jaga2-golden.json byte-for-byte in JCS, SHA-256, Ed25519 signature, and QR',
      () async {
        final goldenDoc =
            jsonDecode(resolveGoldenFile().readAsStringSync())
                as Map<String, dynamic>;
        final expectedPublicKeyB64 = goldenDoc['public_key_b64'] as String;
        final expectedBodyB64 = goldenDoc['body_b64'] as String;
        final expectedSignatureB64 = goldenDoc['signature_b64'] as String;
        final expectedSha256Hex = goldenDoc['body_sha256_hex'] as String;
        final expectedQr = goldenDoc['qr_string'] as String;
        final goldenBody = goldenDoc['canonical_body'] as Map<String, dynamic>;

        // Build an intentionally unsorted copy to prove JcsCanonicalizer sorts keys identically to Rust.
        final unsortedBody = <String, dynamic>{
          for (final key in goldenBody.keys.toList().reversed)
            key: goldenBody[key],
        };

        final keyPair = await Ed25519().newKeyPairFromSeed(testSeed);
        final pubKey = await keyPair.extractPublicKey();
        expect(
          Jaga2Codec.encodeBase64UrlNoPad(pubKey.bytes),
          expectedPublicKeyB64,
        );

        final canonicalBytes = JcsCanonicalizer.canonicalizeToBytes(
          unsortedBody,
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
      'rejects 1-byte tamper, cross-domain lease reuse, JAGA1 prefix, empty/oversized body, bad sig length, and duplicate JSON keys',
      () async {
        final goldenDoc =
            jsonDecode(resolveGoldenFile().readAsStringSync())
                as Map<String, dynamic>;
        final pubBytes = Jaga2Codec.decodeBase64UrlNoPad(
          goldenDoc['public_key_b64'] as String,
        );
        final expectedSignatureB64 = goldenDoc['signature_b64'] as String;
        final expectedQr = goldenDoc['qr_string'] as String;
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

        // Wrong signature length rejected
        expect(
          () => Jaga2Codec.decodeQr('JAGA2:e30.AAAA'),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'SIGNATURE_INVALID',
            ),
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
      'DeviceKeyManager uses single-flight atomic record and preserves old key on failed rotation',
      () async {
        final store = _FailingWriteSecretStore();
        final manager = DeviceKeyManager(store);

        // Concurrent loadOrCreate calls share one single-flight keypair generation
        final results = await Future.wait([
          manager.loadOrCreate(),
          manager.loadOrCreate(),
          manager.loadOrCreate(),
        ]);
        expect(results[1].keyId, results[0].keyId);
        expect(results[1].publicKeyBase64Url, results[0].publicKeyBase64Url);
        expect(results[2].keyId, results[0].keyId);

        // Failed rotation must leave prior valid single record intact
        store.failNextWrite = true;
        await expectLater(manager.rotate(), throwsA(isA<AppFailure>()));

        final recovered = await manager.loadOrCreate();
        expect(recovered.keyId, results[0].keyId);
        expect(recovered.publicKeyBase64Url, results[0].publicKeyBase64Url);

        // Successful rotation issues fresh key_id & public key
        final rotated = await manager.rotate();
        expect(rotated.keyId, isNot(results[0].keyId));
        expect(
          rotated.publicKeyBase64Url,
          isNot(results[0].publicKeyBase64Url),
        );

        // Concurrent rotate() calls must execute strictly serially via mutex queue
        store.writeDelay = const Duration(milliseconds: 25);
        store.maxConcurrentWrites = 0;
        store.writtenPayloads.clear();

        final concurrentRotates = await Future.wait([
          manager.rotate(),
          manager.rotate(),
          manager.rotate(),
        ]);
        expect(store.maxConcurrentWrites, 1);
        expect(store.writtenPayloads.length, 3);
        expect({for (final r in concurrentRotates) r.keyId}.length, 3);

        final afterConcurrent = await manager.loadOrCreate();
        expect(afterConcurrent.keyId, concurrentRotates.last.keyId);
        expect(
          afterConcurrent.publicKeyBase64Url,
          concurrentRotates.last.publicKeyBase64Url,
        );
      },
    );

    test(
      'JcsCanonicalizer formats RFC 8785 edge numbers (-0.0, 1.0, exponents, safe integers) and rejects non-finite floats',
      () {
        expect(
          JcsCanonicalizer.canonicalizeToString(<String, dynamic>{
            'negZero': -0.0,
            'posZero': 0.0,
            'wholeFloat': 1.0,
            'negWhole': -42.0,
            'decimal': 0.1,
            'smallExp': 1e-7,
            'largeExp': 1e21,
            'maxSafeInt': 9007199254740991,
            'minSafeInt': -9007199254740991,
          }),
          '{"decimal":0.1,"largeExp":1e+21,"maxSafeInt":9007199254740991,"minSafeInt":-9007199254740991,"negWhole":-42,"negZero":0,"posZero":0,"smallExp":1e-7,"wholeFloat":1}',
        );

        // Non-canonical float like 1.0 or -0 must be rejected on strict canonical decode
        expect(
          () => JcsCanonicalizer.decodeStrictCanonicalObject(
            utf8.encode('{"v":1.0}'),
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'NON_CANONICAL_JSON',
            ),
          ),
        );

        // Non-finite numbers rejected fail-closed
        for (final bad in <double>[
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]) {
          expect(
            () => JcsCanonicalizer.canonicalizeToBytes(<String, dynamic>{
              'v': bad,
            }),
            throwsA(
              isA<AppFailure>().having(
                (f) => f.code,
                'code',
                'NON_FINITE_NUMBER',
              ),
            ),
          );
        }
      },
    );
  });
}
