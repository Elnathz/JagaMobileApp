import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../crypto/jaga2_codec.dart';

/// Abstraction over OS secure storage (Android Keystore / iOS Keychain) so
/// private seeds and session tokens are never stored in SQLite or logs.
abstract interface class SecretKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureSecretStore implements SecretKeyStore {
  FlutterSecureSecretStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Test-only in-memory secret store for deterministic unit testing.
class InMemorySecretStore implements SecretKeyStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

class DeviceKeyMaterial {
  const DeviceKeyMaterial({
    required this.keyId,
    required this.publicKeyBytes,
    required this.keyPair,
  });

  final String keyId;
  final Uint8List publicKeyBytes;
  final SimpleKeyPair keyPair;

  String get publicKeyBase64Url =>
      Jaga2Codec.encodeBase64UrlNoPad(publicKeyBytes);
}

/// Manages per-installation Ed25519 device keys in OS secure storage.
class DeviceKeyManager {
  DeviceKeyManager(this._store);

  static const _seedStorageKey = 'jaga.device.ed25519.seed.v1';
  static const _keyIdStorageKey = 'jaga.device.ed25519.key_id.v1';
  static const _uuid = Uuid();
  static final Ed25519 _ed25519 = Ed25519();

  final SecretKeyStore _store;

  /// Loads the existing per-install Ed25519 keypair or generates a new one once.
  Future<DeviceKeyMaterial> loadOrCreate() async {
    final existingSeedB64 = await _store.read(_seedStorageKey);
    final existingKeyId = await _store.read(_keyIdStorageKey);

    if (existingSeedB64 != null && existingKeyId != null) {
      final seedBytes = Jaga2Codec.decodeBase64UrlNoPad(existingSeedB64);
      final keyPair = await _ed25519.newKeyPairFromSeed(seedBytes);
      final pubKey = await keyPair.extractPublicKey();
      return DeviceKeyMaterial(
        keyId: existingKeyId,
        publicKeyBytes: Uint8List.fromList(pubKey.bytes),
        keyPair: keyPair,
      );
    }

    return rotate();
  }

  /// Generates a brand-new Ed25519 keypair and fresh UUID `key_id`.
  /// Never reuses an old `key_id` for a new public key (TDD §7).
  Future<DeviceKeyMaterial> rotate() async {
    final keyPair = await _ed25519.newKeyPair();
    final seedBytes = await keyPair.extractPrivateKeyBytes();
    final pubKey = await keyPair.extractPublicKey();
    final keyId = _uuid.v4();

    await _store.write(
      _seedStorageKey,
      Jaga2Codec.encodeBase64UrlNoPad(seedBytes),
    );
    await _store.write(_keyIdStorageKey, keyId);

    return DeviceKeyMaterial(
      keyId: keyId,
      publicKeyBytes: Uint8List.fromList(pubKey.bytes),
      keyPair: keyPair,
    );
  }
}
