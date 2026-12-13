/// Operational vs isolated drill namespace (PRD v0.5 FR24).
enum AppMode {
  operational('operational'),
  drill('drill');

  const AppMode(this.wireName);
  final String wireName;
}

/// Source data mode; fixture must always display explicit SIMULASI banner.
enum DataMode {
  live('live'),
  fixture('fixture');

  const DataMode(this.wireName);
  final String wireName;
}

/// Server-authoritative roles (PRD v0.5 §4). Guest has no private scope.
enum UserRole {
  guest,
  warga,
  relawan,
  petugasPosko,
  koordinatorRt,
  koordinatorDesa,
}

/// Offline lease trust state (TDD v0.5 §3 & §7).
enum LeaseStatus { none, active, expired, revoked, clockUncertain }

/// Authenticated or guest session state emitted by [JagaRepository.watchSession].
class SessionState {
  const SessionState({
    required this.role,
    required this.dataMode,
    required this.appMode,
    this.accountId,
    this.membershipId,
    this.communityId,
    this.communityLabel,
    this.areaId,
    this.deviceId,
    this.keyId,
    this.leaseId,
    this.scopeEpoch = 0,
    this.mustChangePassword = false,
    this.leaseStatus = LeaseStatus.none,
    this.leaseExpiresAtUtc,
    this.capabilities = const <String>{},
  });

  final UserRole role;
  final DataMode dataMode;
  final AppMode appMode;
  final String? accountId;
  final String? membershipId;
  final String? communityId;
  final String? communityLabel;
  final String? areaId;
  final String? deviceId;
  final String? keyId;
  final String? leaseId;
  final int scopeEpoch;
  final bool mustChangePassword;
  final LeaseStatus leaseStatus;
  final DateTime? leaseExpiresAtUtc;
  final Set<String> capabilities;

  bool get isGuest => role == UserRole.guest;
  bool get isAuthenticated => !isGuest && accountId != null;

  /// Private cache and new offline mutations must fail closed if lease is not active.
  bool get isPrivateScopeLocked =>
      isAuthenticated && leaseStatus != LeaseStatus.active;

  SessionState withAppMode(AppMode mode) => SessionState(
    role: role,
    dataMode: dataMode,
    appMode: mode,
    accountId: accountId,
    membershipId: membershipId,
    communityId: communityId,
    communityLabel: communityLabel,
    areaId: areaId,
    deviceId: deviceId,
    keyId: keyId,
    leaseId: leaseId,
    scopeEpoch: scopeEpoch,
    mustChangePassword: mustChangePassword,
    leaseStatus: leaseStatus,
    leaseExpiresAtUtc: leaseExpiresAtUtc,
    capabilities: capabilities,
  );

  factory SessionState.guest({DataMode dataMode = DataMode.fixture}) =>
      SessionState(
        role: UserRole.guest,
        dataMode: dataMode,
        appMode: AppMode.operational,
      );
}

class BootstrapSnapshot {
  const BootstrapSnapshot({
    required this.session,
    required this.cursor,
    required this.serverTimeUtc,
    required this.dataMode,
  });

  final SessionState session;
  final String cursor;
  final DateTime serverTimeUtc;
  final DataMode dataMode;
}
