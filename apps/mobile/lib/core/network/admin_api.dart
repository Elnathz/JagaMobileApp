import '../errors/app_failure.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

/// Typed HTTP client for online-only coordinator & staff administrative
/// endpoints (`/api/v1/accounts`, `/api/v1/cycles/*`, `/api/v1/operations/*`,
/// `/api/v1/tasks/*`, `/api/v1/help-requests/*`, `/api/v1/areas`,
/// `/api/v1/households`, `/api/v1/residents/*`, `/api/v1/grants/*`,
/// `/api/v1/devices/{id}/revoke`).
class AdminApi {
  const AdminApi(this._client);

  final ApiClient _client;

  Future<List<ManagedAccountView>> fetchAccounts({
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/accounts',
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final rows = WireJson.asMapList(envelope.data, requestId: reqId);
    return rows.map((row) => _toAccount(row, reqId)).toList(growable: false);
  }

  Future<AdminResult> executeAdmin({
    required AdminCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final p = command.payload;
    final headers = <String, String>{
      if (command.idempotencyKey.trim().isNotEmpty)
        'Idempotency-Key': command.idempotencyKey.trim(),
    };

    switch (command.action) {
      case 'OPEN_CYCLE':
        final env = await _client.post(
          '/api/v1/cycles',
          body: <String, Object?>{
            'report_version_id': p['report_version_id'],
            if (p['mode'] != null) 'mode': p['mode'],
            if (p['local_note'] != null) 'local_note': p['local_note'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'SUPERSEDE_CYCLE':
        final id = _reqStr(p, 'cycle_id');
        final env = await _client.post(
          '/api/v1/cycles/$id/supersede',
          body: <String, Object?>{
            'expected_version': command.expectedVersion ?? 1,
            'report_version_id': p['report_version_id'],
            if (p['local_note'] != null) 'local_note': p['local_note'],
            if (p['reason'] != null) 'reason': p['reason'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'CLOSE_CYCLE':
        final id = _reqStr(p, 'cycle_id');
        final reason = (p['reason'] as String?)?.trim();
        final env = await _client.post(
          '/api/v1/cycles/$id/close',
          body: <String, Object?>{
            'expected_version': command.expectedVersion ?? 1,
            'reason': (reason == null || reason.isEmpty)
                ? 'Ditutup oleh koordinator via aplikasi'
                : reason,
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'OPEN_OPERATION':
        final targetIds = (p['target_person_ids'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(growable: false);
        final createEnv = await _client.post(
          '/api/v1/operations',
          body: <String, Object?>{
            if (p['mode'] != null) 'mode': p['mode'],
            'volcano_id': p['volcano_id'],
            'authority_ref': p['authority_ref'],
            'authority_source': p['authority_source'],
            'authority_issued_at':
                p['authority_issued_at'] ??
                DateTime.now().toUtc().toIso8601String(),
            'target_person_ids': targetIds,
            if (p['site_ids'] != null) 'site_ids': p['site_ids'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        WireJson.assertEnvelopeScope(
          createEnv,
          expectedDataMode: expectedDataMode,
          expectedScopeEpoch: expectedScopeEpoch,
        );
        final created = WireJson.asMap(
          createEnv.data,
          requestId: createEnv.requestId,
        );
        final opId = WireJson.requiredUuid(
          created,
          'id',
          requestId: createEnv.requestId,
        );
        final createdStatus = (created['status'] as String? ?? '')
            .toUpperCase();
        if (createdStatus == 'DRAFT') {
          final openEnv = await _client.post(
            '/api/v1/operations/$opId/open',
            body: <String, Object?>{
              'expected_version': (created['version'] as num?)?.toInt() ?? 1,
              'reason': 'Pembukaan operasi sesuai arahan resmi',
            },
            accessToken: accessToken,
            headers: headers,
          );
          return _adminResult(openEnv, expectedDataMode, expectedScopeEpoch);
        }
        return _adminResult(createEnv, expectedDataMode, expectedScopeEpoch);

      case 'CLOSE_OPERATION':
        final id = _reqStr(p, 'operation_id');
        final ref = (p['authority_ref'] as String? ?? '').trim();
        final source = (p['authority_source'] as String? ?? '').trim();
        final reasonText = [
          if (ref.isNotEmpty) ref,
          if (source.isNotEmpty) source,
        ].join(' - ');
        final env = await _client.post(
          '/api/v1/operations/$id/close',
          body: <String, Object?>{
            'expected_version': command.expectedVersion ?? 1,
            'reason': reasonText.isEmpty
                ? 'Penutupan operasi sesuai arahan resmi'
                : reasonText,
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'ASSIGN_TASK':
        final env = await _client.post(
          '/api/v1/tasks',
          body: <String, Object?>{
            if (p['mode'] != null) 'mode': p['mode'],
            'kind': p['kind'],
            if (p['request_id'] != null) 'request_id': p['request_id'],
            'subject_kind': p['subject_kind'],
            if (p['household_id'] != null) 'household_id': p['household_id'],
            if (p['resident_id'] != null) 'resident_id': p['resident_id'],
            if (p['cycle_id'] != null) 'cycle_id': p['cycle_id'],
            if (p['operation_id'] != null) 'operation_id': p['operation_id'],
            'assignee_membership_id': p['assignee_membership_id'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'RESOLVE_REQUEST':
        final id = _reqStr(p, 'request_id');
        final env = await _client.post(
          '/api/v1/help-requests/$id/resolve',
          body: <String, Object?>{
            'expected_version': command.expectedVersion ?? 1,
            'status': p['status'],
            'reason': p['reason'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'REVIEW_TASK':
        final id = _reqStr(p, 'task_id');
        final env = await _client.post(
          '/api/v1/tasks/$id/review',
          body: <String, Object?>{
            'expected_version': command.expectedVersion ?? 1,
            'resolve_request': p['resolve_request'] == true,
            if (p['reason'] != null) 'reason': p['reason'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'MANAGE_ROSTER':
        final residentId = _reqStr(p, 'resident_id');
        final envelope = await _client.post(
          '/api/v1/residents/$residentId/profile',
          body: <String, Object?>{
            'expected_version': command.expectedVersion,
            'mode': p['mode'],
            'display_name': _reqStr(p, 'display_name'),
            'age_band': p['age_band'] == '' ? null : p['age_band'],
            'need_codes': p['need_codes'],
            'mark_assessed': p['mark_assessed'],
            'priority_override_band': switch (p['priority_override_band']) {
              'urgentReview' => 'URGENT_REVIEW',
              'assistancePriority' => 'ASSISTANCE_PRIORITY',
              'followUp' => 'FOLLOW_UP',
              'routine' => 'ROUTINE',
              'unassessed' => 'UNASSESSED',
              _ => null,
            },
            'priority_override_reason': p['priority_override_reason'],
            'priority_override_expiry_hours':
                p['priority_override_expiry_hours'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(envelope, expectedDataMode, expectedScopeEpoch);

      case 'CREATE_AREA':
        final env = await _client.post(
          '/api/v1/areas',
          body: <String, Object?>{
            'kind': 'RT',
            'label': p['name'] ?? p['code'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'CREATE_HOUSEHOLD':
        final env = await _client.post(
          '/api/v1/households',
          body: <String, Object?>{
            'area_id': p['area_id'],
            'local_code': p['local_code'],
            if (p['roster_source'] != null) 'roster_source': p['roster_source'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'CREATE_RESIDENT':
        final env = await _client.post(
          '/api/v1/residents',
          body: <String, Object?>{
            'household_id': p['household_id'],
            'display_name': p['display_name'],
            if (p['age_band'] != null) 'age_band': p['age_band'],
            if (p['assessed_source'] != null)
              'assessed_source': p['assessed_source'],
            'mark_assessed': p['mark_assessed'] == true,
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      case 'CREATE_ACCOUNT':
        final env = await _client.post(
          '/api/v1/accounts',
          body: <String, Object?>{
            'username': p['username'],
            'initial_password': p['initial_password'],
            'role': p['role'],
            if (p['area_id'] != null) 'area_id': p['area_id'],
            if (p['household_id'] != null) 'household_id': p['household_id'],
            if (p['resident_id'] != null) 'resident_id': p['resident_id'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(
          env,
          expectedDataMode,
          expectedScopeEpoch,
          idKey: 'account_id',
        );

      case 'RESET_ACCOUNT_PASSWORD':
        final id = _reqStr(p, 'account_id');
        final env = await _client.post(
          '/api/v1/accounts/$id/reset',
          body: <String, Object?>{
            'temporary_password': p['temporary_password'],
            if (p['reason'] != null) 'reason': p['reason'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(
          env,
          expectedDataMode,
          expectedScopeEpoch,
          idKey: 'account_id',
          versionKey: 'new_scope_epoch',
        );

      case 'DISABLE_ACCOUNT':
        final id = _reqStr(p, 'account_id');
        final env = await _client.post(
          '/api/v1/accounts/$id/disable',
          body: <String, Object?>{
            if (p['reason'] != null) 'reason': p['reason'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(
          env,
          expectedDataMode,
          expectedScopeEpoch,
          idKey: 'account_id',
          versionKey: 'new_scope_epoch',
        );

      case 'ISSUE_GRANT':
        final env = await _client.post(
          '/api/v1/grants',
          body: <String, Object?>{
            'membership_id': p['membership_id'],
            'capability': p['capability'],
            if (p['mode'] != null) 'mode': p['mode'],
            if (p['area_id'] != null) 'area_id': p['area_id'],
            if (p['site_id'] != null) 'site_id': p['site_id'],
            if (p['operation_id'] != null) 'operation_id': p['operation_id'],
            if (p['expires_at'] != null) 'expires_at': p['expires_at'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(
          env,
          expectedDataMode,
          expectedScopeEpoch,
          idKey: 'grant_id',
          versionKey: 'new_scope_epoch',
        );

      case 'REVOKE_GRANT':
        final id = _reqStr(p, 'grant_id');
        final env = await _client.post(
          '/api/v1/grants/$id/revoke',
          body: <String, Object?>{
            if (p['reason'] != null) 'reason': p['reason'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(
          env,
          expectedDataMode,
          expectedScopeEpoch,
          idKey: 'grant_id',
          versionKey: 'new_scope_epoch',
        );

      case 'REVOKE_DEVICE':
        final id = _reqStr(p, 'device_id');
        final env = await _client.post(
          '/api/v1/devices/$id/revoke',
          body: <String, Object?>{
            if (p['reason'] != null) 'reason': p['reason'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(
          env,
          expectedDataMode,
          expectedScopeEpoch,
          idKey: 'device_id',
          versionKey: 'new_scope_epoch',
        );

      case 'CREATE_SITE':
        final env = await _client.post(
          '/api/v1/sites',
          body: <String, Object?>{
            'kind': _reqStr(p, 'kind'),
            'label': _reqStr(p, 'label'),
            if (p['state'] != null) 'state': p['state'],
            if (p['capacity'] != null) 'capacity': p['capacity'],
            if (p['latitude'] != null) 'latitude': p['latitude'],
            if (p['longitude'] != null) 'longitude': p['longitude'],
            if (p['coords_verified'] != null)
              'coords_verified': p['coords_verified'],
            if (p['public_visible'] != null)
              'public_visible': p['public_visible'],
            if (p['source'] != null) 'source': p['source'],
          },
          accessToken: accessToken,
          headers: headers,
        );
        return _adminResult(env, expectedDataMode, expectedScopeEpoch);

      default:
        throw AppFailure(
          kind: AppFailureKind.unavailable,
          code: 'UNSUPPORTED_ADMIN_ACTION',
          userMessage: 'Aksi ${command.action} belum tersedia di server.',
        );
    }
  }

  String _reqStr(Map<String, dynamic> p, String key) {
    final val = (p[key] as String?)?.trim() ?? '';
    if (val.isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Field $key wajib diisi.',
      );
    }
    return val;
  }

  AdminResult _adminResult(
    ApiEnvelope envelope,
    DataMode expectedDataMode,
    int? expectedScopeEpoch, {
    String idKey = 'id',
    String versionKey = 'version',
    String? fallbackResourceId,
    int fallbackVersion = 1,
  }) {
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final data = envelope.data is Map<String, dynamic>
        ? envelope.data as Map<String, dynamic>
        : const <String, dynamic>{};
    final resourceId =
        (data[idKey] as String?) ??
        (data['id'] as String?) ??
        fallbackResourceId ??
        '';
    final version =
        (data[versionKey] as num?)?.toInt() ??
        (data['version'] as num?)?.toInt() ??
        fallbackVersion;
    return AdminResult(
      resourceId: resourceId,
      version: version,
      requestId: reqId,
    );
  }

  ManagedAccountView _toAccount(Map<String, dynamic> row, String reqId) {
    final roleWire = WireJson.requiredString(row, 'role', requestId: reqId);
    final areaId = WireJson.optionalUuid(row, 'area_id', requestId: reqId);
    final rawGrants = row['active_grants'];
    final grants = <StaffGrantView>[];
    if (rawGrants is List) {
      for (final raw in rawGrants) {
        final g = WireJson.asMap(raw, requestId: reqId);
        grants.add(
          StaffGrantView(
            id: WireJson.requiredUuid(g, 'id', requestId: reqId),
            membershipId: WireJson.requiredUuid(
              g,
              'membership_id',
              requestId: reqId,
            ),
            capability: WireJson.requiredString(
              g,
              'capability',
              requestId: reqId,
            ),
            mode: (g['mode'] as String?) == 'drill'
                ? AppMode.drill
                : AppMode.operational,
            areaId: WireJson.optionalUuid(g, 'area_id', requestId: reqId),
            areaLabel: WireJson.optionalString(
              g,
              'area_label',
              requestId: reqId,
            ),
            siteId: WireJson.optionalUuid(g, 'site_id', requestId: reqId),
            siteLabel: WireJson.optionalString(
              g,
              'site_label',
              requestId: reqId,
            ),
            operationId: WireJson.optionalUuid(
              g,
              'operation_id',
              requestId: reqId,
            ),
            expiresAtUtc: WireJson.optionalRfc3339(
              g,
              'expires_at',
              requestId: reqId,
            ),
            revokedAtUtc: WireJson.optionalRfc3339(
              g,
              'revoked_at',
              requestId: reqId,
            ),
          ),
        );
      }
    }

    final hasSiteGrant = grants.any(
      (g) => g.isActive && g.capability == 'manage_sites',
    );
    final role = switch (roleWire) {
      'coordinator' =>
        areaId == null ? UserRole.koordinatorDesa : UserRole.koordinatorRt,
      'volunteer' => hasSiteGrant ? UserRole.petugasPosko : UserRole.relawan,
      'resident' => UserRole.warga,
      _ => UserRole.guest,
    };

    return ManagedAccountView(
      accountId: WireJson.requiredUuid(row, 'account_id', requestId: reqId),
      membershipId: WireJson.requiredUuid(
        row,
        'membership_id',
        requestId: reqId,
      ),
      username: WireJson.requiredString(row, 'username', requestId: reqId),
      role: role,
      disabled: row['disabled'] == true,
      mustChangePassword: row['must_change_password'] == true,
      scopeEpoch: (row['scope_epoch'] as num?)?.toInt() ?? 1,
      areaId: areaId,
      areaLabel: WireJson.optionalString(row, 'area_label', requestId: reqId),
      householdId: WireJson.optionalUuid(row, 'household_id', requestId: reqId),
      householdCode: WireJson.optionalString(
        row,
        'household_code',
        requestId: reqId,
      ),
      residentId: WireJson.optionalUuid(row, 'resident_id', requestId: reqId),
      residentName: WireJson.optionalString(
        row,
        'resident_name',
        requestId: reqId,
      ),
      activeGrants: List<StaffGrantView>.unmodifiable(grants),
    );
  }
}
