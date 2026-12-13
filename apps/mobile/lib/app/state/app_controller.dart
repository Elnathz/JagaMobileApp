import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/app_result.dart';
import '../../core/maps/location_service.dart';
import '../../core/maps/position_source.dart';
import '../../core/models/models.dart';
import '../../core/repository/jaga_repository.dart';
import '../../core/security/device_key_store.dart';
import '../../core/security/road_report_draft_store.dart';
import '../../shared/widgets/jaga_widgets.dart';

typedef PasswordChangeHandler =
    Future<AppResult<void>> Function({
      required String currentPassword,
      required String newPassword,
    });

typedef ShareTextHandler = Future<void> Function(String text);

typedef ReportAckContext = ({
  String accountId,
  String? membershipId,
  String communityId,
  int scopeEpoch,
  DataMode dataMode,
  AppMode mode,
  String cycleId,
  String reportVersionId,
  String householdId,
});

/// Presentation-layer state coordinator backed exclusively by [JagaRepository]
/// and [LocationService].
///
/// Widgets must never talk to Drift SQLite or HTTP directly; all reads come
/// from [JagaRepository] streams and all mutations delegate to [JagaRepository]
/// with typed [AppResult] error handling.
class AppController extends ChangeNotifier {
  AppController({
    required this.repository,
    this.locationService,
    this.passwordChangeHandler,
    this.shareTextHandler,
    RoadReportDraftStore? roadDraftStore,
    this.enableOnlineMapTiles = false,
  }) : _roadDraftStore =
           roadDraftStore ?? RoadReportDraftStore(FlutterSecureSecretStore()) {
    _bindStreams();
  }

  final JagaRepository repository;
  final LocationService? locationService;
  final PasswordChangeHandler? passwordChangeHandler;
  final ShareTextHandler? shareTextHandler;
  final RoadReportDraftStore _roadDraftStore;
  final bool enableOnlineMapTiles;

  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  ThemeMode _themeMode = ThemeMode.light;
  bool _reducedMotion = false;
  bool _isDrillMode = false;
  bool _isBusy = false;
  bool _inGuestView = false;
  bool _passwordChangedLocally = false;
  int _adminSeq = 0;
  String? _lastError;
  SyncRunResult? _lastSyncResult;

  SessionState _session = SessionState.guest(dataMode: DataMode.fixture);
  List<VolcanoView> _volcanoes = const <VolcanoView>[];
  ReportVersionView? _latestReport;
  List<ReportVersionView> _currentReports = const <ReportVersionView>[];
  List<GuideItemView> _guides = const <GuideItemView>[];
  List<SiteView> _sites = const <SiteView>[];
  CycleView? _activeCycle;
  OperationView? _activeOperation;
  List<HouseholdView> _households = const <HouseholdView>[];
  List<ResidentView> _residents = const <ResidentView>[];
  List<TaskView> _tasks = const <TaskView>[];
  List<HelpRequestView> _helpRequests = const <HelpRequestView>[];
  DashboardView _dashboard = const DashboardView(
    dataMode: DataMode.fixture,
    appMode: AppMode.operational,
    snapshotHouseholds: 0,
    confirmedHouseholds: 0,
    openHelpRequests: 0,
    activeTasks: 0,
    operationTargetPersons: 0,
    verifiedArrivals: 0,
    unresolvedConflicts: 0,
    localPendingEvents: 0,
  );
  SyncView _syncView = const SyncView(
    isSyncing: false,
    sseConnected: false,
    pendingCount: 0,
    relayedCount: 0,
    conflictCount: 0,
    rejectedCount: 0,
    reviewRequiredCount: 0,
  );
  List<InboxItemView> _inbox = const <InboxItemView>[];
  final List<EventLocalReceipt> _recentReceipts = <EventLocalReceipt>[];
  final Map<String, String> _pendingAdminKeys = <String, String>{};

  static const _roadUuid = Uuid();
  RoadGraphSnapshotView? _roadGraph;
  List<RoadReportView> _roadReports = const <RoadReportView>[];
  final List<RoadReportView> _roadReportDrafts = <RoadReportView>[];
  String? _loadedRoadDraftNamespace;
  int _roadDraftLoadEpoch = 0;
  bool _disposed = false;
  StreamSubscription<RoadGraphSnapshotView?>? _roadGraphSub;
  StreamSubscription<List<RoadReportView>>? _roadReportsSub;
  AppMode? _boundRoadMode;
  String? _lastFailureCode;

  ThemeMode get themeMode => _themeMode;
  bool get reducedMotion => _reducedMotion;
  bool get isDrillMode => _isDrillMode;
  bool get isBusy => _isBusy;
  String? get lastError => _lastError;
  SyncRunResult? get lastSyncResult => _lastSyncResult;

  SessionState get session => _session;
  bool get inGuestView => _inGuestView;
  bool get isAuthenticated => _session.isAuthenticated;
  bool get mustChangePassword =>
      _session.isAuthenticated &&
      _session.mustChangePassword &&
      !_passwordChangedLocally;
  bool get isFixtureMode => _session.dataMode == DataMode.fixture;
  bool get isPrivateScopeLocked => _session.isPrivateScopeLocked;

