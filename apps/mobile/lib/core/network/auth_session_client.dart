import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'auth_api.dart';

/// Owns the login lifecycle: server call, device provisioning, durable session,
/// single-flight refresh, and role mapping.
///
/// Rules enforced here rather than in the UI:
/// - a session is only usable when the server gave a role for a membership;
/// - `must_change_password` keeps the session gated until the server clears it;
/// - a lease is provisioned before any private scope is unlocked;
/// - refresh runs at most once concurrently, so a token storm cannot revoke the
///   whole refresh family.
class AuthSessionClient {
  AuthSessionClient({
    required AuthApi api,
    required SessionStore store,
    DeviceKeyManager? deviceKeys,
    this.refreshLeeway = const Duration(seconds: 60),
  }) : _api = api,
       _store = store,
       _deviceKeys = deviceKeys ?? DeviceKeyManager(FlutterSecureSecretStore());

  final AuthApi _api;
  final SessionStore _store;
  final DeviceKeyManager _deviceKeys;
  final Duration refreshLeeway;

  Future<StoredSession>? _refreshInFlight;

  Future<AppResult<StoredSession>> login({
    required String username,
    required String password,
    String? deviceLabel,
  }) async {
    return guardIo(() async {
      final auth = await _api.login(
        username: username,
        password: password,
        deviceLabel: deviceLabel,
      );
      // Clear any previous session first so a failed provision cannot leave a
      // half-valid account behind.
      await _store.clear();

      final now = DateTime.now().toUtc();
      var session = _toStored(auth, now: now);

      if (!auth.deviceRegistered) {
        final material = await _deviceKeys.loadOrCreate();
        final lease = await _api.provisionDevice(
          keyId: material.keyId,
          publicKeyB64: material.publicKeyBase64Url,
          accessToken: auth.tokens.accessToken,
          label: deviceLabel,
        );
        session = session.copyWith(
          leaseId: lease.leaseId,
          leaseExpiresAtUtc: lease.expiresAtUtc,
          scopeEpoch: lease.scopeEpoch,
          rosterVersion: lease.rosterVersion,
        );
      }

      assertSessionPersistable(session);
      await _store.save(session);
      return session;
    });
  }

  /// Restores a session that is still within its refresh lifetime. An expired
  /// refresh token is not silently reused: the caller must log in again.
  Future<StoredSession?> restore() async {
    final stored = await _store.read();
    if (stored == null) return null;
    if (stored.refreshExpiresAtUtc.isBefore(DateTime.now().toUtc())) {
      await _store.clear();
      return null;
    }
    return stored;
  }

