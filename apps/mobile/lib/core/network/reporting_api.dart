import 'dart:convert';

import '../errors/app_failure.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

/// Typed HTTP client for WBS 4.10 / 4.06 coordinator aggregate reporting
/// and validated CSV roster import endpoints (`reporting.rs`).
class ReportingApi {
  const ReportingApi(this._client);

  final ApiClient _client;

  Future<AggregateExportView> fetchAggregateExport({
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) async {
    final envelope = await _client.get(
      '/api/v1/reports/aggregate/export',
      query: {
        'mode': mode.wireName,
        'min_cell_size': minCellSize,
        'format': 'json',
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
    final rawAreas = WireJson.asMapList(data['areas'], requestId: reqId);
    return AggregateExportView(
      mode: WireJson.requiredString(data, 'mode', requestId: reqId),
      suppressionThreshold: WireJson.requiredInt(
        data,
        'suppression_threshold',
        requestId: reqId,
      ),
      compatibilityNotice: WireJson.requiredString(
        data,
        'compatibility_notice',
        requestId: reqId,
      ),
      areas: rawAreas
          .map((row) {
            final suppressedRaw = row['suppressed_fields'];
            final suppressed = suppressedRaw is List
                ? suppressedRaw.whereType<String>().toList(growable: false)
                : const <String>[];
            return AggregateAreaSummary(
              areaId: WireJson.requiredUuid(row, 'area_id', requestId: reqId),
              areaLabel: WireJson.requiredString(
                row,
                'area_label',
                requestId: reqId,
              ),
              totalHouseholds: WireJson.requiredInt(
                row,
                'total_households',
                requestId: reqId,
              ),
              totalResidents: WireJson.requiredInt(
                row,
                'total_residents',
                requestId: reqId,
              ),
              elderlyCount: WireJson.optionalInt(
                row,
                'elderly_count',
                requestId: reqId,
              ),
              childOrInfantCount: WireJson.optionalInt(
                row,
                'child_or_infant_count',
                requestId: reqId,
              ),
              activeNeedsCount: WireJson.optionalInt(
                row,
                'active_needs_count',
                requestId: reqId,
              ),
              verifiedNeedsCount: WireJson.optionalInt(
                row,
                'verified_needs_count',
                requestId: reqId,
              ),
              suppressedFields: suppressed,
            );
          })
          .toList(growable: false),
    );
  }

  Future<String> fetchAggregateCsv({
    required String accessToken,
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) async {
    final bytes = await _client.getBytes(
      '/api/v1/reports/aggregate/export',
      query: {
        'mode': mode.wireName,
        'min_cell_size': minCellSize,
        'format': 'csv',
      },
      headers: {'Authorization': 'Bearer $accessToken', 'Accept': 'text/csv'},
    );
    return utf8.decode(bytes);
  }

  Future<CsvImportPreviewView> previewCsvImport({
    required String csvContent,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
    AppMode mode = AppMode.operational,
  }) async {
    final envelope = await _client.post(
      '/api/v1/roster/import/preview',
      body: {'csv_content': csvContent, 'mode': mode.wireName},
      accessToken: accessToken,
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    final rawRows = WireJson.asMapList(data['rows'], requestId: reqId);
    return CsvImportPreviewView(
      totalRows: WireJson.requiredInt(data, 'total_rows', requestId: reqId),
      validRows: WireJson.requiredInt(data, 'valid_rows', requestId: reqId),
      duplicateRows: WireJson.requiredInt(
        data,
        'duplicate_rows',
        requestId: reqId,
      ),
      invalidRows: WireJson.requiredInt(data, 'invalid_rows', requestId: reqId),
      canCommit: WireJson.requiredBool(data, 'can_commit', requestId: reqId),
      rows: rawRows
          .map((row) {
            final statusWire = WireJson.requiredString(
              row,
              'status',
              requestId: reqId,
            );
            final status = CsvPreviewRowStatus.fromWire(statusWire);
            if (status == null) {
              throw AppFailure.malformedPayload(requestId: reqId);
            }
            return CsvPreviewRowView(
              rowNumber: WireJson.requiredInt(
                row,
                'row_number',
                requestId: reqId,
              ),
              areaLabel:
                  WireJson.optionalString(
                    row,
                    'area_label',
                    requestId: reqId,
                  ) ??
                  '',
              householdCode:
                  WireJson.optionalString(
                    row,
                    'household_code',
                    requestId: reqId,
                  ) ??
                  '',
              displayName:
                  WireJson.optionalString(
                    row,
                    'display_name',
                    requestId: reqId,
                  ) ??
                  '',
              ageBand:
                  WireJson.optionalString(row, 'age_band', requestId: reqId) ??
                  '',
              status: status,
              reason: WireJson.optionalString(row, 'reason', requestId: reqId),
            );
          })
          .toList(growable: false),
    );
  }

  Future<CsvImportCommitResult> commitCsvImport({
    required String csvContent,
    required String idempotencyKey,
    required String accessToken,
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
    AppMode mode = AppMode.operational,
  }) async {
    final envelope = await _client.post(
      '/api/v1/roster/import/commit',
      body: {'csv_content': csvContent, 'mode': mode.wireName},
      accessToken: accessToken,
      headers: {'Idempotency-Key': idempotencyKey},
    );
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );
    final reqId = envelope.requestId;
    final data = WireJson.asMap(envelope.data, requestId: reqId);
    return CsvImportCommitResult(
      importedHouseholds: WireJson.requiredInt(
        data,
        'imported_households',
        requestId: reqId,
      ),
      importedResidents: WireJson.requiredInt(
        data,
        'imported_residents',
        requestId: reqId,
      ),
      skippedDuplicates: WireJson.requiredInt(
        data,
        'skipped_duplicates',
        requestId: reqId,
      ),
    );
  }
}
