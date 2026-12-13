import '../errors/app_failure.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

/// Typed HTTP client for WBS 3.13 Governance endpoints:
/// - `/api/v1/reviews` & `/api/v1/reviews/{id}/resolve`
/// - `/api/v1/visitors` & `/api/v1/visitors/{id}/match`
/// - `/api/v1/followups`
/// - `/api/v1/contingency` & `/api/v1/contingency/{id}/map`
class GovernanceApi {
  const GovernanceApi(this._client);

  final ApiClient _client;

  Future<List<ReviewCaseView>> fetchReviews({
    required AppMode mode,
    String? status,
    String? kind,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/reviews',
      query: {
        'mode': mode.wireName,
        if (status != null && status.isNotEmpty) 'status': status,
        if (kind != null && kind.isNotEmpty) 'kind': kind,
        'limit': 100,
      },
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
        .map((row) => _toReview(row, expectedMode: mode, requestId: reqId))
        .toList(growable: false);
  }

  Future<ReviewCaseView> resolveReview({
    required ResolveReviewCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final body = <String, Object?>{
      'disposition': command.disposition.trim(),
      'reason': command.reason.trim(),
      if (command.selectedEvidenceIds.length == 1)
        'selected_evidence_id': command.selectedEvidenceIds.first,
      if (command.selectedEvidenceIds.isNotEmpty)
        'selected_evidence_ids': command.selectedEvidenceIds,
      if (command.operationId != null) 'operation_id': command.operationId,
      if (command.version != null) 'version': command.version,
    };
    final envelope = await _client.post(
      '/api/v1/reviews/${command.reviewId}/resolve',
      body: body,
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toReview(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: command.mode,
      requestId: reqId,
    );
  }

  Future<List<VisitorView>> fetchVisitors({
    required AppMode mode,
    String? operationId,
    String? siteId,
    String? status,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/visitors',
      query: {
        'mode': mode.wireName,
        if (operationId != null && operationId.isNotEmpty)
          'operation_id': operationId,
        if (siteId != null && siteId.isNotEmpty) 'site_id': siteId,
        if (status != null && status.isNotEmpty) 'status': status,
        'limit': 100,
      },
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
        .map((row) => _toVisitor(row, requestId: reqId))
        .toList(growable: false);
  }

  Future<VisitorMatchResult> matchVisitor({
    required MatchVisitorCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final body = <String, Object?>{
      'decision': command.decision.wireName,
      'reason': command.reason.trim(),
      if (command.residentId != null) 'resident_id': command.residentId,
      if (command.amendIntoOperation) 'amend_into_operation': true,
      if (command.expectedOperationVersion != null)
        'expected_operation_version': command.expectedOperationVersion,
    };
    final envelope = await _client.post(
      '/api/v1/visitors/${command.visitorId}/match',
      body: body,
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final decisionWire = WireJson.requiredString(
      data,
      'decision',
      requestId: reqId,
    );
    final decision =
        VisitorMatchDecision.values
            .where((d) => d.wireName == decisionWire)
            .firstOrNull ??
        command.decision;
    return VisitorMatchResult(
      id: WireJson.requiredUuid(data, 'id', requestId: reqId),
      visitorId: WireJson.requiredUuid(data, 'visitor_id', requestId: reqId),
      status: WireJson.requiredString(data, 'status', requestId: reqId),
      decision: decision,
      residentId: WireJson.optionalUuid(data, 'resident_id', requestId: reqId),
      targetAmendmentId: WireJson.optionalUuid(
        data,
        'target_amendment_id',
        requestId: reqId,
      ),
      reason: WireJson.requiredString(data, 'reason', requestId: reqId),
      decidedAtUtc: WireJson.requiredRfc3339(
        data,
        'decided_at',
        requestId: reqId,
      ),
    );
  }

  Future<List<FollowupCaseView>> fetchFollowups({
    required AppMode mode,
    String? status,
    String? reasonKind,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/followups',
      query: {
        'mode': mode.wireName,
        if (status != null && status.isNotEmpty) 'status': status,
        if (reasonKind != null && reasonKind.isNotEmpty)
          'reason_kind': reasonKind,
        'limit': 100,
      },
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
        .map((row) => _toFollowup(row, expectedMode: mode, requestId: reqId))
        .toList(growable: false);
  }

  Future<List<ContingencyJournalView>> fetchContingencyJournals({
    required AppMode mode,
    String? status,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/contingency',
      query: {
        'mode': mode.wireName,
        if (status != null && status.isNotEmpty) 'status': status,
        'limit': 100,
      },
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
        .map((row) => _toJournal(row, expectedMode: mode, requestId: reqId))
        .toList(growable: false);
  }

  Future<ContingencyJournalView> mapContingencyJournal({
    required MapContingencyCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.post(
      '/api/v1/contingency/${command.journalId}/map',
      body: {
        'operation_id': command.operationId,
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
    return _toJournal(
      WireJson.asMap(envelope.data, requestId: reqId),
      expectedMode: command.mode,
      requestId: reqId,
    );
  }

  ReviewCaseView _toReview(
    Map<String, dynamic> row, {
    required AppMode expectedMode,
    required String requestId,
  }) {
    final rowMode = WireJson.parseAppMode(
      WireJson.requiredString(row, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (rowMode != expectedMode) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final evidenceRows = row['evidence'] == null
        ? const <Map<String, dynamic>>[]
        : WireJson.asMapList(row['evidence'], requestId: requestId);
    final evidence = evidenceRows
        .map(
          (e) => ReviewEvidenceView(
            reviewId: WireJson.requiredUuid(
              e,
              'review_id',
              requestId: requestId,
            ),
            evidenceKind: WireJson.requiredString(
              e,
              'evidence_kind',
              requestId: requestId,
            ),
            evidenceId: WireJson.requiredUuid(
              e,
              'evidence_id',
              requestId: requestId,
            ),
            selected: WireJson.requiredBool(
              e,
              'selected',
              requestId: requestId,
            ),
          ),
        )
        .toList(growable: false);

    return ReviewCaseView(
      id: WireJson.requiredUuid(row, 'id', requestId: requestId),
      communityId: WireJson.requiredUuid(
        row,
        'community_id',
        requestId: requestId,
      ),
      mode: rowMode,
      kind: WireJson.requiredString(row, 'kind', requestId: requestId),
      subjectKind: WireJson.requiredString(
        row,
        'subject_kind',
        requestId: requestId,
      ),
      subjectId: WireJson.requiredUuid(row, 'subject_id', requestId: requestId),
      expectedVersion: WireJson.optionalInt(
        row,
        'expected_version',
        requestId: requestId,
      ),
      status: WireJson.requiredString(row, 'status', requestId: requestId),
      assignedReviewerId: WireJson.optionalUuid(
        row,
        'assigned_reviewer_id',
        requestId: requestId,
      ),
      disposition: WireJson.optionalString(
        row,
        'disposition',
        requestId: requestId,
      ),
      dispositionReason: WireJson.optionalString(
        row,
        'disposition_reason',
        requestId: requestId,
      ),
      correctionEventId: WireJson.optionalUuid(
        row,
        'correction_event_id',
        requestId: requestId,
      ),
      version: WireJson.requiredInt(row, 'version', requestId: requestId),
      createdAtUtc: WireJson.requiredRfc3339(
        row,
        'created_at',
        requestId: requestId,
      ),
      resolvedAtUtc: WireJson.optionalRfc3339(
        row,
        'resolved_at',
        requestId: requestId,
      ),
      evidence: evidence,
    );
  }

  VisitorView _toVisitor(
    Map<String, dynamic> row, {
    required String requestId,
  }) => VisitorView(
    id: WireJson.requiredUuid(row, 'id', requestId: requestId),
    communityId: WireJson.requiredUuid(
      row,
      'community_id',
      requestId: requestId,
    ),
    operationId: WireJson.optionalUuid(
      row,
      'operation_id',
      requestId: requestId,
    ),
    journalId: WireJson.optionalUuid(row, 'journal_id', requestId: requestId),
    siteId: WireJson.requiredUuid(row, 'site_id', requestId: requestId),
    minimalLabel: WireJson.requiredString(
      row,
      'minimal_label',
      requestId: requestId,
    ),
    observationCode: WireJson.requiredString(
      row,
      'observation_code',
      requestId: requestId,
    ),
    observerId: WireJson.requiredUuid(row, 'observer_id', requestId: requestId),
    eventId: WireJson.optionalUuid(row, 'event_id', requestId: requestId),
    observedAtUtc: WireJson.requiredRfc3339(
      row,
      'observed_at',
      requestId: requestId,
    ),
    status: WireJson.requiredString(row, 'status', requestId: requestId),
  );

  FollowupCaseView _toFollowup(
    Map<String, dynamic> row, {
    required AppMode expectedMode,
    required String requestId,
  }) {
    final rowMode = WireJson.parseAppMode(
      WireJson.requiredString(row, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (rowMode != expectedMode) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return FollowupCaseView(
      id: WireJson.requiredUuid(row, 'id', requestId: requestId),
      communityId: WireJson.requiredUuid(
        row,
        'community_id',
        requestId: requestId,
      ),
      mode: rowMode,
      contextId: WireJson.requiredUuid(row, 'context_id', requestId: requestId),
      subjectKind: WireJson.requiredString(
        row,
        'subject_kind',
        requestId: requestId,
      ),
      subjectId: WireJson.requiredUuid(row, 'subject_id', requestId: requestId),
      reasonKind: WireJson.requiredString(
        row,
        'reason_kind',
        requestId: requestId,
      ),
      status: WireJson.requiredString(row, 'status', requestId: requestId),
      picMembershipId: WireJson.optionalUuid(
        row,
        'pic_membership_id',
        requestId: requestId,
      ),
      dueAtUtc: WireJson.optionalRfc3339(row, 'due_at', requestId: requestId),
      taskId: WireJson.optionalUuid(row, 'task_id', requestId: requestId),
      closeReason: WireJson.optionalString(
        row,
        'close_reason',
        requestId: requestId,
      ),
      version: WireJson.requiredInt(row, 'version', requestId: requestId),
      createdAtUtc: WireJson.requiredRfc3339(
        row,
        'created_at',
        requestId: requestId,
      ),
    );
  }

  ContingencyJournalView _toJournal(
    Map<String, dynamic> row, {
    required AppMode expectedMode,
    required String requestId,
  }) {
    final rowMode = WireJson.parseAppMode(
      WireJson.requiredString(row, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (rowMode != expectedMode) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    JournalMappingView? mapping;
    final rawMap = row['mapping'];
    if (rawMap != null) {
      final map = WireJson.asMap(rawMap, requestId: requestId);
      mapping = JournalMappingView(
        id: WireJson.requiredUuid(map, 'id', requestId: requestId),
        operationId: WireJson.requiredUuid(
          map,
          'operation_id',
          requestId: requestId,
        ),
        approvedBy: WireJson.requiredUuid(
          map,
          'approved_by',
          requestId: requestId,
        ),
        reason: WireJson.requiredString(map, 'reason', requestId: requestId),
        approvedAtUtc: WireJson.requiredRfc3339(
          map,
          'approved_at',
          requestId: requestId,
        ),
      );
    }
    return ContingencyJournalView(
      id: WireJson.requiredUuid(row, 'id', requestId: requestId),
      communityId: WireJson.requiredUuid(
        row,
        'community_id',
        requestId: requestId,
      ),
      mode: rowMode,
      authorityRef: WireJson.requiredString(
        row,
        'authority_ref',
        requestId: requestId,
      ),
      authoritySource: WireJson.requiredString(
        row,
        'authority_source',
        requestId: requestId,
      ),
      authorityObservedAtUtc: WireJson.requiredRfc3339(
        row,
        'authority_observed_at',
        requestId: requestId,
      ),
      actorId: WireJson.requiredUuid(row, 'actor_id', requestId: requestId),
      status: WireJson.requiredString(row, 'status', requestId: requestId),
      createdAtUtc: WireJson.requiredRfc3339(
        row,
        'created_at',
        requestId: requestId,
      ),
      mapping: mapping,
    );
  }
}
