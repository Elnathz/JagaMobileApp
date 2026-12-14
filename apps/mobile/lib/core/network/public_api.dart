import '../errors/app_failure.dart';
import '../maps/geo_math.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'wire_json.dart';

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

  Future<List<GuideItemView>> fetchGuides({DataMode? expectedMode}) async {
    final envelope = await _client.get('/api/v1/public/guides');
    final targetMode = expectedMode ?? envelope.mode;
    if (envelope.mode != targetMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }
    final rows = WireJson.asMapList(
      envelope.data,
      requestId: envelope.requestId,
    );
    return rows
        .map(
          (row) => _toGuide(
            row,
            expectedMode: targetMode,
            requestId: envelope.requestId,
          ),
        )
        .toList(growable: false);
  }

  Future<List<SiteView>> fetchSites({DataMode? expectedMode}) async {
    final envelope = await _client.get('/api/v1/public/sites');
    final targetMode = expectedMode ?? envelope.mode;
    if (envelope.mode != targetMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }
    final rows = WireJson.asMapList(
      envelope.data,
      requestId: envelope.requestId,
    );
    return rows
        .map(
          (row) => _toSite(
            row,
            expectedMode: targetMode,
            requestId: envelope.requestId,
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
      latestLevelRaw: _optionalString(row, 'latest_level_raw'),
      activitySinceUtc: switch (_optionalString(row, 'activity_since')) {
        final date? => DateTime.tryParse('${date}T00:00:00Z'),
        _ => null,
      },
      activityCheckedAtUtc: _optionalDate(row, 'activity_checked_at'),
      activityValidUntilUtc: _optionalDate(row, 'activity_valid_until'),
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
      visualObservation: _optionalString(row, 'visual_observation'),
      seismicObservations:
          (row['seismic_observations'] as List<dynamic>? ?? const [])
              .whereType<String>()
              .toList(growable: false),
      issuedAtUtc: _optionalDate(row, 'issued_at'),
      updatedAtUtc: _optionalDate(row, 'updated_at'),
      fetchedAtUtc: _optionalDate(row, 'fetched_at'),
      officialUrl: _optionalString(row, 'source_url'),
    );
  }

  GuideItemView _toGuide(
    Map<String, dynamic> row, {
    required DataMode expectedMode,
    required String requestId,
  }) {
    final mode = WireJson.parseDataMode(
      WireJson.requiredString(row, 'data_mode', requestId: requestId),
      requestId: requestId,
    );
    if (mode != expectedMode) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return GuideItemView(
      id: WireJson.requiredString(row, 'id', requestId: requestId),
      title: WireJson.requiredString(row, 'title', requestId: requestId),
      summary: WireJson.requiredString(row, 'summary', requestId: requestId),
      body: WireJson.requiredString(row, 'body', requestId: requestId),
      sourceLabel: WireJson.requiredString(
        row,
        'source_label',
        requestId: requestId,
      ),
      verifiedAtUtc: WireJson.requiredRfc3339(
        row,
        'verified_at',
        requestId: requestId,
      ),
      dataMode: mode,
      publicContactPhone: WireJson.optionalString(
        row,
        'public_contact_phone',
        requestId: requestId,
      ),
    );
  }

  SiteView _toSite(
    Map<String, dynamic> row, {
    required DataMode expectedMode,
    required String requestId,
  }) {
    final mode = WireJson.parseDataMode(
      WireJson.requiredString(row, 'mode', requestId: requestId),
      requestId: requestId,
    );
    if (mode != expectedMode) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final coordsVerified = WireJson.requiredBool(
      row,
      'coords_verified',
      requestId: requestId,
    );
    final latitude = WireJson.optionalDouble(
      row,
      'latitude',
      requestId: requestId,
    );
    final longitude = WireJson.optionalDouble(
      row,
      'longitude',
      requestId: requestId,
    );
    if (!isValidOptionalWgs84(
      coordsVerified: coordsVerified,
      latitude: latitude,
      longitude: longitude,
    )) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final kind = switch (WireJson.requiredString(
      row,
      'kind',
      requestId: requestId,
    ).toUpperCase()) {
      'SHELTER' => SiteKind.shelter,
      'ASSEMBLY' => SiteKind.assembly,
      'HEALTH' => SiteKind.health,
      'COORDINATION' => SiteKind.coordination,
      _ => throw AppFailure.malformedPayload(requestId: requestId),
    };
    final status = switch (WireJson.requiredString(
      row,
      'state',
      requestId: requestId,
    ).toLowerCase()) {
      'open' => SiteStatus.open,
      'limited' => SiteStatus.limited,
      'closed' => SiteStatus.closed,
      'unknown' => SiteStatus.unknown,
      _ => throw AppFailure.malformedPayload(requestId: requestId),
    };
    return SiteView(
      id: WireJson.requiredUuid(row, 'id', requestId: requestId),
      name: WireJson.requiredString(row, 'label', requestId: requestId),
      kind: kind,
      status: status,
      sourceLabel: WireJson.requiredString(row, 'source', requestId: requestId),
      dataMode: mode,
      latitude: latitude,
      longitude: longitude,
      coordsVerified: coordsVerified,
      capacity: WireJson.optionalInt(row, 'capacity', requestId: requestId),
      reviewedAtUtc: WireJson.optionalRfc3339(
        row,
        'reviewed_at',
        requestId: requestId,
      ),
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
