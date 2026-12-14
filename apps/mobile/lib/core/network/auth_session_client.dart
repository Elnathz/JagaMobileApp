import 'dart:convert';

import '../crypto/jaga2_codec.dart';
import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../security/device_clock_guard.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'auth_api.dart';

/// Owns the login lifecycle: server call, device provisioning, durable session,
/// single-flight refresh, and role mapping.
///
/// Concurrency rules enforced here rather than in the UI:
/// - the password gate comes **first**: provisioning is skipped while
///   `must_change_password` is set, because the server rejects
///   `/devices/provision` with `403 PASSWORD_CHANGE_REQUIRED` in that state;
/// - every operation that can mutate the stored session bumps a generation
///   counter **at start**. Any completion — success *or* failure — is only
///   allowed to touch the store while its generation is still current, so a
///   delayed refresh from a signed-out account cannot resurrect it and cannot
///   erase a session that a newer login just wrote;
/// - at most one refresh runs at a time, and a finishing refresh only clears its
///   own in-flight slot.
class AuthSessionClient {
  AuthSessionClient({
    required AuthApi api,
    required SessionStore store,
    DeviceKeyManager? deviceKeys,
    DeviceClockGuard? clockGuard,
    this.refreshLeeway = const Duration(seconds: 60),
    DateTime Function()? nowUtc,
  }) : _api = api,
       _store = store,
       _deviceKeys = deviceKeys ?? DeviceKeyManager(FlutterSecureSecretStore()),
       _clockGuard = clockGuard,
       _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final AuthApi _api;
  final SessionStore _store;
  final DeviceKeyManager _deviceKeys;
  final DeviceClockGuard? _clockGuard;
  final Duration refreshLeeway;
  final DateTime Function() _nowUtc;

  Future<StoredSession>? _refreshInFlight;
  int _generation = 0;
  Future<void> _storedWrite = Future<void>.value();
  final _monotonicClock = Stopwatch()..start();
  ({
    LeaseGrant lease,
    DeviceKeyMaterial key,
    Duration receivedAt,
    Duration requestDuration,
    DateTime localWallAt,
  })?
  _captureGrant;

  /// Starts a session-mutating operation and returns its generation.
  int _beginMutation() {
    _captureGrant = null;
    return ++_generation;
  }

  /// Throws when [generation] is no longer the active one, which means another
  /// login, logout, or password change already took over the session.
  void _requireCurrent(int generation) {
    if (generation != _generation) {
      throw AppFailure.conflict(
        code: 'SESSION_CHANGED',
        userMessage: 'Sesi sudah berubah. Muat ulang aplikasi.',
      );
    }
  }

  Future<void> _commitSession(int generation, StoredSession? next) {
    final attempt = _storedWrite.then((_) async {
      _requireCurrent(generation);
      if (next == null) {
        await _store.clear();
      } else {
        await _store.save(next);
      }
      _requireCurrent(generation);
    });
    // A failed write is returned to its caller and releases the next writer.
    _storedWrite = attempt.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return attempt;
  }

  Future<AppResult<StoredSession>> login({
    required String username,
    required String password,
    String? deviceLabel,
  }) async {
    return guardIo(() async {
      // Bump before the request: an in-flight refresh belonging to the previous
      // session is now stale and must not write anything.
      final generation = _beginMutation();
      _refreshInFlight = null;

      final auth = await _api.login(
        username: username,
        password: password,
        deviceLabel: deviceLabel,
      );
      _requireCurrent(generation);

      // Clear any previous session first so a failed provision cannot leave a
      // half-valid account behind.
      await _commitSession(generation, null);
      var session = _toStored(auth, now: DateTime.now().toUtc());
      if (!auth.deviceRegistered && !auth.mustChangePassword) {
        session = await _provision(
          session,
          deviceLabel: deviceLabel,
          generation: generation,
        );
      }

      _requireCurrent(generation);
      await _clockGuard?.evaluateAndAdvance(_nowUtc(), fromServer: true);
      assertSessionPersistable(session);
      await _commitSession(generation, session);
      return session;
    });
  }

