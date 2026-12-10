import 'dart:async';

import '../database/jaga_database.dart';
import '../database/public_cache.dart';
import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import '../network/api_client.dart';
import '../network/public_api.dart';
import 'jaga_repository.dart';

/// Repository backed by a real backend.
///
/// Only the public catalogue slice is wired: `GET /public/volcanoes` and
/// `GET /public/volcanoes/{id}/reports` are the only endpoints that exist on the
/// server today. Every scoped/authenticated capability reports
/// [AppFailureKind.unavailable] instead of inventing data, because returning
/// fixture rows here would present simulated content as a real server response.
class HttpJagaRepository implements JagaRepository {
  HttpJagaRepository({
    required ApiClient client,
    required JagaDatabase database,
  }) : _api = PublicApi(client),
       _cache = PublicCache(database);

  final PublicApi _api;
  final PublicCache _cache;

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
    return _cache.watchCurrentReport();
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
  Future<AppResult<SyncRunResult>> syncNow() => guardIo(() async {
    _emitSync(isSyncing: true);
    try {
      final page = await _api.fetchVolcanoes();
      final reports = <ReportVersionView>[];
      for (final volcano in page.volcanoes) {
        reports.addAll(
          await _api.fetchReports(volcano.id, volcanoName: volcano.name),
        );
      }
      final now = DateTime.now().toUtc();
      await _cache.replaceVolcanoes(
        volcanoes: page.volcanoes,
        cachedAtUtc: now,
      );
      await _cache.replaceReports(reports: reports, cachedAtUtc: now);
      // The server owns the data mode; the app must not assume one.
      _emitSession(SessionState.guest(dataMode: page.dataMode));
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
  }) async => AppError<SessionState>(_unavailable('Login akun'));

  @override
  Future<AppResult<void>> logout({
    bool discardPendingConfirmed = false,
  }) async => AppError<void>(_unavailable('Logout'));

  @override
  Future<AppResult<BootstrapSnapshot>> bootstrap() async =>
      AppError<BootstrapSnapshot>(_unavailable('Bootstrap akun'));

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
  void dispose() {
    _disposed = true;
    _sessionCtrl.close();
    _syncCtrl.close();
  }
}
