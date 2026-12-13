import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../crypto/jaga2_codec.dart';
import '../errors/app_failure.dart';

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

/// Manages per-installation Ed25519 device keys in OS secure storage as a single
/// atomic JSON record with serialized mutex execution across load/rotate calls.
class DeviceKeyManager {
  DeviceKeyManager(this._store);

  static const _recordStorageKey = 'jaga.device.ed25519.record.v1';
  static const _uuid = Uuid();
  static final Ed25519 _ed25519 = Ed25519();

  final SecretKeyStore _store;
  Future<void> _queueTail = Future<void>.value();
  final _activeLoads = <String, Future<DeviceKeyMaterial>>{};

  Future<T> _enqueueExclusive<T>(Future<T> Function() op) {
    final previous = _queueTail;
    final gate = Completer<void>();
    _queueTail = gate.future;
    return previous.then((_) => op(), onError: (_) => op()).whenComplete(() {
      if (!gate.isCompleted) {
        gate.complete();
      }
    });
  }

  /// Loads the existing per-install Ed25519 keypair or generates a new one once.
  /// Concurrent `loadOrCreate()` calls coalesce onto a single serialized run.
  Future<DeviceKeyMaterial> loadOrCreate({String? namespace}) {
    final storageKey = namespace == null
        ? _recordStorageKey
        : '$_recordStorageKey.$namespace';
    final active = _activeLoads[storageKey];
    if (active != null) return active;

    late final Future<DeviceKeyMaterial> created;
    created = _enqueueExclusive(() => _loadOrCreateInternal(storageKey))
        .whenComplete(() {
          if (identical(_activeLoads[storageKey], created)) {
            _activeLoads.remove(storageKey);
          }
        });
    _activeLoads[storageKey] = created;
    return created;
  }

  Future<DeviceKeyMaterial> _loadOrCreateInternal(String storageKey) async {
    final raw = await _store.read(storageKey);
    if (raw != null) {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw AppFailure.storageFailure(
          userMessage: 'Catatan kunci perangkat tidak valid.',
        );
      }
      final keyId = decoded['key_id'];
      final seedB64 = decoded['seed_b64'];
      if (keyId is! String ||
          keyId.isEmpty ||
          seedB64 is! String ||
          seedB64.isEmpty) {
        throw AppFailure.storageFailure(
          userMessage: 'Catatan kunci perangkat tidak lengkap.',
        );
      }
      final seedBytes = Jaga2Codec.decodeBase64UrlNoPad(seedB64);
      final keyPair = await _ed25519.newKeyPairFromSeed(seedBytes);
      final pubKey = await keyPair.extractPublicKey();
      return DeviceKeyMaterial(
        keyId: keyId,
        publicKeyBytes: Uint8List.fromList(pubKey.bytes),
        keyPair: keyPair,
      );
    }
    return _rotateInternal(storageKey);
  }

  /// Generates a brand-new Ed25519 keypair and fresh UUID `key_id` written
  /// atomically as one secure-storage record, strictly serialized by mutex queue.
  /// Never reuses an old `key_id`.
  Future<DeviceKeyMaterial> rotate() =>
      _enqueueExclusive(() => _rotateInternal(_recordStorageKey));

  Future<DeviceKeyMaterial> _rotateInternal(String storageKey) async {
    final keyPair = await _ed25519.newKeyPair();
    final seedBytes = await keyPair.extractPrivateKeyBytes();
    final pubKey = await keyPair.extractPublicKey();
    final keyId = _uuid.v4();

    final record = jsonEncode(<String, String>{
      'key_id': keyId,
      'seed_b64': Jaga2Codec.encodeBase64UrlNoPad(seedBytes),
    });
    await _store.write(storageKey, record);

    return DeviceKeyMaterial(
      keyId: keyId,
      publicKeyBytes: Uint8List.fromList(pubKey.bytes),
      keyPair: keyPair,
    );
  }
}
