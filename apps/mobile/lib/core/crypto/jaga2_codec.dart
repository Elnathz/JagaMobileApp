import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto_hash;
import 'package:cryptography/cryptography.dart';

import '../errors/app_failure.dart';
import 'jcs_canonicalizer.dart';

/// Decoded raw JAGA2 envelope components before domain projection.
class DecodedJaga2Envelope {
  const DecodedJaga2Envelope({
    required this.canonicalBodyBytes,
    required this.signatureBytes,
    required this.bodySha256Hex,
  });

  final Uint8List canonicalBodyBytes;
  final Uint8List signatureBytes;
  final String bodySha256Hex;
}

/// Normative JAGA2 signed event & QR codec (TDD v0.5 §7, contracts/qr.schema.json).
class Jaga2Codec {
  const Jaga2Codec._();

  static const String qrPrefix = 'JAGA2:';
  static const int maxCanonicalBodyBytes = 1024;
  static const int maxQrChars = 1600;
  static const int ed25519PublicKeyBytes = 32;
  static const int ed25519SignatureBytes = 64;

  /// ASCII `JAGA-EVENT-V2\0` (`4a4147412d4556454e542d563200`).
  static final Uint8List eventDomainPrefix = Uint8List.fromList(<int>[
    ...utf8.encode('JAGA-EVENT-V2'),
    0x00,
  ]);

  /// Separate domain prefix for offline lease signatures (`JAGA-LEASE-V2\0`).
  static final Uint8List leaseDomainPrefix = Uint8List.fromList(<int>[
    ...utf8.encode('JAGA-LEASE-V2'),
    0x00,
  ]);

  static final Ed25519 _ed25519 = Ed25519();
  static final RegExp _base64UrlNoPadPattern = RegExp(r'^[A-Za-z0-9_-]+$');