  /// Restores a session that is still within its refresh lifetime. An expired
  /// refresh token is not silently reused: the caller must log in again.
  Future<StoredSession?> restore() async {
    final generation = _generation;
    final stored = await _store.read();
    if (generation != _generation || stored == null) return null;
    if (stored.refreshExpiresAtUtc.isBefore(_nowUtc())) {
      await _commitSession(generation, null);
      return null;
    }
    return stored;
  }

  /// Verifies monotonic wall-clock continuity against persisted high-water
  /// checkpoints so offline clock rollbacks lock private data (WBS 3.04).
  Future<ClockContinuityStatus> evaluateClockContinuity() async {
    final guard = _clockGuard;
    if (guard == null) return ClockContinuityStatus.continuous;
    return guard.evaluateAndAdvance(_nowUtc(), fromServer: false);
  }

  /// Re-verifies an authenticated session's device lease online after process
  /// restart so private scope and offline Ed25519 signing unlock using
  /// server-signed lease claims instead of untrusted device wall clock.
  Future<StoredSession?> reverifyOnlineLease(SessionState expected) async {
    final generation = _generation;
    final provisioned = await scopedRequest(expected, (freshSession) async {
      return _provision(
        freshSession,
        deviceLabel: null,
        generation: generation,
      );
    });
    _requireCurrent(generation);
    if (provisioned.deviceId == null || provisioned.keyId == null) {
      return null;
    }
    await _clockGuard?.evaluateAndAdvance(_nowUtc(), fromServer: true);
    assertSessionPersistable(provisioned);
    await _commitSession(generation, provisioned);
    return provisioned;
  }

