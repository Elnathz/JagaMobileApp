import 'dart:async';

import '../database/jaga_database.dart';
import '../database/public_cache.dart';
import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../network/api_client.dart';
import '../network/auth_api.dart';
import '../network/auth_session_client.dart';
import '../network/inbox_api.dart';
import '../network/public_api.dart';
import '../network/road_reports_api.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'jaga_repository.dart';

/// Repository backed by a real backend.
///
/// Wired: public catalogue (`/public/volcanoes`, `/public/volcanoes/{id}/reports`,
/// `/public/guides`, `/public/sites`, `/public/roads`), auth/session lifecycle
/// (`/auth/*`, `/devices/*`), durable inbox (`/inbox`, `/inbox/{id}/read`),
/// and road reports/verification (`/road-reports`, `/road-reports/{id}/verify`).
/// Endpoints still pending integration report [AppFailureKind.unavailable]
/// instead of inventing fixture rows.
class HttpJagaRepository implements JagaRepository {
  HttpJagaRepository({
    required ApiClient client,
    required JagaDatabase database,
    AuthSessionClient? sessionClient,
    InboxApi? inboxApi,
    RoadReportsApi? roadReportsApi,
    String? publicCommunity,
  }) : _api = PublicApi(client),
       _cache = PublicCache(database),
       _inboxApi = inboxApi ?? InboxApi(client),
       _roadReportsApi = roadReportsApi ?? RoadReportsApi(client),
       _publicCommunity = publicCommunity?.trim().isEmpty == true
           ? null
           : publicCommunity?.trim(),
       _sessionClient =
           sessionClient ??
           AuthSessionClient(
             api: AuthApi(client),
             store: SessionStore(FlutterSecureSecretStore()),
           );

  final PublicApi _api;
  final PublicCache _cache;
  final AuthSessionClient _sessionClient;
  final InboxApi _inboxApi;
  final RoadReportsApi _roadReportsApi;
  final String? _publicCommunity;
  bool _restoreAttempted = false;
  Future<AppResult<SyncRunResult>>? _syncInFlight;

  final _sessionCtrl = StreamController<SessionState>.broadcast();
  final _syncCtrl = StreamController<SyncView>.broadcast();
  final _inboxCtrl = StreamController<List<InboxItemView>>.broadcast();
  final _roadGraphCtrl = StreamController<AppMode>.broadcast();
  final _roadReportsCtrl = StreamController<AppMode>.broadcast();

