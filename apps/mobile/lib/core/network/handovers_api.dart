import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

/// Typed HTTP client for `/api/v1/handovers` and `/api/v1/handovers/{id}/ack`.
class HandoversApi {
  const HandoversApi(this._client);

  final ApiClient _client;

  Future<List<HandoverRecipientView>> fetchHandoverRecipients({
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/handovers/recipients',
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
        .map((row) {
          final roleKind = WireJson.requiredString(
            row,
            'role_kind',
            requestId: reqId,
          );
          final role = switch (roleKind) {
            'koordinator_desa' => UserRole.koordinatorDesa,
            'koordinator_rt' => UserRole.koordinatorRt,
            'petugas_posko' => UserRole.petugasPosko,
            _ => UserRole.relawan,
          };
          return HandoverRecipientView(
            accountId: WireJson.requiredUuid(
              row,
              'account_id',
              requestId: reqId,
            ),
            username: WireJson.requiredString(
              row,
              'username',
              requestId: reqId,
            ),
            role: role,
            areaId: WireJson.optionalUuid(row, 'area_id', requestId: reqId),
            areaLabel: WireJson.requiredString(
              row,
              'area_label',
              requestId: reqId,
            ),
          );
        })
        .toList(growable: false);
  }

  Future<List<HandoverRecordView>> fetchHandovers({
    required AppMode mode,
    String? status,
    String? operationId,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/handovers',
      query: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (operationId != null && operationId.isNotEmpty)
          'operation_id': operationId,
        'limit': 50,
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
        .map((row) => _toHandover(row, mode: mode, requestId: reqId))
        .toList(growable: false);
  }

  Future<HandoverRecordView> createHandover({
    required CreateHandoverCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final body = <String, Object?>{
      if (command.operationId != null) 'operation_id': command.operationId,
      if (command.siteId != null) 'site_id': command.siteId,
      'incoming_actor_id': command.incomingActorId,
      'pending_manifest': [
        for (final item in command.pendingManifestItems)
          {
            'kind': item.kind,
            'id': item.id,
            if (item.note != null && item.note!.trim().isNotEmpty)
              'note': item.note!.trim(),
          },
      ],
      'unresolved_case_ids': command.unresolvedCaseIds,
    };
    final envelope = await _client.post(
      '/api/v1/handovers',
      body: body,
      accessToken: accessToken,
      headers: {
        if (command.idempotencyKey.trim().isNotEmpty)
          'Idempotency-Key': command.idempotencyKey.trim(),
      },
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toHandover(
      WireJson.asMap(envelope.data, requestId: reqId),
      mode: command.mode,
      requestId: reqId,
      kindOverride: command.kind,
      incomingRoleLabelOverride: command.incomingRoleLabel,
      siteOrAreaLabelOverride: command.siteOrAreaLabel,
      requiresDeviceRevokeOverride: command.requiresDeviceRevoke,
      noteOverride: command.note,
    );
  }

  Future<HandoverRecordView> acknowledgeHandover({
    required AckHandoverCommand command,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final body = <String, Object?>{
      if (command.status != null && command.status!.trim().isNotEmpty)
        'status': command.status!.trim(),
      if (command.reason != null && command.reason!.trim().isNotEmpty)
        'reason': command.reason!.trim(),
    };
    final envelope = await _client.post(
      '/api/v1/handovers/${command.handoverId}/ack',
      body: body,
      accessToken: accessToken,
      headers: {
        if (command.idempotencyKey.trim().isNotEmpty)
          'Idempotency-Key': command.idempotencyKey.trim(),
      },
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    return _toHandover(
      WireJson.asMap(envelope.data, requestId: reqId),
      mode: command.mode,
      requestId: reqId,
    );
  }

  HandoverRecordView _toHandover(
    Map<String, dynamic> row, {
    required AppMode mode,
    required String requestId,
    HandoverKind? kindOverride,
    String? incomingRoleLabelOverride,
    String? siteOrAreaLabelOverride,
    bool? requiresDeviceRevokeOverride,
    String? noteOverride,
  }) {
    final id = WireJson.requiredUuid(row, 'id', requestId: requestId);
    final operationId = WireJson.optionalUuid(
      row,
      'operation_id',
      requestId: requestId,
    );
    final siteId = WireJson.optionalUuid(row, 'site_id', requestId: requestId);
    final outgoingActorId = WireJson.requiredUuid(
      row,
      'outgoing_actor_id',
      requestId: requestId,
    );
    final incomingActorId = WireJson.requiredUuid(
      row,
      'incoming_actor_id',
      requestId: requestId,
    );
    final rawManifest = row['pending_manifest'];
    final manifestItems = <HandoverManifestItem>[];
    if (rawManifest is List) {
      for (final raw in rawManifest) {
        final item = WireJson.asMap(raw, requestId: requestId);
        manifestItems.add(
          HandoverManifestItem(
            kind: WireJson.requiredString(item, 'kind', requestId: requestId),
            id: WireJson.requiredUuid(item, 'id', requestId: requestId),
            note: WireJson.optionalString(item, 'note', requestId: requestId),
          ),
        );
      }
    }
    final rawCases = row['unresolved_case_ids'];
    final unresolvedCaseIds = rawCases is List
        ? rawCases.whereType<String>().toList(growable: false)
        : const <String>[];
    final statusWire = WireJson.requiredString(
      row,
      'status',
      requestId: requestId,
    );
    final status = statusWire == 'ACKNOWLEDGED'
        ? HandoverStatus.acknowledged
        : HandoverStatus.waitingAck;
    final firstNote = manifestItems
        .map((m) => m.note)
        .whereType<String>()
        .where((n) => n.isNotEmpty)
        .firstOrNull;
    return HandoverRecordView(
      id: id,
      mode: mode,
      kind: kindOverride ?? HandoverKind.shiftChange,
      outgoingAccountId: outgoingActorId,
      outgoingActorLabel: 'Petugas yang diganti',
      incomingRoleLabel: incomingRoleLabelOverride ?? 'Petugas pengganti',
      siteOrAreaLabel:
          siteOrAreaLabelOverride ??
          (siteId != null ? 'Posko terdaftar' : 'Operasi aktif'),
      outgoingPendingCount: manifestItems.length,
      unresolvedCaseCount: unresolvedCaseIds.length,
      requiresDeviceRevoke: requiresDeviceRevokeOverride ?? false,
      createdAtUtc: WireJson.requiredRfc3339(
        row,
        'created_at',
        requestId: requestId,
      ),
      status: status,
      note: noteOverride ?? firstNote,
      acknowledgedAtUtc: WireJson.optionalRfc3339(
        row,
        'acknowledged_at',
        requestId: requestId,
      ),
      acknowledgedByLabel: status == HandoverStatus.acknowledged
          ? 'Petugas penerima jaga'
          : null,
      operationId: operationId,
      siteId: siteId,
      incomingActorId: incomingActorId,
      manifestItems: List<HandoverManifestItem>.unmodifiable(manifestItems),
      unresolvedCaseIds: List<String>.unmodifiable(unresolvedCaseIds),
    );
  }
}
