import 'session_models.dart';

class AreaView {
  const AreaView({
    required this.id,
    required this.name,
    required this.code,
    this.active = true,
    this.version = 1,
  });

  final String id;
  final String name;
  final String code;
  final bool active;
  final int version;
}

class StaffGrantView {
  const StaffGrantView({
    required this.id,
    required this.membershipId,
    required this.capability,
    required this.mode,
    this.areaId,
    this.areaLabel,
    this.siteId,
    this.siteLabel,
    this.operationId,
    this.expiresAtUtc,
    this.revokedAtUtc,
  });

  final String id;
  final String membershipId;
  final String capability;
  final AppMode mode;
  final String? areaId;
  final String? areaLabel;
  final String? siteId;
  final String? siteLabel;
  final String? operationId;
  final DateTime? expiresAtUtc;
  final DateTime? revokedAtUtc;

  bool isActiveAt(DateTime nowUtc) =>
      revokedAtUtc == null &&
      (expiresAtUtc == null || expiresAtUtc!.isAfter(nowUtc));

  bool get isActive => isActiveAt(DateTime.now().toUtc());

  bool isExpiredAt(DateTime nowUtc) =>
      revokedAtUtc == null &&
      expiresAtUtc != null &&
      !expiresAtUtc!.isAfter(nowUtc);

  bool get isExpired => isExpiredAt(DateTime.now().toUtc());
}

/// Scoped account and membership metadata. Never holds plaintext passwords or
/// cryptographic secrets.
class ManagedAccountView {
  const ManagedAccountView({
    required this.accountId,
    required this.membershipId,
    required this.username,
    required this.role,
    required this.disabled,
    required this.mustChangePassword,
    required this.scopeEpoch,
    this.areaId,
    this.areaLabel,
    this.householdId,
    this.householdCode,
    this.residentId,
    this.residentName,
    this.activeGrants = const <StaffGrantView>[],
  });

  final String accountId;
  final String membershipId;
  final String username;
  final UserRole role;
  final bool disabled;
  final bool mustChangePassword;
  final int scopeEpoch;
  final String? areaId;
  final String? areaLabel;
  final String? householdId;
  final String? householdCode;
  final String? residentId;
  final String? residentName;
  final List<StaffGrantView> activeGrants;
}
