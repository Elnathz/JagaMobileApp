import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'auth_api.dart';

/// Owns the login lifecycle: server call, device provisioning, durable session,
/// single-flight refresh, and role mapping.
///
/// Ordering rules enforced here rather than in the UI:
/// - the password gate comes **first**: provisioning is skipped while
///   `must_change_password` is set, because the server rejects
///   `/devices/provision` with `403 PASSWORD_CHANGE_REQUIRED` in that state.
///   A gated session is stored with no lease so private scope stays locked;
/// - provisioning runs after the gate clears, and a failed provision leaves the
///   session gate-cleared but lease-less (fail closed, recoverable via login);
/// - refresh runs at most once concurrently and is bound to a generation
///   counter, so a response that lands after logout or an account switch is
///   discarded instead of resurrecting a dead session.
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
  int _generation = 0;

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
      _generation++;
      _refreshInFlight = null;

      var session = _toStored(auth, now: DateTime.now().toUtc());
      if (!auth.deviceRegistered && !auth.mustChangePassword) {
        session = await _provision(session, deviceLabel: deviceLabel);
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
      var updated = session.copyWith(mustChangePassword: stillGated);
      // Persist the gate state first: if provisioning fails afterwards, the
      // stored session must still reflect what the server decided.
      await _store.save(updated);
      if (stillGated) {
        throw AppFailure.validation(
          code: 'PASSWORD_STILL_GATED',
          userMessage: 'Kata sandi belum diterima server. Periksa lagi isian.',
        );
      }
      if (updated.leaseId == null) {
        updated = await _provision(updated, deviceLabel: null);
        await _store.save(updated);
      }
    });
  }

  Future<void> logout() async {
    final session = await _store.read();
    // Invalidate any in-flight refresh before clearing, so a late response
    // cannot write the old session back.
    _generation++;
    _refreshInFlight = null;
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
      return (await _refreshOnce()).accessToken;
    });
  }

  /// Invalidates the access token after a 401 so the next call refreshes once.
  Future<AppResult<String>> refreshAfterUnauthorized() async {
    return guardIo(() async => (await _refreshOnce()).accessToken);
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
    final generation = _generation;
    final session = await _requireSession();
    final now = DateTime.now().toUtc();
    if (session.refreshExpiresAtUtc.isBefore(now)) {
      await _store.clear();
      throw AppFailure.unauthorized();
    }

    final AuthSession auth;
    try {
      auth = await _api.refresh(refreshToken: session.refreshToken);
    } on AppFailure catch (failure) {
      // A revoked key or a reused token family cannot be recovered by retrying:
      // drop the session so the app returns to the login screen.
      if (failure.code == 'KEY_REVOKED' || failure.code == 'TOKEN_REUSED') {
        _generation++;
        await _store.clear();
      }
      rethrow;
    }

    if (generation != _generation) {
      throw AppFailure.conflict(
        code: 'SESSION_CHANGED',
        userMessage: 'Sesi sudah berubah. Muat ulang aplikasi.',
      );
    }

    final refreshed = _toStored(auth, now: DateTime.now().toUtc());
    final sameScope =
        refreshed.accountId == session.accountId &&
        refreshed.communityId == session.communityId &&
        refreshed.scopeEpoch == session.scopeEpoch;
    // A lease belongs to one account, community, and scope epoch. Carrying it
    // across a change would unlock private data that the new scope never granted.
    final next = sameScope
        ? refreshed.copyWith(
            leaseId: session.leaseId,
            leaseExpiresAtUtc: session.leaseExpiresAtUtc,
            rosterVersion: session.rosterVersion,
          )
        : refreshed;

    await _store.save(next);
    return next;
  }

  Future<StoredSession> _requireSession() async {
    final session = await _store.read();
    if (session == null) throw AppFailure.unauthorized();
    return session;
  }

  Future<StoredSession> _provision(
    StoredSession session, {
    required String? deviceLabel,
  }) async {
    final material = await _deviceKeys.loadOrCreate();
    final lease = await _api.provisionDevice(
      keyId: material.keyId,
      publicKeyB64: material.publicKeyBase64Url,
      accessToken: session.accessToken,
      label: deviceLabel,
    );
    return session.copyWith(
      leaseId: lease.leaseId,
      leaseExpiresAtUtc: lease.expiresAtUtc,
      scopeEpoch: lease.scopeEpoch,
      rosterVersion: lease.rosterVersion,
    );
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
    final scopeEpoch = auth.scopeEpoch;
    if (scopeEpoch == null) {
      // An authenticated scoped session must carry the epoch; guessing 0 would
      // make stale-scope detection compare against a fabricated value.
      throw AppFailure.malformedPayload(requestId: auth.requestId);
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
      scopeEpoch: scopeEpoch,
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

  /// Builds the UI session from a stored session.
  ///
  /// A session read back from disk is *not* proof that its lease is still valid:
  /// wall clock is not trustworthy offline and a revoked key looks the same.
  /// Pass [leaseVerifiedOnline] only after the server confirmed the lease, which
  /// keeps restored sessions locked instead of unlocking private scope.
  SessionState toSessionState(
    StoredSession stored, {
    bool leaseVerifiedOnline = false,
  }) {
    final now = DateTime.now().toUtc();
    final leaseExpiry = stored.leaseExpiresAtUtc;
    final leaseStatus = switch (leaseExpiry) {
      null => LeaseStatus.none,
      _ when !leaseVerifiedOnline => LeaseStatus.clockUncertain,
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
