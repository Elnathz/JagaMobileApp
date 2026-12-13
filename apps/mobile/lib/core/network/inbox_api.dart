import '../errors/app_failure.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

/// Typed HTTP client for the authenticated durable inbox endpoints
/// (`/api/v1/inbox`, `/api/v1/inbox/{id}/read`).
class InboxApi {
  const InboxApi(this._client);

  final ApiClient _client;

  Future<List<InboxItemView>> fetchInbox({
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.get(
      '/api/v1/inbox',
      query: {'mode': mode.wireName, 'limit': 50},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );

    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final wireMode = WireJson.parseAppMode(
      WireJson.requiredString(data, 'mode', requestId: reqId),
      requestId: reqId,
    );
    if (wireMode != mode) {
      throw AppFailure.malformedPayload(requestId: reqId);
    }

    final items = WireJson.asMapList(data['items'], requestId: reqId);
    return items
        .map((row) => _toInboxItem(row, expectedMode: mode, requestId: reqId))
        .toList(growable: false);
  }

  Future<void> markRead({
    required String itemId,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) async {
    final envelope = await _client.post(
      '/api/v1/inbox/$itemId/read',
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );

    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final ackId = WireJson.requiredUuid(data, 'id', requestId: reqId);
    final isRead = WireJson.requiredBool(data, 'is_read', requestId: reqId);
    if (ackId != itemId || !isRead) {
      throw AppFailure.malformedPayload(requestId: reqId);
    }
  }

  InboxItemView _toInboxItem(
    Map<String, dynamic> row, {
    required AppMode expectedMode,
    required String requestId,
  }) {
    final itemMode = WireJson.parseAppMode(
      WireJson.requiredString(row, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (itemMode != expectedMode) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }

    final id = WireJson.requiredUuid(row, 'id', requestId: requestId);
    final kind = WireJson.requiredString(row, 'kind', requestId: requestId);
    final refKind = WireJson.requiredString(
      row,
      'ref_entity_kind',
      requestId: requestId,
    );
    final refId = WireJson.requiredUuid(
      row,
      'ref_entity_id',
      requestId: requestId,
    );
    final isRead = WireJson.requiredBool(row, 'is_read', requestId: requestId);
    final createdAt = WireJson.requiredRfc3339(
      row,
      'created_at',
      requestId: requestId,
    );

    final (title, body) = _describeNotification(kind: kind, refKind: refKind);

    return InboxItemView(
      id: id,
      kind: kind,
      title: title,
      body: body,
      createdAtUtc: createdAt,
      isRead: isRead,
      refEntityKind: refKind,
      refEntityId: refId,
    );
  }

  (String, String) _describeNotification({
    required String kind,
    required String refKind,
  }) {
    final k = kind.toLowerCase();
    final r = refKind.toLowerCase();
    if (r == 'help_request') {
      return (
        'Permintaan bantuan warga',
        'Ada permintaan atau pembaruan bantuan warga yang perlu dipantau.',
      );
    }
    return switch (k) {
      'report_version' => (
        'Pembaruan laporan gunung api',
        'Laporan aktivitas gunung api terbaru tersedia di aplikasi.',
      ),
      'cycle_change' || 'cycle' || 'info_cycle' => (
        'Pembaruan siklus informasi',
        'Siklus informasi komunitas diperbarui. Buka rincian untuk konfirmasi.',
      ),
      'task' || 'assignment' => (
        'Penugasan tindak lanjut',
        'Ada penugasan baru atau perubahan status tindak lanjut lapangan.',
      ),
      'operation' => (
        'Pembaruan operasi evakuasi',
        'Status operasi evakuasi komunitas telah diperbarui petugas berwenang.',
      ),
      'road_restriction' => (
        'Pembaruan akses koridor jalan',
        'Status pembatasan atau pembukaan jalur jalan baru saja ditinjau.',
      ),
      'review' => (
        'Kasus perlu tinjauan',
        'Ada pengamatan ganda atau antrean verifikasi yang memerlukan tinjauan.',
      ),
      _ => (
        'Pemberitahuan komunitas',
        'Ada pembaruan data baru dari server untuk sesi aktif.',
      ),
    };
  }
}
