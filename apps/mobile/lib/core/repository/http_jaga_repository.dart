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
import '../realtime/realtime_controller.dart';
import '../realtime/realtime_notifier.dart';
import '../realtime/sse_transport.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'jaga_repository.dart';

typedef _RealtimePullKey = ({
  int generation,
  String? accountId,
  String? membershipId,
  String? communityId,
  int? scopeEpoch,
  AppMode appMode,
  DataMode dataMode,
});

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
    SseTransport? realtimeTransport,
  }) : _api = PublicApi(client),
       _cache = PublicCache(database),
       _sessionClient =
           sessionClient ??
           AuthSessionClient(
             api: AuthApi(client),
             store: SessionStore(FlutterSecureSecretStore()),
           ) {
    _realtime = RealtimeController(
      transport: realtimeTransport ?? DioSseTransport(client),
      readAccessToken: () async {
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
      onPull: _pullPublicForRealtime,
      notifier: InAppRealtimeNotifier(_emitSync),
      onConnectionChanged: (_) => _emitSync(),
      onLocked: _emitLockedSession,
    );
  }

  final PublicApi _api;
  final PublicCache _cache;
  final AuthSessionClient _sessionClient;
  late final RealtimeController _realtime;
  bool _restoreAttempted = false;
  int _realtimeSessionIdentity = 0;
  Future<AppResult<SyncRunResult>>? _syncInFlight;
  int? _syncInFlightRunId;
  int _syncRunId = 0;
  final Map<_RealtimePullKey, Future<void>> _realtimePullsInFlight =
      <_RealtimePullKey, Future<void>>{};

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

  /// Locks private scope after a stream 403 (revoked/refused). The session keeps
  /// its identity but `isPrivateScopeLocked` becomes true, so the UI stops
  /// showing private data until a rebootstrap.
  void _emitLockedSession() {
    if (!_session.isAuthenticated) return;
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
  }

  void _emitSync({
    bool? isSyncing,
    DateTime? lastServerContactUtc,
    String? errorMessage,
  }) {
    _sync = SyncView(
      isSyncing: isSyncing ?? _sync.isSyncing,
      sseConnected: _realtime.isConnected,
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
        // A restored session has a token, so the wake stream may start; the
        // server re-checks scope on every request and stream, so a stale key
        // fails closed (401/403) rather than leaking data.
        _syncRunId++;
        _realtime.setAuthenticated(
          true,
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
    if (pending != null && _syncInFlightRunId == _syncRunId) return pending;

    final runId = ++_syncRunId;
    late final Future<AppResult<SyncRunResult>> attempt;
    attempt = _runPublicSync(runId: runId).whenComplete(() {
      if (identical(_syncInFlight, attempt)) {
        _syncInFlight = null;
        _syncInFlightRunId = null;
      }
    });
    _syncInFlight = attempt;
    _syncInFlightRunId = runId;
    return attempt;
  }

  // Until bootstrap and scoped cursor installation are wired, this remains a
  // public-catalogue refresh only; it must not be mistaken for private sync.
  Future<void> _pullPublicForRealtime(
    int generation,
    bool Function() isCurrent,
  ) {
    if (!isCurrent()) return Future<void>.value();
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

    final runId = ++_syncRunId;
    late final Future<void> attempt;
    attempt = _runPublicSync(runId: runId, isCurrent: isCurrent)
        .then<void>((_) {})
        .whenComplete(() {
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

  Future<AppResult<SyncRunResult>> _runPublicSync({
    required int runId,
    bool Function()? isCurrent,
  }) {
    bool isActive() =>
        runId == _syncRunId && (isCurrent == null || isCurrent());

    void requireActive() {
      if (!isActive()) throw _supersededSyncFailure();
    }

    var terminalStateEmitted = false;
    return guardIo(() async {
      requireActive();
      _emitSync(isSyncing: true);
      try {
        final page = await _api.fetchVolcanoes();
        requireActive();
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
        if (!committed) requireActive();
        requireActive();
        // Only a guest session takes its mode from a public fetch. An
        // authenticated session keeps the identity it logged in with.
        if (!_session.isAuthenticated) {
          _emitSession(SessionState.guest(dataMode: page.dataMode));
        }
        _emitSync(isSyncing: false, lastServerContactUtc: now);
        terminalStateEmitted = true;
        return SyncRunResult(
          pushedAccepted: 0,
          pushedDuplicate: 0,
          pushedConflict: 0,
          pushedRejected: 0,
          pulledChanges: page.volcanoes.length + reports.length,
          ranAtUtc: now,
        );
      } on AppFailure catch (failure) {
        if (isActive()) {
          _emitSync(isSyncing: false, errorMessage: failure.userMessage);
          terminalStateEmitted = true;
        }
        rethrow;
      } finally {
        if (runId == _syncRunId && !terminalStateEmitted) {
          _emitSync(isSyncing: false);
        }
      }
    });
  }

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
        _syncRunId++;
        _emitSession(state);
        _realtime.setAuthenticated(
          true,
          sessionIdentity: ++_realtimeSessionIdentity,
        );
        return state;
      case AppError<StoredSession>(failure: final failure):
        throw failure;
    }
  });

  @override
  Future<AppResult<void>> logout({bool discardPendingConfirmed = false}) =>
      guardIo(() async {
        _syncRunId++;
        _realtime.setAuthenticated(false);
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
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) async =>
      AppError<AdminResult>(_unavailable('Perubahan admin'));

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
  Stream<List<HouseholdView>> watchHouseholds() =>
      Stream<List<HouseholdView>>.value(const <HouseholdView>[]);

  @override
  Stream<List<ResidentView>> watchResidents() =>
      Stream<List<ResidentView>>.value(const <ResidentView>[]);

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
  void setForeground(bool isForeground) =>
      _realtime.setForeground(isForeground);

  @override
  void dispose() {
    _disposed = true;
    unawaited(_realtime.dispose());
    _sessionCtrl.close();
    _syncCtrl.close();
  }
}
