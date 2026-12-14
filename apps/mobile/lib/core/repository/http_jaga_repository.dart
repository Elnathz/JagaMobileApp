import 'dart:async';
import 'dart:typed_data';

import '../database/jaga_database.dart';
import '../database/public_cache.dart';
import '../database/scoped_projection_reader.dart';
import '../database/scoped_sync_cache.dart';
import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../network/admin_api.dart';
import '../network/api_client.dart';
import '../network/auth_api.dart';
import '../network/auth_session_client.dart';
import '../network/governance_api.dart';
import '../network/handovers_api.dart';
import '../network/inbox_api.dart';
import '../network/public_api.dart';
import '../network/recovery_api.dart';
import '../network/reporting_api.dart';
import '../network/road_reports_api.dart';
import '../network/sync_api.dart';
import '../network/wire_json.dart';
import '../realtime/realtime_controller.dart';
import '../realtime/realtime_notifier.dart';
import '../realtime/sse_transport.dart';
import '../security/device_clock_guard.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'http_outbox.dart';
import 'jaga_repository.dart';

typedef _RealtimePullKey = ({
  int generation,
  String? accountId,
  String? membershipId,
  String? communityId,
  int scopeEpoch,
  AppMode appMode,
  DataMode dataMode,
});

/// Repository backed by a real HTTP backend.
///
/// Wired: public catalogue (`/public/volcanoes`, `/public/volcanoes/{id}/reports`,
/// `/public/guides`, `/public/sites`, `/public/roads`), auth/session lifecycle
/// (`/auth/*`, `/devices/*`), scoped bootstrap/pull & durable signed JAGA2 outbox
/// (`/bootstrap`, `/sync/pull`, `/sync/events`), durable inbox (`/inbox`,
/// `/inbox/{id}/read`), and road reports/verification (`/road-reports`,
/// `/road-reports/{id}/verify`). Endpoints still pending integration report
/// [AppFailureKind.unavailable] instead of inventing fixture rows.
class HttpJagaRepository
    implements
        JagaRepository,
        RoadObservationRepository,
        FamilyRosterRepository,
        VolcanoInformationRepository {
  HttpJagaRepository({
    required ApiClient client,
    required JagaDatabase database,
    AuthSessionClient? sessionClient,
    SecretKeyStore? projectionSecrets,
    InboxApi? inboxApi,
    RoadReportsApi? roadReportsApi,
    AuthApi? authApi,
    GovernanceApi? governanceApi,
    HandoversApi? handoversApi,
    RecoveryApi? recoveryApi,
    ReportingApi? reportingApi,
    AdminApi? adminApi,
    SseTransport? realtimeTransport,
    bool initialForeground = false,
    String? publicCommunity,
  }) : _client = client,
       _api = PublicApi(client),
       _cache = PublicCache(database),
       _syncApi = SyncApi(client),
       _outbox = HttpOutbox(database),
       _scopedCache = ScopedSyncCache(
         database,
         projectionSecrets ?? FlutterSecureSecretStore(),
       ),
       _inboxApi = inboxApi ?? InboxApi(client),
       _roadReportsApi = roadReportsApi ?? RoadReportsApi(client),
       _governanceApi = governanceApi ?? GovernanceApi(client),
       _handoversApi = handoversApi ?? HandoversApi(client),
       _recoveryApi = recoveryApi ?? RecoveryApi(client),
       _reportingApi = reportingApi ?? ReportingApi(client),
       _adminApi = adminApi ?? AdminApi(client),
       _authApi = authApi ?? AuthApi(client),
       _publicCommunity = publicCommunity?.trim().isEmpty == true
           ? null
           : publicCommunity?.trim(),
       _sessionClient =
           sessionClient ??
           AuthSessionClient(
             api: authApi ?? AuthApi(client),
             store: SessionStore(FlutterSecureSecretStore()),
             clockGuard: DeviceClockGuard(FlutterSecureSecretStore()),
           ) {
    _projectionReader = ScopedProjectionReader(database, _scopedCache);
    _realtime = RealtimeController(
      transport: realtimeTransport ?? DioSseTransport(client),
      readAccessToken: () async {
        if (_disposed ||
            !_session.isAuthenticated ||
            _session.mustChangePassword ||
            _session.leaseStatus == LeaseStatus.revoked) {
          return null;
        }
        final result = await _sessionClient.accessToken();
        return switch (result) {
          AppSuccess<String>(:final data) => data,
          AppError<String>() => null,
        };
      },
      refreshAfterUnauthorized: () async {
        final result = await _sessionClient.refreshAfterUnauthorized();
        return switch (result) {
          AppSuccess<String>(:final data) => data,
          AppError<String>(failure: final failure) => throw failure,
        };
      },
      onPull: _pullForRealtime,
      onPullError: (_, _) {},
      initialForeground: initialForeground,
      notifier: InAppRealtimeNotifier(_emitSync),
      onConnectionChanged: (_) => _emitSync(),
      onLocked: _emitLockedSession,
    );
  }

  final ApiClient _client;
  final PublicApi _api;
  final PublicCache _cache;
  final AuthSessionClient _sessionClient;
  final AuthApi _authApi;
  final SyncApi _syncApi;
  final ScopedSyncCache _scopedCache;
  late final ScopedProjectionReader _projectionReader;
  final HttpOutbox _outbox;
  final InboxApi _inboxApi;
  final RoadReportsApi _roadReportsApi;
  final GovernanceApi _governanceApi;
  final HandoversApi _handoversApi;
  final RecoveryApi _recoveryApi;
  final ReportingApi _reportingApi;
  final AdminApi _adminApi;
  late final RealtimeController _realtime;
  final String? _publicCommunity;
  int _sessionRevision = 0;
  int _realtimeSessionIdentity = 0;
  bool _changingSession = false;
  ({int revision, AppMode mode, Future<AppResult<BootstrapSnapshot>> future})?
  _bootstrapInFlight;
  bool _restoreAttempted = false;
  ({int revision, AppMode mode, Future<AppResult<SyncRunResult>> future})?
  _syncInFlight;
  final Map<_RealtimePullKey, Future<void>> _realtimePullsInFlight =
      <_RealtimePullKey, Future<void>>{};

  final _sessionCtrl = StreamController<SessionState>.broadcast();
  final _syncCtrl = StreamController<SyncView>.broadcast();
  final _inboxCtrl = StreamController<List<InboxItemView>>.broadcast();
  final _roadGraphCtrl = StreamController<AppMode>.broadcast();
  final _roadReportsCtrl = StreamController<AppMode>.broadcast();
  final _communityRoadReportsCtrl = StreamController<AppMode>.broadcast();
  final _governanceCtrl = StreamController<AppMode>.broadcast();
  final _handoverCtrl = StreamController<AppMode>.broadcast();
  final _recoveryCtrl = StreamController<AppMode>.broadcast();
  final _managedAccountsCtrl =
      StreamController<List<ManagedAccountView>>.broadcast();

  SessionState _session = SessionState.guest();
  List<InboxItemView> _inbox = const <InboxItemView>[];
  List<ManagedAccountView> _managedAccounts = const <ManagedAccountView>[];
  final Map<AppMode, RoadGraphSnapshotView> _roadGraphs =
      <AppMode, RoadGraphSnapshotView>{};
  final Map<AppMode, List<RoadReportView>> _roadReports =
      <AppMode, List<RoadReportView>>{};
  final Map<AppMode, List<RoadReportView>> _communityRoadReports =
      <AppMode, List<RoadReportView>>{};
  final Set<AppMode> _roadGraphRefreshStarted = <AppMode>{};
  final Map<AppMode, List<ReviewCaseView>> _reviews =
      <AppMode, List<ReviewCaseView>>{};
  final Map<AppMode, List<VisitorView>> _visitors =
      <AppMode, List<VisitorView>>{};
  final Map<AppMode, List<FollowupCaseView>> _followups =
      <AppMode, List<FollowupCaseView>>{};
  final Map<AppMode, List<ContingencyJournalView>> _contingencyJournals =
      <AppMode, List<ContingencyJournalView>>{};
  final Map<AppMode, List<HandoverRecordView>> _handovers =
      <AppMode, List<HandoverRecordView>>{};
  final Map<AppMode, List<RecoveryCaseView>> _recoveryCases =
      <AppMode, List<RecoveryCaseView>>{};
  final Map<AppMode, LifecyclePhaseView> _lifecyclePhases =
      <AppMode, LifecyclePhaseView>{};
  final Set<String> _lazyRefreshStarted = <String>{};
  SyncView _sync = const SyncView(
    isSyncing: false,
    sseConnected: false,
    pendingCount: 0,
    relayedCount: 0,
    conflictCount: 0,
    rejectedCount: 0,
    reviewRequiredCount: 0,
  );
  bool _publicRefreshStarted = false;
  bool _disposed = false;

  /// Starts exactly one background catalogue load per session. Failures are
  /// reported through [watchSync] and never silently replace cached data.
  void _ensurePublicRefresh() {
    if (_publicRefreshStarted) return;
    _publicRefreshStarted = true;
    if (_session.isAuthenticated) {
      unawaited(_runPublicSync(_sessionRevision));
    } else {
      unawaited(syncNow());
    }
  }

  void _emitSession(SessionState next) {
    final previousCommunity = _effectiveCommunity;
    final previousMode = _session.dataMode;
    _session = next;
    if (previousCommunity != _effectiveCommunity ||
        previousMode != next.dataMode) {
      _roadGraphs.removeWhere(
        (_, value) =>
            previousCommunity != _effectiveCommunity ||
            value.dataMode != next.dataMode,
      );
      _roadGraphRefreshStarted.clear();
      if (!_disposed) {
        _roadGraphCtrl.add(AppMode.operational);
        _roadGraphCtrl.add(AppMode.drill);
      }
    }
    if (!_disposed) _sessionCtrl.add(next);
  }

  /// Locks private scope after a stream 403 (revoked/refused). The session keeps
  /// its identity but `isPrivateScopeLocked` becomes true, so the UI stops
  /// showing private data until a rebootstrap.
  void _emitLockedSession() {
    if (!_session.isAuthenticated) return;
    final previousAccount = _session.accountId;
    _sessionRevision++;
    _emitSync(isSyncing: false);
    _emitSession(
      SessionState(
        role: _session.role,
        dataMode: _session.dataMode,
        appMode: _session.appMode,
        accountId: _session.accountId,
        membershipId: _session.membershipId,
        communityId: _session.communityId,
        communityLabel: _session.communityLabel,
        areaId: _session.areaId,
        deviceId: _session.deviceId,
        keyId: _session.keyId,
        leaseId: _session.leaseId,
        scopeEpoch: _session.scopeEpoch,
        mustChangePassword: _session.mustChangePassword,
        leaseStatus: LeaseStatus.revoked,
        leaseExpiresAtUtc: _session.leaseExpiresAtUtc,
        capabilities: _session.capabilities,
      ),
    );
    _clearGovernanceAndHandoverMemory();
    if (previousAccount != null) {
      unawaited(_scopedCache.purge(previousAccount));
    }
  }

  void _emitSync({
    bool? isSyncing,
    DateTime? lastServerContactUtc,
    String? errorMessage,
    Map<String, int>? outboxCounts,
  }) {
    int count(OutboxStatus status, int previous) =>
        outboxCounts == null ? previous : outboxCounts[status.name] ?? 0;
    _sync = SyncView(
      isSyncing: isSyncing ?? _sync.isSyncing,
      sseConnected: _realtime.isConnected,
      pendingCount: count(OutboxStatus.pending, _sync.pendingCount),
      relayedCount: count(OutboxStatus.relayed, _sync.relayedCount),
      conflictCount: count(OutboxStatus.conflict, _sync.conflictCount),
      rejectedCount: count(OutboxStatus.rejected, _sync.rejectedCount),
      reviewRequiredCount: count(
        OutboxStatus.reviewRequired,
        _sync.reviewRequiredCount,
      ),
      lastServerContactUtc: lastServerContactUtc ?? _sync.lastServerContactUtc,
      lastErrorMessage: errorMessage,
    );
    if (!_disposed) _syncCtrl.add(_sync);
  }

  @override
  Stream<SessionState> watchSession() async* {
    if (!_restoreAttempted) {
      _restoreAttempted = true;
      final revision = _sessionRevision;
      final stored = await _sessionClient.restore();
      if (stored != null && revision == _sessionRevision && !_changingSession) {
        // Restored sessions stay locked: wall clock is not proof that the lease
        // is still valid, so private scope unlocks only after online validation.
        _sessionRevision++;
        _emitSync(isSyncing: false);
        _session = _sessionClient.toSessionState(
          stored,
          leaseVerifiedOnline: false,
        );
        // A restored session has a token, so the wake stream may start (unless
        // initial password change is required); the server re-checks scope on
        // every request and stream, so a stale key fails closed (401/403).
        _realtime.setAuthenticated(
          !_session.mustChangePassword,
          sessionIdentity: ++_realtimeSessionIdentity,
        );
      }
    }
    yield _session;
    yield* _sessionCtrl.stream;
  }

  @override
  Stream<List<VolcanoView>> watchPublicVolcanoes() {
    _ensurePublicRefresh();
    return _cache.watchVolcanoes();
  }

  @override
  Stream<ReportVersionView?> watchLatestReport() {
    _ensurePublicRefresh();
    return _cache.watchLatestReport();
  }

  @override
  Stream<List<ReportVersionView>> watchCurrentReports() {
    _ensurePublicRefresh();
    return _cache.watchCurrentReports();
  }

  @override
  Stream<ReportVersionView?> watchCurrentReportFor(String volcanoId) {
    _ensurePublicRefresh();
    return _cache.watchCurrentReportFor(volcanoId);
  }

  String? get _effectiveCommunity {
    final c = _session.communityId?.trim();
    if (c != null && c.isNotEmpty) return c;
    return _publicCommunity;
  }

  Future<T> _withBearerRetry<T>(
    Future<T> Function(String accessToken) call,
  ) async {
    if (!_session.isAuthenticated) {
      throw AppFailure.unauthorized();
    }
    if (_session.mustChangePassword) {
      throw AppFailure.forbidden(
        code: 'PASSWORD_CHANGE_REQUIRED',
        userMessage: 'Ubah kata sandi awal terlebih dahulu.',
      );
    }
    if (_session.isPrivateScopeLocked) {
      throw AppFailure.forbidden(
        code: 'SCOPE_REVERIFICATION_REQUIRED',
        userMessage:
            'Sesi atau izin perangkat perlu diverifikasi ulang online.',
      );
    }
    final tokenRes = await _sessionClient.accessToken();
    if (tokenRes.failureOrNull case final failure?) throw failure;
    final token = tokenRes.dataOrNull!;
    try {
      return await call(token);
    } on AppFailure catch (failure) {
      if (failure.kind != AppFailureKind.unauthorized ||
          failure.code == 'KEY_REVOKED' ||
          failure.code == 'TOKEN_REUSED') {
        rethrow;
      }
      final refreshed = await _sessionClient.refreshAfterUnauthorized();
      if (refreshed.failureOrNull case final refreshErr?) throw refreshErr;
      return call(refreshed.dataOrNull!);
    }
  }

  Future<T?> _ignoreNotRouted<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on AppFailure catch (failure) {
      if (failure.kind == AppFailureKind.unavailable ||
          failure.kind == AppFailureKind.notFound) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> _refreshRoadGraphFor(
    AppMode mode, {
    required DataMode dataMode,
  }) async {
    final community = _effectiveCommunity;
    if (community == null || mode != AppMode.operational) return;
    final revision = _sessionRevision;
    final graph = await _ignoreNotRouted(
      () => _roadReportsApi.fetchRoadGraph(
        community: community,
        mode: mode,
        expectedDataMode: dataMode,
      ),
    );
    if (graph != null &&
        _isCurrent(revision) &&
        _effectiveCommunity == community) {
      await _cache.replaceRoadGraphSnapshot(
        communityId: community,
        graph: graph,
        cachedAtUtc: DateTime.now().toUtc(),
      );
      if (_isCurrent(revision) && _effectiveCommunity == community) {
        _roadGraphs[mode] = graph;
        _roadGraphCtrl.add(mode);
      }
    }
  }

  Future<void> _hydrateRoadGraphFromCache(AppMode mode) async {
    final community = _effectiveCommunity;
    if (community == null) return;
    final revision = _sessionRevision;
    if (_roadGraphs[mode] != null &&
        _roadGraphs[mode]!.dataMode == _session.dataMode) {
      return;
    }
    final cached = await _cache.readRoadGraphSnapshot(
      mode: mode,
      dataMode: _session.dataMode,
      communityId: community,
    );
    if (cached != null &&
        _isCurrent(revision) &&
        _effectiveCommunity == community &&
        _roadGraphs[mode] == null) {
      _roadGraphs[mode] = cached;
      _roadGraphCtrl.add(mode);
    }
  }

  Future<void> _flushRoadReportDrafts(SessionState session) async {
    final revision = _sessionRevision;
    _requirePrivateScope(session, revision);
    final accountId = session.accountId;
    final communityId = session.communityId;
    if (accountId == null || communityId == null) return;
    final drafts = await _cache.listRoadReportDraftRows(
      accountId: accountId,
      communityId: communityId,
      mode: session.appMode,
      dataMode: session.dataMode,
    );
    if (drafts.isEmpty) return;

    final labels = <String, String>{
      if (_roadGraphs[session.appMode] != null)
        for (final s in _roadGraphs[session.appMode]!.segments)
          s.segmentId: s.label,
    };

    for (final row in drafts) {
      String? photo;
      if (row.photoBase64 case final sealed?) {
        try {
          photo = await _scopedCache.openRoadPhoto(
            session,
            row.draftId,
            sealed,
          );
        } on AppFailure {
          continue;
        }
      }
      final command = CreateRoadReportCommand(
        idempotencyKey: row.draftId,
        mode: session.appMode,
        graphVersion:
            row.graphVersion ?? _roadGraphs[session.appMode]?.graphVersion ?? 1,
        segmentId: row.segmentId,
        category: RoadReportCategory.values.firstWhere(
          (c) => c.wireName == row.category,
          orElse: () => RoadReportCategory.other,
        ),
        direction: RoadDirection.values
            .where((direction) => direction.wireName == row.direction)
            .firstOrNull,
        profile: RoadTravelProfile.values
            .where((profile) => profile.wireName == row.profile)
            .firstOrNull,
        observedAtUtc: row.observedAtUtc.toUtc(),
        note: row.note,
        photoBase64: photo,
      );
      _requirePrivateScope(session, revision);
      try {
        final created = await _withBearerRetry((token) {
          _requirePrivateScope(session, revision);
          return _roadReportsApi.submitRoadReport(
            command: command,
            accessToken: token,
            expectedDataMode: session.dataMode,
            expectedScopeEpoch: session.scopeEpoch,
            segmentLabels: labels,
          );
        });
        await _cache.deleteRoadReportDraft(row.draftId);
        _requireRevision(revision);
        final current = List<RoadReportView>.from(
          _roadReports[session.appMode] ?? const <RoadReportView>[],
        );
        current.removeWhere((r) => r.reportId == created.reportId);
        current.insert(0, created);
        _roadReports[session.appMode] = List<RoadReportView>.unmodifiable(
          current,
        );
        if (!_disposed) _roadReportsCtrl.add(session.appMode);
      } on AppFailure catch (failure) {
        if (!_isCurrent(revision)) return;
        if (failure.kind == AppFailureKind.offline ||
            failure.kind == AppFailureKind.timeout ||
            failure.kind == AppFailureKind.rateLimited) {
          break;
        }
        await _cache.saveRoadReportDraft(
          accountId: accountId,
          communityId: communityId,
          dataMode: session.dataMode,
          command: command,
          segmentLabel: row.segmentLabel,
          lastErrorCode: failure.code,
        );
      }
    }
  }

  Future<void> _refreshInboxFor(AppMode mode) async {
    final items = await _withBearerRetry(
      (token) => _inboxApi.fetchInbox(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_disposed) {
      _inbox = List<InboxItemView>.unmodifiable(items);
      _inboxCtrl.add(_inbox);
    }
  }

  Future<void> _refreshRoadReportsFor(AppMode mode) async {
    final labels = <String, String>{
      if (_roadGraphs[mode] != null)
        for (final s in _roadGraphs[mode]!.segments) s.segmentId: s.label,
    };
    try {
      final items = await _withBearerRetry(
        (token) => _roadReportsApi.fetchRoadReports(
          mode: mode,
          accessToken: token,
          expectedDataMode: _session.dataMode,
          expectedScopeEpoch: _session.scopeEpoch,
          segmentLabels: labels,
        ),
      );
      if (!_disposed) {
        _roadReports[mode] = List<RoadReportView>.unmodifiable(items);
        _roadReportsCtrl.add(mode);
      }
    } on AppFailure catch (failure) {
      // Residents and volunteers without `verify_road_report` capability
      // receive 403 FORBIDDEN on the verifier queue; treat queue as empty
      // without poisoning sync or blocking their ability to submit reports.
      if (failure.kind == AppFailureKind.forbidden &&
          failure.code == 'FORBIDDEN') {
        if (!_disposed) {
          _roadReports[mode] = const <RoadReportView>[];
          _roadReportsCtrl.add(mode);
        }
        return;
      }
      if (failure.kind == AppFailureKind.unavailable ||
          failure.kind == AppFailureKind.notFound) {
        return;
      }
      rethrow;
    }
  }

  Future<void> _refreshCommunityRoadReportsFor(AppMode mode) async {
    final labels = <String, String>{
      if (_roadGraphs[mode] != null)
        for (final s in _roadGraphs[mode]!.segments) s.segmentId: s.label,
    };
    try {
      final items = await _withBearerRetry(
        (token) => _roadReportsApi.fetchCommunityRoadReports(
          mode: mode,
          accessToken: token,
          expectedDataMode: _session.dataMode,
          expectedScopeEpoch: _session.scopeEpoch,
          segmentLabels: labels,
        ),
      );
      if (!_disposed) {
        _communityRoadReports[mode] = List<RoadReportView>.unmodifiable(items);
        _communityRoadReportsCtrl.add(mode);
      }
    } on AppFailure catch (failure) {
      if (failure.kind == AppFailureKind.forbidden ||
          failure.kind == AppFailureKind.unavailable ||
          failure.kind == AppFailureKind.notFound) {
        return;
      }
      rethrow;
    }
  }

  @override
  Stream<List<GuideItemView>> watchPublicGuides() {
    _ensurePublicRefresh();
    return watchSession()
        .map((s) => s.dataMode)
        .distinct()
        .asyncExpand((mode) => _cache.watchGuides(dataMode: mode));
  }

  @override
  Stream<List<SiteView>> watchPublicSites() {
    _ensurePublicRefresh();
    return watchSession()
        .map((s) => s.dataMode)
        .distinct()
        .asyncExpand((mode) => _cache.watchSites(dataMode: mode));
  }

  @override
  Stream<SyncView> watchSync() async* {
    yield _sync;
    yield* _syncCtrl.stream;
  }

  @override
  Future<AppResult<SyncRunResult>> syncNow({AppMode? mode}) {
    final revision = _sessionRevision;
    final session = _session.withAppMode(mode ?? _session.appMode);
    final pending = _syncInFlight;
    if (pending != null && pending.revision == revision) {
      if (pending.mode == session.appMode) return pending.future;
      return pending.future.then((_) {
        if (!_isCurrent(revision)) {
          return AppError<SyncRunResult>(_sessionChanged());
        }
        return syncNow(mode: session.appMode);
      });
    }

    final pendingBootstrap = _bootstrapInFlight;
    late final Future<AppResult<SyncRunResult>> attempt;
    attempt =
        (session.isAuthenticated
                ? _runAuthenticatedSync(
                    session,
                    revision,
                    pendingBootstrap?.revision == revision
                        ? pendingBootstrap?.future
                        : null,
                  )
                : _runPublicSync(revision))
            .whenComplete(() {
              if (identical(_syncInFlight?.future, attempt)) {
                _syncInFlight = null;
              }
            });
    _syncInFlight = (
      revision: revision,
      mode: session.appMode,
      future: attempt,
    );
    return attempt;
  }

  Future<void> _pullForRealtime(int generation, bool Function() isCurrent) {
    if (!isCurrent() || _disposed) return Future<void>.value();
    final session = _session;
    final key = (
      generation: generation,
      accountId: session.accountId,
      membershipId: session.membershipId,
      communityId: session.communityId,
      scopeEpoch: session.scopeEpoch,
      appMode: session.appMode,
      dataMode: session.dataMode,
    );
    final pending = _realtimePullsInFlight[key];
    if (pending != null) return pending;

    final revision = _sessionRevision;
    bool isActive() => _isCurrent(revision) && isCurrent();
    final hasPrivateScope =
        session.isAuthenticated &&
        session.communityId != null &&
        session.membershipId != null &&
        session.scopeEpoch >= 1 &&
        !session.mustChangePassword &&
        session.leaseStatus != LeaseStatus.revoked;
    late final Future<void> attempt;
    final future = hasPrivateScope
        ? _runAuthenticatedSync(
            session,
            revision,
            _bootstrapInFlight?.revision == revision
                ? _bootstrapInFlight?.future
                : null,
            isCurrent: isActive,
          )
        : _runPublicSync(revision, isCurrent: isActive);
    attempt = future.then<void>((_) {}).whenComplete(() {
      if (identical(_realtimePullsInFlight[key], attempt)) {
        _realtimePullsInFlight.remove(key);
      }
    });
    _realtimePullsInFlight[key] = attempt;
    return attempt;
  }

  AppFailure _supersededSyncFailure() => AppFailure.conflict(
    code: 'SYNC_SUPERSEDED',
    userMessage: 'Pembaruan lama dibatalkan setelah sesi atau koneksi berubah.',
  );

  Future<AppResult<SyncRunResult>> _runPublicSync(
    int revision, {
    bool reportStatus = true,
    bool Function()? isCurrent,
  }) => guardIo(() async {
    bool isActive() =>
        _isCurrent(revision) && (isCurrent == null || isCurrent());

    void requireActive() {
      if (!isActive()) throw _supersededSyncFailure();
    }

    final tracksStatus =
        reportStatus && (!_session.isAuthenticated || _syncInFlight == null);
    if (tracksStatus && isActive()) _emitSync(isSyncing: true);
    try {
      requireActive();
      final page = await _api.fetchVolcanoes();
      requireActive();
      // Public provenance must not overwrite an authenticated identity, and a
      // server that reports a different mode than the active session means the
      // session is stale. Reject before touching the cache or the session.
      if (_session.isAuthenticated && page.dataMode != _session.dataMode) {
        throw AppFailure.conflict(
          code: 'DATA_MODE_MISMATCH',
          userMessage: 'Mode data server berbeda dengan sesi aktif.',
        );
      }
      final reports = <ReportVersionView>[];
      for (final volcano in page.volcanoes) {
        final fetched = await _api.fetchReports(
          volcano.id,
          volcanoName: volcano.name,
          expectedMode: page.dataMode,
        );
        requireActive();
        reports.addAll(fetched);
      }
      requireActive();
      final now = DateTime.now().toUtc();
      // One transaction for the whole snapshot: catalogue and reports can never
      // be published from two different fetches. A generation change during
      // the transaction aborts it instead of publishing stale rows.
      final committed = await _cache.replaceSnapshot(
        volcanoes: page.volcanoes,
        reports: reports,
        dataMode: page.dataMode,
        cachedAtUtc: now,
        canCommit: isActive,
      );
      if (!committed) throw _supersededSyncFailure();
      requireActive();
      var pulledCount = page.volcanoes.length + reports.length;
      final guides = await _ignoreNotRouted(
        () => _api.fetchGuides(expectedMode: page.dataMode),
      );
      requireActive();
      if (guides != null) {
        await _cache.replaceGuidesSnapshot(
          guides: guides,
          dataMode: page.dataMode,
        );
        requireActive();
        pulledCount += guides.length;
      }
      final sites = await _ignoreNotRouted(
        () => _api.fetchSites(expectedMode: page.dataMode),
      );
      requireActive();
      if (sites != null) {
        await _cache.replaceSitesSnapshot(
          sites: sites,
          dataMode: page.dataMode,
        );
        requireActive();
        pulledCount += sites.length;
      }
      if (isActive()) {
        await _refreshRoadGraphFor(
          AppMode.operational,
          dataMode: page.dataMode,
        );
      }
      requireActive();
      // Only a guest session takes its mode from a public fetch. An
      // authenticated session keeps the identity it logged in with.
      if (isActive() && !_session.isAuthenticated) {
        _emitSession(SessionState.guest(dataMode: page.dataMode));
      }
      if (tracksStatus && isActive()) {
        _emitSync(isSyncing: false, lastServerContactUtc: now);
      }
      return SyncRunResult(
        pushedAccepted: 0,
        pushedDuplicate: 0,
        pushedConflict: 0,
        pushedRejected: 0,
        pulledChanges: pulledCount,
        ranAtUtc: now,
      );
    } on AppFailure catch (failure) {
      if (tracksStatus && isActive()) {
        _emitSync(isSyncing: false, errorMessage: failure.userMessage);
      }
      rethrow;
    } finally {
      if (tracksStatus && isActive() && _sync.isSyncing) {
        _emitSync(isSyncing: false);
      }
    }
  });

  @override
  Future<AppResult<SessionState>> login({
    required String username,
    required String password,
    required String deviceLabel,
  }) => guardIo(() async {
    final previousAccount = _session.accountId;
    final revision = _beginSessionChange();
    try {
      final result = await _sessionClient.login(
        username: username,
        password: password,
        deviceLabel: deviceLabel,
      );
      if (result.failureOrNull case final failure?) throw failure;
      final stored = result.dataOrNull!;
      _requireRevision(revision);
      if (previousAccount != null && previousAccount != stored.accountId) {
        await _scopedCache.purge(previousAccount);
      }
      _requireRevision(revision);
      final state = _sessionClient.toSessionState(
        stored,
        leaseVerifiedOnline: true,
      );
      _restoreAttempted = true;
      _inbox = const <InboxItemView>[];
      if (!_disposed) _inboxCtrl.add(_inbox);
      _roadReports.clear();
      _communityRoadReports.clear();
      _roadGraphRefreshStarted.clear();
      _clearGovernanceAndHandoverMemory();
      _emitSession(state);
      _realtime.setAuthenticated(
        !state.mustChangePassword,
        sessionIdentity: ++_realtimeSessionIdentity,
      );
      return state;
    } finally {
      if (revision == _sessionRevision) _changingSession = false;
    }
  });

  @override
  Future<AppResult<void>> logout({bool discardPendingConfirmed = false}) =>
      guardIo(() async {
        final previous = _session;
        final revision = _beginSessionChange();
        _realtime.setAuthenticated(false);
        _restoreAttempted = true;
        _inbox = const <InboxItemView>[];
        if (!_disposed) _inboxCtrl.add(_inbox);
        _roadReports.clear();
        _communityRoadReports.clear();
        _roadGraphs.remove(AppMode.drill);
        _clearGovernanceAndHandoverMemory();
        if (!_disposed) {
          _roadReportsCtrl.add(AppMode.operational);
          _roadReportsCtrl.add(AppMode.drill);
          _communityRoadReportsCtrl.add(AppMode.operational);
          _communityRoadReportsCtrl.add(AppMode.drill);
        }
        _emitSession(SessionState.guest(dataMode: previous.dataMode));
        try {
          // Start local purging before waiting on server revocation.
          final purge = previous.accountId == null
              ? Future<void>.value()
              : _scopedCache.purge(previous.accountId!);
          await Future.wait([purge, _sessionClient.logout()]);
          _requireRevision(revision);
        } finally {
          if (revision == _sessionRevision) _changingSession = false;
        }
      });

  @override
  Future<AppResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) => guardIo(() async {
    final revision = _beginSessionChange();
    try {
      final result = await _sessionClient.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      final stored = await _sessionClient.restore();
      _requireRevision(revision);
      if (stored != null) {
        final next = _sessionClient.toSessionState(
          stored,
          leaseVerifiedOnline: true,
        );
        _emitSession(next);
        _realtime.setAuthenticated(
          !next.mustChangePassword,
          sessionIdentity: ++_realtimeSessionIdentity,
        );
      }
      if (result.failureOrNull case final failure?) throw failure;
    } finally {
      if (revision == _sessionRevision) _changingSession = false;
    }
  });

  @override
  Future<AppResult<BootstrapSnapshot>> bootstrap({AppMode? mode}) {
    final revision = _sessionRevision;
    final session = _session.withAppMode(mode ?? _session.appMode);
    final pending = _bootstrapInFlight;
    if (pending != null && pending.revision == revision) {
      if (pending.mode == session.appMode) return pending.future;
      return pending.future.then((_) {
        if (!_isCurrent(revision)) {
          return AppError<BootstrapSnapshot>(_sessionChanged());
        }
        return bootstrap(mode: session.appMode);
      });
    }

    final pendingSync = _syncInFlight;
    late final Future<AppResult<BootstrapSnapshot>> attempt;
    attempt =
        guardIo(() async {
          try {
            if (pendingSync?.revision == revision) await pendingSync!.future;
            final snapshot = await _fetchAndInstallBootstrap(session, revision);
            return BootstrapSnapshot(
              session: _session,
              cursor: snapshot.snapshot.cursor,
              serverTimeUtc: snapshot.snapshot.serverTimeUtc,
              dataMode: snapshot.snapshot.dataMode,
            );
          } on AppFailure catch (failure) {
            await _lockOnDeniedScope(session, revision, failure);
            rethrow;
          }
        }).whenComplete(() {
          if (identical(_bootstrapInFlight?.future, attempt)) {
            _bootstrapInFlight = null;
          }
        });
    _bootstrapInFlight = (
      revision: revision,
      mode: session.appMode,
      future: attempt,
    );
    return attempt;
  }

  Future<SyncBootstrap> _fetchAndInstallBootstrap(
    SessionState session,
    int revision, {
    bool Function()? isCurrent,
  }) async {
    void assertActive() {
      _requirePrivateScope(session, revision);
      if (isCurrent != null && !isCurrent()) throw _supersededSyncFailure();
    }

    assertActive();
    final snapshot = await _sessionClient.scopedRequest(
      session,
      (identity) => _syncApi.bootstrap(session: session, identity: identity),
    );
    await _scopedCache.install(session, snapshot, assertCurrent: assertActive);
    assertActive();
    final resolved = snapshot.snapshot.session;
    if (resolved.role != _session.role ||
        resolved.capabilities.length != _session.capabilities.length ||
        !resolved.capabilities.containsAll(_session.capabilities)) {
      _emitSession(resolved);
    }
    return snapshot;
  }

  @override
  Future<AppResult<SessionState>> reverifySession() => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    try {
      final verified = await _sessionClient.reverifyOnlineLease(session);
      _requireRevision(revision);
      if (verified == null) {
        throw AppFailure.forbidden(
          code: 'LEASE_REVERIFICATION_REQUIRED',
          userMessage:
              'Verifikasi perangkat belum berhasil. Silakan masuk ulang saat terhubung.',
        );
      }
      final next = _sessionClient
          .toSessionState(verified, leaseVerifiedOnline: true)
          .withAppMode(session.appMode);
      _emitSession(next);
      if (!next.isPrivateScopeLocked && !next.mustChangePassword) {
        _realtime.setAuthenticated(
          true,
          sessionIdentity: ++_realtimeSessionIdentity,
        );
        unawaited(_ignoreNotRouted(() => _refreshInboxFor(next.appMode)));
        if (next.role != UserRole.warga) {
          unawaited(_ignoreNotRouted(() => _refreshManagedAccounts()));
        }
      }
      return next;
    } on AppFailure catch (failure) {
      await _lockOnDeniedScope(session, revision, failure);
      rethrow;
    }
  });

  Future<AppResult<SyncRunResult>> _runAuthenticatedSync(
    SessionState session,
    int revision,
    Future<AppResult<BootstrapSnapshot>>? pendingBootstrap, {
    bool Function()? isCurrent,
  }) => guardIo(() async {
    bool isActive() =>
        _isCurrent(revision) && (isCurrent == null || isCurrent());

    void assertActive() {
      _requirePrivateScope(session, revision);
      if (isCurrent != null && !isCurrent()) throw _supersededSyncFailure();
    }

    _emitSync(isSyncing: true);
    final publicRefresh = _runPublicSync(
      revision,
      reportStatus: false,
      isCurrent: isCurrent,
    );
    try {
      assertActive();
      if (pendingBootstrap != null) {
        final result = await pendingBootstrap;
        if (result.failureOrNull case final failure?) throw failure;
        assertActive();
      }
      final pushed = await _outbox.push(
        session: session,
        auth: _sessionClient,
        api: _syncApi,
        assertCurrent: assertActive,
      );
      final counts = await _outbox.counts(session);
      assertActive();
      _emitSync(outboxCounts: counts);
      final pulledChanges = await _pullScopedChanges(
        session,
        revision,
        isCurrent: isCurrent,
      );
      if (isActive() &&
          !session.mustChangePassword &&
          !session.isPrivateScopeLocked) {
        await _ignoreNotRouted(() => _refreshInboxFor(session.appMode));
        assertActive();
        await _refreshRoadGraphFor(session.appMode, dataMode: session.dataMode);
        assertActive();
        await _flushRoadReportDrafts(session);
        assertActive();
        await _refreshRoadReportsFor(session.appMode);
        assertActive();
        await _refreshCommunityRoadReportsFor(session.appMode);
        assertActive();
        if (_canRelayQr(session.role)) {
          await _ignoreNotRouted(
            () => _outbox.refreshTrustRoster(session, _sessionClient, _authApi),
          );
          assertActive();
        }
        if (session.role != UserRole.warga) {
          await _ignoreNotRouted(() => _refreshManagedAccounts());
          assertActive();
          await _ignoreNotRouted(() => _refreshHandoversFor(session.appMode));
          assertActive();
          await _ignoreNotRouted(() => _refreshVisitorsFor(session.appMode));
          assertActive();
          await _ignoreNotRouted(() => _refreshFollowupsFor(session.appMode));
          assertActive();
          if (session.role == UserRole.koordinatorDesa ||
              session.role == UserRole.koordinatorRt) {
            await _ignoreNotRouted(() => _refreshReviewsFor(session.appMode));
            assertActive();
            await _ignoreNotRouted(
              () => _refreshContingencyFor(session.appMode),
            );
            assertActive();
          }
        }
      }
      final public = await publicRefresh;
      assertActive();
      if (public.failureOrNull case final failure?) throw failure;
      await _refreshRoadGraphFor(session.appMode, dataMode: session.dataMode);
      assertActive();
      final now = DateTime.now().toUtc();
      _emitSync(isSyncing: false, lastServerContactUtc: now);
      return SyncRunResult(
        pushedAccepted: pushed.accepted,
        pushedDuplicate: pushed.duplicate,
        pushedConflict: pushed.conflict,
        pushedRejected: pushed.rejected,
        pulledChanges: pulledChanges,
        ranAtUtc: now,
      );
    } on AppFailure catch (failure) {
      await _lockOnDeniedScope(session, revision, failure);
      if (isActive()) {
        _emitSync(isSyncing: false, errorMessage: failure.userMessage);
      }
      rethrow;
    } finally {
      await publicRefresh;
      if (isActive() && _sync.isSyncing) _emitSync(isSyncing: false);
    }
  });

  Future<int> _pullScopedChanges(
    SessionState session,
    int revision, {
    bool Function()? isCurrent,
  }) async {
    void assertActive() {
      _requirePrivateScope(session, revision);
      if (isCurrent != null && !isCurrent()) throw _supersededSyncFailure();
    }

    assertActive();
    var canReset = true;
    var pulledChanges = 0;
    const maxPages = 20;
    for (var pageIndex = 0; pageIndex < maxPages; pageIndex++) {
      assertActive();
      var prior = await _scopedCache.read(session);
      if (prior == null) {
        await _fetchAndInstallBootstrap(
          session,
          revision,
          isCurrent: isCurrent,
        );
        prior = await _scopedCache.read(session);
        if (prior == null) throw AppFailure.storageFailure();
      }
      final checkpoint = prior;
      try {
        final page = await _sessionClient.scopedRequest(
          session,
          (identity) => _syncApi.pullPage(
            cursor: checkpoint.cursor,
            mode: session.appMode,
            accessToken: identity.accessToken,
            expectedDataMode: session.dataMode,
            expectedScopeEpoch: session.scopeEpoch,
            expectedEpoch: checkpoint.epoch,
            lastCommittedSequence: checkpoint.lastSequence,
            expectedCommunityId: session.communityId,
          ),
        );
        await _scopedCache.apply(
          session,
          checkpoint,
          page,
          assertCurrent: assertActive,
        );
        assertActive();
        pulledChanges += page.changes.length;
        if (!page.hasMore) return pulledChanges;
      } on AppFailure catch (failure) {
        if (failure.code != 'CURSOR_RESET_REQUIRED') rethrow;
        assertActive();
        await _scopedCache.resetCheckpoint(session);
        if (!canReset) rethrow;
        canReset = false;
        pulledChanges = 0;
      }
    }
    throw AppFailure(
      kind: AppFailureKind.unavailable,
      code: 'SYNC_MORE_PENDING',
      userMessage: 'Masih ada pembaruan. Lanjutkan sinkronisasi.',
      isRetryable: true,
    );
  }

  int _beginSessionChange() {
    _changingSession = true;
    _emitSync(isSyncing: false, outboxCounts: const {});
    return ++_sessionRevision;
  }

  bool _isCurrent(int revision) => !_disposed && _sessionRevision == revision;

  void _requireRevision(int revision) {
    if (!_isCurrent(revision)) throw _sessionChanged();
  }

  AppFailure _sessionChanged() => AppFailure.conflict(
    code: 'SESSION_CHANGED',
    userMessage: 'Sesi sudah berubah. Muat ulang aplikasi.',
  );

  void _requirePrivateScope(SessionState session, int revision) {
    _requireRevision(revision);
    if (_changingSession) {
      throw AppFailure.conflict(
        code: 'SESSION_CHANGED',
        userMessage: 'Tunggu sampai perubahan sesi selesai.',
      );
    }
    if (!session.isAuthenticated ||
        session.communityId == null ||
        session.membershipId == null ||
        session.scopeEpoch < 1) {
      throw AppFailure.unauthorized();
    }
    if (session.mustChangePassword) {
      throw AppFailure.forbidden(code: 'PASSWORD_CHANGE_REQUIRED');
    }
    if (session.leaseStatus == LeaseStatus.revoked) {
      throw AppFailure.forbidden(code: 'SCOPE_REVERIFICATION_REQUIRED');
    }
  }

  Future<void> _lockOnDeniedScope(
    SessionState session,
    int revision,
    AppFailure failure,
  ) async {
    final accountId = session.accountId;
    if (accountId == null ||
        _disposed ||
        revision != _sessionRevision ||
        _changingSession ||
        failure.code == 'PASSWORD_CHANGE_REQUIRED' ||
        failure.code == 'SCOPE_REVERIFICATION_REQUIRED') {
      return;
    }
    if (failure.kind == AppFailureKind.forbidden ||
        failure.kind == AppFailureKind.unauthorized ||
        failure.code == 'SCOPE_EPOCH_MISMATCH' ||
        failure.code == 'DATA_MODE_MISMATCH') {
      _sessionRevision++;
      _realtime.setAuthenticated(false);
      _emitSync(isSyncing: false, errorMessage: failure.userMessage);
      _emitSession(
        SessionState(
          role: session.role,
          dataMode: session.dataMode,
          appMode: session.appMode,
          accountId: session.accountId,
          membershipId: session.membershipId,
          communityId: session.communityId,
          areaId: session.areaId,
          scopeEpoch: session.scopeEpoch,
          leaseStatus: LeaseStatus.revoked,
        ),
      );
      await _scopedCache.purge(accountId);
      _clearGovernanceAndHandoverMemory();
    }
  }

  void _clearGovernanceAndHandoverMemory() {
    _reviews.clear();
    _visitors.clear();
    _followups.clear();
    _contingencyJournals.clear();
    _handovers.clear();
    _recoveryCases.clear();
    _lifecyclePhases.clear();
    _managedAccounts = const <ManagedAccountView>[];
    _lazyRefreshStarted.clear();
    if (!_disposed) {
      _managedAccountsCtrl.add(_managedAccounts);
      for (final mode in AppMode.values) {
        _governanceCtrl.add(mode);
        _handoverCtrl.add(mode);
        _recoveryCtrl.add(mode);
      }
    }
  }

  @override
  bool get supportsInbox => true;

  @override
  Future<AppResult<void>> markInboxRead(String itemId) => guardIo(() async {
    await _withBearerRetry(
      (token) => _inboxApi.markRead(
        itemId: itemId,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    _inbox = List<InboxItemView>.unmodifiable(
      _inbox.map(
        (item) => item.id == itemId
            ? InboxItemView(
                id: item.id,
                kind: item.kind,
                title: item.title,
                body: item.body,
                createdAtUtc: item.createdAtUtc,
                isRead: true,
                refEntityKind: item.refEntityKind,
                refEntityId: item.refEntityId,
              )
            : item,
      ),
    );
    if (!_disposed) _inboxCtrl.add(_inbox);
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.ackReceived,
    subjectKind: SubjectKind.household,
    subjectId: command.householdId,
    cycleId: command.cycleId,
    reportVersionId: command.reportVersionId,
    valid:
        const {
          'app',
          'wa_reply',
          'phone',
          'radio_reply',
          'visit',
        }.contains(command.channel) &&
        const {'self', 'assisted'}.contains(command.confirmationMethod),
    payload: {
      'channel': command.channel,
      'confirmation_method': command.confirmationMethod,
      'task_id': ?command.taskId,
    },
  );

  @override
  Future<AppResult<EventLocalReceipt>> enqueueHelpRequest(
    HelpRequestCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.helpRequested,
    subjectKind: command.subjectKind,
    subjectId: command.subjectId,
    cycleId: command.cycleId,
    operationId: command.operationId,
    valid:
        (command.subjectKind == SubjectKind.household ||
            command.subjectKind == SubjectKind.resident) &&
        (command.cycleId != null || command.operationId != null) &&
        const {
          'mobility',
          'information_access',
          'transport',
          'escort',
          'other',
        }.contains(command.category),
    payload: {
      'category': command.category,
      'subject_ref_id': command.subjectId,
      'task_id': ?command.taskId,
    },
  );

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskStart(
    TaskStartCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.taskStarted,
    subjectKind: SubjectKind.task,
    subjectId: command.taskId,
    expectedVersion: command.expectedVersion,
    valid: command.expectedVersion > 0,
    payload: const {},
  );

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.taskOutcome,
    subjectKind: SubjectKind.task,
    subjectId: command.taskId,
    expectedVersion: command.expectedVersion,
    valid:
        command.expectedVersion > 0 &&
        const {
          'DELIVERED',
          'ASSISTED',
          'UNREACHABLE',
          'FOLLOW_UP_REQUIRED',
        }.contains(command.outcomeCode),
    payload: {'outcome': command.outcomeCode},
  );

  Future<AppResult<EventLocalReceipt>> _enqueueOutbox({
    required AppMode mode,
    required Jaga2EventType type,
    required SubjectKind subjectKind,
    required String subjectId,
    required bool valid,
    required Map<String, Object?> payload,
    String? cycleId,
    String? reportVersionId,
    String? operationId,
    String? journalId,
    int? expectedVersion,
  }) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session.withAppMode(mode);
    _requirePrivateScope(session, revision);
    if (!valid) {
      throw AppFailure.validation(
        code: 'INVALID_EVENT_CONTEXT',
        userMessage:
            'Data untuk mencatat tindakan belum lengkap atau tidak valid.',
      );
    }
    if ((subjectKind == SubjectKind.task ||
            subjectKind == SubjectKind.visitor ||
            type == Jaga2EventType.contingencyObserved) &&
        session.role == UserRole.warga) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    final receipt = await _outbox.enqueue(
      session: session,
      auth: _sessionClient,
      assertCurrent: () => _requirePrivateScope(session, revision),
      type: type,
      subjectKind: subjectKind,
      subjectId: subjectId,
      payload: payload,
      cycleId: cycleId,
      reportVersionId: reportVersionId,
      operationId: operationId,
      journalId: journalId,
      expectedVersion: expectedVersion,
    );
    if (_isCurrent(revision)) {
      // Persistence succeeded even if refreshing the status view fails.
      final counts = await guardIo(() => _outbox.counts(session));
      if (_isCurrent(revision)) {
        final values = counts.dataOrNull;
        if (values != null) {
          _emitSync(outboxCounts: values);
        }
      }
    }
    return receipt;
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsReport(
    WhereaboutsReportCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.whereaboutsReported,
    subjectKind: SubjectKind.resident,
    subjectId: command.residentId,
    operationId: command.operationId,
    valid:
        const {
          'REPORTED_HOME',
          'REPORTED_ELSEWHERE',
          'REPORTED_IN_TRANSIT',
        }.contains(command.statusCode) &&
        command.reportMethod.trim().isNotEmpty,
    payload: {
      'status': command.statusCode,
      'site_id': ?command.siteId,
      'report_method': command.reportMethod.trim(),
    },
  );

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsVerification(
    WhereaboutsVerifyCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.whereaboutsVerified,
    subjectKind: SubjectKind.resident,
    subjectId: command.residentId,
    operationId: command.operationId,
    expectedVersion: command.expectedVersion,
    valid:
        command.expectedVersion > 0 &&
        const {
          'VERIFIED_DEPARTED',
          'VERIFIED_ASSEMBLY',
          'VERIFIED_SHELTER',
          'VERIFIED_ELSEWHERE',
          'VERIFIED_RETURNED',
        }.contains(command.verifiedKind) &&
        const {
          'officer_physical',
          'trusted_counterpart',
        }.contains(command.methodCode) &&
        ((command.verifiedKind != 'VERIFIED_SHELTER' &&
                command.verifiedKind != 'VERIFIED_ASSEMBLY') ||
            (command.siteId != null && command.siteId!.trim().isNotEmpty)),
    payload: {
      'verified_kind': command.verifiedKind,
      'site_id': ?command.siteId,
      'method': command.methodCode,
      if (command.evidenceRef != null && command.evidenceRef!.trim().isNotEmpty)
        'evidence_ref': command.evidenceRef!.trim(),
    },
  );

  @override
  Future<AppResult<EventLocalReceipt>> enqueueContingencyObservation(
    ContingencyObservationCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.contingencyObserved,
    subjectKind: SubjectKind.journal,
    subjectId: command.journalId,
    valid:
        command.authorityRef.trim().isNotEmpty &&
        command.authorityRef.trim().length <= 64 &&
        command.observedStatusCode.trim().isNotEmpty &&
        command.observedStatusCode.trim().length <= 32,
    payload: {
      'authority_ref': command.authorityRef.trim(),
      'site_id': ?command.siteId,
      'kind': command.observedStatusCode.trim(),
    },
  );

  @override
  Future<AppResult<EventLocalReceipt>> enqueueVisitorObservation(
    VisitorObservationCommand command,
  ) => _enqueueOutbox(
    mode: command.mode,
    type: Jaga2EventType.visitorObserved,
    subjectKind: SubjectKind.visitor,
    subjectId: command.visitorId,
    operationId: command.operationId,
    journalId: command.journalId,
    valid:
        ((command.operationId != null &&
                command.operationId!.trim().isNotEmpty) ||
            (command.journalId != null &&
                command.journalId!.trim().isNotEmpty)) &&
        command.siteId.trim().isNotEmpty &&
        command.observationCode.trim().isNotEmpty &&
        command.observationCode.trim().length <= 32,
    payload: {
      'site_id': command.siteId.trim(),
      'observation_code': command.observationCode.trim(),
    },
  );

  @override
  bool get supportsOnlineAdmin => _canReadCoordinatorEndpoints;

  @override
  bool get supportsTaskReassignment => false;

  @override
  List<VolunteerCandidateView> volunteerCandidates() {
    if (!_canReadCoordinatorEndpoints) {
      return const <VolunteerCandidateView>[];
    }
    final myArea = _session.areaId;
    return _managedAccounts
        .where((acc) {
          if (acc.disabled) return false;
          if (acc.role != UserRole.relawan &&
              acc.role != UserRole.petugasPosko) {
            return false;
          }
          if (myArea != null && acc.areaId != null && acc.areaId != myArea) {
            return false;
          }
          return true;
        })
        .map(
          (acc) => VolunteerCandidateView(
            membershipId: acc.membershipId,
            displayLabel: _accountDisplayLabel(acc),
            areaLabel: acc.areaLabel ?? 'Komunitas terdaftar',
            areaId: acc.areaId,
          ),
        )
        .toList(growable: false);
  }

  String _accountDisplayLabel(ManagedAccountView acc) {
    final name = acc.residentName?.trim();
    if (name != null && name.isNotEmpty) {
      return name;
    }
    return humanizeStaffUsername(acc.username);
  }

  @override
  bool get supportsRosterAccountAdmin => _canReadCoordinatorEndpoints;

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        if (command.action != 'REVOKE_DEVICE' &&
            session.role != UserRole.koordinatorDesa &&
            session.role != UserRole.koordinatorRt) {
          throw AppFailure.forbidden(code: 'FORBIDDEN');
        }
        final result = await _withBearerRetry(
          (token) => _adminApi.executeAdmin(
            command: command,
            accessToken: token,
            expectedDataMode: session.dataMode,
            expectedScopeEpoch: session.scopeEpoch,
          ),
        );
        _requireRevision(revision);
        if (command.action == 'CREATE_SITE') {
          await _runPublicSync(revision, reportStatus: false);
        }
        await _ignoreNotRouted(() => _refreshManagedAccounts());
        unawaited(syncNow());
        return result;
      });

  @override
  bool get supportsRoadReports => true;

  @override
  Future<AppResult<void>> discardRoadObservationDraft(String draftId) =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        final scoped = await _cache.listRoadReportDraftRows(
          accountId: session.accountId!,
          communityId: session.communityId!,
          mode: session.appMode,
          dataMode: session.dataMode,
        );
        _requireRevision(revision);
        if (scoped.any((row) => row.draftId == draftId)) {
          await _cache.deleteRoadReportDraft(draftId);
          if (_isCurrent(revision) && !_disposed) {
            _roadReportsCtrl.add(session.appMode);
          }
        }
      });

  @override
  Future<AppResult<VolcanoNotices>> readVolcanoNotices(String volcanoId) =>
      guardIo(() async {
        final envelope = await _client.get(
          '/api/v1/public/volcanoes/$volcanoId/notices',
        );
        if (envelope.mode != DataMode.live) throw AppFailure.malformedPayload();
        final data = WireJson.asMap(envelope.data);
        final items =
            <({bool eruption, String text, String? date, Uri? url})>[];
        for (final row in WireJson.asMapList(data['items'])) {
          final text = row['text'];
          if (text is! String || text.trim().isEmpty) {
            continue;
          }
          final url = Uri.tryParse(row['url'] as String? ?? '');
          items.add((
            eruption: row['kind'] == 'eruption',
            text: text,
            date: row['date'] as String?,
            url: url != null && url.scheme == 'https' && url.host.isNotEmpty
                ? url
                : null,
          ));
        }
        return (
          items: items,
          isStale: data['is_stale'] != false,
          fetchedAtUtc: DateTime.tryParse(
            data['fetched_at'] as String? ?? '',
          )?.toUtc(),
        );
      });

  @override
  Future<List<ReportVersionView>> readVolcanoHistory(String volcanoId) =>
      _cache.readVolcanoHistory(volcanoId, _session.dataMode);

  @override
  Future<AppResult<({String? area, String? volcano, String? advice})>>
  checkVolcanicPoint(double latitude, double longitude) => guardIo(() async {
    final envelope = await _client.post(
      '/api/v1/public/geohazard/point',
      body: {'lat': latitude, 'lng': longitude},
    );
    if (envelope.mode != DataMode.live) throw AppFailure.malformedPayload();
    final data = WireJson.asMap(envelope.data);
    final hazard = data['volcano'] == null
        ? null
        : WireJson.asMap(data['volcano']);
    final area = [
      data['kab_kota'],
      data['provinsi'],
    ].whereType<String>().join(', ');
    return (
      area: area.isEmpty ? null : area,
      volcano: hazard?['namobj'] as String?,
      advice: hazard?['remark'] as String?,
    );
  });

  FamilyNameChangeRequest _readFamilyRequest(Map<String, dynamic> data) {
    final residentId = data['resident_id'] as String?;
    return FamilyNameChangeRequest(
      id: WireJson.requiredString(data, 'id'),
      residentId: residentId,
      proposedName: WireJson.requiredString(data, 'proposed_name'),
      ageBand: data['age_band'] as String?,
      reason: data['reason'] as String?,
      submittedAtUtc: DateTime.parse(
        WireJson.requiredString(data, 'created_at'),
      ).toUtc(),
      isAddNew: residentId == null,
      status: WireJson.requiredString(data, 'status'),
    );
  }

  @override
  Future<AppResult<void>> reviewFamilyRequest(String requestId, bool accept) =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        final envelope = await _withBearerRetry(
          (token) => _client.post(
            '/api/v1/family-roster-requests/$requestId/review',
            accessToken: token,
            body: {'mode': session.appMode.wireName, 'accept': accept},
          ),
        );
        _requireRevision(revision);
        WireJson.assertEnvelopeScope(
          envelope,
          expectedDataMode: session.dataMode,
          expectedScopeEpoch: session.scopeEpoch,
        );
        unawaited(syncNow(mode: session.appMode));
      });

  @override
  Future<AppResult<List<FamilyNameChangeRequest>>> listFamilyRequests({
    String? householdId,
  }) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    final envelope = await _withBearerRetry(
      (token) => _client.get(
        '/api/v1/family-roster-requests',
        accessToken: token,
        query: {'mode': session.appMode.wireName, 'household_id': ?householdId},
      ),
    );
    _requireRevision(revision);
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: session.dataMode,
      expectedScopeEpoch: session.scopeEpoch,
    );
    return WireJson.asMapList(
      envelope.data,
    ).map(_readFamilyRequest).toList(growable: false);
  });

  @override
  Future<AppResult<FamilyNameChangeRequest>> createFamilyRequest(
    FamilyNameChangeRequest request,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    final envelope = await _withBearerRetry(
      (token) => _client.post(
        '/api/v1/family-roster-requests',
        accessToken: token,
        body: {
          'id': request.id,
          'mode': session.appMode.wireName,
          'resident_id': request.residentId,
          'proposed_name': request.proposedName,
          'age_band': request.ageBand,
          'reason': request.reason,
        },
      ),
    );
    _requireRevision(revision);
    WireJson.assertEnvelopeScope(
      envelope,
      expectedDataMode: session.dataMode,
      expectedScopeEpoch: session.scopeEpoch,
    );
    return _readFamilyRequest(WireJson.asMap(envelope.data));
  });

  @override
  Future<AppResult<void>> corroborateRoadObservation(String reportId) =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        await _withBearerRetry(
          (token) => _roadReportsApi.corroborate(
            reportId: reportId,
            mode: session.appMode,
            accessToken: token,
            expectedDataMode: session.dataMode,
            expectedScopeEpoch: session.scopeEpoch,
          ),
        );
        _requireRevision(revision);
        unawaited(
          _refreshRoadGraphFor(session.appMode, dataMode: session.dataMode),
        );
      });

  @override
  Future<AppResult<Uint8List>> fetchRoadObservationPhoto(String reportId) =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        final photo = await _withBearerRetry(
          (token) => _roadReportsApi.fetchObservationPhoto(
            reportId: reportId,
            mode: session.appMode,
            accessToken: token,
            expectedDataMode: session.dataMode,
            expectedScopeEpoch: session.scopeEpoch,
          ),
        );
        _requireRevision(revision);
        return photo;
      });

  @override
  Stream<RoadGraphSnapshotView?> watchRoadGraph(AppMode mode) async* {
    if (_roadGraphs[mode] == null ||
        _roadGraphs[mode]!.dataMode != _session.dataMode) {
      await _hydrateRoadGraphFromCache(mode);
    }
    if ((_roadGraphs[mode] == null ||
            _roadGraphs[mode]!.dataMode != _session.dataMode) &&
        mode == AppMode.operational &&
        _effectiveCommunity != null &&
        _roadGraphRefreshStarted.add(mode)) {
      unawaited(
        _refreshRoadGraphFor(
          mode,
          dataMode: _session.dataMode,
        ).catchError((_) {}),
      );
    }
    yield _roadGraphs[mode];
    await for (final updatedMode in _roadGraphCtrl.stream) {
      if (updatedMode == mode) yield _roadGraphs[mode];
    }
  }

  Future<List<RoadReportView>> _combinedRoadReports(AppMode mode) async {
    final server = _roadReports[mode] ?? const <RoadReportView>[];
    final accountId = _session.accountId;
    final communityId = _session.communityId;
    if (!_session.isAuthenticated ||
        _session.leaseStatus == LeaseStatus.revoked ||
        accountId == null ||
        communityId == null) {
      return server;
    }
    final drafts = await _cache.listRoadReportDraftViews(
      accountId: accountId,
      communityId: communityId,
      mode: mode,
      dataMode: _session.dataMode,
    );
    if (drafts.isEmpty) return server;
    return List<RoadReportView>.unmodifiable(<RoadReportView>[
      ...drafts,
      ...server,
    ]);
  }

  @override
  Stream<List<RoadReportView>> watchRoadReports(AppMode mode) async* {
    yield await _combinedRoadReports(mode);
    await for (final updatedMode in _roadReportsCtrl.stream) {
      if (updatedMode == mode) {
        yield await _combinedRoadReports(mode);
      }
    }
  }

  @override
  Stream<List<RoadReportView>> watchCommunityRoadReports(AppMode mode) async* {
    yield _communityRoadReports[mode] ?? const <RoadReportView>[];
    await for (final updatedMode in _communityRoadReportsCtrl.stream) {
      if (updatedMode == mode) {
        yield _communityRoadReports[mode] ?? const <RoadReportView>[];
      }
    }
  }

  @override
  Future<AppResult<RoadReportView>> submitRoadReport(
    CreateRoadReportCommand command,
  ) => guardIo(() async {
    final session = _session;
    final revision = _sessionRevision;
    _requirePrivateScope(session, revision);
    final labels = <String, String>{
      if (_roadGraphs[command.mode] != null)
        for (final s in _roadGraphs[command.mode]!.segments)
          s.segmentId: s.label,
    };
    try {
      final created = await _withBearerRetry((token) {
        _requirePrivateScope(session, revision);
        return _roadReportsApi.submitRoadReport(
          command: command,
          accessToken: token,
          expectedDataMode: session.dataMode,
          expectedScopeEpoch: session.scopeEpoch,
          segmentLabels: labels,
        );
      });
      await _cache.deleteRoadReportDraft(command.idempotencyKey);
      _requireRevision(revision);
      final current = List<RoadReportView>.from(
        _roadReports[command.mode] ?? const <RoadReportView>[],
      );
      current.removeWhere((r) => r.reportId == created.reportId);
      current.insert(0, created);
      _roadReports[command.mode] = List<RoadReportView>.unmodifiable(current);
      if (!_disposed) _roadReportsCtrl.add(command.mode);

      final community = List<RoadReportView>.from(
        _communityRoadReports[command.mode] ?? const <RoadReportView>[],
      );
      community.removeWhere((r) => r.reportId == created.reportId);
      community.insert(0, created);
      _communityRoadReports[command.mode] = List<RoadReportView>.unmodifiable(
        community,
      );
      if (!_disposed) _communityRoadReportsCtrl.add(command.mode);
      return created;
    } on AppFailure catch (failure) {
      if ((failure.kind == AppFailureKind.offline ||
              failure.kind == AppFailureKind.timeout) &&
          _isCurrent(revision) &&
          !session.isPrivateScopeLocked &&
          session.accountId != null &&
          session.communityId != null) {
        await _cache.saveRoadReportDraft(
          accountId: session.accountId!,
          communityId: session.communityId!,
          dataMode: session.dataMode,
          command: command,
          segmentLabel: labels[command.segmentId] ?? command.segmentId,
          lastErrorCode: failure.code,
          sealedPhoto: command.photoBase64 == null
              ? null
              : await _scopedCache.sealRoadPhoto(
                  session,
                  command.idempotencyKey,
                  command.photoBase64!,
                ),
        );
        if (_isCurrent(revision) && !_disposed) {
          _roadReportsCtrl.add(command.mode);
        }
      }
      rethrow;
    }
  });

  @override
  Future<AppResult<EndorseRoadReportResult>> endorseRoadReport({
    required String reportId,
    required AppMode mode,
  }) => guardIo(() async {
    final labels = <String, String>{
      if (_roadGraphs[mode] != null)
        for (final s in _roadGraphs[mode]!.segments) s.segmentId: s.label,
    };
    final result = await _withBearerRetry(
      (token) => _roadReportsApi.endorseRoadReport(
        reportId: reportId,
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
        segmentLabels: labels,
      ),
    );
    void upsertInto(
      Map<AppMode, List<RoadReportView>> store,
      StreamController<AppMode> ctrl,
    ) {
      final list = List<RoadReportView>.from(
        store[mode] ?? const <RoadReportView>[],
      );
      final idx = list.indexWhere((r) => r.reportId == reportId);
      if (idx != -1) {
        list[idx] = result.report;
      } else {
        list.insert(0, result.report);
      }
      store[mode] = List<RoadReportView>.unmodifiable(list);
      if (!_disposed) ctrl.add(mode);
    }

    upsertInto(_communityRoadReports, _communityRoadReportsCtrl);
    if ((_roadReports[mode] ?? const <RoadReportView>[]).isNotEmpty) {
      upsertInto(_roadReports, _roadReportsCtrl);
    }

    final existingGraph = _roadGraphs[mode];
    if (existingGraph != null && result.restrictionStatus != null) {
      final nextSegments = existingGraph.segments
          .map(
            (seg) => seg.segmentId == result.report.segmentId
                ? seg.copyWith(
                    status: () => result.restrictionStatus,
                    restrictionReason: () =>
                        result.reason ?? seg.restrictionReason,
                  )
                : seg,
          )
          .toList(growable: false);
      final updatedGraph = existingGraph.copyWith(
        routingRevision: result.routingRevision,
        asOfUtc: DateTime.now().toUtc(),
        segments: nextSegments,
      );
      _roadGraphs[mode] = updatedGraph;
      if (!_disposed) _roadGraphCtrl.add(mode);
    }
    unawaited(
      _refreshRoadGraphFor(mode, dataMode: _session.dataMode).catchError((_) {}),
    );
    return result;
  });

  @override
  Future<AppResult<VerifyRoadReportResult>> verifyRoadReport(
    VerifyRoadReportCommand command,
  ) => guardIo(() async {
    final result = await _withBearerRetry(
      (token) => _roadReportsApi.verifyRoadReport(
        command: command,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    final current = List<RoadReportView>.from(
      _roadReports[command.mode] ?? const <RoadReportView>[],
    );
    final idx = current.indexWhere((r) => r.reportId == command.reportId);
    if (idx != -1) {
      final old = current[idx];
      current[idx] = RoadReportView(
        reportId: old.reportId,
        graphVersion: old.graphVersion,
        segmentId: old.segmentId,
        segmentLabel: old.segmentLabel,
        category: old.category,
        direction: old.direction,
        profile: old.profile,
        observedAtUtc: old.observedAtUtc,
        receivedAtUtc: old.receivedAtUtc,
        state: result.reportState,
        version: result.reportVersion,
        mode: old.mode,
        note: old.note,
        isOwnReport: old.isOwnReport,
        verifyReason: result.reason,
        verifyDecision: command.decision,
      );
      _roadReports[command.mode] = List<RoadReportView>.unmodifiable(current);
      if (!_disposed) _roadReportsCtrl.add(command.mode);

      final existingGraph = _roadGraphs[command.mode];
      if (existingGraph != null && result.restrictionStatus != null) {
        final nextSegments = existingGraph.segments
            .map(
              (seg) => seg.segmentId == old.segmentId
                  ? seg.copyWith(
                      status: () => result.restrictionStatus,
                      reviewDueUtc: () => result.reviewDueUtc,
                      restrictionReason: () => result.reason,
                      sourceRef: result.sourceRef ?? seg.sourceRef,
                    )
                  : seg,
            )
            .toList(growable: false);
        final updatedGraph = existingGraph.copyWith(
          routingRevision: result.routingRevision,
          asOfUtc: DateTime.now().toUtc(),
          segments: nextSegments,
        );
        _roadGraphs[command.mode] = updatedGraph;
        if (_effectiveCommunity != null) {
          await _cache.replaceRoadGraphSnapshot(
            communityId: _effectiveCommunity!,
            graph: updatedGraph,
            cachedAtUtc: DateTime.now().toUtc(),
          );
        }
        if (!_disposed) _roadGraphCtrl.add(command.mode);
      }
    }
    unawaited(
      _refreshRoadGraphFor(
        command.mode,
        dataMode: _session.dataMode,
      ).catchError((_) {}),
    );
    return result;
  });

  @override
  Future<AppResult<CorridorRouteView>> calculateCorridorRoute({
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
    AppMode? mode,
  }) => guardIo(() async {
    final targetMode = mode ?? _session.appMode;
    if (targetMode != AppMode.operational) {
      throw AppFailure.validation(
        code: 'DRILL_ROUTING_UNAVAILABLE',
        userMessage: 'Mode drill memerlukan endpoint koridor terautentikasi.',
      );
    }
    final community = _effectiveCommunity;
    if (community == null) {
      throw AppFailure.validation(
        code: 'COMMUNITY_REQUIRED',
        userMessage: 'Pilih wilayah komunitas sebelum menghitung rute koridor.',
      );
    }
    if (_roadGraphs[targetMode] == null ||
        _roadGraphs[targetMode]!.dataMode != _session.dataMode) {
      final graph = await _roadReportsApi.fetchRoadGraph(
        community: community,
        mode: targetMode,
        expectedDataMode: _session.dataMode,
      );
      if (!_disposed) {
        _roadGraphs[targetMode] = graph;
        _roadGraphCtrl.add(targetMode);
      }
    }
    try {
      final route = await _roadReportsApi.calculateRoute(
        community: community,
        mode: targetMode,
        expectedDataMode: _session.dataMode,
        startNodeId: startNodeId,
        destinationSiteId: destinationSiteId,
        profile: profile,
      );
      if (route.status == CorridorRouteStatus.staleGraph) {
        await _refreshRoadGraphFor(
          targetMode,
          dataMode: _session.dataMode,
        ).catchError((_) {});
      }
      return route;
    } on AppFailure catch (failure) {
      if (failure.code == 'STALE_GRAPH' || failure.code == 'GRAPH_STALE') {
        await _refreshRoadGraphFor(
          targetMode,
          dataMode: _session.dataMode,
        ).catchError((_) {});
      }
      rethrow;
    }
  });

  @override
  Stream<List<EventLocalReceipt>> watchOutboxReceipts(AppMode mode) {
    return Stream<List<EventLocalReceipt>>.multi((controller) {
      StreamSubscription<SessionState>? sessionSub;
      StreamSubscription<List<EventLocalReceipt>>? dbSub;
      String? boundKey;

      void rebind() {
        final session = _session;
        final canRead =
            !_disposed &&
            session.isAuthenticated &&
            !session.isPrivateScopeLocked &&
            session.accountId != null &&
            session.communityId != null;
        final nextKey = canRead
            ? '${session.accountId}|${session.communityId}|${session.dataMode.wireName}|${mode.wireName}'
            : 'locked';
        if (boundKey == nextKey) return;
        boundKey = nextKey;
        unawaited(dbSub?.cancel());
        dbSub = null;
        if (!canRead) {
          if (!controller.isClosed) {
            controller.add(const <EventLocalReceipt>[]);
          }
          return;
        }
        dbSub = _outbox
            .watchReceipts(session.withAppMode(mode))
            .listen(
              (rows) {
                if (!controller.isClosed) controller.add(rows);
              },
              onError: (Object err, StackTrace st) {
                if (!controller.isClosed) controller.addError(err, st);
              },
            );
      }

      sessionSub = _sessionCtrl.stream.listen((_) => rebind());
      rebind();
      controller.onCancel = () {
        unawaited(sessionSub?.cancel());
        unawaited(dbSub?.cancel());
        sessionSub = null;
        dbSub = null;
        boundKey = null;
      };
    });
  }

  @override
  Future<AppResult<String>> exportQr(String eventId) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role == UserRole.warga) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    return _outbox.exportQr(session, eventId);
  });

  @override
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope) =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        if (!_canRelayQr(session.role)) {
          throw AppFailure.forbidden(code: 'FORBIDDEN');
        }
        try {
          await _outbox.refreshTrustRoster(session, _sessionClient, _authApi);
        } on AppFailure catch (failure) {
          await _lockOnDeniedScope(session, revision, failure);
          if (failure.kind == AppFailureKind.unauthorized ||
              failure.kind == AppFailureKind.forbidden) {
            rethrow;
          }
        }
        _requirePrivateScope(session, revision);
        return _outbox.inspectQr(session, rawEnvelope);
      });

  @override
  Future<AppResult<RelayReceipt>> importQr(QrPreview preview) =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        if (!_canRelayQr(session.role)) {
          throw AppFailure.forbidden(code: 'FORBIDDEN');
        }
        final receipt = await _outbox.importQr(
          session,
          preview,
          assertCurrent: () => _requirePrivateScope(session, revision),
        );
        if (_isCurrent(revision)) {
          final counts = await guardIo(() => _outbox.counts(session));
          if (_isCurrent(revision)) {
            final values = counts.dataOrNull;
            if (values != null) {
              _emitSync(outboxCounts: values);
            }
          }
        }
        return receipt;
      });

  bool _canRelayQr(UserRole role) =>
      role == UserRole.petugasPosko ||
      role == UserRole.koordinatorRt ||
      role == UserRole.koordinatorDesa;

  Stream<T> _watchScoped<T>(T Function(ScopedProjectionBundle bundle) select) {
    return Stream<T>.multi((controller) {
      StreamSubscription<SessionState>? sessionSub;
      StreamSubscription<ScopedProjectionBundle>? dbSub;
      String? boundKey;

      void rebind() {
        final session = _session;
        final canRead =
            !_disposed &&
            session.isAuthenticated &&
            !session.isPrivateScopeLocked &&
            session.accountId != null &&
            session.communityId != null;
        final nextKey = canRead
            ? '${session.accountId}|${session.communityId}|${session.dataMode.wireName}|${session.appMode.wireName}|${session.scopeEpoch}'
            : 'locked|${session.dataMode.wireName}|${session.appMode.wireName}';
        if (boundKey == nextKey) return;
        boundKey = nextKey;
        unawaited(dbSub?.cancel());
        dbSub = null;
        if (!canRead) {
          if (!controller.isClosed) {
            controller.add(select(ScopedProjectionBundle.empty(session)));
          }
          return;
        }
        dbSub = _projectionReader
            .watchBundle(session)
            .listen(
              (bundle) {
                if (!controller.isClosed) controller.add(select(bundle));
              },
              onError: (Object err, StackTrace st) {
                if (!controller.isClosed) controller.addError(err, st);
              },
            );
      }

      sessionSub = _sessionCtrl.stream.listen((_) => rebind());
      rebind();
      controller.onCancel = () {
        unawaited(sessionSub?.cancel());
        unawaited(dbSub?.cancel());
        sessionSub = null;
        dbSub = null;
        boundKey = null;
      };
    });
  }

  @override
  Stream<CycleView?> watchActiveCycle() =>
      _watchScoped((bundle) => bundle.activeCycle);

  @override
  Stream<OperationView?> watchActiveOperation() =>
      _watchScoped((bundle) => bundle.activeOperation);

  @override
  Stream<List<AreaView>> watchAreas() => _watchScoped((bundle) => bundle.areas);

  @override
  Stream<List<HouseholdView>> watchHouseholds() =>
      _watchScoped((bundle) => bundle.households);

  @override
  Stream<List<ResidentView>> watchResidents() =>
      _watchScoped((bundle) => bundle.residents);

  Future<void> _refreshManagedAccounts() async {
    if (!_canReadStaffEndpoints) return;
    final revision = _sessionRevision;
    final items = await _withBearerRetry(
      (token) => _adminApi.fetchAccounts(
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _managedAccounts = List<ManagedAccountView>.unmodifiable(items);
    _managedAccountsCtrl.add(_managedAccounts);
  }

  @override
  Stream<List<ManagedAccountView>> watchManagedAccounts() {
    return Stream<List<ManagedAccountView>>.multi((controller) {
      StreamSubscription<SessionState>? sessionSub;
      StreamSubscription<List<ManagedAccountView>>? listSub;

      void emitCurrent() {
        if (controller.isClosed) return;
        if (!_canReadStaffEndpoints) {
          controller.add(const <ManagedAccountView>[]);
          return;
        }
        controller.add(_managedAccounts);
        if (_managedAccounts.isEmpty &&
            _lazyRefreshStarted.add('managed_accounts')) {
          unawaited(
            _refreshManagedAccounts().catchError((_) {
              _lazyRefreshStarted.remove('managed_accounts');
            }),
          );
        }
      }

      sessionSub = _sessionCtrl.stream.listen((_) => emitCurrent());
      listSub = _managedAccountsCtrl.stream.listen((items) {
        if (!controller.isClosed) controller.add(items);
      });
      emitCurrent();
      controller.onCancel = () {
        unawaited(sessionSub?.cancel());
        unawaited(listSub?.cancel());
      };
    });
  }

  @override
  Stream<List<TaskView>> watchTasks(TaskFilter filter) =>
      _watchScoped((bundle) => bundle.tasksFor(filter));

  @override
  Stream<List<HelpRequestView>> watchHelpRequests() =>
      _watchScoped((bundle) => bundle.helpRequests);

  @override
  Stream<List<InboxItemView>> watchInbox() async* {
    yield _inbox;
    yield* _inboxCtrl.stream;
  }

  /// Zero counts with a null `asOfUtc` mean "no snapshot loaded", not
  /// "zero households confirmed". Guest surfaces never render this.
  @override
  Stream<DashboardView> watchDashboard() =>
      _watchScoped((bundle) => bundle.dashboard);

  @override
  bool get supportsHandovers => true;

  bool get _canReadStaffEndpoints =>
      !_disposed &&
      _session.isAuthenticated &&
      !_session.mustChangePassword &&
      !_session.isPrivateScopeLocked &&
      _session.role != UserRole.warga &&
      _session.role != UserRole.guest;

  bool get _canReadCoordinatorEndpoints =>
      _canReadStaffEndpoints &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt);

  Future<void> _refreshHandoversFor(AppMode mode) async {
    final revision = _sessionRevision;
    final items = await _withBearerRetry(
      (token) => _handoversApi.fetchHandovers(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _handovers[mode] = List<HandoverRecordView>.unmodifiable(items);
    _handoverCtrl.add(mode);
  }

  Future<void> _refreshReviewsFor(AppMode mode) async {
    final revision = _sessionRevision;
    final items = await _withBearerRetry(
      (token) => _governanceApi.fetchReviews(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _reviews[mode] = List<ReviewCaseView>.unmodifiable(items);
    _governanceCtrl.add(mode);
  }

  Future<void> _refreshVisitorsFor(AppMode mode) async {
    final revision = _sessionRevision;
    final items = await _withBearerRetry(
      (token) => _governanceApi.fetchVisitors(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _visitors[mode] = List<VisitorView>.unmodifiable(items);
    _governanceCtrl.add(mode);
  }

  Future<void> _refreshFollowupsFor(AppMode mode) async {
    final revision = _sessionRevision;
    final items = await _withBearerRetry(
      (token) => _governanceApi.fetchFollowups(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _followups[mode] = List<FollowupCaseView>.unmodifiable(items);
    _governanceCtrl.add(mode);
  }

  Future<void> _refreshContingencyFor(AppMode mode) async {
    final revision = _sessionRevision;
    final items = await _withBearerRetry(
      (token) => _governanceApi.fetchContingencyJournals(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _contingencyJournals[mode] = List<ContingencyJournalView>.unmodifiable(
      items,
    );
    _governanceCtrl.add(mode);
  }

  Stream<List<T>> _watchModeList<T>({
    required AppMode mode,
    required Stream<AppMode> updates,
    required bool Function() canRead,
    required List<T>? Function() current,
    required String refreshKey,
    required Future<void> Function() refresh,
  }) {
    return Stream<List<T>>.multi((controller) {
      StreamSubscription<SessionState>? sessionSub;
      StreamSubscription<AppMode>? updateSub;

      void emitCurrent() {
        if (controller.isClosed) return;
        if (!canRead()) {
          controller.add(const <Never>[]);
          return;
        }
        final cached = current();
        controller.add(cached ?? const <Never>[]);
        if (cached == null && _lazyRefreshStarted.add(refreshKey)) {
          unawaited(
            refresh().catchError((_) {
              _lazyRefreshStarted.remove(refreshKey);
            }),
          );
        }
      }

      sessionSub = _sessionCtrl.stream.listen((_) => emitCurrent());
      updateSub = updates.listen((changedMode) {
        if (changedMode == mode) emitCurrent();
      });
      emitCurrent();
      controller.onCancel = () {
        unawaited(sessionSub?.cancel());
        unawaited(updateSub?.cancel());
      };
    });
  }

  @override
  Stream<List<HandoverRecordView>> watchHandovers(AppMode mode) =>
      _watchModeList(
        mode: mode,
        updates: _handoverCtrl.stream,
        canRead: () => _canReadStaffEndpoints,
        current: () => _handovers[mode],
        refreshKey: 'handover:${mode.wireName}',
        refresh: () => _refreshHandoversFor(mode),
      );

  @override
  Future<AppResult<List<HandoverRecipientView>>> fetchHandoverRecipients() =>
      guardIo(() async {
        final revision = _sessionRevision;
        final session = _session;
        _requirePrivateScope(session, revision);
        if (session.role == UserRole.warga) {
          return const <HandoverRecipientView>[];
        }
        final rows = await _withBearerRetry(
          (token) => _handoversApi.fetchHandoverRecipients(
            accessToken: token,
            expectedDataMode: session.dataMode,
            expectedScopeEpoch: session.scopeEpoch,
          ),
        );
        _requireRevision(revision);
        return rows;
      });

  @override
  Future<AppResult<HandoverRecordView>> createHandover(
    CreateHandoverCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role == UserRole.warga) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    final incomingActorId = command.incomingActorId?.trim();
    if (incomingActorId == null ||
        !WireJson.uuidPattern.hasMatch(incomingActorId)) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Pilih petugas atau koordinator penerima serah terima.',
      );
    }
    if ((command.operationId == null ||
            !WireJson.uuidPattern.hasMatch(command.operationId!)) &&
        (command.siteId == null ||
            !WireJson.uuidPattern.hasMatch(command.siteId!))) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Serah terima membutuhkan konteks operasi atau posko.',
      );
    }
    final created = await _withBearerRetry(
      (token) => _handoversApi.createHandover(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    final list = _handovers[command.mode] ?? const <HandoverRecordView>[];
    _handovers[command.mode] = List<HandoverRecordView>.unmodifiable([
      created,
      ...list.where((h) => h.id != created.id),
    ]);
    if (!_disposed) _handoverCtrl.add(command.mode);
    return created;
  });

  @override
  Future<AppResult<HandoverRecordView>> acknowledgeHandover(
    AckHandoverCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (!WireJson.uuidPattern.hasMatch(command.handoverId)) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'ID serah terima tidak valid.',
      );
    }
    final updated = await _withBearerRetry(
      (token) => _handoversApi.acknowledgeHandover(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    final list = _handovers[command.mode] ?? const <HandoverRecordView>[];
    final next = list.any((h) => h.id == updated.id)
        ? list.map((h) => h.id == updated.id ? updated : h).toList()
        : [updated, ...list];
    _handovers[command.mode] = List<HandoverRecordView>.unmodifiable(next);
    if (!_disposed) _handoverCtrl.add(command.mode);
    return updated;
  });

  @override
  bool get supportsGovernance => true;

  @override
  Stream<List<ReviewCaseView>> watchReviews(AppMode mode) => _watchModeList(
    mode: mode,
    updates: _governanceCtrl.stream,
    canRead: () => _canReadCoordinatorEndpoints,
    current: () => _reviews[mode],
    refreshKey: 'reviews:${mode.wireName}',
    refresh: () => _refreshReviewsFor(mode),
  );

  @override
  void setForeground(bool isForeground) =>
      _realtime.setForeground(isForeground);

  @override
  Future<AppResult<ReviewCaseView>> resolveReview(
    ResolveReviewCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role != UserRole.koordinatorDesa &&
        session.role != UserRole.koordinatorRt) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(command.reviewId) ||
        command.disposition.trim().isEmpty ||
        command.reason.trim().isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Disposisi dan alasan resolusi review wajib diisi.',
      );
    }
    final resolved = await _withBearerRetry(
      (token) => _governanceApi.resolveReview(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    final list = _reviews[command.mode] ?? const <ReviewCaseView>[];
    final next = list.any((r) => r.id == resolved.id)
        ? list.map((r) => r.id == resolved.id ? resolved : r).toList()
        : [resolved, ...list];
    _reviews[command.mode] = List<ReviewCaseView>.unmodifiable(next);
    if (!_disposed) _governanceCtrl.add(command.mode);
    return resolved;
  });

  @override
  Stream<List<VisitorView>> watchVisitors(AppMode mode) => _watchModeList(
    mode: mode,
    updates: _governanceCtrl.stream,
    canRead: () => _canReadStaffEndpoints,
    current: () => _visitors[mode],
    refreshKey: 'visitors:${mode.wireName}',
    refresh: () => _refreshVisitorsFor(mode),
  );

  @override
  Future<AppResult<VisitorMatchResult>> matchVisitor(
    MatchVisitorCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role == UserRole.warga) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(command.visitorId) ||
        command.reason.trim().isEmpty ||
        (command.decision == VisitorMatchDecision.match &&
            (command.residentId == null ||
                !WireJson.uuidPattern.hasMatch(command.residentId!)))) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Data pencocokan pengunjung wajib dilengkapi.',
      );
    }
    final result = await _withBearerRetry(
      (token) => _governanceApi.matchVisitor(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    final list = _visitors[command.mode] ?? const <VisitorView>[];
    _visitors[command.mode] = List<VisitorView>.unmodifiable(
      list.map(
        (v) => v.id == result.visitorId
            ? VisitorView(
                id: v.id,
                communityId: v.communityId,
                operationId: v.operationId,
                journalId: v.journalId,
                siteId: v.siteId,
                minimalLabel: v.minimalLabel,
                observationCode: v.observationCode,
                observerId: v.observerId,
                eventId: v.eventId,
                observedAtUtc: v.observedAtUtc,
                status: result.status,
              )
            : v,
      ),
    );
    if (!_disposed) _governanceCtrl.add(command.mode);
    return result;
  });

  @override
  Stream<List<FollowupCaseView>> watchFollowups(AppMode mode) => _watchModeList(
    mode: mode,
    updates: _governanceCtrl.stream,
    canRead: () => _canReadStaffEndpoints,
    current: () => _followups[mode],
    refreshKey: 'followups:${mode.wireName}',
    refresh: () => _refreshFollowupsFor(mode),
  );

  @override
  Stream<List<ContingencyJournalView>> watchContingencyJournals(AppMode mode) =>
      _watchModeList(
        mode: mode,
        updates: _governanceCtrl.stream,
        canRead: () => _canReadCoordinatorEndpoints,
        current: () => _contingencyJournals[mode],
        refreshKey: 'contingency:${mode.wireName}',
        refresh: () => _refreshContingencyFor(mode),
      );

  @override
  Future<AppResult<ContingencyJournalView>> mapContingencyJournal(
    MapContingencyCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role != UserRole.koordinatorDesa &&
        session.role != UserRole.koordinatorRt) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(command.journalId) ||
        !WireJson.uuidPattern.hasMatch(command.operationId) ||
        command.reason.trim().isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'ID jurnal, ID operasi, dan alasan pemetaan wajib diisi.',
      );
    }
    final updated = await _withBearerRetry(
      (token) => _governanceApi.mapContingencyJournal(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    final list =
        _contingencyJournals[command.mode] ?? const <ContingencyJournalView>[];
    final next = list.any((j) => j.id == updated.id)
        ? list.map((j) => j.id == updated.id ? updated : j).toList()
        : [updated, ...list];
    _contingencyJournals[command.mode] =
        List<ContingencyJournalView>.unmodifiable(next);
    if (!_disposed) _governanceCtrl.add(command.mode);
    return updated;
  });

  // --- Disaster Lifecycle & Recovery Monitoring (WBS 3.21 / FR39–41) ---

  @override
  bool get supportsRecovery => true;

  Future<void> _refreshRecoveryCasesFor(AppMode mode) async {
    final revision = _sessionRevision;
    final items = await _withBearerRetry(
      (token) => _recoveryApi.fetchRecoveryCases(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _recoveryCases[mode] = List<RecoveryCaseView>.unmodifiable(items);
    _recoveryCtrl.add(mode);
  }

  Future<void> _refreshLifecyclePhaseFor(AppMode mode) async {
    final revision = _sessionRevision;
    final phase = await _withBearerRetry(
      (token) => _recoveryApi.fetchLifecyclePhase(
        mode: mode,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
      ),
    );
    if (!_isCurrent(revision) || _disposed) return;
    _lifecyclePhases[mode] = phase;
    _recoveryCtrl.add(mode);
  }

  @override
  bool get supportsRecoveryLifecycle => true;

  bool _hasRecoveryCaseAuthority(SessionState session) =>
      session.role == UserRole.koordinatorDesa ||
      session.role == UserRole.koordinatorRt ||
      ((session.role == UserRole.relawan ||
              session.role == UserRole.petugasPosko) &&
          session.capabilities.any(
            (c) =>
                c == 'manage_recovery' ||
                c == 'manage_operation' ||
                c == 'review_conflict',
          ));

  bool _hasEvaluationAuthority(SessionState session) =>
      session.role == UserRole.koordinatorDesa ||
      session.role == UserRole.koordinatorRt ||
      ((session.role == UserRole.relawan ||
              session.role == UserRole.petugasPosko) &&
          session.capabilities.any(
            (c) => c == 'manage_recovery' || c == 'manage_operation',
          ));

  @override
  Stream<List<RecoveryCaseView>> watchRecoveryCases(AppMode mode) =>
      _watchModeList(
        mode: mode,
        updates: _recoveryCtrl.stream,
        canRead: () => _canReadStaffEndpoints,
        current: () => _recoveryCases[mode],
        refreshKey: 'recovery_cases:${mode.wireName}',
        refresh: () => _refreshRecoveryCasesFor(mode),
      );

  @override
  Future<AppResult<RecoveryCaseView>> createRecoveryCase(
    CreateRecoveryCaseCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (!_hasRecoveryCaseAuthority(session)) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(command.sourceOperationId) ||
        !WireJson.uuidPattern.hasMatch(command.subjectId) ||
        command.category.trim().isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage:
            'Operasi sumber, subjek, dan kategori pemulihan wajib diisi.',
      );
    }
    final created = await _withBearerRetry(
      (token) => _recoveryApi.createRecoveryCase(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    final list = _recoveryCases[command.mode] ?? const <RecoveryCaseView>[];
    _recoveryCases[command.mode] = List<RecoveryCaseView>.unmodifiable([
      created,
      ...list.where((c) => c.caseId != created.caseId),
    ]);
    if (!_disposed) _recoveryCtrl.add(command.mode);
    return created;
  });

  @override
  Future<AppResult<RecoveryCaseView>> actOnRecoveryCase(
    RecoveryCaseActionCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role == UserRole.warga) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(command.caseId) ||
        command.reason.trim().isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'ID kasus pemulihan dan alasan tindakan wajib diisi.',
      );
    }
    final updated = await _withBearerRetry(
      (token) => _recoveryApi.actOnRecoveryCase(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    final list = _recoveryCases[command.mode] ?? const <RecoveryCaseView>[];
    final next = list.any((c) => c.caseId == updated.caseId)
        ? list.map((c) => c.caseId == updated.caseId ? updated : c).toList()
        : [updated, ...list];
    _recoveryCases[command.mode] = List<RecoveryCaseView>.unmodifiable(next);
    if (!_disposed) _recoveryCtrl.add(command.mode);
    return updated;
  });

  @override
  Stream<List<RecoveryCaseHistoryEntry>> watchRecoveryCaseHistory(
    String caseId,
    AppMode mode,
  ) {
    return Stream<List<RecoveryCaseHistoryEntry>>.multi((controller) {
      Future<void> load() async {
        final result = await fetchRecoveryCaseHistory(caseId);
        if (controller.isClosed) return;
        switch (result) {
          case AppSuccess<List<RecoveryCaseHistoryEntry>>(:final data):
            controller.add(data);
          case AppError<List<RecoveryCaseHistoryEntry>>():
            controller.add(const <RecoveryCaseHistoryEntry>[]);
        }
      }

      unawaited(load());
      final sub = _recoveryCtrl.stream.listen((changedMode) {
        if (changedMode == mode) unawaited(load());
      });
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Future<AppResult<List<RecoveryCaseHistoryEntry>>> fetchRecoveryCaseHistory(
    String caseId,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role == UserRole.warga) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(caseId)) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'ID kasus pemulihan tidak valid.',
      );
    }
    final history = await _withBearerRetry(
      (token) => _recoveryApi.fetchRecoveryCaseHistory(
        caseId: caseId,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    return history;
  });

  @override
  Stream<OperationEvaluationView?> watchOperationEvaluation(
    AppMode mode, {
    bool externalView = false,
  }) {
    return Stream<OperationEvaluationView?>.multi((controller) {
      Future<void> load() async {
        if (!_canReadStaffEndpoints) {
          if (!controller.isClosed) controller.add(null);
          return;
        }
        final op = await watchActiveOperation().first;
        if (op == null || op.mode != mode) {
          if (!controller.isClosed) controller.add(null);
          return;
        }
        final result = await fetchOperationEvaluation(
          op.id,
          external: externalView,
        );
        if (controller.isClosed) return;
        switch (result) {
          case AppSuccess<OperationEvaluationView>(:final data):
            controller.add(data);
          case AppError<OperationEvaluationView>():
            controller.add(null);
        }
      }

      unawaited(load());
      final sub = _recoveryCtrl.stream.listen((changedMode) {
        if (changedMode == mode) unawaited(load());
      });
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Stream<LifecyclePhaseView?> watchLifecyclePhase(AppMode mode) {
    return Stream<LifecyclePhaseView?>.multi((controller) {
      StreamSubscription<SessionState>? sessionSub;
      StreamSubscription<AppMode>? updateSub;

      void emitCurrent() {
        if (controller.isClosed) return;
        if (!_canReadStaffEndpoints && _session.role != UserRole.warga) {
          controller.add(null);
          return;
        }
        final cached = _lifecyclePhases[mode];
        controller.add(cached);
        final key = 'lifecycle_phase:${mode.wireName}';
        if (cached == null && _lazyRefreshStarted.add(key)) {
          unawaited(
            _refreshLifecyclePhaseFor(mode).catchError((_) {
              _lazyRefreshStarted.remove(key);
            }),
          );
        }
      }

      sessionSub = _sessionCtrl.stream.listen((_) => emitCurrent());
      updateSub = _recoveryCtrl.stream.listen((changedMode) {
        if (changedMode == mode) emitCurrent();
      });
      emitCurrent();

      controller.onCancel = () async {
        await sessionSub?.cancel();
        await updateSub?.cancel();
      };
    });
  }

  @override
  Future<AppResult<LifecyclePhaseView>> transitionLifecyclePhase(
    TransitionPhaseCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (session.role != UserRole.koordinatorDesa) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (command.authorityRef.trim().isEmpty ||
        command.authoritySource.trim().isEmpty ||
        command.reason.trim().isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage:
            'Referensi otoritas, sumber, dan alasan transisi wajib diisi.',
      );
    }
    final updated = await _withBearerRetry(
      (token) => _recoveryApi.transitionLifecyclePhase(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    _lifecyclePhases[command.mode] = updated;
    if (!_disposed) _recoveryCtrl.add(command.mode);
    return updated;
  });

  @override
  Future<AppResult<OperationEvaluationView>> fetchOperationEvaluation(
    String operationId, {
    bool external = false,
  }) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (!_hasEvaluationAuthority(session)) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(operationId)) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'ID operasi tidak valid.',
      );
    }
    final mode = session.appMode;
    final eval = await _withBearerRetry(
      (token) => _recoveryApi.fetchOperationEvaluation(
        operationId: operationId,
        expectedMode: mode,
        external: external,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    return eval;
  });

  @override
  Future<AppResult<OperationEvaluationView>> createEvaluationSnapshot({
    required AppMode mode,
    String? notes,
    bool externalView = false,
  }) async {
    final op = await watchActiveOperation().first;
    if (op == null || op.mode != mode) {
      return AppError<OperationEvaluationView>(
        AppFailure.validation(
          code: 'NO_ACTIVE_OPERATION',
          userMessage: 'Belum ada operasi aktif untuk dibuatkan evaluasi.',
        ),
      );
    }
    return createOperationEvaluation(
      CreateOperationEvaluationCommand(
        mode: mode,
        operationId: op.id,
        notes: notes,
        externalSuppressed: externalView,
      ),
    );
  }

  @override
  Future<AppResult<OperationEvaluationView>> createOperationEvaluation(
    CreateOperationEvaluationCommand command,
  ) => guardIo(() async {
    final revision = _sessionRevision;
    final session = _session;
    _requirePrivateScope(session, revision);
    if (!_hasEvaluationAuthority(session)) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    if (!WireJson.uuidPattern.hasMatch(command.operationId)) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'ID operasi tidak valid.',
      );
    }
    final eval = await _withBearerRetry(
      (token) => _recoveryApi.createOperationEvaluation(
        command: command,
        accessToken: token,
        expectedDataMode: session.dataMode,
        expectedScopeEpoch: session.scopeEpoch,
      ),
    );
    _requireRevision(revision);
    return eval;
  });

  @override
  bool get supportsReporting => true;

  void _requireCoordinatorOperationalReporting(AppMode mode) {
    if (_session.role != UserRole.koordinatorDesa &&
        _session.role != UserRole.koordinatorRt) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Hanya koordinator yang dapat mengakses laporan agregat dan impor data.',
      );
    }
    if (mode != AppMode.operational) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage:
            'Laporan agregat dan impor CSV hanya tersedia pada mode operasi utama.',
      );
    }
  }

  @override
  Future<AppResult<AggregateExportView>> fetchAggregateExport({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) => guardIo(() async {
    _requireCoordinatorOperationalReporting(mode);
    return _withBearerRetry(
      (token) => _reportingApi.fetchAggregateExport(
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
        mode: mode,
        minCellSize: minCellSize,
      ),
    );
  });

  @override
  Future<AppResult<String>> exportAggregateCsv({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) => guardIo(() async {
    _requireCoordinatorOperationalReporting(mode);
    return _withBearerRetry(
      (token) => _reportingApi.fetchAggregateCsv(
        accessToken: token,
        mode: mode,
        minCellSize: minCellSize,
      ),
    );
  });

  @override
  Future<AppResult<CsvImportPreviewView>> previewCsvImport({
    required String csvContent,
    AppMode mode = AppMode.operational,
  }) => guardIo(() async {
    _requireCoordinatorOperationalReporting(mode);
    if (csvContent.trim().isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Tempel atau pilih teks CSV sebelum memeriksa data.',
      );
    }
    return _withBearerRetry(
      (token) => _reportingApi.previewCsvImport(
        csvContent: csvContent,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
        mode: mode,
      ),
    );
  });

  @override
  Future<AppResult<CsvImportCommitResult>> commitCsvImport({
    required String csvContent,
    required String idempotencyKey,
    AppMode mode = AppMode.operational,
  }) => guardIo(() async {
    _requireCoordinatorOperationalReporting(mode);
    if (csvContent.trim().isEmpty || idempotencyKey.trim().isEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Data CSV dan kunci transaksi impor wajib tersedia.',
      );
    }
    return _withBearerRetry(
      (token) => _reportingApi.commitCsvImport(
        csvContent: csvContent,
        idempotencyKey: idempotencyKey.trim(),
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
        mode: mode,
      ),
    );
  });

  @override
  String? get krbWmsProxyBaseUrl {
    final raw = _client.baseUrl?.trim();
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    final normalized = raw.replaceAll(RegExp(r'/+$'), '');
    return '$normalized/api/v1/public/geohazard/map-layer/wms?';
  }

  @override
  Future<AppResult<Uint8List>> fetchKrbLegendGraphic({
    String layer = 'pmbgi:KRB_GA_2023_KSP',
  }) => guardIo(() async {
    final bytes = await _client.getBytes(
      '/api/v1/public/geohazard/map-layer/wms',
      query: {
        'service': 'WMS',
        'request': 'GetLegendGraphic',
        'version': '1.1.1',
        'format': 'image/png',
        'layer': layer,
      },
    );
    if (bytes.length < 8 ||
        bytes[0] != 0x89 ||
        bytes[1] != 0x50 ||
        bytes[2] != 0x4E ||
        bytes[3] != 0x47) {
      throw AppFailure.malformedPayload();
    }
    return bytes;
  });

  @override
  void dispose() {
    _disposed = true;
    unawaited(_realtime.dispose());
    _sessionCtrl.close();
    _syncCtrl.close();
    _inboxCtrl.close();
    _roadGraphCtrl.close();
    _roadReportsCtrl.close();
    _communityRoadReportsCtrl.close();
    _governanceCtrl.close();
    _handoverCtrl.close();
    _recoveryCtrl.close();
    _managedAccountsCtrl.close();
  }
}