  SessionState _session = SessionState.guest();
  List<InboxItemView> _inbox = const <InboxItemView>[];
  final Map<AppMode, RoadGraphSnapshotView> _roadGraphs =
      <AppMode, RoadGraphSnapshotView>{};
  final Map<AppMode, List<RoadReportView>> _roadReports =
      <AppMode, List<RoadReportView>>{};
  final Set<AppMode> _roadGraphRefreshStarted = <AppMode>{};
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
    unawaited(syncNow());
  }

  AppFailure _unavailable(String label) => AppFailure(
    kind: AppFailureKind.unavailable,
    code: 'ENDPOINT_UNAVAILABLE',
    userMessage: '$label belum tersedia di server.',
  );

  void _emitSession(SessionState next) {
    _session = next;
    if (!_disposed) _sessionCtrl.add(next);
  }

  void _emitSync({
    bool? isSyncing,
    DateTime? lastServerContactUtc,
    String? errorMessage,
  }) {
    _sync = SyncView(
      isSyncing: isSyncing ?? _sync.isSyncing,
      sseConnected: false,
      pendingCount: _sync.pendingCount,
      relayedCount: _sync.relayedCount,
      conflictCount: _sync.conflictCount,
      rejectedCount: _sync.rejectedCount,
      reviewRequiredCount: _sync.reviewRequiredCount,
      lastServerContactUtc: lastServerContactUtc ?? _sync.lastServerContactUtc,
      lastErrorMessage: errorMessage,
    );
    if (!_disposed) _syncCtrl.add(_sync);
  }

  @override
  Stream<SessionState> watchSession() async* {
    if (!_restoreAttempted) {
      _restoreAttempted = true;
      final stored = await _sessionClient.restore();
      if (stored != null) {
        // Restored sessions stay locked: wall clock is not proof that the lease
        // is still valid, so private scope unlocks only after online validation.
        _session = _sessionClient.toSessionState(
          stored,
          leaseVerifiedOnline: false,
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
    final graph = await _ignoreNotRouted(
      () => _roadReportsApi.fetchRoadGraph(
        community: community,
        mode: mode,
        expectedDataMode: dataMode,
      ),
    );
    if (graph != null && !_disposed) {
      _roadGraphs[mode] = graph;
      _roadGraphCtrl.add(mode);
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

  void _refreshAuthenticatedFeedsSilently(SessionState state) {
    if (!state.isAuthenticated ||
        state.mustChangePassword ||
        state.isPrivateScopeLocked) {
      return;
    }
    unawaited(() async {
      try {
        await _refreshInboxFor(state.appMode);
      } on AppFailure catch (_) {}
      try {
        await _refreshRoadGraphFor(state.appMode, dataMode: state.dataMode);
      } on AppFailure catch (_) {}
      try {
        await _refreshRoadReportsFor(state.appMode);
      } on AppFailure catch (_) {}
    }());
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
  Future<AppResult<SyncRunResult>> syncNow() {
    final pending = _syncInFlight;
    if (pending != null) return pending;
    final attempt = _runPublicSync().whenComplete(() => _syncInFlight = null);
    _syncInFlight = attempt;
    return attempt;
  }

  Future<AppResult<SyncRunResult>> _runPublicSync() => guardIo(() async {
    _emitSync(isSyncing: true);
    try {
      final page = await _api.fetchVolcanoes();
      // Public provenance must not overwrite an authenticated identity, and a
      // server that reports a different mode than the active session means the
      // session is stale. Reject before touching the cache or the session.
      if (_session.isAuthenticated && page.dataMode != _session.dataMode) {
        throw AppFailure.validation(
          code: 'DATA_MODE_MISMATCH',
          userMessage:
              'Mode data server berbeda dengan sesi aktif. Masuk ulang untuk menyegarkan sesi.',
        );
      }
      final reports = <ReportVersionView>[];
      for (final volcano in page.volcanoes) {
        reports.addAll(
          await _api.fetchReports(
            volcano.id,
            volcanoName: volcano.name,
            expectedMode: page.dataMode,
          ),
        );
      }
      final now = DateTime.now().toUtc();
      // One transaction for the whole snapshot: catalogue and reports can never
      // be published from two different fetches.
      await _cache.replaceSnapshot(
        volcanoes: page.volcanoes,
        reports: reports,
        dataMode: page.dataMode,
        cachedAtUtc: now,
      );
      var pulledCount = page.volcanoes.length + reports.length;
      final guides = await _ignoreNotRouted(
        () => _api.fetchGuides(expectedMode: page.dataMode),
      );
      if (guides != null) {
        await _cache.replaceGuidesSnapshot(
          guides: guides,
          dataMode: page.dataMode,
        );
        pulledCount += guides.length;
      }
      final sites = await _ignoreNotRouted(
        () => _api.fetchSites(expectedMode: page.dataMode),
      );
      if (sites != null) {
        await _cache.replaceSitesSnapshot(
          sites: sites,
          dataMode: page.dataMode,
        );
        pulledCount += sites.length;
      }
      await _refreshRoadGraphFor(AppMode.operational, dataMode: page.dataMode);
      if (_session.isAuthenticated &&
          !_session.mustChangePassword &&
          !_session.isPrivateScopeLocked) {
        await _ignoreNotRouted(() => _refreshInboxFor(_session.appMode));
        await _refreshRoadReportsFor(_session.appMode);
      }
      // Only a guest session takes its mode from a public fetch. An
      // authenticated session keeps the identity it logged in with.
      if (!_session.isAuthenticated) {
        _emitSession(SessionState.guest(dataMode: page.dataMode));
      }
      _emitSync(isSyncing: false, lastServerContactUtc: now);
      return SyncRunResult(
        pushedAccepted: 0,
        pushedDuplicate: 0,
        pushedConflict: 0,
        pushedRejected: 0,
        pulledChanges: pulledCount,
        ranAtUtc: now,
      );
    } on AppFailure catch (failure) {
      _emitSync(isSyncing: false, errorMessage: failure.userMessage);
      rethrow;
    } finally {
      if (_sync.isSyncing) _emitSync(isSyncing: false);
    }
  });

  @override
  Future<AppResult<SessionState>> login({
    required String username,
    required String password,
    required String deviceLabel,
  }) => guardIo(() async {
    final result = await _sessionClient.login(
      username: username,
      password: password,
      deviceLabel: deviceLabel,
    );
    switch (result) {
      case AppSuccess<StoredSession>(data: final stored):
        final state = _sessionClient.toSessionState(
          stored,
          leaseVerifiedOnline: true,
        );
        _restoreAttempted = true;
        _inbox = const <InboxItemView>[];
        if (!_disposed) _inboxCtrl.add(_inbox);
        _roadReports.clear();
        _roadGraphRefreshStarted.clear();
        _emitSession(state);
        _refreshAuthenticatedFeedsSilently(state);
        return state;
      case AppError<StoredSession>(failure: final failure):
        throw failure;
    }
  });

  @override
  Future<AppResult<void>> logout({bool discardPendingConfirmed = false}) =>
      guardIo(() async {
        await _sessionClient.logout();
        _restoreAttempted = true;
        _inbox = const <InboxItemView>[];
        if (!_disposed) _inboxCtrl.add(_inbox);
        _roadReports.clear();
        _roadGraphs.remove(AppMode.drill);
        if (!_disposed) {
          _roadReportsCtrl.add(AppMode.operational);
          _roadReportsCtrl.add(AppMode.drill);
        }
        _emitSession(SessionState.guest(dataMode: _session.dataMode));
      });

  @override
  Future<AppResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) => guardIo(() async {
    final result = await _sessionClient.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    // Emit whatever the store now holds, even on failure: the server may have
    // cleared the password gate while device provisioning failed, and the UI
    // must show the locked state instead of a stale "change password" screen.
    final stored = await _sessionClient.restore();
    if (stored != null) {
      _emitSession(
        _sessionClient.toSessionState(stored, leaseVerifiedOnline: true),
      );
    }
    switch (result) {
      case AppSuccess<void>():
        return;
      case AppError<void>(failure: final failure):
        throw failure;
    }
  });

  /// `GET /bootstrap` is not routed on the server yet. Reporting the gap is
  /// better than returning a snapshot with a fabricated cursor.
  @override
  Future<AppResult<BootstrapSnapshot>> bootstrap() async =>
      AppError<BootstrapSnapshot>(
        _unavailable('Bootstrap akun (endpoint /bootstrap belum ada)'),
      );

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
  ) async => AppError<EventLocalReceipt>(_unavailable('Konfirmasi informasi'));

  @override
  Future<AppResult<EventLocalReceipt>> enqueueHelpRequest(
    HelpRequestCommand command,
  ) async => AppError<EventLocalReceipt>(_unavailable('Permintaan bantuan'));

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskStart(
    TaskStartCommand command,
  ) async => AppError<EventLocalReceipt>(_unavailable('Mulai tugas'));

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) async => AppError<EventLocalReceipt>(_unavailable('Hasil tugas'));

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsReport(
    WhereaboutsReportCommand command,
  ) async => AppError<EventLocalReceipt>(_unavailable('Laporan keberadaan'));

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsVerification(
    WhereaboutsVerifyCommand command,
  ) async => AppError<EventLocalReceipt>(_unavailable('Verifikasi keberadaan'));

  @override
  Future<AppResult<EventLocalReceipt>> enqueueContingencyObservation(
    ContingencyObservationCommand command,
  ) async => AppError<EventLocalReceipt>(_unavailable('Jurnal kontingensi'));

  @override
  bool get supportsOnlineAdmin => false;

  @override
  bool get supportsTaskReassignment => false;

  @override
  List<VolunteerCandidateView> volunteerCandidates() =>
      const <VolunteerCandidateView>[];

  @override
  bool get supportsRosterAccountAdmin => false;

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) async =>
      AppError<AdminResult>(_unavailable('Perubahan admin'));

  @override
  bool get supportsRoadReports => true;

  @override
  Stream<RoadGraphSnapshotView?> watchRoadGraph(AppMode mode) async* {
    if (_roadGraphs[mode] == null &&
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

  @override
  Stream<List<RoadReportView>> watchRoadReports(AppMode mode) async* {
    yield _roadReports[mode] ?? const <RoadReportView>[];
    await for (final updatedMode in _roadReportsCtrl.stream) {
      if (updatedMode == mode) {
        yield _roadReports[mode] ?? const <RoadReportView>[];
      }
    }
  }

  @override
  Future<AppResult<RoadReportView>> submitRoadReport(
    CreateRoadReportCommand command,
  ) => guardIo(() async {
    final labels = <String, String>{
      if (_roadGraphs[command.mode] != null)
        for (final s in _roadGraphs[command.mode]!.segments)
          s.segmentId: s.label,
    };
    final created = await _withBearerRetry(
      (token) => _roadReportsApi.submitRoadReport(
        command: command,
        accessToken: token,
        expectedDataMode: _session.dataMode,
        expectedScopeEpoch: _session.scopeEpoch,
        segmentLabels: labels,
      ),
    );
    final current = List<RoadReportView>.from(
      _roadReports[command.mode] ?? const <RoadReportView>[],
    );
    current.removeWhere((r) => r.reportId == created.reportId);
    current.insert(0, created);
    _roadReports[command.mode] = List<RoadReportView>.unmodifiable(current);
    if (!_disposed) _roadReportsCtrl.add(command.mode);
    return created;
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
        _roadGraphs[command.mode] = existingGraph.copyWith(
          routingRevision: result.routingRevision,
          asOfUtc: DateTime.now().toUtc(),
          segments: nextSegments,
        );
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
  Future<AppResult<String>> exportQr(String eventId) async =>
      AppError<String>(_unavailable('Ekspor QR'));

  @override
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope) async =>
      AppError<QrPreview>(_unavailable('Pindai QR'));

  @override
  Future<AppResult<RelayReceipt>> importQr(QrPreview preview) async =>
      AppError<RelayReceipt>(_unavailable('Relay QR'));

  // Scoped projections have no server endpoint yet. They emit empty values so a
  // guest shell can mount safely; nothing here is presented as real data.
  @override
  Stream<CycleView?> watchActiveCycle() => Stream<CycleView?>.value(null);

  @override
  Stream<OperationView?> watchActiveOperation() =>
      Stream<OperationView?>.value(null);

  @override
  Stream<List<AreaView>> watchAreas() => Stream<List<AreaView>>.value(const []);

  @override
  Stream<List<HouseholdView>> watchHouseholds() =>
      Stream<List<HouseholdView>>.value(const <HouseholdView>[]);

  @override
  Stream<List<ResidentView>> watchResidents() =>
      Stream<List<ResidentView>>.value(const <ResidentView>[]);

  @override
  Stream<List<ManagedAccountView>> watchManagedAccounts() =>
      Stream<List<ManagedAccountView>>.value(const <ManagedAccountView>[]);

  @override
  Stream<List<TaskView>> watchTasks(TaskFilter filter) =>
      Stream<List<TaskView>>.value(const <TaskView>[]);

  @override
  Stream<List<HelpRequestView>> watchHelpRequests() =>
      Stream<List<HelpRequestView>>.value(const <HelpRequestView>[]);

  @override
  Stream<List<InboxItemView>> watchInbox() async* {
    yield _inbox;
    yield* _inboxCtrl.stream;
  }

  /// Zero counts with a null `asOfUtc` mean "no snapshot loaded", not
  /// "zero households confirmed". Guest surfaces never render this.
  @override
  Stream<DashboardView> watchDashboard() => Stream<DashboardView>.value(
    DashboardView(
      dataMode: _session.dataMode,
      appMode: AppMode.operational,
      snapshotHouseholds: 0,
      confirmedHouseholds: 0,
      openHelpRequests: 0,
      activeTasks: 0,
      operationTargetPersons: 0,
      verifiedArrivals: 0,
      unresolvedConflicts: 0,
      localPendingEvents: 0,
    ),
  );

  @override
  bool get supportsHandovers => false;

  @override
  Stream<List<HandoverRecordView>> watchHandovers(AppMode mode) =>
      Stream<List<HandoverRecordView>>.value(const <HandoverRecordView>[]);

  @override
  Future<AppResult<HandoverRecordView>> createHandover(
    CreateHandoverCommand command,
  ) async => AppError<HandoverRecordView>(
    _unavailable('Serah terima shift dan perangkat'),
  );

  @override
  Future<AppResult<HandoverRecordView>> acknowledgeHandover(
    AckHandoverCommand command,
  ) async => AppError<HandoverRecordView>(
    _unavailable('Konfirmasi serah terima shift dan perangkat'),
  );

  @override
  void dispose() {
    _disposed = true;
    _sessionCtrl.close();
    _syncCtrl.close();
    _inboxCtrl.close();
    _roadGraphCtrl.close();
    _roadReportsCtrl.close();
  }
}