  Future<AppResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    return guardIo(() async {
      final generation = _beginMutation();
      final session = await _requireSession();
      final stillGated = await _api.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
        accessToken: session.accessToken,
      );
      _requireCurrent(generation);

      final updated = session.copyWith(mustChangePassword: stillGated);
      // Persist the gate state first: if provisioning fails afterwards, the
      // stored session must still reflect what the server decided.
      await _commitSession(generation, updated);
      if (stillGated) {
        throw AppFailure.validation(
          code: 'PASSWORD_STILL_GATED',
          userMessage: 'Kata sandi belum diterima server. Periksa lagi isian.',
        );
      }
      if (updated.leaseId == null || updated.deviceId != null) {
        final provisioned = await _provision(
          updated,
          deviceLabel: null,
          generation: generation,
        );
        _requireCurrent(generation);
        await _commitSession(generation, provisioned);
      }
    });
  }

  Future<void> logout() async {
    // Fence delayed reads and refreshes before touching durable state.
    final generation = _beginMutation();
    _refreshInFlight = null;
    final session = await _store.read();
    _requireCurrent(generation);
    await _commitSession(generation, null);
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
      final generation = _generation;
      final session = await _requireSession();
      _requireCurrent(generation);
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

  /// A persisted wall-clock timestamp cannot prove elapsed lease time across
  /// a process restart. Only grants verified by this process can sign events.
  Future<
    ({
      String deviceId,
      String keyId,
      String leaseId,
      DateTime occurredAtUtc,
      DeviceKeyMaterial key,
    })
  >
  signingIdentity(SessionState expected) async {
    final generation = _generation;
    final stored = await _requireSession();
    _requireCurrent(generation);
    _checkScope(stored, expected);
    if (await evaluateClockContinuity() == ClockContinuityStatus.rolledBack) {
      throw AppFailure.forbidden(
        code: 'CLOCK_UNCERTAIN',
        userMessage:
            'Jam perangkat tidak konsisten. Sambungkan ke jaringan untuk verifikasi ulang.',
      );
    }
    final proof = _captureGrant;
    if (proof != null &&
        stored.deviceId == proof.lease.deviceId &&
        stored.keyId == proof.lease.keyId &&
        stored.leaseId == proof.lease.leaseId) {
      final elapsed = _monotonicClock.elapsed - proof.receivedAt;
      final wallElapsed = _nowUtc().difference(proof.localWallAt);
      final occurred = proof.lease.issuedAtUtc.add(elapsed);
      if ((wallElapsed - elapsed).abs() <= const Duration(seconds: 10) &&
          occurred
              .add(proof.requestDuration)
              .isBefore(proof.lease.expiresAtUtc)) {
        return (
          deviceId: proof.lease.deviceId,
          keyId: proof.lease.keyId,
          leaseId: proof.lease.leaseId,
          occurredAtUtc: occurred,
          key: proof.key,
        );
      }
    }
    throw AppFailure.forbidden(
      code: 'LEASE_REVERIFICATION_REQUIRED',
      userMessage: 'Masuk ulang saat terhubung untuk memverifikasi perangkat.',
    );
  }

  /// Execute one scope-bound HTTP request, refreshing at most once on 401.
  Future<T> scopedRequest<T>(
    SessionState expected,
    Future<T> Function(StoredSession) request,
  ) async {
    final generation = _generation;
    Future<StoredSession> checkedSession() async {
      _requireCurrent(generation);
      final stored = await _store.read();
      _requireCurrent(generation);
      if (stored == null) throw AppFailure.unauthorized();
      _checkScope(stored, expected);
      return stored;
    }

    await checkedSession();
    final token = await accessToken();
    if (token.failureOrNull case final failure?) throw failure;
    final session = await checkedSession();

    late final T result;
    try {
      result = await request(session);
    } on AppFailure catch (failure) {
      _requireCurrent(generation);
      if (failure.kind != AppFailureKind.unauthorized ||
          failure.code == 'KEY_REVOKED' ||
          failure.code == 'TOKEN_REUSED') {
        rethrow;
      }
      final refreshed = await refreshAfterUnauthorized();
      if (refreshed.failureOrNull case final failure?) throw failure;
      final updated = await checkedSession();
      final retried = await request(updated);
      await checkedSession();
      return retried;
    }
    await checkedSession();
    return result;
  }

  void _checkScope(StoredSession stored, SessionState expected) {
    if (stored.accountId != expected.accountId ||
        stored.membershipId != expected.membershipId ||
        stored.communityId != expected.communityId ||
        stored.areaId != expected.areaId ||
        stored.scopeEpoch != expected.scopeEpoch ||
        stored.dataMode != expected.dataMode.wireName ||
        _mapRole(stored.role, stored.areaId) != expected.role) {
      throw AppFailure.conflict(
        code: 'SCOPE_EPOCH_MISMATCH',
        userMessage:
            'Cakupan akun sudah berubah. Masuk ulang untuk melanjutkan.',
      );
    }
    if (stored.mustChangePassword) {
      throw AppFailure.forbidden(code: 'PASSWORD_CHANGE_REQUIRED');
    }
  }

  Future<StoredSession> _refreshOnce() {
    final pending = _refreshInFlight;
    if (pending != null) return pending;
    final attempt = _performRefresh();
    _refreshInFlight = attempt;
    // Only clear our own slot: a newer refresh may already have replaced it.
    // `.ignore()` keeps the derived future from reporting an unhandled error;
    // the original attempt still delivers its failure to the caller.
    attempt.whenComplete(() {
      if (identical(_refreshInFlight, attempt)) _refreshInFlight = null;
    }).ignore();
    return attempt;
  }

  Future<StoredSession> _performRefresh() async {
    // Not a mutation: refreshing must not invalidate itself. It is bound to the
    // generation it started under.
    final generation = _generation;
    final session = await _requireSession();
    final now = DateTime.now().toUtc();
    if (session.refreshExpiresAtUtc.isBefore(now)) {
      _requireCurrent(generation);
      await _commitSession(generation, null);
      throw AppFailure.unauthorized();
    }

    final AuthSession auth;
    try {
      auth = await _api.refresh(refreshToken: session.refreshToken);
    } on AppFailure catch (failure) {
      // Only the session that started this refresh may be invalidated. A stale
      // response from account A must not erase account B's session.
      if (failure.code == 'KEY_REVOKED' || failure.code == 'TOKEN_REUSED') {
        _requireCurrent(generation);
        final revokedGeneration = _beginMutation();
        await _commitSession(revokedGeneration, null);
      }
      rethrow;
    }

    _requireCurrent(generation);

    final refreshed = _toStored(auth, now: DateTime.now().toUtc());
    final sameScope =
        refreshed.accountId == session.accountId &&
        refreshed.communityId == session.communityId &&
        refreshed.membershipId == session.membershipId &&
        refreshed.role == session.role &&
        refreshed.areaId == session.areaId &&
        refreshed.householdId == session.householdId &&
        refreshed.dataMode == session.dataMode &&
        refreshed.scopeEpoch == session.scopeEpoch;
    // A lease belongs to one account, community, and scope epoch. Carrying it
    // across a change would unlock private data that the new scope never granted.
    final next = sameScope
        ? refreshed.copyWith(
            deviceId: session.deviceId,
            keyId: session.keyId,
            leaseId: session.leaseId,
            leaseExpiresAtUtc: session.leaseExpiresAtUtc,
            rosterVersion: session.rosterVersion,
          )
        : refreshed;

    _requireCurrent(generation);
    await _commitSession(generation, next);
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
    required int generation,
  }) async {
    final material = await _deviceKeys.loadOrCreate(
      namespace:
          '${session.dataMode}.${session.communityId}.${session.membershipId}',
    );
    _requireCurrent(generation);
    final requestedAt = _monotonicClock.elapsed;
    final lease = await _api.provisionDevice(
      keyId: material.keyId,
      publicKeyB64: material.publicKeyBase64Url,
      accessToken: session.accessToken,
      label: deviceLabel,
    );
    final receivedAt = _monotonicClock.elapsed;
    final wallAt = DateTime.now().toUtc();
    final verified = await _verifyLease(lease, material, session);
    _requireCurrent(generation);
    if (verified) {
      _captureGrant = (
        lease: lease,
        key: material,
        receivedAt: receivedAt,
        requestDuration: receivedAt - requestedAt,
        localWallAt: wallAt,
      );
    }
    return session.copyWith(
      deviceId: verified ? lease.deviceId : null,
      keyId: verified ? lease.keyId : null,
      leaseId: lease.leaseId,
      leaseExpiresAtUtc: lease.expiresAtUtc,
      rosterVersion: lease.rosterVersion,
    );
  }

  Future<bool> _verifyLease(
    LeaseGrant lease,
    DeviceKeyMaterial material,
    StoredSession session,
  ) async {
    if (lease.keyId != material.keyId ||
        lease.dataMode.wireName != session.dataMode ||
        lease.scopeEpoch != session.scopeEpoch ||
        lease.rosterVersion < 1 ||
        !isValid72hLease(lease.issuedAtUtc, lease.expiresAtUtc)) {
      return false;
    }
    try {
      final bytes = Jaga2Codec.decodeBase64UrlNoPad(lease.claimsB64);
      if (!await Jaga2Codec.verifyLeaseSignature(
        publicKeyBytes: Jaga2Codec.decodeBase64UrlNoPad(
          lease.serverPublicKeyB64,
        ),
        canonicalBodyBytes: bytes,
        signatureBytes: Jaga2Codec.decodeBase64UrlNoPad(lease.signatureB64),
      )) {
        return false;
      }
      final claims = jsonDecode(utf8.decode(bytes));
      if (claims is! Map<String, dynamic>) return false;
      return claims['v'] == 2 &&
          claims['actor_id'] == session.accountId &&
          claims['community_id'] == session.communityId &&
          claims['membership_id'] == session.membershipId &&
          claims['scope_epoch'] == session.scopeEpoch &&
          claims['key_id'] == material.keyId &&
          claims['device_id'] == lease.deviceId &&
          claims['lease_id'] == lease.leaseId &&
          claims['roster_version'] == lease.rosterVersion &&
          claims['server_key_id'] == lease.serverKeyId &&
          claims['issued_at'] is String &&
          claims['expires_at'] is String &&
          DateTime.tryParse(claims['issued_at'] as String) ==
              lease.issuedAtUtc &&
          DateTime.tryParse(claims['expires_at'] as String) ==
              lease.expiresAtUtc;
    } on AppFailure {
      return false;
    } on FormatException {
      return false;
    }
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
