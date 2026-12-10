import 'package:drift/drift.dart';

import '../models/models.dart';
import 'jaga_database.dart';

/// Public catalogue cache: the only place that writes `public_*` tables.
///
/// Public projections are global (no account scope) but they are still mode
/// specific, so a `live` snapshot can never overwrite a `fixture` one.
class PublicCache {
  const PublicCache(this._db);

  final JagaDatabase _db;

  Future<void> replaceVolcanoes({
    required List<VolcanoView> volcanoes,
    required DateTime cachedAtUtc,
  }) {
    return _db.transaction(() async {
      await _db.delete(_db.publicVolcanoes).go();
      for (final volcano in volcanoes) {
        await _db
            .into(_db.publicVolcanoes)
            .insertOnConflictUpdate(
              PublicVolcanoesCompanion.insert(
                id: volcano.id,
                sourceKey: volcano.sourceKey,
                name: volcano.name,
                dataMode: volcano.dataMode.wireName,
                coordsVerified: Value(volcano.coordsVerified),
                latitude: Value(volcano.latitude),
                longitude: Value(volcano.longitude),
                latestLevelRaw: Value(volcano.latestLevelRaw),
                cachedAtUtc: cachedAtUtc,
              ),
            );
      }
    });
  }

  Future<void> replaceReports({
    required List<ReportVersionView> reports,
    required DateTime cachedAtUtc,
  }) {
    return _db.transaction(() async {
      await _db.delete(_db.publicReports).go();
      for (final report in reports) {
        await _db
            .into(_db.publicReports)
            .insertOnConflictUpdate(
              PublicReportsCompanion.insert(
                id: report.id,
                volcanoId: report.volcanoId,
                volcanoName: report.volcanoName,
                versionSeq: report.versionSeq,
                sourceLabel: report.sourceLabel,
                freshness: report.freshness.name,
                isCurrent: Value(report.isCurrent),
                dataMode: report.dataMode.wireName,
                title: Value(report.title),
                levelRaw: Value(report.levelRaw),
                recommendationRaw: Value(report.recommendationRaw),
                issuedAtUtc: Value(report.issuedAtUtc),
                updatedAtUtc: Value(report.updatedAtUtc),
                fetchedAtUtc: Value(report.fetchedAtUtc),
                officialUrl: Value(report.officialUrl),
              ),
            );
      }
    });
  }

  Stream<List<VolcanoView>> watchVolcanoes() {
    final query = _db.select(_db.publicVolcanoes)
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return query.watch().map(
      (rows) => rows.map<VolcanoView>(_toVolcanoView).toList(growable: false),
    );
  }

  /// Emits the current report head only. A delayed (`out_of_order_chronology`)
  /// version stays historical even when its `received_at` is the newest.
  Stream<ReportVersionView?> watchCurrentReport() {
    final query = _db.select(_db.publicReports)
      ..where((t) => t.isCurrent.equals(true))
      ..orderBy([(t) => OrderingTerm.desc(t.versionSeq)])
      ..limit(1);
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _toReportView(row),
    );
  }

  Future<DateTime?> lastWriteUtc() async {
    final row =
        await (_db.select(_db.publicVolcanoes)
              ..orderBy([(t) => OrderingTerm.desc(t.cachedAtUtc)])
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _asUtc(row.cachedAtUtc);
  }

  /// Drift round-trips `dateTime()` as local wall clock, so every value is
  /// re-anchored to UTC before it leaves the cache layer.
  DateTime _asUtc(DateTime value) => value.toUtc();

  DateTime? _asUtcOrNull(DateTime? value) => value?.toUtc();

  VolcanoView _toVolcanoView(PublicVolcanoRow row) {
    return VolcanoView(
      id: row.id,
      sourceKey: row.sourceKey,
      name: row.name,
      dataMode: _dataModeOf(row.dataMode),
      coordsVerified: row.coordsVerified,
      latitude: row.latitude,
      longitude: row.longitude,
      latestLevelRaw: row.latestLevelRaw,
    );
  }

  ReportVersionView _toReportView(PublicReport row) {
    return ReportVersionView(
      id: row.id,
      volcanoId: row.volcanoId,
      volcanoName: row.volcanoName,
      versionSeq: row.versionSeq,
      sourceLabel: row.sourceLabel,
      freshness: _freshnessOf(row.freshness),
      dataMode: _dataModeOf(row.dataMode),
      isCurrent: row.isCurrent,
      title: row.title,
      levelRaw: row.levelRaw,
      recommendationRaw: row.recommendationRaw,
      issuedAtUtc: _asUtcOrNull(row.issuedAtUtc),
      updatedAtUtc: _asUtcOrNull(row.updatedAtUtc),
      fetchedAtUtc: _asUtcOrNull(row.fetchedAtUtc),
      officialUrl: row.officialUrl,
    );
  }

  DataMode _dataModeOf(String wire) {
    return DataMode.values.firstWhere(
      (mode) => mode.wireName == wire,
      orElse: () => DataMode.fixture,
    );
  }

  FreshnessState _freshnessOf(String wire) {
    return FreshnessState.values.firstWhere(
      (state) => state.name == wire,
      orElse: () => FreshnessState.unavailable,
    );
  }
}