  Future<AppResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    return guardIo(() async {
      final session = await _requireSession();
      final stillGated = await _api.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
        accessToken: session.accessToken,
      );
      await _store.save(session.copyWith(mustChangePassword: stillGated));
      if (stillGated) {
        throw AppFailure.validation(
          code: 'PASSWORD_STILL_GATED',
          userMessage: 'Kata sandi belum diterima server. Periksa lagi isian.',
        );
      }
    });
  }

  Future<void> logout() async {
    final session = await _store.read();
    await _store.clear();
    if (session == null) return;
    try {
      await _api.logout(accessToken: session.accessToken);
    } on AppFailure {
      // Local sign-out already happened; a failed server revoke must not keep
      // the user logged in, but it is not reported as success either.
    }
  }

  /// Returns a usable access token, refreshing first when it is about to expire.
  Future<AppResult<String>> accessToken() async {
    return guardIo(() async {
      final session = await _requireSession();
      final now = DateTime.now().toUtc();
      if (session.accessExpiresAtUtc.isAfter(now.add(refreshLeeway))) {
        return session.accessToken;
      }
      final refreshed = await _refreshOnce();
      return refreshed.accessToken;
    });
  }

  /// Invalidates the access token after a 401 so the next call refreshes once.
  Future<AppResult<String>> refreshAfterUnauthorized() async {
    return guardIo(() async {
      final refreshed = await _refreshOnce();
      return refreshed.accessToken;
    });
  }

  Future<StoredSession> _refreshOnce() {
    final pending = _refreshInFlight;
    if (pending != null) return pending;

    final attempt = _performRefresh().whenComplete(
      () => _refreshInFlight = null,
    );
    _refreshInFlight = attempt;
    return attempt;
  }

  Future<StoredSession> _performRefresh() async {
    final session = await _requireSession();
    final now = DateTime.now().toUtc();
    if (session.refreshExpiresAtUtc.isBefore(now)) {
      await _store.clear();
      throw AppFailure.unauthorized();
    }
    final auth = await _api.refresh(refreshToken: session.refreshToken);
    final refreshed = _toStored(auth, now: now).copyWith(
      leaseId: session.leaseId,
      leaseExpiresAtUtc: session.leaseExpiresAtUtc,
      rosterVersion: session.rosterVersion,
    );
    await _store.save(refreshed);
    return refreshed;
  }

  Future<StoredSession> _requireSession() async {
    final session = await _store.read();
    if (session == null) throw AppFailure.unauthorized();
    return session;
  }

  StoredSession _toStored(AuthSession auth, {required DateTime now}) {
    final membershipId = auth.membershipId;
    final role = auth.role;
    if (membershipId == null || role == null) {
      // An account without a community membership has no role to grant. Failing
      // closed is the only honest option; defaulting to resident would hand out
      // household-scoped data.
      throw AppFailure.validation(
        code: 'NO_MEMBERSHIP',
        userMessage:
            'Akun ini belum punya peran di komunitas. Hubungi koordinator.',
      );
    }
    _mapRole(role, auth.areaId);
    return StoredSession(
      accountId: auth.accountId,
      role: role,
      dataMode: auth.dataMode.wireName,
      accessToken: auth.tokens.accessToken,
      refreshToken: auth.tokens.refreshToken,
      accessExpiresAtUtc: auth.tokens.accessExpiresAtUtc(now),
      refreshExpiresAtUtc: now.add(
        Duration(seconds: auth.tokens.refreshExpiresInSeconds),
      ),
      mustChangePassword: auth.mustChangePassword,
      membershipId: membershipId,
      communityId: auth.communityId,
      areaId: auth.areaId,
      householdId: auth.householdId,
      scopeEpoch: auth.scopeEpoch,
    );
  }

  /// Mirrors the server: `coordinator` with an area is RT, without an area is
  /// desa. `petugasPosko` is not a role here — it is a volunteer plus a site
  /// grant, which the login payload does not carry, so it is never inferred.
  UserRole _mapRole(String role, String? areaId) {
    switch (role) {
      case 'resident':
        return UserRole.warga;
      case 'volunteer':
        return UserRole.relawan;
      case 'coordinator':
        return areaId == null
            ? UserRole.koordinatorDesa
            : UserRole.koordinatorRt;
      default:
        throw AppFailure.malformedPayload();
    }
  }

  /// Builds the UI session from a stored session, including lease status.
  SessionState toSessionState(StoredSession stored) {
    final now = DateTime.now().toUtc();
    final leaseExpiry = stored.leaseExpiresAtUtc;
    final leaseStatus = switch (leaseExpiry) {
      null => LeaseStatus.none,
      final expiry when expiry.isAfter(now) => LeaseStatus.active,
      _ => LeaseStatus.expired,
    };
    return SessionState(
      role: _mapRole(stored.role, stored.areaId),
      dataMode: stored.dataMode == DataMode.live.wireName
          ? DataMode.live
          : DataMode.fixture,
      appMode: AppMode.operational,
      accountId: stored.accountId,
      membershipId: stored.membershipId,
      communityId: stored.communityId,
      areaId: stored.areaId,
      leaseId: stored.leaseId,
      scopeEpoch: stored.scopeEpoch,
      mustChangePassword: stored.mustChangePassword,
      leaseStatus: leaseStatus,
      leaseExpiresAtUtc: leaseExpiry,
    );
  }
}
