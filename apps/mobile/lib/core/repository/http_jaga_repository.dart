import 'dart:async';

import '../database/jaga_database.dart';
import '../database/public_cache.dart';
import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../network/api_client.dart';
import '../network/auth_api.dart';
import '../network/auth_session_client.dart';
import '../network/public_api.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'jaga_repository.dart';

/// Repository backed by a real backend.
///
/// Wired so far: the public catalogue (`GET /public/volcanoes`,
/// `GET /public/volcanoes/{id}/reports`) and the auth/session lifecycle
/// (`/auth/login`, `/auth/refresh`, `/auth/logout`, `/auth/change-password`,
/// `/devices/provision`, `/devices/trust`). Anything without a server endpoint
/// reports [AppFailureKind.unavailable] instead of inventing data, because
/// returning fixture rows here would present simulated content as a real
/// server response.
class HttpJagaRepository implements JagaRepository {
  HttpJagaRepository({
    required ApiClient client,
    required JagaDatabase database,
    AuthSessionClient? sessionClient,
  }) : _api = PublicApi(client),
       _cache = PublicCache(database),
       _sessionClient =
           sessionClient ??
           AuthSessionClient(
             api: AuthApi(client),
             store: SessionStore(FlutterSecureSecretStore()),
           );

  final PublicApi _api;
  final PublicCache _cache;
  final AuthSessionClient _sessionClient;
  bool _restoreAttempted = false;
  Future<AppResult<SyncRunResult>>? _syncInFlight;

  final _sessionCtrl = StreamController<SessionState>.broadcast();
  final _syncCtrl = StreamController<SyncView>.broadcast();

  SessionState _session = SessionState.guest();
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

  /// `GET /public/guides` is declared in `contracts/openapi.yaml` but not routed
  /// on the server yet, so this stays empty rather than falling back to fixture.
  @override
  Stream<List<GuideItemView>> watchPublicGuides() =>
      Stream<List<GuideItemView>>.value(const <GuideItemView>[]);

  /// Same as [watchPublicGuides]: no `/public/sites` route exists yet.
  @override
  Stream<List<SiteView>> watchPublicSites() =>
      Stream<List<SiteView>>.value(const <SiteView>[]);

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
        pulledChanges: page.volcanoes.length + reports.length,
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
        _emitSession(state);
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
  bool get supportsInbox => false;

  @override
  Future<AppResult<void>> markInboxRead(String itemId) async =>
      AppError<void>(_unavailable('Inbox'));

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
  bool get supportsRoadReports => false;

  @override
  Stream<RoadGraphSnapshotView?> watchRoadGraph(AppMode mode) =>
      Stream<RoadGraphSnapshotView?>.value(null);

  @override
  Stream<List<RoadReportView>> watchRoadReports(AppMode mode) =>
      Stream<List<RoadReportView>>.value(const <RoadReportView>[]);

  @override
  Future<AppResult<RoadReportView>> submitRoadReport(
    CreateRoadReportCommand command,
  ) async => AppError<RoadReportView>(_unavailable('Pelaporan kondisi jalan'));

  @override
  Future<AppResult<VerifyRoadReportResult>> verifyRoadReport(
    VerifyRoadReportCommand command,
  ) async =>
      AppError<VerifyRoadReportResult>(_unavailable('Verifikasi akses jalan'));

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
  Stream<List<InboxItemView>> watchInbox() =>
      Stream<List<InboxItemView>>.value(const <InboxItemView>[]);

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
  bool get supportsRecoveryLifecycle => false;

  @override
  Stream<LifecyclePhaseView?> watchLifecyclePhase(AppMode mode) =>
      Stream<LifecyclePhaseView?>.value(null);

  @override
  Stream<List<RecoveryCaseView>> watchRecoveryCases(AppMode mode) =>
      Stream<List<RecoveryCaseView>>.value(const <RecoveryCaseView>[]);

  @override
  Stream<List<RecoveryCaseHistoryEntry>> watchRecoveryCaseHistory(
    String caseId,
    AppMode mode,
  ) => Stream<List<RecoveryCaseHistoryEntry>>.value(
    const <RecoveryCaseHistoryEntry>[],
  );

  @override
  Stream<OperationEvaluationView?> watchOperationEvaluation(
    AppMode mode, {
    bool externalView = false,
  }) => Stream<OperationEvaluationView?>.value(null);

  @override
  Future<AppResult<LifecyclePhaseView>> transitionLifecyclePhase(
    TransitionPhaseCommand command,
  ) async =>
      AppError<LifecyclePhaseView>(_unavailable('Transisi fase bencana'));

  @override
  Future<AppResult<RecoveryCaseView>> createRecoveryCase(
    CreateRecoveryCaseCommand command,
  ) async =>
      AppError<RecoveryCaseView>(_unavailable('Pembuatan kasus pemulihan'));

  @override
  Future<AppResult<RecoveryCaseView>> actOnRecoveryCase(
    RecoveryCaseActionCommand command,
  ) async =>
      AppError<RecoveryCaseView>(_unavailable('Tindak lanjut kasus pemulihan'));

  @override
  Future<AppResult<OperationEvaluationView>> createEvaluationSnapshot({
    required AppMode mode,
    String? notes,
    bool externalView = false,
  }) async => AppError<OperationEvaluationView>(
    _unavailable('Ringkasan evaluasi operasi'),
  );

  @override
  void dispose() {
    _disposed = true;
    _sessionCtrl.close();
    _syncCtrl.close();
  }
}
