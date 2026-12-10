import '../errors/app_failure.dart';
import '../models/models.dart';
import 'api_client.dart';

/// Opaque token pair returned by `POST /auth/login` and `POST /auth/refresh`.
///
/// The server stores only SHA-256 hashes, so these strings are the only copy the
/// device will ever see. They never enter Drift, the outbox, logs, or the QR
/// envelope; persistence is the secure store's job.
class AuthTokens {
  const AuthTokens({
    required this.accessToken,
    required this.accessExpiresInSeconds,
    required this.refreshToken,
    required this.refreshExpiresInSeconds,
  });

  final String accessToken;
  final int accessExpiresInSeconds;
  final String refreshToken;
  final int refreshExpiresInSeconds;

  DateTime accessExpiresAtUtc(DateTime nowUtc) =>
      nowUtc.add(Duration(seconds: accessExpiresInSeconds));

  @override
  String toString() => 'AuthTokens(access: <redacted>, refresh: <redacted>)';
}

/// Server-resolved identity for one login. Role strings stay raw here; mapping
/// to [UserRole] happens in the session layer where scope is validated.
class AuthSession {
  const AuthSession({
    required this.accountId,
    required this.mustChangePassword,
    required this.deviceRegistered,
    required this.tokens,
    required this.dataMode,
    required this.scopeEpoch,
    this.membershipId,
    this.communityId,
    this.role,
    this.areaId,
    this.householdId,
  });

  final String accountId;
  final bool mustChangePassword;
  final bool deviceRegistered;
  final AuthTokens tokens;
  final DataMode dataMode;
  final int scopeEpoch;
  final String? membershipId;
  final String? communityId;
  final String? role;
  final String? areaId;
  final String? householdId;
}

class LeaseGrant {
  const LeaseGrant({
    required this.deviceId,
    required this.keyId,
    required this.leaseId,
    required this.claimsB64,
    required this.signatureB64,
    required this.serverKeyId,
    required this.serverPublicKeyB64,
    required this.issuedAtUtc,
    required this.expiresAtUtc,
    required this.scopeEpoch,
    required this.rosterVersion,
  });

  final String deviceId;
  final String keyId;
  final String leaseId;
  final String claimsB64;
  final String signatureB64;
  final String serverKeyId;
  final String serverPublicKeyB64;
  final DateTime issuedAtUtc;
  final DateTime expiresAtUtc;
  final int scopeEpoch;
  final int rosterVersion;

  @override
  String toString() => 'LeaseGrant(lease: $leaseId, expires: $expiresAtUtc)';
}

class DeviceTrustRoster {
  const DeviceTrustRoster({
    required this.rosterVersion,
    required this.serverKeys,
    required this.devices,
  });

  final int rosterVersion;
  final List<TrustServerKey> serverKeys;
  final List<TrustDevice> devices;
}

class TrustServerKey {
  const TrustServerKey({required this.keyId, required this.publicKeyB64});

  final String keyId;
  final String publicKeyB64;
}

/// One peer device in the trust roster, used to verify QR envelopes offline.
/// `leaseExpiresAtUtc` is required: knowing only the public key cannot tell you
/// whether the sender's lease was still valid when the event was captured.
class TrustDevice {
  const TrustDevice({
    required this.deviceId,
    required this.keyId,
    required this.membershipId,
    required this.accountId,
    required this.role,
    required this.publicKeyB64,
    this.areaId,
    this.label,
    this.leaseId,
    this.leaseExpiresAtUtc,
  });

  final String deviceId;
  final String keyId;
  final String membershipId;
  final String accountId;
  final String role;
  final String publicKeyB64;
  final String? areaId;
  final String? label;
  final String? leaseId;
  final DateTime? leaseExpiresAtUtc;
}

/// Typed reader for the authentication and device endpoints.
class AuthApi {
  const AuthApi(this._client);

  final ApiClient _client;

  Future<AuthSession> login({
    required String username,
    required String password,
    String? deviceLabel,
  }) async {
    final envelope = await _client.post(
      '/api/v1/auth/login',
      body: {
        'username': username,
        'password': password,
        'device_label': ?deviceLabel,
      },
    );
    return _toSession(envelope);
  }

  Future<AuthSession> refresh({required String refreshToken}) async {
    final envelope = await _client.post(
      '/api/v1/auth/refresh',
      body: {'refresh_token': refreshToken},
    );
    return _toSession(envelope);
  }