  List<VolcanoView> get publicVolcanoes => _volcanoes;
  ReportVersionView? get latestReport => _latestReport;
  List<ReportVersionView> get currentReports => _currentReports;
  List<GuideItemView> get publicGuides => _guides;
  List<SiteView> get publicSites => _sites;
  CycleView? get activeCycle => _activeCycle;
  OperationView? get activeOperation => _activeOperation;
  List<HouseholdView> get households => _households;
  List<ResidentView> get scopedResidents => _residents;
  List<TaskView> get scopedTasks => _tasks;
  List<HelpRequestView> get scopedHelpRequests => _helpRequests;
  DashboardView get dashboard => _dashboard;
  SyncView get syncView => _syncView;
  List<InboxItemView> get inboxItems => _inbox;
  List<EventLocalReceipt> get recentReceipts =>
      List<EventLocalReceipt>.unmodifiable(_recentReceipts);

  bool get supportsRoadReports => repository.supportsRoadReports;
  RoadGraphSnapshotView? get roadGraph => _roadGraph;
  List<RoadReportView> get roadReports => _roadReports;
  String? get lastFailureCode => _lastFailureCode;

  String? get _validatedRoadDraftNamespace {
    if (!repository.supportsRoadReports) return null;
    return RoadReportDraftStore.namespaceForSession(
      _session,
      activeAppMode: activeAppMode,
      mustChangePassword: mustChangePassword,
    );
  }

  List<RoadReportView> get scopedRoadReportDrafts {
    final ns = _validatedRoadDraftNamespace;
    if (ns == null || _loadedRoadDraftNamespace != ns) {
      return const <RoadReportView>[];
    }
    return List<RoadReportView>.unmodifiable(_roadReportDrafts);
  }

  /// Ensures durable road drafts for the currently verified scope are loaded.
  Future<void> ensureRoadDraftsLoaded() =>
      _syncRoadDraftsForActiveNamespace(force: true);

  Future<void> _syncRoadDraftsForActiveNamespace({bool force = false}) async {
    final targetNamespace = _validatedRoadDraftNamespace;
    if (targetNamespace == null) {
      _roadDraftLoadEpoch++;
      if (_loadedRoadDraftNamespace != null || _roadReportDrafts.isNotEmpty) {
        _loadedRoadDraftNamespace = null;
        _roadReportDrafts.clear();
        if (!_disposed) {
          notifyListeners();
        }
      }
      return;
    }
    if (!force && _loadedRoadDraftNamespace == targetNamespace) {
      return;
    }
    final epoch = ++_roadDraftLoadEpoch;
    try {
      final loaded = await _roadDraftStore.loadForNamespace(targetNamespace);
      if (_disposed ||
          epoch != _roadDraftLoadEpoch ||
          _validatedRoadDraftNamespace != targetNamespace) {
        return;
      }
      _loadedRoadDraftNamespace = targetNamespace;
      _roadReportDrafts
        ..clear()
        ..addAll(loaded);
      notifyListeners();
    } catch (_) {
      if (_disposed || epoch != _roadDraftLoadEpoch) return;
      _loadedRoadDraftNamespace = null;
      _roadReportDrafts.clear();
      _lastError =
          'Draf laporan lokal belum dapat dipulihkan dari penyimpanan.';
      _lastFailureCode = 'DRAFT_STORAGE_ERROR';
      notifyListeners();
    }
  }

  int get pendingCount => _syncView.pendingCount + _syncView.relayedCount;

  AppMode get activeAppMode => _isDrillMode ? AppMode.drill : _session.appMode;

  ReportAckContext? acknowledgementContextFor(ReportVersionView report) =>
      _acknowledgementContext(report.id, report.dataMode);

  ReportAckContext? _acknowledgementContext(
    String reportId,
    DataMode dataMode,
  ) {
    final cycle = _activeCycle;
    final accountId = _session.accountId;
    final communityId = _session.communityId;
    final mode = activeAppMode;
    if (_session.role != UserRole.warga ||
        accountId == null ||
        communityId == null ||
        isPrivateScopeLocked ||
        mustChangePassword ||
        _session.dataMode != dataMode ||
        cycle == null ||
        cycle.communityId != communityId ||
        cycle.mode != mode ||
        cycle.status != 'OPEN' ||
        cycle.reportVersionId != reportId ||
        _households.length != 1) {
      return null;
    }
    return (
      accountId: accountId,
      membershipId: _session.membershipId,
      communityId: communityId,
      scopeEpoch: _session.scopeEpoch,
      dataMode: dataMode,
      mode: mode,
      cycleId: cycle.id,
      reportVersionId: reportId,
      householdId: _households.single.id,
    );
  }

  bool get canVerifyWhereabouts =>
      !isPrivateScopeLocked &&
      _session.capabilities.contains('verify_whereabouts');

  bool get canManageOperation =>
      !isPrivateScopeLocked &&
      _session.capabilities.contains('manage_operation');

  bool get canManageRoster =>
      !isPrivateScopeLocked && _session.capabilities.contains('manage_roster');

  bool get canVerifyRoadReports =>
      !isPrivateScopeLocked &&
      ((_session.role == UserRole.koordinatorDesa && _session.areaId == null) ||
          (_session.capabilities.contains('verify_road_report') &&
              _session.areaId == null));

  String get roleDisplayName => switch (_session.role) {
    UserRole.guest => 'Akses Publik',
    UserRole.warga => 'Warga',
    UserRole.relawan => 'Relawan Lapangan',
    UserRole.petugasPosko => 'Petugas Posko',
    UserRole.koordinatorRt => 'Koordinator RT',
    UserRole.koordinatorDesa => 'Koordinator Desa',
  };

  String get scopeSummary {
    if (_session.isGuest) return 'Informasi publik tanpa akun';
    final community = _session.communityLabel ?? 'Komunitas terdaftar';
    return '$community · $roleDisplayName';
  }

