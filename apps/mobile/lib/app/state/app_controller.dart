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
  int _adminSeq = 0;
  static const _handoverUuid = Uuid();
  String? _lastError;
  SyncRunResult? _lastSyncResult;
  LocalNotificationPermission _notificationPermission =
      LocalNotificationPermission.notRequested;
  bool _foregroundReminderEnabled = true;
  bool _soundFeedbackEnabled = true;
  bool _vibrationFeedbackEnabled = true;
  String? _localNotificationPreview;
  List<HandoverRecordView> _handovers = const <HandoverRecordView>[];
  StreamSubscription<List<HandoverRecordView>>? _handoverSub;
  AppMode? _boundHandoverMode;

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

  int get pendingCount => _syncView.pendingCount + _syncView.relayedCount;

  AppMode get activeAppMode => _isDrillMode ? AppMode.drill : _session.appMode;

  bool get supportsHandovers => repository.supportsHandovers;
  List<HandoverRecordView> get scopedHandovers => _handovers;
  int get unresolvedHandoverWorkCount =>
      _helpRequests
          .where((r) => r.status != 'RESOLVED' && r.status != 'CLOSED')
          .length +
      _tasks
          .where((t) => t.status != 'VERIFIED' && t.status != 'CANCELLED')
          .length;

  bool get canManageHandover =>
      !isPrivateScopeLocked &&
      !mustChangePassword &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt ||
          _session.role == UserRole.petugasPosko ||
          _session.role == UserRole.relawan);

  bool get canAcknowledgeHandover =>
      !isPrivateScopeLocked &&
      !mustChangePassword &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt ||
          _session.role == UserRole.petugasPosko);

  LocalNotificationPermission get notificationPermission =>
      _notificationPermission;
  bool get foregroundReminderEnabled => _foregroundReminderEnabled;
  bool get soundFeedbackEnabled => _soundFeedbackEnabled;
  bool get vibrationFeedbackEnabled => _vibrationFeedbackEnabled;
  String? get localNotificationPreview => _localNotificationPreview;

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
      _rebindHandoverStreamIfNeeded();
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
    _rebindHandoverStreamIfNeeded();
  }

  void _rebindHandoverStreamIfNeeded() {
    final targetMode = activeAppMode;
    if (_boundHandoverMode == targetMode) return;
    _boundHandoverMode = targetMode;
    _handoverSub?.cancel();
    _handoverSub = repository.watchHandovers(targetMode).listen((value) {
      if (_boundHandoverMode == targetMode) {
        _handovers = value;
        notifyListeners();
      }
    });
  }

  void enterGuestMode() {
    _inGuestView = true;
    _isDrillMode = false;
    _lastError = null;
    _rebindHandoverStreamIfNeeded();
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
          _pendingAdminKeys.clear();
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
      _rebindHandoverStreamIfNeeded();
      notifyListeners();
    }
  }

  void setNotificationPermission(LocalNotificationPermission value) {
    _notificationPermission = value;
    _localNotificationPreview = null;
    notifyListeners();
  }

  void setForegroundReminderEnabled(bool enabled) {
    _foregroundReminderEnabled = enabled;
    notifyListeners();
  }

  void setSoundFeedbackEnabled(bool enabled) {
    _soundFeedbackEnabled = enabled;
    notifyListeners();
  }

  void setVibrationFeedbackEnabled(bool enabled) {
    _vibrationFeedbackEnabled = enabled;
    notifyListeners();
  }

  void triggerLocalNotificationFeedback() {
    if (_notificationPermission == LocalNotificationPermission.denied) {
      _localNotificationPreview =
          'Izin notifikasi perangkat ditolak. Pratinjau suara tidak diputar; pembaruan tetap dapat ditarik langsung saat aplikasi dibuka.';
    } else if (!_foregroundReminderEnabled) {
      _localNotificationPreview =
          'Pengingat di dalam aplikasi sedang dimatikan. Pembaruan tetap muncul di Pusat Sinkronisasi dan Kotak Masuk.';
    } else {
      final modeText = _soundFeedbackEnabled && _vibrationFeedbackEnabled
          ? 'suara dan getar lokal'
          : _soundFeedbackEnabled
          ? 'suara lokal'
          : _vibrationFeedbackEnabled
          ? 'getar lokal'
          : 'tampilan tenang di layar';
      _localNotificationPreview =
          'Pratinjau umpan balik aktif ($modeText). Ini uji tampilan lokal, bukan alarm darurat atau pengiriman latar belakang seketika.';
    }
    notifyListeners();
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

  /// WBS 3.15 / UI46: Records a shift or lost-device handover with retry-safe UUID idempotency.
  Future<HandoverRecordView?> createHandover({
    required HandoverKind kind,
    required String incomingRoleLabel,
    required String siteOrAreaLabel,
    String? note,
  }) async {
    final mode = activeAppMode;
    final cleanNote = note?.trim();
    final logicalKey =
        'handover:${_session.accountId ?? ''}:${mode.wireName}:${kind.name}:${incomingRoleLabel.trim()}:${siteOrAreaLabel.trim()}:${cleanNote ?? ''}';
    final idemKey = _pendingAdminKeys.putIfAbsent(
      logicalKey,
      () => _handoverUuid.v4(),
    );

    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.createHandover(
        CreateHandoverCommand(
          idempotencyKey: idemKey,
          mode: mode,
          kind: kind,
          incomingRoleLabel: incomingRoleLabel,
          siteOrAreaLabel: siteOrAreaLabel,
          outgoingPendingCount: pendingCount,
          unresolvedCaseCount: unresolvedHandoverWorkCount,
          requiresDeviceRevoke: kind == HandoverKind.lostDevice,
          note: cleanNote?.isEmpty == true ? null : cleanNote,
        ),
      );
      switch (result) {
        case AppSuccess<HandoverRecordView>(data: final created):
          _pendingAdminKeys.remove(logicalKey);
          return created;
        case AppError<HandoverRecordView>(failure: final failure):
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
      _lastError = 'Catatan serah terima gagal dikirim.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.15 / UI46: Authorized incoming acknowledgement of a shift/device handover.
  Future<HandoverRecordView?> acknowledgeHandover(
    HandoverRecordView item,
  ) async {
    final mode = activeAppMode;
    final logicalKey =
        'handover_ack:${_session.accountId ?? ''}:${mode.wireName}:${item.id}';
    final idemKey = _pendingAdminKeys.putIfAbsent(
      logicalKey,
      () => _handoverUuid.v4(),
    );

    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.acknowledgeHandover(
        AckHandoverCommand(
          idempotencyKey: idemKey,
          mode: mode,
          handoverId: item.id,
        ),
      );
      switch (result) {
        case AppSuccess<HandoverRecordView>(data: final updated):
          _pendingAdminKeys.remove(logicalKey);
          return updated;
        case AppError<HandoverRecordView>(failure: final failure):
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
      _lastError = 'Konfirmasi serah terima gagal diproses.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _handoverSub?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    super.dispose();
  }
}