  /// Returns the server's `must_change_password` after the change. A caller must
  /// treat `true` as "still gated", never as success.
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
    required String accessToken,
  }) async {
    final envelope = await _client.post(
      '/api/v1/auth/change-password',
      body: {'current_password': currentPassword, 'new_password': newPassword},
      accessToken: accessToken,
    );
    return _requiredBool(_asObject(envelope.data), 'must_change_password');
  }

  Future<void> logout({required String accessToken}) async {
    await _client.post(
      '/api/v1/auth/logout',
      body: const {'revoke_device': false},
      accessToken: accessToken,
    );
  }

  Future<LeaseGrant> provisionDevice({
    required String keyId,
    required String publicKeyB64,
    required String accessToken,
    String? label,
  }) async {
    final envelope = await _client.post(
      '/api/v1/devices/provision',
      body: {'key_id': keyId, 'public_key_b64': publicKeyB64, 'label': ?label},
      accessToken: accessToken,
    );
    final data = _asObject(envelope.data);
    final lease = _asObject(data['lease']);
    return LeaseGrant(
      deviceId: _requiredString(data, 'device_id'),
      keyId: _requiredString(data, 'key_id'),
      leaseId: _requiredString(lease, 'lease_id'),
      claimsB64: _requiredString(lease, 'claims_b64'),
      signatureB64: _requiredString(lease, 'signature_b64'),
      serverKeyId: _requiredString(lease, 'server_key_id'),
      serverPublicKeyB64: _requiredString(lease, 'server_public_key_b64'),
      issuedAtUtc: _requiredDate(lease, 'issued_at'),
      expiresAtUtc: _requiredDate(lease, 'expires_at'),
      scopeEpoch: _requiredInt(lease, 'scope_epoch'),
      rosterVersion: _requiredInt(lease, 'roster_version'),
    );
  }

  Future<DeviceTrustRoster> fetchTrust({required String accessToken}) async {
    final envelope = await _client.get(
      '/api/v1/devices/trust',
      accessToken: accessToken,
    );
    final data = _asObject(envelope.data);
    final keys = _asList(data['server_keys'])
        .map(
          (row) => TrustServerKey(
            keyId: _requiredString(row, 'key_id'),
            publicKeyB64: _requiredString(row, 'public_key_b64'),
          ),
        )
        .toList(growable: false);
    final devices = _asList(data['devices'])
        .map(
          (row) => TrustDevice(
            deviceId: _requiredString(row, 'device_id'),
            keyId: _requiredString(row, 'key_id'),
            membershipId: _requiredString(row, 'membership_id'),
            accountId: _requiredString(row, 'account_id'),
            role: _requiredString(row, 'role'),
            publicKeyB64: _requiredString(row, 'public_key_b64'),
            areaId: _optionalString(row, 'area_id'),
            label: _optionalString(row, 'label'),
            leaseId: _optionalString(row, 'lease_id'),
            leaseExpiresAtUtc: _optionalDate(row, 'lease_expires_at'),
          ),
        )
        .toList(growable: false);
    return DeviceTrustRoster(
      rosterVersion: _requiredInt(data, 'roster_version'),
      serverKeys: keys,
      devices: devices,
    );
  }

  /// A 403 `PASSWORD_CHANGE_REQUIRED` is a first-class state, not a generic
  /// denial: callers must route to the password gate instead of locking scope.
  bool isPasswordChangeRequired(AppFailure failure) =>
      failure.kind == AppFailureKind.forbidden &&
      failure.code == 'PASSWORD_CHANGE_REQUIRED';

  AuthSession _toSession(ApiEnvelope envelope) {
    final data = _asObject(envelope.data);
    return AuthSession(
      accountId: _requiredString(data, 'account_id'),
      mustChangePassword: _requiredBool(data, 'must_change_password'),
      deviceRegistered: _requiredBool(data, 'device_registered'),
      dataMode: _toDataMode(envelope.dataMode),
      scopeEpoch: _scopeEpochOf(envelope),
      membershipId: _optionalString(data, 'membership_id'),
      communityId: _optionalString(data, 'community_id'),
      role: _optionalString(data, 'role'),
      areaId: _optionalString(data, 'area_id'),
      householdId: _optionalString(data, 'household_id'),
      tokens: AuthTokens(
        accessToken: _requiredString(data, 'access_token'),
        accessExpiresInSeconds: _requiredInt(data, 'access_expires_in'),
        refreshToken: _requiredString(data, 'refresh_token'),
        refreshExpiresInSeconds: _requiredInt(data, 'refresh_expires_in'),
      ),
    );
  }

  Map<String, dynamic> _asObject(Object? value) {
    if (value is! Map) throw AppFailure.malformedPayload();
    return Map<String, dynamic>.from(value);
  }

  /// The server owns the data mode; the app must never assume fixture or live.
  DataMode _toDataMode(String? wire) {
    switch (wire) {
      case 'live':
        return DataMode.live;
      case 'fixture':
        return DataMode.fixture;
      default:
        throw AppFailure.malformedPayload();
    }
  }

  int _scopeEpochOf(ApiEnvelope envelope) {
    final raw = envelope.meta['scope_epoch'];
    if (raw == null) return 0;
    if (raw is! int) throw AppFailure.malformedPayload();
    return raw;
  }

  List<Map<String, dynamic>> _asList(Object? value) {
    if (value is! List) throw AppFailure.malformedPayload();
    return value.map((row) => _asObject(row)).toList(growable: false);
  }

  String _requiredString(Map<String, dynamic> row, String key) {
    final raw = row[key];
    if (raw is! String || raw.isEmpty) throw AppFailure.malformedPayload();
    return raw;
  }

  String? _optionalString(Map<String, dynamic> row, String key) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is! String) throw AppFailure.malformedPayload();
    return raw;
  }

  int _requiredInt(Map<String, dynamic> row, String key) {
    final raw = row[key];
    if (raw is! int) throw AppFailure.malformedPayload();
    return raw;
  }

  bool _requiredBool(Map<String, dynamic> row, String key) {
    final raw = row[key];
    if (raw is! bool) throw AppFailure.malformedPayload();
    return raw;
  }

  DateTime _requiredDate(Map<String, dynamic> row, String key) {
    final parsed = _optionalDate(row, key);
    if (parsed == null) throw AppFailure.malformedPayload();
    return parsed;
  }

  DateTime? _optionalDate(Map<String, dynamic> row, String key) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is! String) throw AppFailure.malformedPayload();
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) throw AppFailure.malformedPayload();
    return parsed.toUtc();
  }
}
