import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/app_result.dart';
import '../../core/maps/location_service.dart';
import '../../core/maps/position_source.dart';
import '../../core/models/models.dart';
import '../../core/repository/jaga_repository.dart';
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
    this.enableOnlineMapTiles = false,
  }) {
    _bindStreams();
  }

  final JagaRepository repository;
  final LocationService? locationService;
  final PasswordChangeHandler? passwordChangeHandler;
  final ShareTextHandler? shareTextHandler;
  final bool enableOnlineMapTiles;

  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  ThemeMode _themeMode = ThemeMode.light;
  bool _reducedMotion = false;
  bool _isDrillMode = false;
  bool _isBusy = false;
  bool _inGuestView = false;
  bool _passwordChangedLocally = false;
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
  bool get supportsInbox => repository.supportsInbox;
  int get unreadInboxCount {
    final seen = <String>{};
    var count = 0;
    for (final item in _inbox) {
      if (seen.add(item.id) && !item.isRead) {
        count++;
      }
    }
    return count;
  }

  List<EventLocalReceipt> get recentReceipts =>
      List<EventLocalReceipt>.unmodifiable(_recentReceipts);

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
  }

  void enterGuestMode() {
    _inGuestView = true;
    _isDrillMode = false;
    _lastError = null;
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
          _lastSyncResult = null;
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
          _lastSyncResult = null;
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
        case AppSuccess<BootstrapSnapshot>():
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
            methodCode: 'in_person',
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

  Future<bool> markInboxRead(String itemId) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.markInboxRead(itemId);
      switch (result) {
        case AppSuccess<void>():
          _inbox = _inbox
              .map(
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
              )
              .toList(growable: false);
          return true;
        case AppError<void>(failure: final failure):
          _lastError = failure.userMessage;
          return false;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Status baca pesan gagal diperbarui.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    super.dispose();
  }
}