  void _bindStreams() {
    void listen<T>(Stream<T> stream, void Function(T value) onData) {
      _subscriptions.add(
        stream.listen((value) {
          onData(value);
          notifyListeners();
        }),
      );
    }

    listen(repository.watchSession(), (value) {
      final accountChanged = value.accountId != _session.accountId;
      _session = value;
      if (accountChanged || !value.mustChangePassword) {
        _passwordChangedLocally = false;
      }
      if (value.isAuthenticated) {
        _inGuestView = false;
      }
      final nextNs = _validatedRoadDraftNamespace;
      if (nextNs != _loadedRoadDraftNamespace) {
        _roadReportDrafts.clear();
        _loadedRoadDraftNamespace = null;
        unawaited(_syncRoadDraftsForActiveNamespace(force: true));
      }
      _rebindRoadStreamsIfNeeded();
    });
    listen(repository.watchPublicVolcanoes(), (value) => _volcanoes = value);
    listen(repository.watchLatestReport(), (value) => _latestReport = value);
    listen(
      repository.watchCurrentReports(),
      (value) => _currentReports = value,
    );
    listen(repository.watchPublicGuides(), (value) => _guides = value);
    listen(repository.watchPublicSites(), (value) => _sites = value);
    listen(repository.watchActiveCycle(), (value) => _activeCycle = value);
    listen(
      repository.watchActiveOperation(),
      (value) => _activeOperation = value,
    );
    listen(repository.watchHouseholds(), (value) => _households = value);
    listen(repository.watchResidents(), (value) => _residents = value);
    listen(
      repository.watchTasks(const TaskFilter(onlyAssignedToMe: false)),
      (value) => _tasks = value,
    );
    listen(repository.watchHelpRequests(), (value) => _helpRequests = value);
    listen(repository.watchDashboard(), (value) => _dashboard = value);
    listen(repository.watchSync(), (value) => _syncView = value);
    listen(repository.watchInbox(), (value) => _inbox = value);
    _rebindRoadStreamsIfNeeded();
  }

  void _rebindRoadStreamsIfNeeded() {
    final targetMode = activeAppMode;
    if (_boundRoadMode == targetMode) return;
    _boundRoadMode = targetMode;
    _roadGraphSub?.cancel();
    _roadReportsSub?.cancel();
    _roadGraphSub = repository.watchRoadGraph(targetMode).listen((value) {
      if (_boundRoadMode == targetMode) {
        _roadGraph = value;
        notifyListeners();
      }
    });
    _roadReportsSub = repository.watchRoadReports(targetMode).listen((value) {
      if (_boundRoadMode == targetMode) {
        _roadReports = value;
        notifyListeners();
      }
    });
  }

  void enterGuestMode() {
    _inGuestView = true;
    _isDrillMode = false;
    _lastError = null;
    _rebindRoadStreamsIfNeeded();
    notifyListeners();
  }

  void leaveGuestView() {
    _inGuestView = false;
    _lastError = null;
    notifyListeners();
  }

  void clearError() {
    if (_lastError != null) {
      _lastError = null;
      notifyListeners();
    }
  }

  /// Transient one-shot location fix on explicit user action (WBS 2.16 / FR19).
  /// Coordinates stay strictly in memory and are never logged or persisted.
  Future<GeoFixResult> requestOneShotLocation() async {
    try {
      return await locationService?.requestFix() ?? const GeoFixResult.failed();
    } on Exception {
      return const GeoFixResult.failed();
    }
  }

