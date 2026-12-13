import '../errors/app_failure.dart';
import '../maps/geo_math.dart';
import '../models/models.dart';
import 'api_client.dart';

/// Typed reader for the public catalogue endpoints.
///
/// Every field is read strictly: an unexpected shape becomes
/// [AppFailure.malformedPayload] instead of a silently defaulted value, because
/// a missing `freshness` or `mode` would otherwise show fixture data as live.
class PublicApi {
  const PublicApi(this._client);

  final ApiClient _client;

  Future<PublicCatalogPage> fetchVolcanoes() async {
    final envelope = await _client.get('/api/v1/public/volcanoes');
    final rows = _asList(envelope.data);
    final volcanoes = rows
        .map((row) => _toVolcano(row, expectedMode: envelope.mode))
        .toList(growable: false);
    return PublicCatalogPage(
      volcanoes: volcanoes,
      dataMode: envelope.mode,
      serverTimeUtc: envelope.serverTimeUtc,
    );
  }

  Future<List<ReportVersionView>> fetchReports(
    String volcanoId, {
    required String volcanoName,
    required DataMode expectedMode,
  }) async {
    final envelope = await _client.get(
      '/api/v1/public/volcanoes/$volcanoId/reports',
    );
    if (envelope.mode != expectedMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }
    final rows = _asList(envelope.data);
    return rows
        .map(
          (row) => _toReport(
            row,
            volcanoId: volcanoId,
            volcanoName: volcanoName,
            expectedMode: expectedMode,
          ),
        )
        .toList(growable: false);
  }

  List<Map<String, dynamic>> _asList(Object? data) {
    if (data is! List) {
      throw AppFailure.malformedPayload();
    }
    return data
        .map((row) {
          if (row is! Map) throw AppFailure.malformedPayload();
          return Map<String, dynamic>.from(row);
        })
        .toList(growable: false);
  }

  VolcanoView _toVolcano(
    Map<String, dynamic> row, {
    required DataMode expectedMode,
  }) {
    final mode = _toDataMode(_requiredString(row, 'mode'));
    if (mode != expectedMode) throw AppFailure.malformedPayload();
    final coordsVerified = _requiredBool(row, 'coords_verified');
    final latitude = _optionalDouble(row, 'latitude');
    final longitude = _optionalDouble(row, 'longitude');
    if (!isValidOptionalWgs84(
      coordsVerified: coordsVerified,
      latitude: latitude,
      longitude: longitude,
    )) {
      throw AppFailure.malformedPayload();
    }
    return VolcanoView(
      id: _requiredString(row, 'id'),
      sourceKey: _requiredString(row, 'source_key'),
      name: _requiredString(row, 'name'),
      dataMode: mode,
      coordsVerified: coordsVerified,
      latitude: latitude,
      longitude: longitude,
      // The volcano endpoint carries no activity level; it is never inferred here.
      latestLevelRaw: null,
    );
  }

  ReportVersionView _toReport(
    Map<String, dynamic> row, {
    required String volcanoId,
    required String volcanoName,
    required DataMode expectedMode,
  }) {
    final mode = _toDataMode(_requiredString(row, 'mode'));
    if (mode != expectedMode) throw AppFailure.malformedPayload();
    // A report attributed to a different volcano would be shown under the wrong
    // name by the guest screen, so identity is validated rather than trusted.
    if (_requiredString(row, 'volcano_id') != volcanoId) {
      throw AppFailure.malformedPayload();
    }
    return ReportVersionView(
      id: _requiredString(row, 'id'),
      volcanoId: volcanoId,
      volcanoName: volcanoName,
      versionSeq: _requiredInt(row, 'version_seq'),
      sourceLabel: _requiredString(row, 'source'),
      freshness: _toFreshness(_requiredString(row, 'freshness')),
      dataMode: mode,
      isCurrent: _requiredBool(row, 'is_current'),
      title: _optionalString(row, 'title'),
      levelRaw: _optionalString(row, 'level_raw'),
      recommendationRaw: _optionalString(row, 'recommendation_raw'),
      issuedAtUtc: _optionalDate(row, 'issued_at'),
      updatedAtUtc: _optionalDate(row, 'updated_at'),
      fetchedAtUtc: _optionalDate(row, 'fetched_at'),
      officialUrl: _optionalString(row, 'source_url'),
    );
  }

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

  FreshnessState _toFreshness(String wire) {
    switch (wire) {
      case 'live':
        return FreshnessState.live;
      case 'cached':
        return FreshnessState.cached;
      case 'stale':
        return FreshnessState.stale;
      case 'partial':
        return FreshnessState.partial;
      case 'unavailable':
        return FreshnessState.unavailable;
      default:
        throw AppFailure.malformedPayload();
    }
  }

  DateTime? _optionalDate(Map<String, dynamic> row, String key) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is! String) throw AppFailure.malformedPayload();
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) throw AppFailure.malformedPayload();
    return parsed.toUtc();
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

  double? _optionalDouble(Map<String, dynamic> row, String key) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is num) return raw.toDouble();
    throw AppFailure.malformedPayload();
  }
}

/// Result of one public catalogue fetch, including the server's own data mode.
class PublicCatalogPage {
  const PublicCatalogPage({
    required this.volcanoes,
    required this.dataMode,
    required this.serverTimeUtc,
  });

  final List<VolcanoView> volcanoes;
  final DataMode dataMode;
  final DateTime serverTimeUtc;
}
