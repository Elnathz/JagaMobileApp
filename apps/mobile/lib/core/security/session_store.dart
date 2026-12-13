import 'dart:convert';

import '../errors/app_failure.dart';
import 'device_key_store.dart';

/// Persisted login state.
///
/// Holds identifiers and tokens only. Coordinates, roster, and household data
/// are never written here: the private projections live in Drift and are purged
/// by scope epoch, while the tokens belong in OS-backed secure storage.
class StoredSession {
  const StoredSession({
    required this.accountId,
    required this.role,
    required this.dataMode,
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAtUtc,
    required this.refreshExpiresAtUtc,
    required this.mustChangePassword,
    this.membershipId,
    this.communityId,
    this.areaId,
    this.householdId,
    this.scopeEpoch = 0,
    this.deviceId,
    this.keyId,
    this.leaseId,
    this.leaseExpiresAtUtc,
    this.rosterVersion,
  });

  final String accountId;
  final String role;
  final String dataMode;
  final String accessToken;
  final String refreshToken;
  final DateTime accessExpiresAtUtc;
  final DateTime refreshExpiresAtUtc;
  final bool mustChangePassword;
  final String? membershipId;
  final String? communityId;
  final String? areaId;
  final String? householdId;
  final int scopeEpoch;
  final String? deviceId;
  final String? keyId;
  final String? leaseId;
  final DateTime? leaseExpiresAtUtc;
  final int? rosterVersion;

  StoredSession copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? accessExpiresAtUtc,
    DateTime? refreshExpiresAtUtc,
    bool? mustChangePassword,
    int? scopeEpoch,
    String? deviceId,
    String? keyId,
    String? leaseId,
    DateTime? leaseExpiresAtUtc,
    int? rosterVersion,
  }) {
    return StoredSession(
      accountId: accountId,
      role: role,
      dataMode: dataMode,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      accessExpiresAtUtc: accessExpiresAtUtc ?? this.accessExpiresAtUtc,
      refreshExpiresAtUtc: refreshExpiresAtUtc ?? this.refreshExpiresAtUtc,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      membershipId: membershipId,
      communityId: communityId,
      areaId: areaId,
      householdId: householdId,
      scopeEpoch: scopeEpoch ?? this.scopeEpoch,
      deviceId: deviceId ?? this.deviceId,
      keyId: keyId ?? this.keyId,
      leaseId: leaseId ?? this.leaseId,
      leaseExpiresAtUtc: leaseExpiresAtUtc ?? this.leaseExpiresAtUtc,
      rosterVersion: rosterVersion ?? this.rosterVersion,
    );
  }

  Map<String, Object?> toJson() => {
    'account_id': accountId,
    'role': role,
    'data_mode': dataMode,
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'access_expires_at': accessExpiresAtUtc.toIso8601String(),
    'refresh_expires_at': refreshExpiresAtUtc.toIso8601String(),
    'must_change_password': mustChangePassword,
    'membership_id': membershipId,
    'community_id': communityId,
    'area_id': areaId,
    'household_id': householdId,
    'scope_epoch': scopeEpoch,
    'device_id': deviceId,
    'key_id': keyId,
    'lease_id': leaseId,
    'lease_expires_at': leaseExpiresAtUtc?.toIso8601String(),
    'roster_version': rosterVersion,
  };

  /// Never prints tokens, so a stray log line cannot leak a session.
  @override
  String toString() =>
      'StoredSession(account: $accountId, role: $role, epoch: $scopeEpoch)';
}

/// Reads and writes exactly one session blob through [SecretKeyStore].
///
/// A single key is used so a refresh never leaves a half-written session behind.
class SessionStore {
  SessionStore(this._store);

  static const String storageKey = 'jaga.session.v1';

  final SecretKeyStore _store;

  Future<StoredSession?> read() async {
    final raw = await _store.read(storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('session is not a map');
      return _fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      // Corrupt or downgraded blob: drop it and require a fresh login rather
      // than guessing a partially valid session.
      await _store.delete(storageKey);
      return null;
    }
  }

  Future<void> save(StoredSession session) async {
    await _store.write(storageKey, jsonEncode(session.toJson()));
  }

  Future<void> clear() => _store.delete(storageKey);

  StoredSession _fromJson(Map<String, dynamic> json) {
    return StoredSession(
      accountId: _string(json, 'account_id'),
      role: _string(json, 'role'),
      dataMode: _string(json, 'data_mode'),
      accessToken: _string(json, 'access_token'),
      refreshToken: _string(json, 'refresh_token'),
      accessExpiresAtUtc: _date(json, 'access_expires_at'),
      refreshExpiresAtUtc: _date(json, 'refresh_expires_at'),
      mustChangePassword: json['must_change_password'] == true,
      membershipId: json['membership_id'] as String?,
      communityId: json['community_id'] as String?,
      areaId: json['area_id'] as String?,
      householdId: json['household_id'] as String?,
      scopeEpoch: json['scope_epoch'] is int ? json['scope_epoch'] as int : 0,
      deviceId: json['device_id'] as String?,
      keyId: json['key_id'] as String?,
      leaseId: json['lease_id'] as String?,
      leaseExpiresAtUtc: _dateOrNull(json, 'lease_expires_at'),
      rosterVersion: json['roster_version'] as int?,
    );
  }

  String _string(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.isEmpty) {
      throw const FormatException('missing session field');
    }
    return value;
  }

  DateTime _date(Map<String, dynamic> json, String key) {
    final parsed = _dateOrNull(json, key);
    if (parsed == null) throw const FormatException('missing session date');
    return parsed;
  }

  DateTime? _dateOrNull(Map<String, dynamic> json, String key) {
    final raw = json[key];
    if (raw is! String) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }
}

/// Guard so callers never persist a session with an empty token pair.
void assertSessionPersistable(StoredSession session) {
  if (session.accessToken.isEmpty || session.refreshToken.isEmpty) {
    throw AppFailure.malformedPayload();
  }
}
