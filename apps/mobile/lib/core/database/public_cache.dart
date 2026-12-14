import 'dart:convert';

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
        await (_db.delete(
          _db.publicRoadGraphs,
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
                  activitySinceUtc: Value(volcano.activitySinceUtc?.toUtc()),
                  activityCheckedAtUtc: Value(
                    volcano.activityCheckedAtUtc?.toUtc(),
                  ),
                  activityValidUntilUtc: Value(
                    volcano.activityValidUntilUtc?.toUtc(),
                  ),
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
                  visualObservation: Value(report.visualObservation),
                  seismicObservationsJson: Value(
                    jsonEncode(report.seismicObservations),
                  ),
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

  Future<List<ReportVersionView>> readVolcanoHistory(
    String volcanoId,
    DataMode dataMode,
  ) async {
    final query = _db.select(_db.publicReports)
      ..where(
        (row) =>
            row.volcanoId.equals(volcanoId) &
            row.dataMode.equals(dataMode.wireName) &
            row.isCurrent.equals(false),
      )
      ..orderBy([
        (row) => OrderingTerm.desc(row.issuedAtUtc),
        (row) => OrderingTerm.desc(row.versionSeq),
      ])
      ..limit(20);
    return (await query.get())
        .map(_toReportView)
        .whereType<ReportVersionView>()
        .toList(growable: false);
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
      activitySinceUtc: row.activitySinceUtc?.toUtc(),
      activityCheckedAtUtc: row.activityCheckedAtUtc?.toUtc(),
      activityValidUntilUtc: row.activityValidUntilUtc?.toUtc(),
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
      visualObservation: row.visualObservation,
      seismicObservations: row.seismicObservationsJson == null
          ? const []
          : (jsonDecode(row.seismicObservationsJson!) as List<dynamic>)
                .whereType<String>()
                .toList(growable: false),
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

  // --- Corridor Road Graph Cache & Road Report Drafts (WBS 3.17) ---

  Future<void> replaceRoadGraphSnapshot({
    required String communityId,
    required RoadGraphSnapshotView graph,
    required DateTime cachedAtUtc,
  }) async {
    final encoded = jsonEncode(<String, dynamic>{
      'graph_version': graph.graphVersion,
      'routing_revision': graph.routingRevision,
      'as_of': graph.asOfUtc.toUtc().toIso8601String(),
      'source_ref': graph.sourceRef,
      'mode': graph.mode.wireName,
      'data_mode': graph.dataMode.wireName,
      'observations': graph.observations.map((item) => item.toJson()).toList(),
      'nodes': graph.nodes
          .map(
            (n) => <String, dynamic>{
              'node_id': n.nodeId,
              'label': n.label,
              'kind': n.kind,
              'lat': n.latitude,
              'lon': n.longitude,
              'site_id': n.siteId,
              'manual_start_allowed': n.manualStartAllowed,
            },
          )
          .toList(growable: false),
      'segments': graph.segments
          .map(
            (s) => <String, dynamic>{
              'segment_id': s.segmentId,
              'from_node_id': s.fromNodeId,
              'to_node_id': s.toNodeId,
              'label': s.label,
              'geometry': s.geometry
                  .map(
                    (p) => <String, dynamic>{
                      'lat': p.latitude,
                      'lon': p.longitude,
                    },
                  )
                  .toList(growable: false),
              'length_m': s.lengthM,
              'direction': s.direction.wireName,
              'travel_profiles': s.travelProfiles
                  .map((p) => p.wireName)
                  .toList(growable: false),
              'status': s.status?.wireName,
              'review_due_at': s.reviewDueUtc?.toUtc().toIso8601String(),
              'source_ref': s.sourceRef,
              'restriction_reason': s.restrictionReason,
            },
          )
          .toList(growable: false),
      'destinations': graph.destinations
          .map(
            (d) => <String, dynamic>{
              'site_id': d.siteId,
              'node_id': d.nodeId,
              'label': d.label,
              'kind': d.kind,
              'state': d.state,
              'eligible': d.eligible,
            },
          )
          .toList(growable: false),
    });

    await _db.transaction(() async {
      await (_db.delete(
        _db.publicRoadGraphs,
      )..where((t) => t.dataMode.isNotValue(graph.dataMode.wireName))).go();
      await _db
          .into(_db.publicRoadGraphs)
          .insertOnConflictUpdate(
            PublicRoadGraphsCompanion.insert(
              communityId: communityId,
              mode: graph.mode.wireName,
              dataMode: graph.dataMode.wireName,
              graphVersion: graph.graphVersion,
              routingRevision: graph.routingRevision,
              sourceLabel: graph.sourceRef,
              asOfUtc: graph.asOfUtc.toUtc(),
              payloadJson: encoded,
              cachedAtUtc: cachedAtUtc.toUtc(),
            ),
          );
    });
  }

  Future<RoadGraphSnapshotView?> readRoadGraphSnapshot({
    required AppMode mode,
    required DataMode dataMode,
    String? communityId,
  }) async {
    final row =
        await (_db.select(_db.publicRoadGraphs)..where(
              (t) =>
                  t.mode.equals(mode.wireName) &
                  t.dataMode.equals(dataMode.wireName) &
                  (communityId == null
                      ? const Constant(true)
                      : t.communityId.equals(communityId)),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    try {
      final map = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      final storedMode = map['mode'] as String?;
      final storedDataMode = map['data_mode'] as String?;
      if (storedMode != mode.wireName || storedDataMode != dataMode.wireName) {
        return null;
      }
      final nodes = ((map['nodes'] as List<dynamic>?) ?? const <dynamic>[])
          .cast<Map<String, dynamic>>()
          .map(
            (n) => RoadNodeView(
              nodeId: n['node_id'] as String,
              label: n['label'] as String,
              kind: n['kind'] as String,
              latitude: (n['lat'] as num).toDouble(),
              longitude: (n['lon'] as num).toDouble(),
              siteId: n['site_id'] as String?,
              manualStartAllowed: n['manual_start_allowed'] as bool? ?? true,
            ),
          )
          .toList(growable: false);

      final segments =
          ((map['segments'] as List<dynamic>?) ?? const <dynamic>[])
              .cast<Map<String, dynamic>>()
              .map(
                (s) => RoadSegmentView(
                  segmentId: s['segment_id'] as String,
                  fromNodeId: s['from_node_id'] as String,
                  toNodeId: s['to_node_id'] as String,
                  label: s['label'] as String,
                  geometry: ((s['geometry'] as List<dynamic>?) ?? const [])
                      .cast<Map<String, dynamic>>()
                      .map(
                        (p) => RoadPointView(
                          latitude: (p['lat'] as num).toDouble(),
                          longitude: (p['lon'] as num).toDouble(),
                        ),
                      )
                      .toList(growable: false),
                  lengthM: (s['length_m'] as num).toInt(),
                  direction: RoadDirection.values.firstWhere(
                    (d) => d.wireName == s['direction'],
                  ),
                  travelProfiles:
                      ((s['travel_profiles'] as List<dynamic>?) ?? const [])
                          .cast<String>()
                          .map(
                            (p) => RoadTravelProfile.values.firstWhere(
                              (v) => v.wireName == p,
                            ),
                          )
                          .toList(growable: false),
                  status: s['status'] == null
                      ? null
                      : RoadRestrictionStatus.values.firstWhere(
                          (st) => st.wireName == s['status'],
                        ),
                  reviewDueUtc: s['review_due_at'] == null
                      ? null
                      : DateTime.parse(s['review_due_at'] as String).toUtc(),
                  sourceRef: s['source_ref'] as String,
                  restrictionReason: s['restriction_reason'] as String?,
                ),
              )
              .toList(growable: false);

      final destinations =
          ((map['destinations'] as List<dynamic>?) ?? const <dynamic>[])
              .cast<Map<String, dynamic>>()
              .map(
                (d) => RoadDestinationView(
                  siteId: d['site_id'] as String,
                  nodeId: d['node_id'] as String,
                  label: d['label'] as String,
                  kind: d['kind'] as String,
                  state: d['state'] as String,
                  eligible: d['eligible'] as bool,
                ),
              )
              .toList(growable: false);

      return RoadGraphSnapshotView(
        graphVersion: (map['graph_version'] as num).toInt(),
        routingRevision: (map['routing_revision'] as num).toInt(),
        asOfUtc: DateTime.parse(map['as_of'] as String).toUtc(),
        sourceRef: map['source_ref'] as String,
        mode: mode,
        dataMode: dataMode,
        nodes: List<RoadNodeView>.unmodifiable(nodes),
        segments: List<RoadSegmentView>.unmodifiable(segments),
        destinations: List<RoadDestinationView>.unmodifiable(destinations),
        observations: (map['observations'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .map(RoadObservationView.fromJson)
            .toList(growable: false),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRoadReportDraft({
    required String accountId,
    required String communityId,
    required DataMode dataMode,
    required CreateRoadReportCommand command,
    required String segmentLabel,
    String? lastErrorCode,
    String? sealedPhoto,
  }) async {
    await _db
        .into(_db.roadReportDrafts)
        .insertOnConflictUpdate(
          RoadReportDraftsCompanion.insert(
            draftId: command.idempotencyKey,
            accountId: accountId,
            communityId: communityId,
            mode: command.mode.wireName,
            dataMode: dataMode.wireName,
            segmentId: command.segmentId,
            segmentLabel: segmentLabel,
            category: command.category.wireName,
            direction: command.direction?.wireName ?? '',
            profile: command.profile?.wireName ?? '',
            note: Value(command.note),
            photoBase64: Value.absentIfNull(sealedPhoto),
            graphVersion: Value(command.graphVersion),
            observedAtUtc: command.observedAtUtc.toUtc(),
            createdAtUtc: DateTime.now().toUtc(),
            lastErrorCode: Value(lastErrorCode),
          ),
        );
  }

  Future<List<RoadReportDraft>> listRoadReportDraftRows({
    required String accountId,
    required String communityId,
    required AppMode mode,
    required DataMode dataMode,
  }) {
    return (_db.select(_db.roadReportDrafts)
          ..where(
            (t) =>
                t.accountId.equals(accountId) &
                t.communityId.equals(communityId) &
                t.mode.equals(mode.wireName) &
                t.dataMode.equals(dataMode.wireName),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.createdAtUtc)]))
        .get();
  }

  Future<List<RoadReportView>> listRoadReportDraftViews({
    required String accountId,
    required String communityId,
    required AppMode mode,
    required DataMode dataMode,
  }) async {
    final rows = await listRoadReportDraftRows(
      accountId: accountId,
      communityId: communityId,
      mode: mode,
      dataMode: dataMode,
    );
    return rows
        .map(
          (row) => RoadReportView(
            reportId: row.draftId,
            graphVersion: row.graphVersion ?? 0,
            segmentId: row.segmentId,
            segmentLabel: row.segmentLabel,
            category: RoadReportCategory.values.firstWhere(
              (c) => c.wireName == row.category,
              orElse: () => RoadReportCategory.other,
            ),
            direction: RoadDirection.values
                .where((d) => d.wireName == row.direction)
                .firstOrNull,
            profile: RoadTravelProfile.values
                .where((p) => p.wireName == row.profile)
                .firstOrNull,
            observedAtUtc: row.observedAtUtc.toUtc(),
            receivedAtUtc: row.createdAtUtc.toUtc(),
            state: RoadReportState.pending,
            version: 0,
            mode: mode,
            note: row.note,
            isOwnReport: true,
            isLocalDraft: true,
            pendingIdempotencyKey: row.draftId,
          ),
        )
        .toList(growable: false);
  }

  Future<void> deleteRoadReportDraft(String draftId) async {
    await (_db.delete(
      _db.roadReportDrafts,
    )..where((t) => t.draftId.equals(draftId))).go();
  }
}

class _SnapshotWriteCancelled implements Exception {
  const _SnapshotWriteCancelled();
}