  Future<bool> signIn({
    required String username,
    required String password,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.login(
        username: username.trim(),
        password: password,
        deviceLabel: 'JAGA Mobile',
      );
      switch (result) {
        case AppSuccess<SessionState>(data: final nextSession):
          _session = nextSession;
          _inGuestView = false;
          _isDrillMode = false;
          _passwordChangedLocally = false;
          _recentReceipts.clear();
          _pendingAdminKeys.clear();
          _lastSyncResult = null;
          _roadReportDrafts.clear();
          _loadedRoadDraftNamespace = null;
          _isBusy = false;
          notifyListeners();
          await _syncRoadDraftsForActiveNamespace(force: true);
          return true;
        case AppError<SessionState>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Tidak dapat memproses masuk saat ini. Coba lagi nanti.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> submitFirstPasswordChange({
    required String currentPassword,
    required String newPassword,
  }) async {
    // Client-side UX policy check (12+ chars, non-identical); server remains
    // authoritative via `JagaRepository.changePassword`.
    if (currentPassword.isEmpty ||
        newPassword.length < 12 ||
        newPassword == currentPassword) {
      _lastError =
          'Kata sandi baru minimal 12 karakter dan harus berbeda dari sandi sementara.';
      notifyListeners();
      return false;
    }

    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = passwordChangeHandler != null
          ? await passwordChangeHandler!(
              currentPassword: currentPassword,
              newPassword: newPassword,
            )
          : await repository.changePassword(
              currentPassword: currentPassword,
              newPassword: newPassword,
            );
      switch (result) {
        case AppSuccess<void>():
          _passwordChangedLocally = true;
          _isBusy = false;
          notifyListeners();
          await _syncRoadDraftsForActiveNamespace(force: true);
          return true;
        case AppError<void>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Gagal menyimpan kata sandi baru. Coba lagi saat online.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> signOut({bool discardPendingConfirmed = false}) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.logout(
        discardPendingConfirmed: discardPendingConfirmed,
      );
      switch (result) {
        case AppSuccess<void>():
          _inGuestView = false;
          _isDrillMode = false;
          _passwordChangedLocally = false;
          _recentReceipts.clear();
          _pendingAdminKeys.clear();
          _lastSyncResult = null;
          _roadDraftLoadEpoch++;
          _loadedRoadDraftNamespace = null;
          _roadReportDrafts.clear();
          return true;
        case AppError<void>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Gagal memproses keluar akun.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> refreshBootstrap() async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.bootstrap();
      switch (result) {
        case AppSuccess<BootstrapSnapshot>(data: final snapshot):
          _session = snapshot.session;
          _isBusy = false;
          notifyListeners();
          await _syncRoadDraftsForActiveNamespace(force: true);
          return true;
        case AppError<BootstrapSnapshot>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Gagal memperbarui data dari server.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<SyncRunResult?> syncNow() async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.syncNow();
      switch (result) {
        case AppSuccess<SyncRunResult>(data: final run):
          _lastSyncResult = run;
          return run;
        case AppError<SyncRunResult>(failure: final failure):
          _lastError = failure.userMessage;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return null;
    } catch (_) {
      _lastError = 'Sinkronisasi gagal dijalankan. Catatan lokal tetap aman.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    notifyListeners();
  }

  void setReducedMotion(bool enabled) {
    _reducedMotion = enabled;
    notifyListeners();
  }

  void setDrillMode(bool enabled) {
    if (_session.role == UserRole.koordinatorDesa ||
        _session.role == UserRole.koordinatorRt) {
      _isDrillMode = enabled;
      _roadReportDrafts.clear();
      _loadedRoadDraftNamespace = null;
      _rebindRoadStreamsIfNeeded();
      unawaited(_syncRoadDraftsForActiveNamespace(force: true));
      notifyListeners();
    }
  }

  /// Builds strictly sanitized public report text with zero PII (WBS 2.04 / FR07).
  String buildSanitizedPublicShareText(ReportVersionView report) {
    if (report.dataMode == DataMode.fixture) {
      return '${report.volcanoName}\n'
          'Laporan resmi belum tersedia di JAGA.\n'
          '$jagaOfficialDisclaimer';
    }
    final level = (report.levelRaw == null || report.levelRaw!.isEmpty)
        ? 'Tidak tersedia pada data ini'
        : report.levelRaw!;
    final recommendation = displayRecommendationText(
      report.recommendationRaw,
      dataMode: report.dataMode,
    );
    final url = Uri.tryParse(report.officialUrl?.trim() ?? '');
    final hasOfficialLink =
        report.sourceLabel.trim() == 'MAGMA Indonesia, PVMBG' &&
        url != null &&
        url.scheme == 'https' &&
        url.host == 'magma.esdm.go.id' &&
        url.port == 443 &&
        !url.authority.contains('@') &&
        !url.hasQuery &&
        !url.hasFragment;
    return [
      '${report.volcanoName} (Pembaruan ke-${report.versionSeq})',
      'Status aktivitas: $level',
      freshnessLabel(report.freshness),
      if (report.issuedAtUtc case final issued?)
        'Terbit: ${formatUtcTimestamp(issued)}',
      if (report.updatedAtUtc case final updated?)
        'Diperbarui oleh sumber: ${formatUtcTimestamp(updated)}',
      if (report.fetchedAtUtc case final fetched?)
        'Data diambil: ${formatUtcTimestamp(fetched)}',
      'Sumber: ${displaySourceText(report.sourceLabel)}',
      if (hasOfficialLink) 'Tautan sumber: $url',
      if (recommendation != null && recommendation.isNotEmpty)
        'Arahan: $recommendation',
      jagaOfficialDisclaimer,
    ].join('\n');
  }

  Future<bool> sharePublicReport(ReportVersionView report) async {
    _lastError = null;
    final text = buildSanitizedPublicShareText(report);
    try {
      if (shareTextHandler != null) {
        await shareTextHandler!(text);
      } else {
        await Share.share(text);
      }
      return true;
    } catch (_) {
      _lastError = 'Gagal membuka menu berbagi informasi publik.';
      notifyListeners();
      return false;
    }
  }

  Future<bool> confirmInformationReceipt({
    String channel = 'app',
    String confirmationMethod = 'self',
    String? householdId,
    String? taskId,
    ReportAckContext? viewedContext,
  }) async {
    if (_session.role == UserRole.warga &&
        (viewedContext == null ||
            _acknowledgementContext(
                  viewedContext.reportVersionId,
                  viewedContext.dataMode,
                ) !=
                viewedContext)) {
      _lastError = 'Buka laporan terbaru sebelum mengonfirmasi.';
      notifyListeners();
      return false;
    }
    if (viewedContext != null && _session.role != UserRole.warga) {
      _lastError = 'Buka laporan terbaru sebelum mengonfirmasi.';
      notifyListeners();
      return false;
    }
    final cycle = _activeCycle;
    final mode = activeAppMode;
    final targetHouseholdId = viewedContext?.householdId ?? householdId;
    if (cycle == null || targetHouseholdId == null) {
      _lastError = 'Siklus informasi atau data rumah tangga tidak tersedia.';
      notifyListeners();
      return false;
    }
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.enqueueAcknowledgement(
        AckCommand(
          cycleId: cycle.id,
          reportVersionId: cycle.reportVersionId,
          householdId: targetHouseholdId,
          channel: channel,
          confirmationMethod: confirmationMethod,
          taskId: taskId,
          mode: mode,
        ),
      );
      switch (result) {
        case AppSuccess<EventLocalReceipt>(data: final receipt):
          _recentReceipts.insert(0, receipt);
          return true;
        case AppError<EventLocalReceipt>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Catatan konfirmasi gagal disimpan di perangkat.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> submitAssistanceRequest({
    required SubjectKind subjectKind,
    required String subjectId,
    required String category,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.enqueueHelpRequest(
        HelpRequestCommand(
          subjectKind: subjectKind,
          subjectId: subjectId,
          category: category,
          cycleId: _activeCycle?.id,
          operationId: _activeOperation?.id,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<EventLocalReceipt>(data: final receipt):
          _recentReceipts.insert(0, receipt);
          return true;
        case AppError<EventLocalReceipt>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Permintaan pendampingan gagal disimpan.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> startTask(TaskView task) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.enqueueTaskStart(
        TaskStartCommand(
          taskId: task.id,
          expectedVersion: task.version,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<EventLocalReceipt>(data: final receipt):
          _recentReceipts.insert(0, receipt);
          return true;
        case AppError<EventLocalReceipt>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Gagal mencatat mulai tugas di perangkat.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> recordTaskOutcome({
    required TaskView task,
    required String outcomeCode,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.enqueueTaskOutcome(
        TaskOutcomeCommand(
          taskId: task.id,
          expectedVersion: task.version,
          outcomeCode: outcomeCode,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<EventLocalReceipt>(data: final receipt):
          _recentReceipts.insert(0, receipt);
          return true;
        case AppError<EventLocalReceipt>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Gagal mencatat hasil lapangan di perangkat.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<int> recordRapidCheckIn({
    required String siteId,
    required List<String> residentIds,
  }) async {
    if (residentIds.isEmpty) return 0;
    final op = _activeOperation;
    if (op == null) {
      _lastError = 'Belum ada operasi evakuasi aktif untuk pencatatan posko.';
      notifyListeners();
      return 0;
    }
    final selectedSite = _sites.where((s) => s.id == siteId).firstOrNull;
    if (selectedSite?.kind != SiteKind.shelter) {
      _lastError =
          'Lokasi yang dipilih bukan posko pengungsian untuk Check-in Posko.';
      notifyListeners();
      return 0;
    }
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    var recorded = 0;
    try {
      for (final residentId in residentIds) {
        final resident = _residents
            .where((r) => r.id == residentId)
            .firstOrNull;
        if (resident == null) {
          _lastError = 'Data warga tidak ditemukan pada cakupan akun ini.';
          continue;
        }
        final result = await repository.enqueueWhereaboutsVerification(
          WhereaboutsVerifyCommand(
            operationId: op.id,
            residentId: resident.id,
            expectedVersion: resident.version,
            verifiedKind: 'VERIFIED_SHELTER',
            methodCode: 'officer_physical',
            siteId: siteId,
            mode: activeAppMode,
          ),
        );
        switch (result) {
          case AppSuccess<EventLocalReceipt>(data: final receipt):
            _recentReceipts.insert(0, receipt);
            recorded++;
          case AppError<EventLocalReceipt>(failure: final failure):
            _lastError = failure.userMessage;
        }
      }
      return recorded;
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return recorded;
    } catch (_) {
      _lastError = 'Catatan kedatangan gagal disimpan.';
      return recorded;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  String _nextAdminKey(String action) {
    _adminSeq++;
    return '$action-${DateTime.now().toUtc().microsecondsSinceEpoch}-$_adminSeq';
  }

  /// Executes an online-only admin command with logical idempotency-key reuse:
  /// - Retries of the same [logicalKey] after retryable/uncertain failures
  ///   (offline, timeout, 5xx, lost response) reuse the exact same key.
  /// - Once the server succeeds or rejects permanently (`!failure.isRetryable`),
  ///   the pending key is cleared so a future distinct action receives a new key.
  /// - Reuse is limited to this controller and sign-in. A process restart or
  ///   sign-out loses the pending key; read authoritative state and reconcile
  ///   uncertain commands before enabling live retries across that boundary.
  Future<AdminResult?> _runAdmin({
    required String action,
    required String logicalKey,
    required Map<String, dynamic> payload,
    int? expectedVersion,
    required String fallbackError,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    final idempotencyKey = _pendingAdminKeys.putIfAbsent(
      logicalKey,
      () => _nextAdminKey(action),
    );
    try {
      final result = await repository.executeAdmin(
        AdminCommand(
          action: action,
          idempotencyKey: idempotencyKey,
          payload: payload,
          expectedVersion: expectedVersion,
        ),
      );
      switch (result) {
        case AppSuccess<AdminResult>(data: final adminResult):
          _pendingAdminKeys.remove(logicalKey);
          return adminResult;
        case AppError<AdminResult>(failure: final failure):
          if (!failure.isRetryable) {
            _pendingAdminKeys.remove(logicalKey);
          }
          _lastError = failure.userMessage;
          return null;
      }
    } on AppFailure catch (failure) {
      if (!failure.isRetryable) {
        _pendingAdminKeys.remove(logicalKey);
      }
      _lastError = failure.userMessage;
      return null;
    } catch (_) {
      // Uncertain transport/runtime error: keep key for safe idempotent retry.
      _lastError = fallbackError;
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 2.11: Opens a new information cycle online via `executeAdmin`.
  Future<AdminResult?> openCycle({required String reportVersionId}) {
    return _runAdmin(
      action: 'OPEN_CYCLE',
      logicalKey: 'OPEN_CYCLE:${activeAppMode.wireName}:$reportVersionId',
      payload: <String, dynamic>{
        'report_version_id': reportVersionId,
        'mode': activeAppMode.wireName,
      },
      fallbackError: 'Gagal membuka siklus informasi baru.',
    );
  }

  /// WBS 2.11: Supersedes an open cycle with a newer report version online.
  Future<AdminResult?> supersedeCycle({
    required CycleView cycle,
    required String reportVersionId,
  }) {
    return _runAdmin(
      action: 'SUPERSEDE_CYCLE',
      logicalKey:
          'SUPERSEDE_CYCLE:${cycle.id}:v${cycle.version}:$reportVersionId:${activeAppMode.wireName}',
      expectedVersion: cycle.version,
      payload: <String, dynamic>{
        'cycle_id': cycle.id,
        'report_version_id': reportVersionId,
        'mode': activeAppMode.wireName,
      },
      fallbackError: 'Gagal memperbarui siklus informasi.',
    );
  }

  /// WBS 2.11: Closes an open cycle online via `executeAdmin`.
  Future<AdminResult?> closeCycle({required CycleView cycle, String? reason}) {
    final payload = <String, dynamic>{
      'cycle_id': cycle.id,
      'reason': reason?.trim(),
      'mode': activeAppMode.wireName,
    };
    return _runAdmin(
      action: 'CLOSE_CYCLE',
      logicalKey: jsonEncode(['CLOSE_CYCLE', cycle.version, payload]),
      expectedVersion: cycle.version,
      payload: payload,
      fallbackError: 'Gagal menutup siklus informasi.',
    );
  }

  /// WBS 2.14: Updates individual operational profile / priority override online.
  /// Priority overrides MUST carry an explicit reason and expiry duration.
  Future<AdminResult?> manageRosterEntry({
    required ResidentView resident,
    required String ageBand,
    required List<String> needCodes,
    PriorityBand? overrideBand,
    String? overrideReason,
    int? overrideExpiryHours,
  }) async {
    if (overrideBand != null) {
      final cleanReason = overrideReason?.trim() ?? '';
      if (cleanReason.isEmpty ||
          overrideExpiryHours == null ||
          overrideExpiryHours <= 0) {
        _lastError =
            'Override prioritas wajib mencantumkan alasan dan masa berlaku yang valid.';
        notifyListeners();
        return null;
      }
    }
    final sortedNeeds = List<String>.from(needCodes)..sort();
    return _runAdmin(
      action: 'MANAGE_ROSTER',
      logicalKey:
          'MANAGE_ROSTER:${resident.id}:v${resident.version}:$ageBand:${sortedNeeds.join(",")}:${overrideBand?.name ?? ""}:${overrideReason?.trim() ?? ""}:${overrideExpiryHours ?? ""}',
      expectedVersion: resident.version,
      payload: <String, dynamic>{
        'resident_id': resident.id,
        'age_band': ageBand,
        'need_codes': sortedNeeds,
        if (overrideBand != null) ...<String, dynamic>{
          'priority_override_band': overrideBand.name,
          'priority_override_reason': overrideReason!.trim(),
          'priority_override_expiry_hours': overrideExpiryHours,
        },
      },
      fallbackError: 'Gagal memperbarui profil operasional warga.',
    );
  }

  /// WBS 2.15: Opens an evacuation operation online with explicit authority reference.
  /// Never triggered automatically by MAGMA status changes.
  Future<AdminResult?> openOperation({
    required String authorityRef,
    required String authoritySource,
    String? volcanoId,
  }) async {
    final cleanRef = authorityRef.trim();
    final cleanSource = authoritySource.trim();
    if (cleanRef.isEmpty || cleanSource.isEmpty) {
      _lastError =
          'Referensi dan sumber arahan pihak berwenang wajib diisi sebelum membuka operasi.';
      notifyListeners();
      return null;
    }
    final resolvedVolcanoId = volcanoId ?? _latestReport?.volcanoId;
    return _runAdmin(
      action: 'OPEN_OPERATION',
      logicalKey:
          'OPEN_OPERATION:${activeAppMode.wireName}:${resolvedVolcanoId ?? ""}:$cleanRef:$cleanSource',
      payload: <String, dynamic>{
        'authority_ref': cleanRef,
        'authority_source': cleanSource,
        'volcano_id': resolvedVolcanoId,
        'mode': activeAppMode.wireName,
      },
      fallbackError: 'Gagal membuka operasi evakuasi.',
    );
  }

  /// WBS 2.15: Closes an evacuation operation online with explicit authority reference.
  Future<AdminResult?> closeOperation({
    required OperationView operation,
    required String authorityRef,
    required String authoritySource,
  }) async {
    final cleanRef = authorityRef.trim();
    final cleanSource = authoritySource.trim();
    if (cleanRef.isEmpty || cleanSource.isEmpty) {
      _lastError =
          'Referensi dan sumber arahan pihak berwenang wajib diisi sebelum menutup operasi.';
      notifyListeners();
      return null;
    }
    return _runAdmin(
      action: 'CLOSE_OPERATION',
      logicalKey:
          'CLOSE_OPERATION:${operation.id}:v${operation.version}:${activeAppMode.wireName}:$cleanRef:$cleanSource',
      expectedVersion: operation.version,
      payload: <String, dynamic>{
        'operation_id': operation.id,
        'authority_ref': cleanRef,
        'authority_source': cleanSource,
        'mode': activeAppMode.wireName,
      },
      fallbackError: 'Gagal menutup operasi evakuasi.',
    );
  }

  /// WBS 2.15: Records a single-person whereabouts verification or checkout via JAGA2.
  Future<EventLocalReceipt?> verifyResidentWhereabouts({
    required ResidentView resident,
    required String verifiedKind,
    String? siteId,
    String methodCode = 'officer_physical',
    String? evidenceRef,
  }) async {
    final op = _activeOperation;
    if (op == null) {
      _lastError =
          'Belum ada operasi evakuasi aktif untuk pencatatan individu.';
      notifyListeners();
      return null;
    }
    final selectedSite = siteId == null
        ? null
        : _sites.where((s) => s.id == siteId).firstOrNull;
    if (verifiedKind == 'VERIFIED_SHELTER' &&
        selectedSite?.kind != SiteKind.shelter) {
      _lastError =
          'Lokasi yang dipilih bukan posko pengungsian untuk Check-in Posko.';
      notifyListeners();
      return null;
    }
    if (verifiedKind == 'VERIFIED_ASSEMBLY' &&
        selectedSite?.kind != SiteKind.assembly) {
      _lastError =
          'Lokasi yang dipilih bukan titik kumpul untuk pencatatan Titik kumpul.';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.enqueueWhereaboutsVerification(
        WhereaboutsVerifyCommand(
          operationId: op.id,
          residentId: resident.id,
          expectedVersion: resident.version,
          verifiedKind: verifiedKind,
          methodCode: methodCode,
          siteId: siteId,
          evidenceRef: evidenceRef,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<EventLocalReceipt>(data: final receipt):
          _recentReceipts.insert(0, receipt);
          return receipt;
        case AppError<EventLocalReceipt>(failure: final failure):
          _lastError = failure.userMessage;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return null;
    } catch (_) {
      _lastError = 'Catatan verifikasi keberadaan gagal disimpan di perangkat.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.19 / UI53: Submits an authenticated road condition observation.
  /// Retryable/offline failures preserve a mode- and account-scoped local draft
  /// carrying the same UUID `idempotencyKey` so retries never double-submit.
  Future<RoadReportView?> submitRoadReport({
    required RoadSegmentView segment,
    required RoadReportCategory category,
    required DateTime observedAtUtc,
    RoadDirection? direction,
    RoadTravelProfile? profile,
    String? note,
    String? existingIdempotencyKey,
  }) async {
    final graph = _roadGraph;
    if (graph == null) {
      _lastError = 'Data koridor jalan belum tersedia.';
      _lastFailureCode = 'GRAPH_UNAVAILABLE';
      notifyListeners();
      return null;
    }
    final idemKey =
        (existingIdempotencyKey != null &&
            existingIdempotencyKey.trim().isNotEmpty)
        ? existingIdempotencyKey.trim()
        : _roadUuid.v4();
    final mode = activeAppMode;
    final namespace = _validatedRoadDraftNamespace;
    final cleanNote = note?.trim();

    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.submitRoadReport(
        CreateRoadReportCommand(
          idempotencyKey: idemKey,
          mode: mode,
          graphVersion: graph.graphVersion,
          segmentId: segment.segmentId,
          category: category,
          direction: direction,
          profile: profile,
          observedAtUtc: observedAtUtc.toUtc(),
          note: cleanNote?.isEmpty == true ? null : cleanNote,
        ),
      );
      switch (result) {
        case AppSuccess<RoadReportView>(data: final report):
          if (namespace != null) {
            await _removeRoadDraft(namespace, idemKey);
          }
          return report;
        case AppError<RoadReportView>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          if (failure.isRetryable &&
              repository.supportsRoadReports &&
              namespace != null) {
            await _saveOrKeepRoadDraft(
              namespaceKey: namespace,
              idemKey: idemKey,
              graphVersion: graph.graphVersion,
              segment: segment,
              category: category,
              direction: direction,
              profile: profile,
              observedAtUtc: observedAtUtc.toUtc(),
              note: cleanNote?.isEmpty == true ? null : cleanNote,
              mode: mode,
            );
          }
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      if (failure.isRetryable &&
          repository.supportsRoadReports &&
          namespace != null) {
        await _saveOrKeepRoadDraft(
          namespaceKey: namespace,
          idemKey: idemKey,
          graphVersion: graph.graphVersion,
          segment: segment,
          category: category,
          direction: direction,
          profile: profile,
          observedAtUtc: observedAtUtc.toUtc(),
          note: cleanNote?.isEmpty == true ? null : cleanNote,
          mode: mode,
        );
      }
      return null;
    } catch (_) {
      _lastError = 'Laporan akses jalan gagal dikirim.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> _saveOrKeepRoadDraft({
    required String namespaceKey,
    required String idemKey,
    required int graphVersion,
    required RoadSegmentView segment,
    required RoadReportCategory category,
    required RoadDirection? direction,
    required RoadTravelProfile? profile,
    required DateTime observedAtUtc,
    required String? note,
    required AppMode mode,
  }) async {
    final draft = RoadReportView(
      reportId: idemKey,
      graphVersion: graphVersion,
      segmentId: segment.segmentId,
      segmentLabel: segment.label,
      category: category,
      direction: direction,
      profile: profile,
      observedAtUtc: observedAtUtc,
      receivedAtUtc: DateTime.now().toUtc(),
      state: RoadReportState.pending,
      version: 1,
      note: note,
      mode: mode,
      isOwnReport: true,
      isLocalDraft: true,
      pendingIdempotencyKey: idemKey,
    );
    try {
      await _roadDraftStore.upsertDraft(namespaceKey, draft);
      if (_disposed || _validatedRoadDraftNamespace != namespaceKey) {
        return true;
      }
      _roadDraftLoadEpoch++;
      _loadedRoadDraftNamespace = namespaceKey;
      final exists = _roadReportDrafts.any(
        (d) => (d.pendingIdempotencyKey ?? d.reportId) == idemKey,
      );
      if (!exists) {
        _roadReportDrafts.insert(0, draft);
      }
      return true;
    } catch (_) {
      _lastError =
          'Koneksi terputus dan draf gagal disimpan secara permanen di perangkat.';
      _lastFailureCode = 'DRAFT_STORAGE_ERROR';
      return false;
    }
  }

  Future<void> _removeRoadDraft(String namespaceKey, String key) async {
    try {
      await _roadDraftStore.removeDraft(namespaceKey, key);
    } finally {
      if (!_disposed && _validatedRoadDraftNamespace == namespaceKey) {
        _roadDraftLoadEpoch++;
        _roadReportDrafts.removeWhere(
          (d) => (d.pendingIdempotencyKey ?? d.reportId) == key,
        );
      }
    }
  }

  Future<RoadReportView?> retryRoadReportDraft(RoadReportView draft) async {
    final graph = _roadGraph;
    if (graph == null) {
      _lastError = 'Data koridor jalan belum tersedia.';
      _lastFailureCode = 'GRAPH_UNAVAILABLE';
      notifyListeners();
      return null;
    }
    final segment = graph.segments
        .where((s) => s.segmentId == draft.segmentId)
        .firstOrNull;
    if (segment == null) {
      _lastError =
          'Ruas jalan pada draf ini sudah tidak tersedia pada peta koridor aktif.';
      _lastFailureCode = 'GRAPH_VERSION_STALE';
      notifyListeners();
      return null;
    }
    return submitRoadReport(
      segment: segment,
      category: draft.category,
      observedAtUtc: draft.observedAtUtc,
      direction: draft.direction,
      profile: draft.profile,
      note: draft.note,
      existingIdempotencyKey: draft.pendingIdempotencyKey ?? draft.reportId,
    );
  }

  Future<bool> discardRoadReportDraft(RoadReportView draft) async {
    final ns = _validatedRoadDraftNamespace;
    if (ns == null) return false;
    final key = draft.pendingIdempotencyKey ?? draft.reportId;
    try {
      await _roadDraftStore.removeDraft(ns, key);
      if (!_disposed && _validatedRoadDraftNamespace == ns) {
        _roadDraftLoadEpoch++;
        _roadReportDrafts.removeWhere(
          (d) => (d.pendingIdempotencyKey ?? d.reportId) == key,
        );
        notifyListeners();
      }
      return true;
    } catch (_) {
      _lastError = 'Draf lokal gagal dihapus dari penyimpanan.';
      _lastFailureCode = 'DRAFT_STORAGE_ERROR';
      if (!_disposed) {
        notifyListeners();
      }
      return false;
    }
  }

  /// WBS 3.19 / UI54: Authorized verification / rejection / reopen decision
  /// with CAS (`expected_version` & `expected_routing_revision`) + idempotent retry.
  Future<VerifyRoadReportResult?> verifyRoadReport({
    required RoadReportView report,
    required RoadVerifyDecision decision,
    required String reason,
    DateTime? reviewDueUtc,
    String? sourceRef,
    int? expectedRoutingRevision,
  }) async {
    final graph = _roadGraph;
    if (graph == null) {
      _lastError = 'Data koridor jalan belum tersedia.';
      _lastFailureCode = 'GRAPH_UNAVAILABLE';
      notifyListeners();
      return null;
    }
    final routingRev = expectedRoutingRevision ?? graph.routingRevision;
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty || cleanReason.length > 240) {
      _lastError = 'Alasan verifikasi wajib diisi (1–240 karakter).';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    if (decision == RoadVerifyDecision.openReviewed && reviewDueUtc == null) {
      _lastError =
          'Batas waktu tinjau ulang wajib dipilih untuk membuka akses kembali.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }

    final logicalKey =
        'VERIFY_ROAD:${activeAppMode.wireName}:${report.reportId}:v${report.version}:rev$routingRev:${decision.wireName}:$cleanReason:${reviewDueUtc?.toIso8601String() ?? ""}';
    final idemKey = _pendingAdminKeys.putIfAbsent(
      logicalKey,
      () => _roadUuid.v4(),
    );

    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.verifyRoadReport(
        VerifyRoadReportCommand(
          reportId: report.reportId,
          idempotencyKey: idemKey,
          mode: activeAppMode,
          decision: decision,
          expectedVersion: report.version,
          expectedRoutingRevision: routingRev,
          reason: cleanReason,
          reviewDueUtc: reviewDueUtc?.toUtc(),
          sourceRef: sourceRef?.trim().isEmpty == true
              ? null
              : sourceRef?.trim(),
        ),
      );
      switch (result) {
        case AppSuccess<VerifyRoadReportResult>(data: final verified):
          _pendingAdminKeys.remove(logicalKey);
          return verified;
        case AppError<VerifyRoadReportResult>(failure: final failure):
          if (!failure.isRetryable) {
            _pendingAdminKeys.remove(logicalKey);
          }
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      if (!failure.isRetryable) {
        _pendingAdminKeys.remove(logicalKey);
      }
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Verifikasi akses jalan gagal diproses.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _roadGraphSub?.cancel();
    _roadReportsSub?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    super.dispose();
  }
}
