import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:jaga_mobile/core/core.dart';
import 'package:uuid/uuid.dart';

class _NamespacedSecretKeyStore implements SecretKeyStore {
  _NamespacedSecretKeyStore(this._delegate, this._namespace);

  final SecretKeyStore _delegate;
  final String _namespace;
  final Set<String> _touchedKeys = <String>{};

  String _scopedKey(String key) {
    final scoped = '$_namespace$key';
    _touchedKeys.add(scoped);
    return scoped;
  }

  @override
  Future<String?> read(String key) => _delegate.read(_scopedKey(key));

  @override
  Future<void> write(String key, String value) =>
      _delegate.write(_scopedKey(key), value);

  @override
  Future<void> delete(String key) => _delegate.delete(_scopedKey(key));

  Future<void> clear() async {
    for (final key in _touchedKeys) {
      await _delegate.delete(key);
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android secure storage reloads a persisted Ed25519 device key', (
    _,
  ) async {
    final storage = FlutterSecureSecretStore();
    final namespacedStore = _NamespacedSecretKeyStore(
      storage,
      'jaga.integration.${const Uuid().v4()}.',
    );

    try {
      final first = await DeviceKeyManager(namespacedStore).loadOrCreate();
      final reloaded = await DeviceKeyManager(namespacedStore).loadOrCreate();

      expect(reloaded.keyId, first.keyId);
      expect(reloaded.publicKeyBytes, orderedEquals(first.publicKeyBytes));

      const message = <int>[0x4a, 0x41, 0x47, 0x41];
      final algorithm = Ed25519();
      final signature = await algorithm.sign(
        message,
        keyPair: reloaded.keyPair,
      );
      final expectedPublicKey = SimplePublicKey(
        first.publicKeyBytes,
        type: KeyPairType.ed25519,
      );
      expect(
        await algorithm.verify(
          message,
          signature: Signature(signature.bytes, publicKey: expectedPublicKey),
        ),
        isTrue,
      );

      // Corrupt/invalid secure storage records must fail closed, never fall back.
      await namespacedStore.write(
        'jaga.device.ed25519.record.v1',
        '{"key_id":"k","seed_b64":""}',
      );
      await expectLater(
        DeviceKeyManager(namespacedStore).loadOrCreate(),
        throwsA(isA<AppFailure>()),
      );
    } finally {
      await namespacedStore.clear();
    }
  }, skip: defaultTargetPlatform != TargetPlatform.android);
}
