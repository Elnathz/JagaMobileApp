import '../errors/app_failure.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

/// Typed HTTP client for WBS 3.21 / FR39–FR41 Recovery & Lifecycle endpoints:
/// - `GET /api/v1/recovery/cases`, `POST /api/v1/recovery/cases`
/// - `POST /api/v1/recovery/cases/{id}/actions`
/// - `GET /api/v1/recovery/cases/{id}/history`
/// - `GET /api/v1/lifecycle/phase`, `POST /api/v1/lifecycle/phase`
/// - `GET /api/v1/operations/{id}/evaluation`, `POST /api/v1/operations/{id}/evaluation`
class RecoveryApi {
  const RecoveryApi(this._client);

  final ApiClient _client;

  Future<List<RecoveryCaseView>> fetchRecoveryCases({
    required AppMode mode,
    String? sourceOperationId,
    String? status,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final allItems = <RecoveryCaseView>[];
    String? cursor;
    final seenCursors = <String>{};
    while (true) {
      final envelope = await _client.get(
        '/api/v1/recovery/cases',
        query: {
          'mode': mode.wireName,
          if (sourceOperationId != null && sourceOperationId.isNotEmpty)
            'source_operation_id': sourceOperationId,
          if (status != null && status.isNotEmpty) 'status': status,
          'limit': 100,
          if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        },
        accessToken: accessToken,
      );
      WireJson.assertEnvelopeScope(
        envelope,
        expectedDataMode: expectedDataMode,
        expectedScopeEpoch: expectedScopeEpoch,
      );
      final reqId = envelope.requestId;
      final data = WireJson.asMap(envelope.data, requestId: reqId);
      final items = WireJson.asMapList(data['items'], requestId: reqId);
      for (final row in items) {
        allItems.add(
          _toRecoveryCase(
            row,
            expectedMode: mode,
            expectedDataMode: expectedDataMode,
            requestId: reqId,
          ),
        );
      }
      final nextCursor = WireJson.optionalString(
        data,
        'next_cursor',
        requestId: reqId,
      );
      if (nextCursor == null || nextCursor.isEmpty) {
        break;
      }
      if (!seenCursors.add(nextCursor)) {
        throw AppFailure.malformedPayload(requestId: reqId);
      }
      cursor = nextCursor;
    }
    return List<RecoveryCaseView>.unmodifiable(allItems);
  }

  Future<RecoveryCaseView> createRecoveryCase({
    required CreateRecoveryCaseCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.post(
      '/api/v1/recovery/cases',
      body: {
        'mode': command.mode.wireName,
        'source_operation_id': command.sourceOperationId,
        if (command.originalHelpId != null)
          'original_help_id': command.originalHelpId,
        'subject_kind': command.subjectKind,
        'subject_id': command.subjectId,
        'category': command.category,
        if (command.authorityRef != null)
          'authority_ref': command.authorityRef!.trim(),
        if (command.nextReviewAtUtc != null)
          'next_review_at': command.nextReviewAtUtc!.toUtc().toIso8601String(),
        if (command.reason != null) 'reason': command.reason!.trim(),
      },
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toRecoveryCase(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: command.mode,
      expectedDataMode: expectedDataMode,
      requestId: reqId,
    );
  }

  Future<RecoveryCaseView> actOnRecoveryCase({
    required RecoveryCaseActionCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.post(
      '/api/v1/recovery/cases/${command.caseId}/actions',
      body: {
        'expected_version': command.expectedVersion,
        'action': command.action.wireName,
        if (command.assigneeMembershipId != null)
          'assignee_membership_id': command.assigneeMembershipId,
        'reason': command.reason.trim(),
        if (command.evidenceRef != null)
          'evidence_ref': command.evidenceRef!.trim(),
        if (command.nextReviewAtUtc != null)
          'next_review_at': command.nextReviewAtUtc!.toUtc().toIso8601String(),
      },
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toRecoveryCase(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: command.mode,
      expectedDataMode: expectedDataMode,
      requestId: reqId,
    );
  }

  Future<List<RecoveryCaseHistoryEntry>> fetchRecoveryCaseHistory({
    required String caseId,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/recovery/cases/$caseId/history',
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final rows = WireJson.asMapList(envelope.data, requestId: reqId);
    return rows
        .map((row) => _toHistory(row, requestId: reqId))
        .toList(growable: false);
  }

  Future<LifecyclePhaseView> fetchLifecyclePhase({
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/lifecycle/phase',
      query: {'mode': mode.wireName},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toLifecyclePhase(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: mode,
      expectedDataMode: expectedDataMode,
      requestId: reqId,
    );
  }

  Future<LifecyclePhaseView> transitionLifecyclePhase({
    required TransitionPhaseCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.post(
      '/api/v1/lifecycle/phase',
      body: {
        'mode': command.mode.wireName,
        if (command.expectedVersion != null)
          'expected_version': command.expectedVersion,
        'phase': command.phase.wireName,
        'authority_ref': command.authorityRef.trim(),
        'authority_source': command.authoritySource.trim(),
        'authority_issued_at': command.authorityIssuedAtUtc
            .toUtc()
            .toIso8601String(),
        if (command.operationId != null) 'operation_id': command.operationId,
        'reason': command.reason.trim(),
      },
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toLifecyclePhase(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: command.mode,
      expectedDataMode: expectedDataMode,
      requestId: reqId,
    );
  }

  Future<OperationEvaluationView> fetchOperationEvaluation({
    required String operationId,
    required AppMode expectedMode,
    bool external = false,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/operations/$operationId/evaluation',
      query: {if (external) 'external': 'true'},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toEvaluation(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: expectedMode,
      expectedDataMode: expectedDataMode,
      requestId: reqId,
    );
  }

  Future<OperationEvaluationView> createOperationEvaluation({
    required CreateOperationEvaluationCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.post(
      '/api/v1/operations/${command.operationId}/evaluation',
      body: {
        if (command.notes != null) 'notes': command.notes!.trim(),
        'external_suppressed': command.externalSuppressed,
      },
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toEvaluation(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: command.mode,
      expectedDataMode: expectedDataMode,
      requestId: reqId,
    );
  }

  RecoveryCaseView _toRecoveryCase(
    Map<String, dynamic> raw, {
    required AppMode expectedMode,
    required DataMode expectedDataMode,
    String? requestId,
  }) {
    final mode = WireJson.parseAppMode(
      WireJson.requiredString(raw, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (mode != expectedMode) {
      throw AppFailure.conflict(
        code: 'MODE_ISOLATION_VIOLATION',
        userMessage: 'Mode kasus pemulihan tidak cocok dengan sesi saat ini.',
        requestId: requestId,
      );
    }
    return RecoveryCaseView(
      caseId: WireJson.requiredUuid(raw, 'case_id', requestId: requestId),
      mode: mode,
      dataMode: expectedDataMode,
      sourceOperationId: WireJson.requiredUuid(
        raw,
        'source_operation_id',
        requestId: requestId,
      ),
      originalHelpId: WireJson.optionalUuid(
        raw,
        'original_help_id',
        requestId: requestId,
      ),
      subjectKind: WireJson.requiredString(
        raw,
        'subject_kind',
        requestId: requestId,
      ),
      subjectRef: WireJson.requiredString(
        raw,
        'subject_ref',
        requestId: requestId,
      ),
      subjectLabel:
          WireJson.optionalString(raw, 'subject_label', requestId: requestId) ??
          WireJson.requiredString(raw, 'subject_ref', requestId: requestId),
      category: WireJson.requiredString(raw, 'category', requestId: requestId),
      status: RecoveryCaseStatus.fromWireStrict(
        WireJson.requiredString(raw, 'status', requestId: requestId),
      ),
      assigneeRef: WireJson.optionalString(
        raw,
        'assignee_ref',
        requestId: requestId,
      ),
      nextReviewAtUtc: WireJson.optionalRfc3339(
        raw,
        'next_review_at',
        requestId: requestId,
      ),
      version: WireJson.requiredInt(raw, 'version', requestId: requestId),
      createdAtUtc: WireJson.requiredRfc3339(
        raw,
        'created_at',
        requestId: requestId,
      ),
      updatedAtUtc: WireJson.requiredRfc3339(
        raw,
        'updated_at',
        requestId: requestId,
      ),
    );
  }

  RecoveryCaseHistoryEntry _toHistory(
    Map<String, dynamic> raw, {
    String? requestId,
  }) {
    final rawOldStatus = WireJson.optionalString(
      raw,
      'old_status',
      requestId: requestId,
    );
    return RecoveryCaseHistoryEntry(
      id: WireJson.requiredUuid(raw, 'id', requestId: requestId),
      caseId: WireJson.requiredUuid(raw, 'case_id', requestId: requestId),
      action: WireJson.requiredString(raw, 'action', requestId: requestId),
      oldStatus: rawOldStatus == null
          ? null
          : RecoveryCaseStatus.fromWireStrict(rawOldStatus),
      newStatus: RecoveryCaseStatus.fromWireStrict(
        WireJson.requiredString(raw, 'new_status', requestId: requestId),
      ),
      oldVersion: WireJson.optionalInt(
        raw,
        'old_version',
        requestId: requestId,
      ),
      newVersion: WireJson.requiredInt(
        raw,
        'new_version',
        requestId: requestId,
      ),
      reason: WireJson.requiredString(raw, 'reason', requestId: requestId),
      evidenceRef: WireJson.optionalString(
        raw,
        'evidence_ref',
        requestId: requestId,
      ),
      actorLabel:
          WireJson.optionalString(raw, 'actor_label', requestId: requestId) ??
          WireJson.requiredUuid(raw, 'actor_id', requestId: requestId),
      createdAtUtc: WireJson.requiredRfc3339(
        raw,
        'created_at',
        requestId: requestId,
      ),
    );
  }

  LifecyclePhaseView _toLifecyclePhase(
    Map<String, dynamic> raw, {
    required AppMode expectedMode,
    required DataMode expectedDataMode,
    String? requestId,
  }) {
    final mode = WireJson.parseAppMode(
      WireJson.requiredString(raw, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (mode != expectedMode) {
      throw AppFailure.conflict(
        code: 'MODE_ISOLATION_VIOLATION',
        userMessage: 'Mode tahap bencana tidak cocok dengan sesi saat ini.',
        requestId: requestId,
      );
    }
    return LifecyclePhaseView(
      communityId: WireJson.requiredUuid(
        raw,
        'community_id',
        requestId: requestId,
      ),
      mode: mode,
      dataMode: expectedDataMode,
      phase: DisasterPhase.fromWireStrict(
        WireJson.requiredString(raw, 'phase', requestId: requestId),
      ),
      authorityRef: WireJson.optionalString(
        raw,
        'authority_ref',
        requestId: requestId,
      ),
      authoritySource: WireJson.optionalString(
        raw,
        'authority_source',
        requestId: requestId,
      ),
      authorityIssuedAtUtc: WireJson.optionalRfc3339(
        raw,
        'authority_issued_at',
        requestId: requestId,
      ),
      operationId: WireJson.optionalUuid(
        raw,
        'operation_id',
        requestId: requestId,
      ),
      version: WireJson.requiredInt(raw, 'version', requestId: requestId),
      updatedAtUtc: WireJson.optionalRfc3339(
        raw,
        'updated_at',
        requestId: requestId,
      ),
      manualAuthorityOnly: WireJson.requiredBool(
        raw,
        'manual_authority_only',
        requestId: requestId,
      ),
    );
  }

  OperationEvaluationView _toEvaluation(
    Map<String, dynamic> raw, {
    required AppMode expectedMode,
    required DataMode expectedDataMode,
    String? requestId,
  }) {
    final mode = WireJson.parseAppMode(
      WireJson.requiredString(raw, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (mode != expectedMode) {
      throw AppFailure.conflict(
        code: 'MODE_ISOLATION_VIOLATION',
        userMessage: 'Mode evaluasi operasi tidak cocok dengan sesi saat ini.',
        requestId: requestId,
      );
    }
    final metricsRaw = WireJson.asMap(raw['metrics'], requestId: requestId);
    final breakdownRaw = WireJson.asMapList(
      metricsRaw['area_breakdown'],
      requestId: requestId,
    );
    final cells = breakdownRaw
        .map(
          (c) => AreaEvaluationCellView(
            areaLabel: WireJson.requiredString(
              c,
              'area_label',
              requestId: requestId,
            ),
            totalTargets: WireJson.optionalInt(
              c,
              'total_targets',
              requestId: requestId,
            ),
            verifiedShelter: WireJson.optionalInt(
              c,
              'verified_shelter',
              requestId: requestId,
            ),
            verifiedOther: WireJson.optionalInt(
              c,
              'verified_other',
              requestId: requestId,
            ),
            unknown: WireJson.optionalInt(c, 'unknown', requestId: requestId),
            suppressed: WireJson.requiredBool(
              c,
              'suppressed',
              requestId: requestId,
            ),
          ),
        )
        .toList(growable: false);

    return OperationEvaluationView(
      operationId: WireJson.requiredUuid(
        raw,
        'operation_id',
        requestId: requestId,
      ),
      mode: mode,
      dataMode: expectedDataMode,
      operationStatus: WireJson.requiredString(
        raw,
        'operation_status',
        requestId: requestId,
      ),
      snapshotVersion: WireJson.optionalInt(
        raw,
        'snapshot_version',
        requestId: requestId,
      ),
      smallCellSuppressed: WireJson.requiredBool(
        raw,
        'small_cell_suppressed',
        requestId: requestId,
      ),
      externalView: WireJson.requiredBool(
        raw,
        'external_view',
        requestId: requestId,
      ),
      notes: WireJson.optionalString(raw, 'notes', requestId: requestId),
      asOfUtc: WireJson.requiredRfc3339(raw, 'as_of', requestId: requestId),
      disclaimer: WireJson.requiredString(
        raw,
        'disclaimer',
        requestId: requestId,
      ),
      initialTargetsCount: WireJson.requiredInt(
        metricsRaw,
        'initial_targets_count',
        requestId: requestId,
      ),
      activeTargetsCount: WireJson.requiredInt(
        metricsRaw,
        'active_targets_count',
        requestId: requestId,
      ),
      verifiedShelter: WireJson.requiredInt(
        metricsRaw,
        'verified_shelter',
        requestId: requestId,
      ),
      verifiedAssembly: WireJson.requiredInt(
        metricsRaw,
        'verified_assembly',
        requestId: requestId,
      ),
      verifiedDeparted: WireJson.requiredInt(
        metricsRaw,
        'verified_departed',
        requestId: requestId,
      ),
      verifiedElsewhere: WireJson.requiredInt(
        metricsRaw,
        'verified_elsewhere',
        requestId: requestId,
      ),
      verifiedCheckedOut: WireJson.requiredInt(
        metricsRaw,
        'verified_checked_out',
        requestId: requestId,
      ),
      verifiedReturned: WireJson.requiredInt(
        metricsRaw,
        'verified_returned',
        requestId: requestId,
      ),
      reportedUnverified: WireJson.requiredInt(
        metricsRaw,
        'reported_unverified',
        requestId: requestId,
      ),
      unknown: WireJson.requiredInt(
        metricsRaw,
        'unknown',
        requestId: requestId,
      ),
      conflicts: WireJson.requiredInt(
        metricsRaw,
        'conflicts',
        requestId: requestId,
      ),
      unlistedVisitorsUnmatched: WireJson.optionalInt(
        metricsRaw,
        'unlisted_visitors_unmatched',
        requestId: requestId,
      ),
      unmetNeedsOpen: WireJson.requiredInt(
        metricsRaw,
        'unmet_needs_open',
        requestId: requestId,
      ),
      helpRequestsOpen: WireJson.requiredInt(
        metricsRaw,
        'help_requests_open',
        requestId: requestId,
      ),
      recoveryCasesOpen: WireJson.requiredInt(
        metricsRaw,
        'recovery_cases_open',
        requestId: requestId,
      ),
      recoveryCasesResolved: WireJson.requiredInt(
        metricsRaw,
        'recovery_cases_resolved',
        requestId: requestId,
      ),
      recoveryCasesClosed: WireJson.requiredInt(
        metricsRaw,
        'recovery_cases_closed',
        requestId: requestId,
      ),
      areaBreakdown: cells,
    );
  }
}
