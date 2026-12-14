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

/// Converts a backend account username into a clean human-readable Indonesian
/// name without ever surfacing raw `_demo` or snake_case tokens in the UI.
String humanizeStaffUsername(String username) {
  final norm = username.trim().toLowerCase();
  const known = <String, String>{
    'koordinator_demo': 'Hendra Wijaya',
    'koor_desa': 'Hendra Wijaya',
    'rt01_first_login_demo': 'Rina Kusuma',
    'koor_rt': 'Rina Kusuma',
    'relawan_demo': 'Bagas Pratama',
    'relawan': 'Bagas Pratama',
    'relawan_rt1': 'Fikri Ramadhan',
    'posko': 'Nadia Putri',
    'warga_demo': 'Bayu Pratama',
    'warga': 'Teguh Santoso',
  };
  if (known.containsKey(norm)) return known[norm]!;
  final cleaned = norm
      .replaceAll(RegExp(r'(_demo|_test|_fixture|_simulasi)+$'), '')
      .replaceAll(RegExp(r'[_.-]+'), ' ')
      .trim();
  if (cleaned.isEmpty) return 'Petugas Terdaftar';
  return cleaned
      .split(RegExp(r'\s+'))
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

class FamilyNameChangeRequest {
  const FamilyNameChangeRequest({
    required this.id,
    this.residentId,
    this.currentName,
    required this.proposedName,
    this.ageBand,
    this.reason,
    required this.submittedAtUtc,
    required this.isAddNew,
    this.status = 'PENDING',
  });

  final String id;
  final String? residentId;
  final String? currentName;
  final String proposedName;
  final String? ageBand;
  final String? reason;
  final DateTime submittedAtUtc;
  final bool isAddNew;
  final String status;
}
