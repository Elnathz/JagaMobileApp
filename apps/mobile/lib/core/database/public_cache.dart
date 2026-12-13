import 'package:drift/drift.dart';

import '../errors/app_failure.dart';
import '../maps/geo_math.dart';
import '../models/models.dart';
import 'jaga_database.dart';

/// Public catalogue cache: the only place that writes `public_*` tables.
///
/// Invariants:
/// - one snapshot is written in a single transaction, so a catalogue and its
///   reports can never come from different fetches;
/// - a snapshot carries exactly one [DataMode]; mixing fixture and live rows is
///   rejected on write and invalidates the previous snapshot atomically, which
///   is why a mode change cannot leave stale rows behind;
/// - data read back from disk is never labelled as `live`/`fresh`, because the
///   app cannot verify freshness offline. No TTL is invented to decide `stale`.
class PublicCache {
  const PublicCache(this._db);

  final JagaDatabase _db;

  /// Replaces the whole public snapshot atomically.
  ///
  /// Rows outside [dataMode] are dropped by the same transaction, so switching
  /// fixture <-> live invalidates the old snapshot instead of blending it.
  /// Returns false without changing the cache if [canCommit] becomes false; if
  /// that happens during the write, the transaction is rolled back.
  Future<bool> replaceSnapshot({
    required List<VolcanoView> volcanoes,
    required List<ReportVersionView> reports,
    required DataMode dataMode,
    required DateTime cachedAtUtc,
    bool Function()? canCommit,
  }) async {
    for (final volcano in volcanoes) {
      _requireMode(volcano.dataMode, dataMode, 'volcano ${volcano.id}');
      if (!isValidOptionalWgs84(
        coordsVerified: volcano.coordsVerified,
        latitude: volcano.latitude,
        longitude: volcano.longitude,
      )) {
        throw AppFailure.validation(
          code: 'INVALID_VOLCANO_COORDINATES',
          userMessage: 'Koordinat gunung tidak valid.',
        );
      }
    }
    for (final report in reports) {
      _requireMode(report.dataMode, dataMode, 'report ${report.id}');
    }
    final cached = cachedAtUtc.toUtc();
    if (canCommit != null && !canCommit()) return false;

    try {
      return await _db.transaction(() async {
        if (canCommit != null && !canCommit()) {
          throw const _SnapshotWriteCancelled();
        }
        await _db.delete(_db.publicVolcanoes).go();
        await _db.delete(_db.publicReports).go();
        await (_db.delete(
          _db.publicGuides,
        )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();
        await (_db.delete(
          _db.publicSites,
        )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();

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
                  cachedAtUtc: cached,
                ),
              );
        }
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
                  issuedAtUtc: Value(report.issuedAtUtc?.toUtc()),
                  updatedAtUtc: Value(report.updatedAtUtc?.toUtc()),
                  fetchedAtUtc: Value(report.fetchedAtUtc?.toUtc()),
                  officialUrl: Value(report.officialUrl),
                ),
              );
        }
        if (canCommit != null && !canCommit()) {
          throw const _SnapshotWriteCancelled();
        }
        return true;
      });
    } on _SnapshotWriteCancelled {
      return false;
    }
  }

  /// Replaces the public site snapshot atomically. Site records require a
  /// source label; missing coordinates remain available to list-only views.
  Future<void> replaceSitesSnapshot({
    required List<SiteView> sites,
    required DataMode dataMode,
  }) async {
    for (final site in sites) {
      _requireMode(site.dataMode, dataMode, 'site ${site.id}');
      _validateSiteCoordinates(site);
      if (site.sourceLabel.trim().isEmpty) {
        throw AppFailure.validation(
          code: 'SITE_SOURCE_REQUIRED',
          userMessage: 'Sumber verifikasi lokasi belum tersedia.',
        );
      }
    }

    await _db.transaction(() async {
      await _db.delete(_db.publicSites).go();
      await (_db.delete(
        _db.publicVolcanoes,
      )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();
      await (_db.delete(
        _db.publicReports,
      )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();
      await (_db.delete(
        _db.publicGuides,
      )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();

      for (final site in sites) {
        await _db
            .into(_db.publicSites)
            .insertOnConflictUpdate(
              PublicSitesCompanion.insert(
                id: site.id,
                name: site.name,
                kind: site.kind.name,
                status: site.status.name,
                sourceLabel: site.sourceLabel,
                dataMode: site.dataMode.wireName,
                latitude: Value(site.latitude),
                longitude: Value(site.longitude),
                coordsVerified: Value(site.coordsVerified),
                capacity: Value(site.capacity),
                observedOccupancy: Value(site.observedOccupancy),
                reviewedAtUtc: Value(site.reviewedAtUtc?.toUtc()),
                publicContactPhone: Value(site.publicContactPhone),
              ),
            );
      }
    });
  }

  Stream<List<SiteView>> watchSites({required DataMode dataMode}) {
    final query = _db.select(_db.publicSites)
      ..where((t) => t.dataMode.equals(dataMode.wireName))
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return query.watch().map(
      (rows) =>
          rows.map(_toSiteView).whereType<SiteView>().toList(growable: false),
    );
  }

  /// Replaces the public preparedness guides snapshot atomically within [dataMode].
  Future<void> replaceGuidesSnapshot({
    required List<GuideItemView> guides,
    required DataMode dataMode,
  }) async {
    for (final guide in guides) {
      _requireMode(guide.dataMode, dataMode, 'guide ${guide.id}');
      if (guide.sourceLabel.trim().isEmpty) {
        throw AppFailure.validation(
          code: 'GUIDE_SOURCE_REQUIRED',
          userMessage: 'Sumber verifikasi panduan belum tersedia.',
        );
      }
    }

    await _db.transaction(() async {
      await _db.delete(_db.publicGuides).go();
      await (_db.delete(
        _db.publicVolcanoes,
      )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();
      await (_db.delete(
        _db.publicReports,
      )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();
      await (_db.delete(
        _db.publicSites,
      )..where((t) => t.dataMode.isNotValue(dataMode.wireName))).go();

      for (final guide in guides) {
        await _db
            .into(_db.publicGuides)
            .insertOnConflictUpdate(
              PublicGuidesCompanion.insert(
                id: guide.id,
                title: guide.title,
                summary: guide.summary,
                body: guide.body,
                sourceLabel: guide.sourceLabel,
                verifiedAtUtc: guide.verifiedAtUtc.toUtc(),
                dataMode: guide.dataMode.wireName,
                publicContactPhone: Value(guide.publicContactPhone),
              ),
            );
      }
    });
  }

  Stream<List<GuideItemView>> watchGuides({required DataMode dataMode}) {
    final query = _db.select(_db.publicGuides)
      ..where((t) => t.dataMode.equals(dataMode.wireName))
      ..orderBy([(t) => OrderingTerm.asc(t.title)]);
    return query.watch().map(
      (rows) => rows
          .map(_toGuideView)
          .whereType<GuideItemView>()
          .toList(growable: false),
    );
  }

  void _validateSiteCoordinates(SiteView site) {
    if (!isValidOptionalWgs84(
      coordsVerified: site.coordsVerified,
      latitude: site.latitude,
      longitude: site.longitude,
    )) {
      throw AppFailure.validation(
        code: 'INVALID_SITE_COORDINATES',
        userMessage: 'Koordinat lokasi tidak valid.',
      );
    }
  }

  void _requireMode(DataMode actual, DataMode expected, String subject) {
    if (actual != expected) {
      throw AppFailure.validation(
        code: 'MIXED_DATA_MODE',
        userMessage: 'Snapshot publik tidak boleh mencampur mode data.',
      );
    }
  }

  Stream<List<VolcanoView>> watchVolcanoes() {
    final query = _db.select(_db.publicVolcanoes)
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    return query.watch().map(
      (rows) => rows
          .map(_toVolcanoView)
          .whereType<VolcanoView>()
          .toList(growable: false),
    );
  }

  /// One current head per volcano. A global `version_seq` sort is wrong because
  /// `v99` of one volcano says nothing about `v2` of another.
  Stream<List<ReportVersionView>> watchCurrentReports() {
    final query = _db.select(_db.publicReports)
      ..where((t) => t.isCurrent.equals(true));
    return query.watch().map((rows) => _heads(rows));
  }

  Stream<ReportVersionView?> watchCurrentReportFor(String volcanoId) {
    final query = _db.select(_db.publicReports)
      ..where((t) => t.isCurrent.equals(true) & t.volcanoId.equals(volcanoId));
    return query.watch().map((rows) {
      final heads = _heads(rows);
      return heads.isEmpty ? null : heads.first;
    });
  }

  /// Deterministic "latest" for callers that only need one card: newest
  /// `issued_at`, then newest `version_seq`, then stable id order.
  Stream<ReportVersionView?> watchLatestReport() {
    return watchCurrentReports().map((heads) {
      if (heads.isEmpty) return null;
      return heads.first;
    });
  }

  Future<DateTime?> lastWriteUtc() async {
    final row =
        await (_db.select(_db.publicVolcanoes)
              ..orderBy([(t) => OrderingTerm.desc(t.cachedAtUtc)])
              ..limit(1))
            .getSingleOrNull();
    return row?.cachedAtUtc.toUtc();
  }

  List<ReportVersionView> _heads(List<PublicReport> rows) {
    final byVolcano = <String, PublicReport>{};
    for (final row in rows) {
      final existing = byVolcano[row.volcanoId];
      if (existing == null || _isNewerHead(row, existing)) {
        byVolcano[row.volcanoId] = row;
      }
    }
    final heads = byVolcano.values
        .map(_toReportView)
        .whereType<ReportVersionView>()
        .toList();
    heads.sort((a, b) {
      final aIssued = a.issuedAtUtc;
      final bIssued = b.issuedAtUtc;
      if (aIssued != null && bIssued != null) {
        final byIssued = bIssued.compareTo(aIssued);
        if (byIssued != 0) return byIssued;
      } else if (aIssued != null) {
        return -1;
      } else if (bIssued != null) {
        return 1;
      }
      final byVersion = b.versionSeq.compareTo(a.versionSeq);
      if (byVersion != 0) return byVersion;
      final byVolcano = a.volcanoId.compareTo(b.volcanoId);
      if (byVolcano != 0) return byVolcano;
      return a.id.compareTo(b.id);
    });
    return heads;
  }

  bool _isNewerHead(PublicReport candidate, PublicReport current) {
    final candidateIssued = candidate.issuedAtUtc;
    final currentIssued = current.issuedAtUtc;
    if (candidateIssued != null && currentIssued != null) {
      final byIssued = candidateIssued.compareTo(currentIssued);
      if (byIssued != 0) return byIssued > 0;
    } else if (candidateIssued != null) {
      return true;
    } else if (currentIssued != null) {
      return false;
    }
    return candidate.versionSeq > current.versionSeq;
  }

  VolcanoView? _toVolcanoView(PublicVolcanoRow row) {
    final mode = _dataModeOrNull(row.dataMode);
    if (mode == null ||
        !isValidOptionalWgs84(
          coordsVerified: row.coordsVerified,
          latitude: row.latitude,
          longitude: row.longitude,
        )) {
      return null;
    }
    return VolcanoView(
      id: row.id,
      sourceKey: row.sourceKey,
      name: row.name,
      dataMode: mode,
      coordsVerified: row.coordsVerified,
      latitude: row.latitude,
      longitude: row.longitude,
      latestLevelRaw: row.latestLevelRaw,
    );
  }

  GuideItemView? _toGuideView(PublicGuide row) {
    final mode = _dataModeOrNull(row.dataMode);
    if (mode == null || row.sourceLabel.trim().isEmpty) return null;
    return GuideItemView(
      id: row.id,
      title: row.title,
      summary: row.summary,
      body: row.body,
      sourceLabel: row.sourceLabel,
      verifiedAtUtc: row.verifiedAtUtc.toUtc(),
      dataMode: mode,
      publicContactPhone: row.publicContactPhone,
    );
  }

  SiteView? _toSiteView(PublicSite row) {
    final mode = _dataModeOrNull(row.dataMode);
    final kind = _siteKindOrNull(row.kind);
    final status = _siteStatusOrNull(row.status);
    if (mode == null || kind == null || status == null) return null;

    final site = SiteView(
      id: row.id,
      name: row.name,
      kind: kind,
      status: status,
      sourceLabel: row.sourceLabel,
      dataMode: mode,
      latitude: row.latitude,
      longitude: row.longitude,
      coordsVerified: row.coordsVerified,
      capacity: row.capacity,
      observedOccupancy: row.observedOccupancy,
      reviewedAtUtc: row.reviewedAtUtc?.toUtc(),
      publicContactPhone: row.publicContactPhone,
    );
    if (site.sourceLabel.trim().isEmpty ||
        !isValidOptionalWgs84(
          coordsVerified: site.coordsVerified,
          latitude: site.latitude,
          longitude: site.longitude,
        )) {
      return null;
    }
    return site;
  }

  SiteKind? _siteKindOrNull(String wire) {
    for (final value in SiteKind.values) {
      if (value.name == wire) return value;
    }
    return null;
  }

  SiteStatus? _siteStatusOrNull(String wire) {
    for (final value in SiteStatus.values) {
      if (value.name == wire) return value;
    }
    return null;
  }

  ReportVersionView? _toReportView(PublicReport row) {
    final mode = _dataModeOrNull(row.dataMode);
    if (mode == null) return null;
    return ReportVersionView(
      id: row.id,
      volcanoId: row.volcanoId,
      volcanoName: row.volcanoName,
      versionSeq: row.versionSeq,
      sourceLabel: row.sourceLabel,
      freshness: _diskFreshness(row.freshness),
      dataMode: mode,
      isCurrent: row.isCurrent,
      title: row.title,
      levelRaw: row.levelRaw,
      recommendationRaw: row.recommendationRaw,
      issuedAtUtc: row.issuedAtUtc?.toUtc(),
      updatedAtUtc: row.updatedAtUtc?.toUtc(),
      fetchedAtUtc: row.fetchedAtUtc?.toUtc(),
      officialUrl: row.officialUrl,
    );
  }

  /// An unknown stored mode is corrupt, not fixture: the row is dropped rather
  /// than relabelled as simulated data.
  DataMode? _dataModeOrNull(String wire) {
    for (final mode in DataMode.values) {
      if (mode.wireName == wire) return mode;
    }
    return null;
  }

  /// Disk-origin data cannot claim to be current. `live` and `fresh` become
  /// `cached`; `partial`, `stale`, and `unavailable` keep the server's word.
  /// Age is surfaced through `as-of`, never converted into a guessed TTL.
  FreshnessState _diskFreshness(String wire) {
    switch (wire) {
      case 'live':
      case 'fresh':
        return FreshnessState.cached;
      case 'cached':
        return FreshnessState.cached;
      case 'partial':
        return FreshnessState.partial;
      case 'stale':
        return FreshnessState.stale;
      case 'unavailable':
        return FreshnessState.unavailable;
      default:
        return FreshnessState.unavailable;
    }
  }
}

class _SnapshotWriteCancelled implements Exception {
  const _SnapshotWriteCancelled();
}
