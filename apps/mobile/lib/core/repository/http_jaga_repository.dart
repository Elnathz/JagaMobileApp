import 'dart:async';

import '../database/jaga_database.dart';
import '../database/public_cache.dart';
import '../database/scoped_sync_cache.dart';
import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../network/api_client.dart';
import '../network/auth_api.dart';
import '../network/auth_session_client.dart';
import '../network/public_api.dart';
import '../network/sync_api.dart';
import '../security/device_key_store.dart';
import '../security/session_store.dart';
import 'http_outbox.dart';
import 'jaga_repository.dart';

/// HTTP repository for public catalogues, session lifecycle, and the
/// authenticated bootstrap and pull pipeline. Private read streams and event
/// submission are wired independently of the encrypted projection cache.
class HttpJagaRepository implements JagaRepository {
  HttpJagaRepository({
    required ApiClient client,
    required JagaDatabase database,
    AuthSessionClient? sessionClient,
    SecretKeyStore? projectionSecrets,
  }) : _api = PublicApi(client),
       _cache = PublicCache(database),
       _syncApi = SyncApi(client),
       _outbox = HttpOutbox(database),
       _scopedCache = ScopedSyncCache(
         database,
         projectionSecrets ?? FlutterSecureSecretStore(),
       ),
       _sessionClient =
           sessionClient ??
           AuthSessionClient(
             api: AuthApi(client),
             store: SessionStore(FlutterSecureSecretStore()),
           );

  final PublicApi _api;
  final PublicCache _cache;
  final AuthSessionClient _sessionClient;
  final SyncApi _syncApi;
  final ScopedSyncCache _scopedCache;
  final HttpOutbox _outbox;
  int _sessionRevision = 0;
  bool _changingSession = false;
  ({int revision, AppMode mode, Future<AppResult<BootstrapSnapshot>> future})?
  _bootstrapInFlight;
  bool _restoreAttempted = false;
  ({int revision, AppMode mode, Future<AppResult<SyncRunResult>> future})?
  _syncInFlight;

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
    if (_session.isAuthenticated) {
      unawaited(_runPublicSync(_sessionRevision));
    } else {
      unawaited(syncNow());
    }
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
    Map<String, int>? outboxCounts,
  }) {
    int count(OutboxStatus status, int previous) =>
        outboxCounts == null ? previous : outboxCounts[status.name] ?? 0;
    _sync = SyncView(
      isSyncing: isSyncing ?? _sync.isSyncing,
      sseConnected: false,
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

  Future<AppResult<SyncRunResult>> _runPublicSync(
    int revision, {
    bool reportStatus = true,
  }) => guardIo(() async {
    final tracksStatus =
        reportStatus && (!_session.isAuthenticated || _syncInFlight == null);
    if (tracksStatus && _isCurrent(revision)) _emitSync(isSyncing: true);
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
      if (_session.isAuthenticated && page.dataMode != _session.dataMode) {
        throw AppFailure.conflict(
          code: 'DATA_MODE_MISMATCH',
          userMessage: 'Mode data server berbeda dengan sesi aktif.',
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
      if (_isCurrent(revision) && !_session.isAuthenticated) {
        _emitSession(SessionState.guest(dataMode: page.dataMode));
      }
      if (tracksStatus && _isCurrent(revision)) {
        _emitSync(isSyncing: false, lastServerContactUtc: now);
      }
      return SyncRunResult(
        pushedAccepted: 0,
        pushedDuplicate: 0,
        pushedConflict: 0,
        pushedRejected: 0,
        pulledChanges: page.volcanoes.length + reports.length,
        ranAtUtc: now,
      );
    } on AppFailure catch (failure) {
      if (tracksStatus && _isCurrent(revision)) {
        _emitSync(isSyncing: false, errorMessage: failure.userMessage);
      }
      rethrow;
    } finally {
      if (tracksStatus && _isCurrent(revision) && _sync.isSyncing) {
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
      _emitSession(state);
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
        _restoreAttempted = true;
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
        _emitSession(
          _sessionClient.toSessionState(stored, leaseVerifiedOnline: true),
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
    int revision,
  ) async {
    _requirePrivateScope(session, revision);
    final snapshot = await _sessionClient.scopedRequest(
      session,
      (identity) => _syncApi.bootstrap(session: session, identity: identity),
    );
    await _scopedCache.install(
      session,
      snapshot,
      assertCurrent: () => _requirePrivateScope(session, revision),
    );
    _requirePrivateScope(session, revision);
    return snapshot;
  }

  Future<AppResult<SyncRunResult>> _runAuthenticatedSync(
    SessionState session,
    int revision,
    Future<AppResult<BootstrapSnapshot>>? pendingBootstrap,
  ) => guardIo(() async {
    _emitSync(isSyncing: true);
    final publicRefresh = _runPublicSync(revision, reportStatus: false);
    try {
      if (pendingBootstrap != null) {
        final result = await pendingBootstrap;
        if (result.failureOrNull case final failure?) throw failure;
      }
      final pushed = await _outbox.push(
        session: session,
        auth: _sessionClient,
        api: _syncApi,
        assertCurrent: () => _requirePrivateScope(session, revision),
      );
      final counts = await _outbox.counts(session);
      _requireRevision(revision);
      _emitSync(outboxCounts: counts);
      final pulledChanges = await _pullScopedChanges(session, revision);
      final public = await publicRefresh;
      _requireRevision(revision);
      if (public.failureOrNull case final failure?) throw failure;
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
      if (_isCurrent(revision)) {
        _emitSync(isSyncing: false, errorMessage: failure.userMessage);
      }
      rethrow;
    } finally {
      await publicRefresh;
      if (_isCurrent(revision) && _sync.isSyncing) _emitSync(isSyncing: false);
    }
  });

  Future<int> _pullScopedChanges(SessionState session, int revision) async {
    _requirePrivateScope(session, revision);
    var canReset = true;
    var pulledChanges = 0;
    const maxPages = 20;
    for (var pageIndex = 0; pageIndex < maxPages; pageIndex++) {
      _requirePrivateScope(session, revision);
      var prior = await _scopedCache.read(session);
      if (prior == null) {
        await _fetchAndInstallBootstrap(session, revision);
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
          assertCurrent: () => _requirePrivateScope(session, revision),
        );
        _requirePrivateScope(session, revision);
        pulledChanges += page.changes.length;
        if (!page.hasMore) return pulledChanges;
      } on AppFailure catch (failure) {
        if (failure.code != 'CURSOR_RESET_REQUIRED') rethrow;
        _requirePrivateScope(session, revision);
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
    }
  }

  @override
  bool get supportsInbox => false;

  @override
  Future<AppResult<void>> markInboxRead(String itemId) async =>
      AppError<void>(_unavailable('Inbox'));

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
    if (subjectKind == SubjectKind.task && session.role == UserRole.warga) {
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

  // Private view adapters are pending. These streams don't publish fixtures
  // or read unverified cached projections into an active session.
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
  void dispose() {
    _disposed = true;
    _sessionCtrl.close();
    _syncCtrl.close();
  }
}