  static String encodeBase64UrlNoPad(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List decodeBase64UrlNoPad(String value) {
    if (value.isEmpty ||
        value.contains('=') ||
        !_base64UrlNoPadPattern.hasMatch(value)) {
      throw AppFailure.validation(
        code: 'INVALID_BASE64URL',
        userMessage: 'Encoding base64url envelope tidak valid.',
      );
    }
    try {
      return Uint8List.fromList(base64Url.decode(base64Url.normalize(value)));
    } on FormatException {
      throw AppFailure.validation(
        code: 'INVALID_BASE64URL',
        userMessage: 'Encoding base64url envelope tidak valid.',
      );
    }
  }

  static String sha256Hex(List<int> bodyBytes) =>
      crypto_hash.sha256.convert(bodyBytes).toString();

  static Uint8List buildDomainMessage(
    Uint8List domainPrefix,
    List<int> canonicalBodyBytes,
  ) {
    final out = Uint8List(domainPrefix.length + canonicalBodyBytes.length);
    out.setRange(0, domainPrefix.length, domainPrefix);
    out.setRange(domainPrefix.length, out.length, canonicalBodyBytes);
    return out;
  }

  /// Signs exact JCS canonical bytes with Ed25519 over `JAGA-EVENT-V2\0 || body`.
  static Future<Uint8List> signEventBytes({
    required SimpleKeyPair keyPair,
    required List<int> canonicalBodyBytes,
  }) async {
    if (canonicalBodyBytes.isEmpty ||
        canonicalBodyBytes.length > maxCanonicalBodyBytes) {
      throw AppFailure.validation(
        code: 'EVENT_BODY_SIZE_INVALID',
        userMessage: 'Ukuran payload event melebihi batas 1024 byte.',
      );
    }
    final message = buildDomainMessage(eventDomainPrefix, canonicalBodyBytes);
    final signature = await _ed25519.sign(message, keyPair: keyPair);
    return Uint8List.fromList(signature.bytes);
  }

  /// Verifies an Ed25519 signature over `JAGA-EVENT-V2\0 || canonicalBodyBytes`.
  static Future<bool> verifyEventSignature({
    required List<int> publicKeyBytes,
    required List<int> canonicalBodyBytes,
    required List<int> signatureBytes,
  }) => _verifyWithDomain(
    domainPrefix: eventDomainPrefix,
    publicKeyBytes: publicKeyBytes,
    canonicalBodyBytes: canonicalBodyBytes,
    signatureBytes: signatureBytes,
  );

  /// Verifies an Ed25519 signature over `JAGA-LEASE-V2\0 || canonicalBodyBytes`.
  static Future<bool> verifyLeaseSignature({
    required List<int> publicKeyBytes,
    required List<int> canonicalBodyBytes,
    required List<int> signatureBytes,
  }) => _verifyWithDomain(
    domainPrefix: leaseDomainPrefix,
    publicKeyBytes: publicKeyBytes,
    canonicalBodyBytes: canonicalBodyBytes,
    signatureBytes: signatureBytes,
  );

  static Future<bool> _verifyWithDomain({
    required Uint8List domainPrefix,
    required List<int> publicKeyBytes,
    required List<int> canonicalBodyBytes,
    required List<int> signatureBytes,
  }) async {
    if (publicKeyBytes.length != ed25519PublicKeyBytes ||
        signatureBytes.length != ed25519SignatureBytes ||
        canonicalBodyBytes.isEmpty ||
        canonicalBodyBytes.length > maxCanonicalBodyBytes) {
      return false;
    }
    final message = buildDomainMessage(domainPrefix, canonicalBodyBytes);
    final publicKey = SimplePublicKey(
      publicKeyBytes,
      type: KeyPairType.ed25519,
    );
    final signature = Signature(signatureBytes, publicKey: publicKey);
    return _ed25519.verify(message, signature: signature);
  }

  static String encodeQr({
    required List<int> canonicalBodyBytes,
    required List<int> signatureBytes,
  }) {
    if (canonicalBodyBytes.isEmpty ||
        canonicalBodyBytes.length > maxCanonicalBodyBytes) {
      throw AppFailure.validation(
        code: 'EVENT_BODY_SIZE_INVALID',
        userMessage: 'Ukuran payload QR melebihi batas 1024 byte.',
      );
    }
    if (signatureBytes.length != ed25519SignatureBytes) {
      throw AppFailure.validation(
        code: 'SIGNATURE_INVALID',
        userMessage: 'Panjang tanda tangan Ed25519 harus 64 byte.',
      );
    }
    final bodyB64 = encodeBase64UrlNoPad(canonicalBodyBytes);
    final sigB64 = encodeBase64UrlNoPad(signatureBytes);
    final qr = '$qrPrefix$bodyB64.$sigB64';
    if (qr.length > maxQrChars) {
      throw AppFailure.validation(
        code: 'QR_TOO_LONG',
        userMessage: 'Panjang QR melebihi batas 1600 karakter ASCII.',
      );
    }
    return qr;
  }

  /// Strict structural & canonical decoder for `JAGA2:<body_b64>.<sig_b64>`.
  static DecodedJaga2Envelope decodeQr(String rawQr) {
    if (rawQr.length > maxQrChars ||
        rawQr.codeUnits.any((c) => c < 0x20 || c > 0x7E)) {
      throw AppFailure.validation(
        code: 'QR_TOO_LONG',
        userMessage: 'Format atau panjang QR tidak valid.',
      );
    }
    if (!rawQr.startsWith(qrPrefix)) {
      throw AppFailure.validation(
        code: 'UNSUPPORTED_PROTOCOL',
        userMessage: 'Prefix QR bukan JAGA2 yang didukung.',
      );
    }

    final rest = rawQr.substring(qrPrefix.length);
    final parts = rest.split('.');
    if (parts.length != 2) {
      throw AppFailure.validation(
        code: 'MALFORMED_QR',
        userMessage: 'Struktur envelope QR tidak valid.',
      );
    }
    if (parts[0].isEmpty || parts[0].length > 1366) {
      throw AppFailure.validation(
        code: parts[0].isEmpty ? 'EMPTY_BODY' : 'EVENT_BODY_SIZE_INVALID',
        userMessage: parts[0].isEmpty
            ? 'Payload QR kosong.'
            : 'Ukuran payload QR melebihi batas.',
      );
    }
    if (parts[1].length != 86) {
      throw AppFailure.validation(
        code: 'SIGNATURE_INVALID',
        userMessage: 'Tanda tangan QR tidak valid.',
      );
    }

    final bodyBytes = decodeBase64UrlNoPad(parts[0]);
    if (bodyBytes.isEmpty || bodyBytes.length > maxCanonicalBodyBytes) {
      throw AppFailure.validation(
        code: 'EVENT_BODY_SIZE_INVALID',
        userMessage: 'Ukuran payload QR tidak valid.',
      );
    }

    final sigBytes = decodeBase64UrlNoPad(parts[1]);
    if (sigBytes.length != ed25519SignatureBytes) {
      throw AppFailure.validation(
        code: 'SIGNATURE_INVALID',
        userMessage: 'Tanda tangan QR tidak valid.',
      );
    }

    // Enforce duplicate-key rejection & exact JCS canonical form.
    JcsCanonicalizer.decodeStrictCanonicalObject(bodyBytes);

    return DecodedJaga2Envelope(
      canonicalBodyBytes: bodyBytes,
      signatureBytes: sigBytes,
      bodySha256Hex: sha256Hex(bodyBytes),
    );
  }
}
