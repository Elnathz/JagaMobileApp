import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.06 — durable session blob.
StoredSession session() => StoredSession(
  accountId: 'acc-1',
  role: 'resident',
  dataMode: 'fixture',
  accessToken: 'access-secret',
  refreshToken: 'refresh-secret',
  accessExpiresAtUtc: DateTime.utc(2026, 12, 10, 12, 15),
  refreshExpiresAtUtc: DateTime.utc(2026, 12, 17, 12),
  mustChangePassword: true,
  membershipId: 'mem-1',
  communityId: 'com-1',
  householdId: 'hh-1',
  scopeEpoch: 3,
  leaseId: 'lease-1',
  leaseExpiresAtUtc: DateTime.utc(2026, 12, 11, 12),
  rosterVersion: 7,
);

void main() {
  group('WBS 2.06 SessionStore', () {
    test('round-trips every field including lease metadata', () async {
      final store = SessionStore(InMemorySecretStore());
      await store.save(session());

      final restored = await store.read();
      expect(restored, isNotNull);
      expect(restored!.accountId, 'acc-1');
      expect(restored.membershipId, 'mem-1');
      expect(restored.householdId, 'hh-1');
      expect(restored.scopeEpoch, 3);
      expect(restored.leaseId, 'lease-1');
      expect(restored.leaseExpiresAtUtc, DateTime.utc(2026, 12, 11, 12));
      expect(restored.rosterVersion, 7);
      expect(restored.accessExpiresAtUtc, DateTime.utc(2026, 12, 10, 12, 15));
      expect(restored.mustChangePassword, isTrue);
    });

    test('a corrupt blob is dropped instead of half-trusted', () async {
      final backing = InMemorySecretStore();
      await backing.write(SessionStore.storageKey, '{"account_id": "acc-1"}');
      final store = SessionStore(backing);

      expect(await store.read(), isNull);
      expect(await backing.read(SessionStore.storageKey), isNull);
    });

    test('clear removes the stored session', () async {
      final store = SessionStore(InMemorySecretStore());
      await store.save(session());
      await store.clear();

      expect(await store.read(), isNull);
    });

    test('toString never exposes tokens', () {
      final text = session().toString();
      expect(text, isNot(contains('access-secret')));
      expect(text, isNot(contains('refresh-secret')));
    });

    test('refuses to persist an empty token pair', () {
      final broken = StoredSession(
        accountId: 'acc-1',
        role: 'resident',
        dataMode: 'fixture',
        accessToken: '',
        refreshToken: '',
        accessExpiresAtUtc: DateTime.utc(2026, 12, 10),
        refreshExpiresAtUtc: DateTime.utc(2026, 12, 17),
        mustChangePassword: false,
      );

      expect(
        () => assertSessionPersistable(broken),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.malformedPayload,
          ),
        ),
      );
    });
  });
}
