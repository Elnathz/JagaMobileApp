import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/app_result.dart';
import '../../core/maps/location_service.dart';
import '../../core/maps/geo_math.dart';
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

  LifecyclePhaseView? _lifecyclePhase;
  List<RecoveryCaseView> _recoveryCases = const <RecoveryCaseView>[];
  OperationEvaluationView? _operationEvaluation;
  bool _externalEvaluationPreview = false;
  StreamSubscription<LifecyclePhaseView?>? _phaseSub;
  StreamSubscription<List<RecoveryCaseView>>? _recoveryCasesSub;
  StreamSubscription<OperationEvaluationView?>? _evaluationSub;
  AppMode? _boundRecoveryMode;
  bool? _boundExternalEvaluation;

  List<ReviewCaseView> _reviews = const <ReviewCaseView>[];
  List<VisitorView> _visitors = const <VisitorView>[];
  List<FollowupCaseView> _followups = const <FollowupCaseView>[];
  List<ContingencyJournalView> _contingencyJournals =
      const <ContingencyJournalView>[];
  StreamSubscription<List<ReviewCaseView>>? _reviewsSub;
  StreamSubscription<List<VisitorView>>? _visitorsSub;
  StreamSubscription<List<FollowupCaseView>>? _followupsSub;
  StreamSubscription<List<ContingencyJournalView>>? _contingencySub;
  String? _boundGovernanceKey;
  StreamSubscription<List<EventLocalReceipt>>? _outboxReceiptsSub;
  String? _boundOutboxReceiptsKey;

  SessionState _session = SessionState.guest(dataMode: DataMode.fixture);
  List<VolcanoView> _volcanoes = const <VolcanoView>[];
  ReportVersionView? _latestReport;
  List<ReportVersionView> _currentReports = const <ReportVersionView>[];
  List<GuideItemView> _guides = const <GuideItemView>[];
  List<SiteView> _sites = const <SiteView>[];
  CycleView? _activeCycle;
  OperationView? _activeOperation;
  List<AreaView> _areas = const <AreaView>[];
  List<HouseholdView> _households = const <HouseholdView>[];
  List<ResidentView> _residents = const <ResidentView>[];
  List<ManagedAccountView> _managedAccounts = const <ManagedAccountView>[];
  List<HandoverRecipientView> _handoverRecipients =
      const <HandoverRecipientView>[];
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
  final Map<String, String> _receiptSummaries = <String, String>{};
  final Set<String> _confirmedAssistanceTaskIds = <String>{};
  final Map<String, String> _pendingAdminKeys = <String, String>{};

  static const _roadUuid = Uuid();
  RoadGraphSnapshotView? _roadGraph;
  List<RoadReportView> _roadReports = const <RoadReportView>[];
  List<RoadReportView> _communityRoadReports = const <RoadReportView>[];
  final List<RoadReportView> _roadReportDrafts = <RoadReportView>[];
  String? _loadedRoadDraftNamespace;
  int _roadDraftLoadEpoch = 0;
  CorridorRouteView? _activeRoute;
  bool _routeInvalidated = false;
  bool _isCalculatingRoute = false;
  String? _lastRouteStartNodeId;
  String? _lastRouteDestinationSiteId;
  RoadTravelProfile _lastRouteProfile = RoadTravelProfile.walk;
  bool _disposed = false;
  String? _autoReverifyKey;
  AggregateExportView? _aggregateExport;
  CsvImportPreviewView? _csvPreview;
  CsvImportCommitResult? _lastCsvCommit;
  StreamSubscription<RoadGraphSnapshotView?>? _roadGraphSub;
  StreamSubscription<List<RoadReportView>>? _roadReportsSub;
  StreamSubscription<List<RoadReportView>>? _communityRoadReportsSub;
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

  String? _preferredVolcanoId;
  String? get preferredVolcanoId => _preferredVolcanoId;
  Map<String, double> _volcanoDistancesKm = const {};
  Map<String, double> get volcanoDistancesKm => _volcanoDistancesKm;

  void selectVolcano(String id) {
    if (_preferredVolcanoId == id || !_volcanoes.any((v) => v.id == id)) {
      return;
    }
    _preferredVolcanoId = id;
    notifyListeners();
  }

  VolcanoView? selectNearestVolcano(GeoFixResult result) {
    final fix = result.fix;
    if (!result.hasFix || fix == null) {
      _volcanoDistancesKm = const {};
      notifyListeners();
      return null;
    }
    VolcanoView? nearest;
    var nearestMeters = double.infinity;
    final distances = <String, double>{};
    for (final volcano in _volcanoes) {
      final lat = volcano.latitude;
      final lon = volcano.longitude;
      if (!volcano.coordsVerified || lat == null || lon == null) continue;
      final distance = haversineMeters(
        fromLatitude: fix.latitude,
        fromLongitude: fix.longitude,
        toLatitude: lat,
        toLongitude: lon,
      );
      distances[volcano.id] = distance / 1000;
      if (distance < nearestMeters) {
        nearest = volcano;
        nearestMeters = distance;
      }
    }
    _volcanoDistancesKm = Map.unmodifiable(distances);
    if (nearest != null) _preferredVolcanoId = nearest.id;
    notifyListeners();
    return nearest;
  }

  List<GuideItemView> get publicGuides => _guides;
  List<SiteView> get publicSites => _sites;
  CycleView? get activeCycle => _activeCycle;
  OperationView? get activeOperation => _activeOperation;
  List<AreaView> get scopedAreas => _areas;
  List<HouseholdView> get households => _households;
  List<ResidentView> get scopedResidents => _residents;
  List<ManagedAccountView> get managedAccounts => _managedAccounts;
  bool get supportsRosterAccountAdmin => repository.supportsRosterAccountAdmin;
  bool get canIssueGrants =>
      !isPrivateScopeLocked &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.capabilities.contains('issue_grants'));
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

  bool get canExportQr =>
      !isPrivateScopeLocked &&
      _session.isAuthenticated &&
      _session.role != UserRole.warga &&
      _session.role != UserRole.guest;

  bool get canImportQr =>
      !isPrivateScopeLocked &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt ||
          _session.role == UserRole.petugasPosko);

  List<EventLocalReceipt> get exportableOutboxReceipts => _recentReceipts
      .where(
        (r) =>
            r.status == OutboxStatus.pending ||
            r.status == OutboxStatus.relayed,
      )
      .toList(growable: false);

  bool get supportsRoadReports => repository.supportsRoadReports;
  RoadGraphSnapshotView? get roadGraph => _roadGraph;
  List<RoadReportView> get roadReports => _roadReports;
  bool get canCorroborateRoadObservation =>
      isAuthenticated &&
      !isPrivateScopeLocked &&
      repository is RoadObservationRepository;

  Future<bool> corroborateRoadObservation(String reportId) async {
    final source = repository;
    if (!canCorroborateRoadObservation ||
        source is! RoadObservationRepository) {
      return false;
    }
    final result = await (source as RoadObservationRepository)
        .corroborateRoadObservation(reportId);
    return result is AppSuccess<void>;
  }

  Future<Uint8List?> fetchRoadObservationPhoto(String reportId) async {
    final source = repository;
    if (!isAuthenticated ||
        isPrivateScopeLocked ||
        source is! RoadObservationRepository) {
      return null;
    }
    return (await (source as RoadObservationRepository)
            .fetchRoadObservationPhoto(reportId))
        .dataOrNull;
  }

  List<RoadReportView> get communityRoadReports => _communityRoadReports;
  bool get canEndorseRoadReports => isAuthenticated && !isPrivateScopeLocked;
  CorridorRouteView? get activeRoute => _activeRoute;
  bool get routeInvalidated => _routeInvalidated;
  bool get isCalculatingRoute => _isCalculatingRoute;
  bool get routeExpired =>
      _activeRoute != null && _activeRoute!.isExpiredAt(DateTime.now().toUtc());
  bool get hasDisplayableRoute {
    final route = _activeRoute;
    final graph = _roadGraph;
    if (route == null || graph == null || _routeInvalidated) return false;
    return route.canDisplayPolylineFor(graph);
  }

  /// Marks an active corridor route as invalidated when its `validUntilUtc`
  /// has elapsed (e.g., offline staleness check on resume/sync) (WBS 3.17).
  bool checkActiveRouteFreshness({DateTime? nowUtc}) {
    final route = _activeRoute;
    if (route == null || _routeInvalidated) return false;
    if (route.isExpiredAt(nowUtc ?? DateTime.now().toUtc())) {
      _routeInvalidated = true;
      notifyListeners();
      return true;
    }
    return false;
  }

  String? get lastFailureCode => _lastFailureCode;

  bool get supportsRecoveryLifecycle => repository.supportsRecoveryLifecycle;
  LifecyclePhaseView? get lifecyclePhase => _lifecyclePhase;
  List<RecoveryCaseView> get recoveryCases => _recoveryCases;
  OperationEvaluationView? get operationEvaluation => _operationEvaluation;
  bool get externalEvaluationPreview => _externalEvaluationPreview;
  bool get canTransitionLifecyclePhase =>
      !isPrivateScopeLocked &&
      _session.role == UserRole.koordinatorDesa &&
      _session.areaId == null;
  bool get canManageRecoveryCases =>
      !isPrivateScopeLocked &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt ||
          _session.capabilities.contains('manage_recovery'));
  bool get canCreateEvaluationSnapshot =>
      !isPrivateScopeLocked &&
      ((_session.role == UserRole.koordinatorDesa && _session.areaId == null) ||
          _session.capabilities.contains('manage_operation') ||
          _session.capabilities.contains('manage_recovery'));

  bool get supportsGovernance => repository.supportsGovernance;
  bool get canManageGovernance =>
      !isPrivateScopeLocked &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt);
  bool get canManageAggregateReporting =>
      repository.supportsReporting && canManageGovernance && !isDrillMode;
  AggregateExportView? get aggregateExport => _aggregateExport;
  CsvImportPreviewView? get csvPreview => _csvPreview;
  CsvImportCommitResult? get lastCsvCommit => _lastCsvCommit;
  bool get canMatchVisitors =>
      !isPrivateScopeLocked &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt ||
          _session.role == UserRole.petugasPosko);
  bool get canRecordContingencyObservation =>
      !isPrivateScopeLocked &&
      _session.isAuthenticated &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt ||
          _session.capabilities.contains('contingency_record'));

  bool isTaskAssistanceConfirmed(TaskView task) {
    if (_confirmedAssistanceTaskIds.contains(task.id)) return true;
    final st = task.status.toUpperCase();
    if (st == 'REVIEWED' || st == 'CANCELLED') {
      return true;
    }
    if (task.subjectKind == 'household') {
      return _households.any(
        (h) =>
            h.id == task.subjectId &&
            (h.acknowledgedCurrentCycle || h.hasPendingLocalAck),
      );
    }
    return false;
  }

  String? receiptSummaryFor(EventLocalReceipt receipt) =>
      receipt.summaryLabel ?? _receiptSummaries[receipt.eventId];
  List<ReviewCaseView> get scopedReviews =>
      List<ReviewCaseView>.unmodifiable(_reviews);
  List<VisitorView> get scopedVisitors =>
      List<VisitorView>.unmodifiable(_visitors);
  List<FollowupCaseView> get scopedFollowups =>
      List<FollowupCaseView>.unmodifiable(_followups);
  List<ContingencyJournalView> get scopedContingencyJournals =>
      List<ContingencyJournalView>.unmodifiable(_contingencyJournals);
  int get openGovernanceActionCount {
    final openReviews = canManageGovernance
        ? _reviews.where((r) => r.status.toUpperCase() == 'OPEN').length
        : 0;
    final pendingVisitors = canMatchVisitors
        ? _visitors
              .where((v) => v.status.toUpperCase() == 'PENDING_MATCH')
              .length
        : 0;
    final openFollowups = _followups
        .where((f) => f.status.toUpperCase() == 'OPEN')
        .length;
    final provisionalJournals = canManageGovernance
        ? _contingencyJournals
              .where((j) => j.status.toUpperCase() == 'PROVISIONAL')
              .length
        : 0;
    return openReviews + pendingVisitors + openFollowups + provisionalJournals;
  }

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

  bool get supportsOnlineAdmin => repository.supportsOnlineAdmin;

  bool get supportsTaskReassignment => repository.supportsTaskReassignment;

  String? get krbWmsProxyBaseUrl => repository.krbWmsProxyBaseUrl;

  bool get canCheckVolcanicPoint =>
      !isFixtureMode && repository is VolcanoInformationRepository;

  Future<({String? area, String? volcano, String? advice})?> checkVolcanicPoint(
    double latitude,
    double longitude,
  ) async {
    final source = repository;
    if (!canCheckVolcanicPoint || source is! VolcanoInformationRepository) {
      return null;
    }
    return (await (source as VolcanoInformationRepository).checkVolcanicPoint(
      latitude,
      longitude,
    )).dataOrNull;
  }

  Future<List<ReportVersionView>> readVolcanoHistory(String volcanoId) async {
    final source = repository;
    if (source is! VolcanoInformationRepository) return const [];
    return (source as VolcanoInformationRepository).readVolcanoHistory(
      volcanoId,
    );
  }

  Future<VolcanoNotices?> readVolcanoNotices(String volcanoId) async {
    final source = repository;
    if (isFixtureMode || source is! VolcanoInformationRepository) return null;
    return (await (source as VolcanoInformationRepository).readVolcanoNotices(
      volcanoId,
    )).dataOrNull;
  }

  Future<AppResult<Uint8List>> fetchKrbLegendGraphic({
    String layer = 'pmbgi:KRB_GA_2023_KSP',
  }) => repository.fetchKrbLegendGraphic(layer: layer);

  List<VolunteerCandidateView> get volunteerCandidates =>
      repository.volunteerCandidates();

  String accountDisplayLabel(ManagedAccountView account) {
    final name = account.residentName?.trim();
    if (name != null && name.isNotEmpty) {
      return name;
    }
    return humanizeStaffUsername(account.username);
  }

  String roleLabelFor(UserRole role) => switch (role) {
    UserRole.guest => 'Akses Publik',
    UserRole.warga => 'Warga',
    UserRole.relawan => 'Relawan Lapangan',
    UserRole.petugasPosko => 'Petugas Posko',
    UserRole.koordinatorRt => 'Koordinator RT',
    UserRole.koordinatorDesa => 'Koordinator Desa',
  };

  String? volunteerNameForMembership(String? membershipId) {
    if (membershipId == null || membershipId.isEmpty) return null;
    for (final acc in _managedAccounts) {
      if (acc.membershipId == membershipId) {
        return accountDisplayLabel(acc);
      }
    }
    for (final candidate in volunteerCandidates) {
      if (candidate.membershipId == membershipId) {
        return candidate.displayLabel;
      }
    }
    return null;
  }

  String? accountNameForId(String? accountId) {
    if (accountId == null || accountId.isEmpty) return null;
    for (final acc in _managedAccounts) {
      if (acc.accountId == accountId) {
        return '${accountDisplayLabel(acc)} (${roleLabelFor(acc.role)})';
      }
    }
    return null;
  }

  /// Active staff eligible to receive a handover from the current role.
  /// Enforces role ceiling: Koordinator RT cannot target Koordinator Desa;
  /// Relawan/Posko cannot target Koordinator Desa/RT.
  List<ManagedAccountView> get allowedHandoverRecipients {
    if (!_session.isAuthenticated || isPrivateScopeLocked) {
      return const <ManagedAccountView>[];
    }
    final myAccount = _session.accountId;
    final myRole = _session.role;
    final myArea = _session.areaId;
    return _managedAccounts
        .where((acc) {
          if (acc.disabled) return false;
          if (acc.accountId == myAccount) return false;
          if (acc.role == UserRole.warga || acc.role == UserRole.guest) {
            return false;
          }
          if (myRole == UserRole.koordinatorRt) {
            if (acc.role == UserRole.koordinatorDesa) return false;
            if (acc.role == UserRole.koordinatorRt &&
                myArea != null &&
                acc.areaId != myArea) {
              return false;
            }
            if (myArea != null && acc.areaId != null && acc.areaId != myArea) {
              return false;
            }
            return true;
          }
          if (myRole == UserRole.relawan || myRole == UserRole.petugasPosko) {
            return acc.role == UserRole.relawan ||
                acc.role == UserRole.petugasPosko;
          }
          return true;
        })
        .toList(growable: false);
  }

  /// Accounts whose device access the current user is allowed to report lost / revoke.
  List<ManagedAccountView> get revocableAccessTargets {
    if (!_session.isAuthenticated || isPrivateScopeLocked) {
      return const <ManagedAccountView>[];
    }
    final myAccount = _session.accountId;
    final myRole = _session.role;
    final myArea = _session.areaId;
    return _managedAccounts
        .where((acc) {
          if (acc.disabled) return false;
          if (acc.accountId == myAccount) return true;
          if (myRole == UserRole.koordinatorDesa) return true;
          if (myRole == UserRole.koordinatorRt) {
            if (acc.role == UserRole.koordinatorDesa ||
                acc.role == UserRole.koordinatorRt) {
              return false;
            }
            return myArea == null || acc.areaId == null || acc.areaId == myArea;
          }
          return false;
        })
        .toList(growable: false);
  }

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

  /// Human-friendly display name for the active profile card.
  /// For Warga accounts this matches their linked family roster member; for
  /// staff accounts it resolves from managed accounts (never leaking `_demo`).
  String get profileDisplayName {
    if (_session.isGuest) return 'Akses Publik';
    if (_session.role == UserRole.warga) {
      if (scopedResidents.isNotEmpty) {
        return scopedResidents.first.displayName;
      }
      return 'Warga';
    }
    final accId = _session.accountId;
    if (accId != null) {
      for (final acc in _managedAccounts) {
        if (acc.accountId == accId) {
          return accountDisplayLabel(acc);
        }
      }
    }
    return roleDisplayName;
  }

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
      _rebindHandoverStreamIfNeeded();
      _rebindRecoveryStreamsIfNeeded();
      _rebindGovernanceStreamsIfNeeded();
      _rebindOutboxReceiptsStreamIfNeeded();
      if (!value.isAuthenticated) {
        _autoReverifyKey = null;
      } else if (value.leaseStatus == LeaseStatus.clockUncertain &&
          !value.mustChangePassword) {
        final key =
            '${value.accountId}:${value.scopeEpoch}:${value.leaseId ?? ""}';
        if (_autoReverifyKey != key) {
          _autoReverifyKey = key;
          unawaited(_autoReverifyRestoredSession());
        }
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
    listen(repository.watchAreas(), (value) => _areas = value);
    listen(repository.watchHouseholds(), (value) => _households = value);
    listen(repository.watchResidents(), (value) => _residents = value);
    listen(
      repository.watchManagedAccounts(),
      (value) => _managedAccounts = value,
    );
    listen(
      repository.watchTasks(const TaskFilter(onlyAssignedToMe: false)),
      (value) => _tasks = value,
    );
    listen(repository.watchHelpRequests(), (value) => _helpRequests = value);
    listen(repository.watchDashboard(), (value) => _dashboard = value);
    listen(repository.watchSync(), (value) => _syncView = value);
    listen(repository.watchInbox(), (value) => _inbox = value);
    _rebindRoadStreamsIfNeeded();
    _rebindHandoverStreamIfNeeded();
    _rebindRecoveryStreamsIfNeeded();
    _rebindGovernanceStreamsIfNeeded();
    _rebindOutboxReceiptsStreamIfNeeded();
  }

  void _rebindRoadStreamsIfNeeded() {
    final targetMode = activeAppMode;
    if (_boundRoadMode == targetMode) return;
    _boundRoadMode = targetMode;
    _activeRoute = null;
    _routeInvalidated = false;
    _roadGraphSub?.cancel();
    _roadReportsSub?.cancel();
    _communityRoadReportsSub?.cancel();
    _roadGraphSub = repository.watchRoadGraph(targetMode).listen((value) {
      if (_boundRoadMode == targetMode) {
        _roadGraph = value;
        final route = _activeRoute;
        if (route != null &&
            (value == null || !route.canDisplayPolylineFor(value))) {
          _routeInvalidated = true;
        }
        notifyListeners();
      }
    });
    _roadReportsSub = repository.watchRoadReports(targetMode).listen((value) {
      if (_boundRoadMode == targetMode) {
        _roadReports = value;
        notifyListeners();
      }
    });
    _communityRoadReportsSub = repository
        .watchCommunityRoadReports(targetMode)
        .listen((value) {
          if (_boundRoadMode == targetMode) {
            _communityRoadReports = value;
            notifyListeners();
          }
        });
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

  void _rebindRecoveryStreamsIfNeeded() {
    final targetMode = activeAppMode;
    final targetExt = _externalEvaluationPreview;
    if (_boundRecoveryMode == targetMode &&
        _boundExternalEvaluation == targetExt) {
      return;
    }
    _boundRecoveryMode = targetMode;
    _boundExternalEvaluation = targetExt;
    _phaseSub?.cancel();
    _recoveryCasesSub?.cancel();
    _evaluationSub?.cancel();
    _phaseSub = repository.watchLifecyclePhase(targetMode).listen((value) {
      if (_boundRecoveryMode == targetMode) {
        _lifecyclePhase = value;
        notifyListeners();
      }
    });
    _recoveryCasesSub = repository.watchRecoveryCases(targetMode).listen((
      value,
    ) {
      if (_boundRecoveryMode == targetMode) {
        _recoveryCases = value;
        notifyListeners();
      }
    });
    _evaluationSub = repository
        .watchOperationEvaluation(targetMode, externalView: targetExt)
        .listen((value) {
          if (_boundRecoveryMode == targetMode &&
              _boundExternalEvaluation == targetExt) {
            _operationEvaluation = value;
            notifyListeners();
          }
        });
  }

  void setExternalEvaluationPreview(bool enabled) {
    if (_externalEvaluationPreview == enabled) return;
    _externalEvaluationPreview = enabled;
    _rebindRecoveryStreamsIfNeeded();
    notifyListeners();
  }

  Stream<List<RecoveryCaseHistoryEntry>> watchRecoveryCaseHistory(
    String caseId,
  ) => repository.watchRecoveryCaseHistory(caseId, activeAppMode);

  void _rebindGovernanceStreamsIfNeeded() {
    if (!repository.supportsGovernance) return;
    final targetMode = activeAppMode;
    final nextKey = _session.isAuthenticated
        ? '${_session.accountId ?? ''}:${_session.role.name}:${targetMode.name}'
        : 'anon:${targetMode.name}';
    if (_boundGovernanceKey == nextKey) return;
    _boundGovernanceKey = nextKey;
    _reviewsSub?.cancel();
    _visitorsSub?.cancel();
    _followupsSub?.cancel();
    _contingencySub?.cancel();
    _reviews = const <ReviewCaseView>[];
    _visitors = const <VisitorView>[];
    _followups = const <FollowupCaseView>[];
    _contingencyJournals = const <ContingencyJournalView>[];
    if (!_session.isAuthenticated || _session.role == UserRole.warga) {
      return;
    }
    _reviewsSub = repository.watchReviews(targetMode).listen((value) {
      if (_boundGovernanceKey == nextKey) {
        _reviews = value;
        notifyListeners();
      }
    });
    _visitorsSub = repository.watchVisitors(targetMode).listen((value) {
      if (_boundGovernanceKey == nextKey) {
        _visitors = value;
        notifyListeners();
      }
    });
    _followupsSub = repository.watchFollowups(targetMode).listen((value) {
      if (_boundGovernanceKey == nextKey) {
        _followups = value;
        notifyListeners();
      }
    });
    _contingencySub = repository.watchContingencyJournals(targetMode).listen((
      value,
    ) {
      if (_boundGovernanceKey == nextKey) {
        _contingencyJournals = value;
        notifyListeners();
      }
    });
  }

  void _rebindOutboxReceiptsStreamIfNeeded() {
    final targetMode = activeAppMode;
    final nextKey = _session.isAuthenticated && !isPrivateScopeLocked
        ? '${_session.accountId ?? ''}:${_session.dataMode.wireName}:${targetMode.name}'
        : 'locked:${targetMode.name}';
    if (_boundOutboxReceiptsKey == nextKey) return;
    _boundOutboxReceiptsKey = nextKey;
    _outboxReceiptsSub?.cancel();
    if (!_session.isAuthenticated || isPrivateScopeLocked) {
      _recentReceipts.clear();
      return;
    }
    _outboxReceiptsSub = repository.watchOutboxReceipts(targetMode).listen((
      value,
    ) {
      if (_boundOutboxReceiptsKey == nextKey) {
        _recentReceipts
          ..clear()
          ..addAll(
            value.map((r) => r.withSummary(_receiptSummaries[r.eventId])),
          );
        notifyListeners();
      }
    });
  }

  void _upsertRecentReceipt(EventLocalReceipt receipt, {String? summaryLabel}) {
    if (summaryLabel != null && summaryLabel.trim().isNotEmpty) {
      _receiptSummaries[receipt.eventId] = summaryLabel.trim();
    }
    final enriched = receipt.withSummary(
      summaryLabel ?? _receiptSummaries[receipt.eventId],
    );
    final idx = _recentReceipts.indexWhere((r) => r.eventId == receipt.eventId);
    if (idx >= 0) {
      _recentReceipts[idx] = enriched;
    } else {
      _recentReceipts.insert(0, enriched);
    }
  }

  void enterGuestMode() {
    _inGuestView = true;
    _isDrillMode = false;
    _lastError = null;
    _rebindRoadStreamsIfNeeded();
    _rebindHandoverStreamIfNeeded();
    _rebindRecoveryStreamsIfNeeded();
    _rebindGovernanceStreamsIfNeeded();
    _rebindOutboxReceiptsStreamIfNeeded();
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
          _receiptSummaries.clear();
          _confirmedAssistanceTaskIds.clear();
          _pendingAdminKeys.clear();
          _lastSyncResult = null;
          _roadReportDrafts.clear();
          _loadedRoadDraftNamespace = null;
          _activeRoute = null;
          _routeInvalidated = false;
          _isBusy = false;
          _rebindGovernanceStreamsIfNeeded();
          _rebindOutboxReceiptsStreamIfNeeded();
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
          _receiptSummaries.clear();
          _confirmedAssistanceTaskIds.clear();
          _pendingAdminKeys.clear();
          _lastSyncResult = null;
          _roadDraftLoadEpoch++;
          _loadedRoadDraftNamespace = null;
          _roadReportDrafts.clear();
          _activeRoute = null;
          _routeInvalidated = false;
          _reviews = const <ReviewCaseView>[];
          _visitors = const <VisitorView>[];
          _followups = const <FollowupCaseView>[];
          _contingencyJournals = const <ContingencyJournalView>[];
          _aggregateExport = null;
          _csvPreview = null;
          _lastCsvCommit = null;
          _boundGovernanceKey = null;
          _boundOutboxReceiptsKey = null;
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

  Future<void> _autoReverifyRestoredSession() async {
    if (_disposed) return;
    try {
      final verified = await repository.reverifySession();
      if (_disposed) return;
      if (verified case AppSuccess<SessionState>(data: final unlocked)) {
        _session = unlocked;
        notifyListeners();
        final boot = await repository.bootstrap(mode: activeAppMode);
        if (_disposed) return;
        if (boot case AppSuccess<BootstrapSnapshot>(data: final snapshot)) {
          _session = snapshot.session;
          notifyListeners();
          await _syncRoadDraftsForActiveNamespace(force: true);
        }
      }
    } catch (_) {
      // Offline or unreachable: stay fail-closed in clockUncertain until
      // the user retries via "Verifikasi ulang sesi".
    }
  }

  Future<bool> refreshBootstrap() async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      if (_session.isAuthenticated &&
          _session.isPrivateScopeLocked &&
          _session.leaseStatus != LeaseStatus.revoked &&
          !_session.mustChangePassword) {
        final verified = await repository.reverifySession();
        switch (verified) {
          case AppSuccess<SessionState>(data: final unlocked):
            _session = unlocked;
          case AppError<SessionState>(failure: final failure):
            _lastError = failure.userMessage;
            return false;
        }
      }
      final result = await repository.bootstrap(mode: activeAppMode);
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
      final result = await repository.syncNow(mode: activeAppMode);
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
      _rebindHandoverStreamIfNeeded();
      _rebindRecoveryStreamsIfNeeded();
      _rebindGovernanceStreamsIfNeeded();
      _rebindOutboxReceiptsStreamIfNeeded();
      unawaited(_syncRoadDraftsForActiveNamespace(force: true));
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
    String? expectedCycleId,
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
    if (expectedCycleId != null && cycle?.id != expectedCycleId) {
      _lastError =
          'Ada informasi baru. Buka kembali detail keluarga sebelum mencatat konfirmasi.';
      notifyListeners();
      return false;
    }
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
          final hhCode = _households
              .where((h) => h.id == targetHouseholdId)
              .map((h) => h.localCode)
              .firstOrNull;
          final methodLabel = confirmationMethod == 'assisted'
              ? 'Konfirmasi terbantu'
              : 'Konfirmasi penerimaan';
          final summary = hhCode != null
              ? '$methodLabel · $hhCode'
              : methodLabel;
          if (taskId != null && confirmationMethod == 'assisted') {
            _confirmedAssistanceTaskIds.add(taskId);
          }
          _upsertRecentReceipt(receipt, summaryLabel: summary);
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
          final subjLabel = subjectKind == SubjectKind.resident
              ? _residents
                    .where((r) => r.id == subjectId)
                    .map((r) => r.displayName)
                    .firstOrNull
              : _households
                    .where((h) => h.id == subjectId)
                    .map((h) => h.localCode)
                    .firstOrNull;
          _upsertRecentReceipt(
            receipt,
            summaryLabel: subjLabel != null
                ? 'Permintaan bantuan · $subjLabel'
                : 'Permintaan bantuan warga',
          );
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
          _upsertRecentReceipt(
            receipt,
            summaryLabel: 'Mulai tugas · ${task.subjectLabel}',
          );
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
          _upsertRecentReceipt(
            receipt,
            summaryLabel: 'Hasil tugas ($outcomeCode) · ${task.subjectLabel}',
          );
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
            _upsertRecentReceipt(
              receipt,
              summaryLabel:
                  'Verifikasi posko · ${resident.displayName} · ${selectedSite?.name ?? "Posko"}',
            );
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

  /// Allows field volunteers without `verify_whereabouts` grant to record
  /// initial arrival observations for posko officers to review and verify.
  Future<int> reportPoskoArrival({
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
      _lastError = 'Pilih posko pengungsian tujuan terlebih dahulu.';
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
        final result = await repository.enqueueWhereaboutsReport(
          WhereaboutsReportCommand(
            operationId: op.id,
            residentId: resident.id,
            statusCode: 'REPORTED_IN_TRANSIT',
            reportMethod: 'volunteer_field',
            siteId: siteId,
            mode: activeAppMode,
          ),
        );
        switch (result) {
          case AppSuccess<EventLocalReceipt>(data: final receipt):
            _upsertRecentReceipt(
              receipt,
              summaryLabel:
                  'Lapor kehadiran awal · ${resident.displayName} · ${selectedSite?.name ?? "Posko"}',
            );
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
      _lastError = 'Catatan kehadiran awal gagal disimpan.';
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
    String? displayName,
    bool markAssessed = false,
    PriorityBand? overrideBand,
    String? overrideReason,
    int? overrideExpiryHours,
  }) async {
    if (isDrillMode) {
      _lastError = 'Akhiri latihan sebelum mengubah data warga.';
      notifyListeners();
      return null;
    }
    if (overrideBand != null) {
      final cleanReason = overrideReason?.trim() ?? '';
      if (cleanReason.isEmpty ||
          overrideExpiryHours == null ||
          overrideExpiryHours <= 0) {
        _lastError =
            'Isi alasan dan berapa lama perubahan prioritas ini berlaku.';
        notifyListeners();
        return null;
      }
    }
    final sortedNeeds = List<String>.from(needCodes)..sort();
    return _runAdmin(
      action: 'MANAGE_ROSTER',
      logicalKey:
          'MANAGE_ROSTER:${resident.id}:v${resident.version}:${displayName?.trim()}:$ageBand:$markAssessed:${sortedNeeds.join(",")}:${overrideBand?.name ?? ""}:${overrideReason?.trim() ?? ""}:${overrideExpiryHours ?? ""}',
      expectedVersion: resident.version,
      payload: <String, dynamic>{
        'resident_id': resident.id,
        'mode': activeAppMode.wireName,
        'display_name': displayName?.trim() ?? resident.displayName,
        'age_band': ageBand,
        'need_codes': sortedNeeds,
        'mark_assessed': markAssessed,
        if (overrideBand != null) ...<String, dynamic>{
          'priority_override_band': overrideBand.name,
          'priority_override_reason': overrideReason!.trim(),
          'priority_override_expiry_hours': overrideExpiryHours,
        },
      },
      fallbackError: 'Gagal memperbarui profil operasional warga.',
    );
  }

  /// WBS 3.03: Online RT area creation (Koordinator Desa only).
  Future<AdminResult?> createArea({
    required String name,
    required String code,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError =
          'Pengelolaan wilayah RT belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanName = name.trim();
    final cleanCode = code.trim().toUpperCase();
    if (cleanName.isEmpty || cleanCode.isEmpty) {
      _lastError = 'Nama dan kode wilayah RT wajib diisi.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{'name': cleanName, 'code': cleanCode};
    return _runAdmin(
      action: 'CREATE_AREA',
      logicalKey: jsonEncode(['CREATE_AREA', payload]),
      payload: payload,
      fallbackError: 'Gagal menambahkan wilayah RT.',
    );
  }

  /// WBS 3.03 / UI29: Online household creation with provenance.
  Future<AdminResult?> createHousehold({
    required String areaId,
    required String localCode,
    String? rosterSource,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError =
          'Penambahan rumah tangga belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanCode = localCode.trim().toUpperCase();
    if (areaId.trim().isEmpty || cleanCode.isEmpty) {
      _lastError = 'Wilayah RT dan nomor rumah tangga wajib diisi.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'area_id': areaId.trim(),
      'local_code': cleanCode,
      if (rosterSource != null && rosterSource.trim().isNotEmpty)
        'roster_source': rosterSource.trim(),
    };
    return _runAdmin(
      action: 'CREATE_HOUSEHOLD',
      logicalKey: jsonEncode(['CREATE_HOUSEHOLD', payload]),
      payload: payload,
      fallbackError: 'Gagal menambahkan rumah tangga.',
    );
  }

  /// WBS 3.03 / UI29: Soft-deactivate household (never deletes active snapshot).
  Future<AdminResult?> deactivateHousehold({
    required HouseholdView household,
    required String reason,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError =
          'Arsip rumah tangga belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      _lastError = 'Alasan penonaktifan keluarga wajib diisi.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'household_id': household.id,
      'reason': cleanReason,
    };
    return _runAdmin(
      action: 'DEACTIVATE_HOUSEHOLD',
      logicalKey: jsonEncode([
        'DEACTIVATE_HOUSEHOLD',
        household.version,
        payload,
      ]),
      expectedVersion: household.version,
      payload: payload,
      fallbackError: 'Gagal menonaktifkan keluarga.',
    );
  }

  /// WBS 3.03 / UI36: Create resident without requiring app account.
  Future<AdminResult?> createResident({
    required String householdId,
    required String displayName,
    required String ageBand,
    List<String> needCodes = const <String>[],
    bool markAssessed = false,
    String? assessedSource,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError =
          'Pendaftaran warga baru belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanName = displayName.trim();
    if (householdId.trim().isEmpty || cleanName.isEmpty) {
      _lastError = 'Rumah tangga dan nama warga wajib diisi.';
      notifyListeners();
      return null;
    }
    final sortedNeeds = List<String>.from(needCodes)..sort();
    final payload = <String, dynamic>{
      'household_id': householdId.trim(),
      'display_name': cleanName,
      if (ageBand.trim().isNotEmpty) 'age_band': ageBand.trim(),
      'need_codes': sortedNeeds,
      'mark_assessed': markAssessed,
      if (assessedSource != null && assessedSource.trim().isNotEmpty)
        'assessed_source': assessedSource.trim(),
    };
    return _runAdmin(
      action: 'CREATE_RESIDENT',
      logicalKey: jsonEncode(['CREATE_RESIDENT', payload]),
      payload: payload,
      fallbackError: 'Gagal menyimpan data warga baru.',
    );
  }

  /// WBS 3.03 / UI29: Soft-deactivate resident (blocks active snapshot deletion).
  Future<AdminResult?> deactivateResident({
    required ResidentView resident,
    required String reason,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError = 'Arsip warga belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      _lastError = 'Alasan penonaktifan warga wajib diisi.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'resident_id': resident.id,
      'reason': cleanReason,
    };
    return _runAdmin(
      action: 'DEACTIVATE_RESIDENT',
      logicalKey: jsonEncode([
        'DEACTIVATE_RESIDENT',
        resident.version,
        payload,
      ]),
      expectedVersion: resident.version,
      payload: payload,
      fallbackError: 'Gagal menonaktifkan warga.',
    );
  }

  /// WBS 3.03 / UI30: Provision account with one-time initial password (never persisted).
  Future<AdminResult?> createManagedAccount({
    required String username,
    required String initialPassword,
    required String role,
    String? areaId,
    String? householdId,
    String? residentId,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError = 'Pembuatan akun belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.length < 3 || initialPassword.length < 12) {
      _lastError =
          'Nama pengguna minimal 3 karakter dan sandi sementara minimal 12 karakter.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'username': cleanUsername,
      'initial_password': initialPassword,
      'role': role.trim().toLowerCase(),
      if (areaId != null && areaId.trim().isNotEmpty) 'area_id': areaId.trim(),
      if (householdId != null && householdId.trim().isNotEmpty)
        'household_id': householdId.trim(),
      if (residentId != null && residentId.trim().isNotEmpty)
        'resident_id': residentId.trim(),
    };
    return _runAdmin(
      action: 'CREATE_ACCOUNT',
      logicalKey: jsonEncode([
        'CREATE_ACCOUNT',
        cleanUsername,
        role,
        areaId,
        householdId,
      ]),
      payload: payload,
      fallbackError: 'Gagal membuat akun baru.',
    );
  }

  /// WBS 3.03 / UI30: Reset account temporary password (revokes sessions/devices).
  Future<AdminResult?> resetManagedAccountPassword({
    required ManagedAccountView account,
    required String temporaryPassword,
    String? reason,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError = 'Reset sandi belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    if (temporaryPassword.length < 12) {
      _lastError = 'Sandi sementara baru wajib minimal 12 karakter.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'account_id': account.accountId,
      'temporary_password': temporaryPassword,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    };
    return _runAdmin(
      action: 'RESET_ACCOUNT_PASSWORD',
      logicalKey: jsonEncode([
        'RESET_ACCOUNT_PASSWORD',
        account.accountId,
        account.scopeEpoch,
      ]),
      expectedVersion: account.scopeEpoch,
      payload: payload,
      fallbackError: 'Gagal mereset kata sandi akun.',
    );
  }

  /// WBS 3.03 / UI30: Disable account and revoke sessions/devices/grants.
  Future<AdminResult?> disableManagedAccount({
    required ManagedAccountView account,
    required String reason,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError =
          'Penonaktifan akun belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      _lastError = 'Alasan penonaktifan akun wajib diisi.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'account_id': account.accountId,
      'reason': cleanReason,
    };
    return _runAdmin(
      action: 'DISABLE_ACCOUNT',
      logicalKey: jsonEncode([
        'DISABLE_ACCOUNT',
        account.accountId,
        account.scopeEpoch,
        cleanReason,
      ]),
      expectedVersion: account.scopeEpoch,
      payload: payload,
      fallbackError: 'Gagal menonaktifkan akun.',
    );
  }

  /// WBS 3.03 / UI30: Issue scoped staff grant with expiry.
  Future<AdminResult?> issueStaffGrant({
    required ManagedAccountView account,
    required String capability,
    required AppMode mode,
    String? areaId,
    String? siteId,
    int expiryHours = 24,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError =
          'Penerbitan izin staf belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'membership_id': account.membershipId,
      'capability': capability,
      'mode': mode.wireName,
      'expiry_hours': expiryHours,
      if (areaId != null && areaId.trim().isNotEmpty) 'area_id': areaId.trim(),
      if (siteId != null && siteId.trim().isNotEmpty) 'site_id': siteId.trim(),
    };
    return _runAdmin(
      action: 'ISSUE_GRANT',
      logicalKey: jsonEncode(['ISSUE_GRANT', account.scopeEpoch, payload]),
      expectedVersion: account.scopeEpoch,
      payload: payload,
      fallbackError: 'Gagal menerbitkan izin delegasi staf.',
    );
  }

  /// WBS 3.03 / UI30: Revoke active staff grant and bump scope epoch.
  Future<AdminResult?> revokeStaffGrant({
    required ManagedAccountView account,
    required StaffGrantView grant,
    String? reason,
  }) async {
    if (!repository.supportsRosterAccountAdmin) {
      _lastError =
          'Pencabutan izin staf belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'grant_id': grant.id,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    };
    return _runAdmin(
      action: 'REVOKE_GRANT',
      logicalKey: jsonEncode(['REVOKE_GRANT', account.scopeEpoch, grant.id]),
      expectedVersion: account.scopeEpoch,
      payload: payload,
      fallbackError: 'Gagal mencabut izin delegasi.',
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
          _upsertRecentReceipt(
            receipt,
            summaryLabel: 'Verifikasi keberadaan · ${resident.displayName}',
          );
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

  /// WBS 3.02: Online coordinator task creation aligned with backend
  /// `CreateTaskRequest` (`household_id`/`resident_id` + UUID `assignee_membership_id`).
  Future<AdminResult?> assignCoordinatorTask({
    required String kind,
    required String subjectKind,
    required String subjectId,
    required String assigneeMembershipId,
    String? requestId,
    int? expectedVersion,
  }) async {
    final cleanAssignee = assigneeMembershipId.trim();
    if (cleanAssignee.isEmpty) {
      _lastError = 'Pilih petugas relawan terlebih dahulu.';
      notifyListeners();
      return null;
    }
    if (!repository.supportsOnlineAdmin) {
      _lastError = 'Penugasan online belum tersedia pada mode server saat ini.';
      notifyListeners();
      return null;
    }
    if (kind == 'ASSISTANCE' &&
        (requestId == null || requestId.trim().isEmpty)) {
      _lastError = 'Penugasan bantuan wajib memilih permintaan warga terkait.';
      notifyListeners();
      return null;
    }
    final normalizedSubjectKind = subjectKind.trim().toLowerCase();
    final cleanSubjectId = subjectId.trim();
    if (!const {'household', 'resident'}.contains(normalizedSubjectKind) ||
        cleanSubjectId.isEmpty) {
      _lastError = 'Target warga atau keluarga penugasan tidak valid.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'mode': activeAppMode.wireName,
      'kind': kind,
      if (requestId != null && requestId.trim().isNotEmpty)
        'request_id': requestId.trim(),
      'subject_kind': normalizedSubjectKind,
      if (normalizedSubjectKind == 'household') 'household_id': cleanSubjectId,
      if (normalizedSubjectKind == 'resident') 'resident_id': cleanSubjectId,
      if (_activeCycle != null) 'cycle_id': _activeCycle!.id,
      if (_activeOperation != null) 'operation_id': _activeOperation!.id,
      'assignee_membership_id': cleanAssignee,
    };
    return _runAdmin(
      action: 'ASSIGN_TASK',
      logicalKey: jsonEncode(['ASSIGN_TASK', expectedVersion, payload]),
      expectedVersion: expectedVersion,
      payload: payload,
      fallbackError: 'Gagal menyimpan penugasan relawan.',
    );
  }

  /// Fixture-only reassignment while `/api/v1/tasks/{id}/reassign` is not yet
  /// exposed on the HTTP backend contract.
  Future<AdminResult?> reassignCoordinatorTask({
    required TaskView task,
    required String assigneeMembershipId,
    String? reason,
  }) async {
    if (!repository.supportsOnlineAdmin ||
        !repository.supportsTaskReassignment) {
      _lastError =
          'Pengalihan petugas tugas belum tersedia pada server saat ini.';
      notifyListeners();
      return null;
    }
    final cleanAssignee = assigneeMembershipId.trim();
    if (cleanAssignee.isEmpty) {
      _lastError = 'Pilih petugas relawan terlebih dahulu.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'task_id': task.id,
      'assignee_membership_id': cleanAssignee,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    };
    return _runAdmin(
      action: 'REASSIGN_TASK',
      logicalKey: jsonEncode(['REASSIGN_TASK', task.version, payload]),
      expectedVersion: task.version,
      payload: payload,
      fallbackError: 'Gagal mengalihkan petugas tugas.',
    );
  }

  /// WBS 3.02: Explicit online coordinator resolution or cancellation of a help
  /// request with CAS expectedVersion and audit reason (UI25, FR08).
  Future<AdminResult?> resolveHelpRequest({
    required HelpRequestView request,
    required String status,
    required String reason,
  }) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty || cleanReason.length > 240) {
      _lastError =
          'Alasan penyelesaian atau pembatalan wajib diisi (1-240 karakter).';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'request_id': request.id,
      'status': status,
      'reason': cleanReason,
      'mode': activeAppMode.wireName,
    };
    return _runAdmin(
      action: 'RESOLVE_REQUEST',
      logicalKey: jsonEncode(['RESOLVE_REQUEST', request.version, payload]),
      expectedVersion: request.version,
      payload: payload,
      fallbackError: 'Gagal memperbarui status permintaan bantuan.',
    );
  }

  /// WBS 3.02: Explicit online coordinator review of a field task withrecorded
  /// outcome (UI25). Resolving any linked request remains opt-in.
  Future<AdminResult?> reviewTaskOutcome({
    required TaskView task,
    bool resolveRequest = false,
    String? reason,
  }) async {
    if (task.status != 'OUTCOME_RECORDED') {
      _lastError =
          'Hanya tugas yang sudah memiliki laporan hasil yang dapat ditinjau.';
      notifyListeners();
      return null;
    }
    final payload = <String, dynamic>{
      'task_id': task.id,
      'resolve_request': resolveRequest,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      'mode': activeAppMode.wireName,
    };
    return _runAdmin(
      action: 'REVIEW_TASK',
      logicalKey: jsonEncode(['REVIEW_TASK', task.version, payload]),
      expectedVersion: task.version,
      payload: payload,
      fallbackError: 'Gagal meninjau hasil tugas.',
    );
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
    String? photoBase64,
    String? photoDataUrl,
    String? existingIdempotencyKey,
    int? draftGraphVersion,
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
    final graphVersion = draftGraphVersion ?? graph.graphVersion;
    final cleanPhoto = photoDataUrl?.trim();

    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.submitRoadReport(
        CreateRoadReportCommand(
          idempotencyKey: idemKey,
          mode: mode,
          graphVersion: graphVersion,
          segmentId: segment.segmentId,
          category: category,
          direction: direction,
          profile: profile,
          observedAtUtc: observedAtUtc.toUtc(),
          note: cleanNote?.isEmpty == true ? null : cleanNote,
          photoBase64: photoBase64,
          photoDataUrl: cleanPhoto?.isEmpty == true ? null : cleanPhoto,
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
              graphVersion: graphVersion,
              segment: segment,
              category: category,
              direction: direction,
              profile: profile,
              observedAtUtc: observedAtUtc.toUtc(),
              note: cleanNote?.isEmpty == true ? null : cleanNote,
              photoBase64: photoBase64,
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
          graphVersion: graphVersion,
          segment: segment,
          category: category,
          direction: direction,
          profile: profile,
          observedAtUtc: observedAtUtc.toUtc(),
          note: cleanNote?.isEmpty == true ? null : cleanNote,
          photoBase64: photoBase64,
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
    required String? photoBase64,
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
      draftPhotoBase64: photoBase64,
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
      photoBase64: draft.draftPhotoBase64,
      existingIdempotencyKey: draft.pendingIdempotencyKey ?? draft.reportId,
      draftGraphVersion: draft.graphVersion > 0 ? draft.graphVersion : null,
    );
  }

  Future<bool> discardRoadReportDraft(RoadReportView draft) async {
    final ns = _validatedRoadDraftNamespace;
    if (ns == null) return false;
    final key = draft.pendingIdempotencyKey ?? draft.reportId;
    try {
      final source = repository;
      if (source is RoadObservationRepository &&
          !(await (source as RoadObservationRepository)
                  .discardRoadObservationDraft(key))
              .isSuccess) {
        _lastError = 'Draf belum dapat dihapus. Coba lagi.';
        notifyListeners();
        return false;
      }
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

  /// Persetujuan kolektif (>= 2 warga/relawan/posko) untuk laporan jalan.
  Future<EndorseRoadReportResult?> endorseRoadReport(
    RoadReportView report,
  ) async {
    if (!canEndorseRoadReports) {
      _lastError =
          'Masuk terlebih dahulu untuk memberi persetujuan kondisi jalan.';
      _lastFailureCode = 'UNAUTHENTICATED';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.endorseRoadReport(
        reportId: report.reportId,
        mode: activeAppMode,
      );
      switch (result) {
        case AppSuccess<EndorseRoadReportResult>(data: final updated):
          return updated;
        case AppError<EndorseRoadReportResult>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Persetujuan kondisi jalan gagal dikirim.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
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

  List<HandoverRecipientView> get handoverRecipients => _handoverRecipients;

  Future<void> refreshHandoverRecipients() async {
    if (!isAuthenticated || isPrivateScopeLocked || _session.role == UserRole.warga) {
      if (_handoverRecipients.isNotEmpty) {
        _handoverRecipients = const <HandoverRecipientView>[];
        notifyListeners();
      }
      return;
    }
    final result = await repository.fetchHandoverRecipients();
    if (_disposed) return;
    if (result case AppSuccess<List<HandoverRecipientView>>(data: final rows)) {
      _handoverRecipients = List<HandoverRecipientView>.unmodifiable(rows);
      notifyListeners();
    }
  }

  /// WBS 3.15 / UI46: Records a shift or lost-device handover with retry-safe UUID idempotency.
  Future<HandoverRecordView?> createHandover({
    required HandoverKind kind,
    required String incomingRoleLabel,
    required String siteOrAreaLabel,
    String? incomingActorId,
    String? incomingActorLabel,
    String? targetActorId,
    String? targetActorLabel,
    String? targetDeviceId,
    String? targetDeviceLabel,
    String? operationId,
    String? siteId,
    String? note,
  }) async {
    final mode = activeAppMode;
    final cleanNote = note?.trim();
    final resolvedOperationId = operationId ?? _activeOperation?.id;
    final resolvedSiteId =
        siteId ?? (_sites.isNotEmpty ? _sites.first.id : null);
    final logicalKey =
        'handover:${_session.accountId ?? ''}:${mode.wireName}:${kind.name}:${incomingActorId ?? ''}:${incomingRoleLabel.trim()}:${siteOrAreaLabel.trim()}:${targetActorId ?? ''}:${cleanNote ?? ''}';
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
          operationId: resolvedOperationId,
          siteId: resolvedSiteId,
          incomingActorId: incomingActorId,
          incomingActorLabel: incomingActorLabel,
          targetActorId: targetActorId,
          targetActorLabel: targetActorLabel,
          targetDeviceId: targetDeviceId,
          targetDeviceLabel: targetDeviceLabel,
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

  /// WBS 3.20 / UI56: Manual disaster lifecycle phase transition requiring
  /// an official authority reference (Koordinator Desa only).
  Future<LifecyclePhaseView?> transitionLifecyclePhase({
    required DisasterPhase phase,
    required String authorityRef,
    required String authoritySource,
    required String reason,
    DateTime? authorityIssuedAtUtc,
  }) async {
    final cleanRef = authorityRef.trim();
    final cleanSource = authoritySource.trim();
    final cleanReason = reason.trim();
    if (cleanRef.isEmpty || cleanSource.isEmpty || cleanReason.isEmpty) {
      _lastError =
          'Nomor rujukan otoritas, sumber resmi, dan alasan peralihan wajib diisi.';
      notifyListeners();
      return null;
    }
    final mode = activeAppMode;
    final expectedVer = _lifecyclePhase?.mode == mode
        ? _lifecyclePhase?.version
        : null;
    final logicalKey =
        'phase:${_session.accountId ?? ''}:${mode.wireName}:${phase.wireName}:$expectedVer:$cleanRef:$cleanReason';
    final idemKey = _pendingAdminKeys.putIfAbsent(
      logicalKey,
      () => _handoverUuid.v4(),
    );

    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.transitionLifecyclePhase(
        TransitionPhaseCommand(
          idempotencyKey: idemKey,
          mode: mode,
          expectedVersion: expectedVer,
          phase: phase,
          authorityRef: cleanRef,
          authoritySource: cleanSource,
          authorityIssuedAtUtc: (authorityIssuedAtUtc ?? DateTime.now())
              .toUtc(),
          operationId: _activeOperation?.id,
          reason: cleanReason,
        ),
      );
      switch (result) {
        case AppSuccess<LifecyclePhaseView>(data: final saved):
          _pendingAdminKeys.remove(logicalKey);
          return saved;
        case AppError<LifecyclePhaseView>(failure: final failure):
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
      _lastError = 'Peralihan fase bencana gagal disimpan.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.20 / UI58: Opens an idempotent carry-over or new recovery case.
  Future<RecoveryCaseView?> createRecoveryCase({
    required String sourceOperationId,
    required String subjectKind,
    required String subjectId,
    required String category,
    String? originalHelpId,
    String? authorityRef,
    DateTime? nextReviewAtUtc,
    String? reason,
  }) async {
    final cleanCategory = category.trim();
    if (cleanCategory.isEmpty) {
      _lastError = 'Kategori kasus pemulihan wajib diisi.';
      notifyListeners();
      return null;
    }
    final mode = activeAppMode;
    final logicalKey =
        'recovery_create:${_session.accountId ?? ''}:${mode.wireName}:$sourceOperationId:${originalHelpId ?? '$subjectKind:$subjectId:$cleanCategory'}';
    final idemKey = _pendingAdminKeys.putIfAbsent(
      logicalKey,
      () => _handoverUuid.v4(),
    );

    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.createRecoveryCase(
        CreateRecoveryCaseCommand(
          idempotencyKey: idemKey,
          mode: mode,
          sourceOperationId: sourceOperationId,
          originalHelpId: originalHelpId,
          subjectKind: subjectKind,
          subjectId: subjectId,
          category: cleanCategory,
          authorityRef: authorityRef,
          nextReviewAtUtc: nextReviewAtUtc,
          reason: reason,
        ),
      );
      switch (result) {
        case AppSuccess<RecoveryCaseView>(data: final created):
          _pendingAdminKeys.remove(logicalKey);
          return created;
        case AppError<RecoveryCaseView>(failure: final failure):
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
      _lastError = 'Kasus pemulihan gagal dibuka.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.20 / UI59: Executes CAS recovery case action with mandatory reason
  /// and UUID v4 opaque evidence reference (required on RESOLVE).
  Future<RecoveryCaseView?> actOnRecoveryCase({
    required RecoveryCaseView item,
    required RecoveryCaseAction action,
    required String reason,
    String? assigneeMembershipId,
    String? evidenceRef,
    DateTime? nextReviewAtUtc,
  }) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty || cleanReason.length > 240) {
      _lastError = 'Alasan tindak lanjut wajib diisi (1-240 huruf).';
      notifyListeners();
      return null;
    }
    final cleanEvidence = evidenceRef?.trim();
    if (action == RecoveryCaseAction.resolve &&
        (cleanEvidence == null || cleanEvidence.isEmpty)) {
      _lastError =
          'Kode rujukan bukti wajib diisi sebelum menyelesaikan kasus pemulihan.';
      notifyListeners();
      return null;
    }
    final mode = activeAppMode;
    final logicalKey =
        'recovery_act:${_session.accountId ?? ''}:${mode.wireName}:${item.caseId}:v${item.version}:${action.wireName}:$cleanReason:${assigneeMembershipId ?? ''}:${cleanEvidence ?? ''}';
    final idemKey = _pendingAdminKeys.putIfAbsent(
      logicalKey,
      () => _handoverUuid.v4(),
    );

    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.actOnRecoveryCase(
        RecoveryCaseActionCommand(
          caseId: item.caseId,
          idempotencyKey: idemKey,
          mode: mode,
          expectedVersion: item.version,
          action: action,
          assigneeMembershipId: assigneeMembershipId,
          reason: cleanReason,
          evidenceRef: cleanEvidence?.isEmpty == true ? null : cleanEvidence,
          nextReviewAtUtc: nextReviewAtUtc,
        ),
      );
      switch (result) {
        case AppSuccess<RecoveryCaseView>(data: final updated):
          _pendingAdminKeys.remove(logicalKey);
          return updated;
        case AppError<RecoveryCaseView>(failure: final failure):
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
      _lastError = 'Pembaruan kasus pemulihan gagal diproses.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.20 / UI60: Persists an immutable authoritative evaluation snapshot.
  Future<OperationEvaluationView?> createEvaluationSnapshot({
    String? notes,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await repository.createEvaluationSnapshot(
        mode: activeAppMode,
        notes: notes,
        externalView: _externalEvaluationPreview,
      );
      switch (result) {
        case AppSuccess<OperationEvaluationView>(data: final saved):
          return saved;
        case AppError<OperationEvaluationView>(failure: final failure):
          _lastError = failure.userMessage;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      return null;
    } catch (_) {
      _lastError = 'Snapshot evaluasi operasi gagal disimpan.';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.18 / UI51–52, UI55: Calculates a directed corridor route along the
  /// published authorized graph for [profile] without inventing GPS connectors.
  Future<CorridorRouteView?> calculateCorridorRoute({
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
  }) async {
    if (startNodeId.trim().isEmpty || destinationSiteId.trim().isEmpty) {
      _lastError = 'Pilih titik awal dan posko tujuan koridor terlebih dahulu.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isCalculatingRoute = true;
    _lastError = null;
    _lastFailureCode = null;
    _lastRouteStartNodeId = startNodeId;
    _lastRouteDestinationSiteId = destinationSiteId;
    _lastRouteProfile = profile;
    notifyListeners();
    try {
      final result = await repository.calculateCorridorRoute(
        startNodeId: startNodeId,
        destinationSiteId: destinationSiteId,
        profile: profile,
        mode: activeAppMode,
      );
      switch (result) {
        case AppSuccess<CorridorRouteView>(data: final route):
          _activeRoute = route;
          if (route.status == CorridorRouteStatus.staleGraph ||
              route.status == CorridorRouteStatus.destinationUnavailable) {
            _routeInvalidated = true;
          } else {
            _routeInvalidated = false;
          }
          return route;
        case AppError<CorridorRouteView>(failure: final failure):
          if (_activeRoute != null) _routeInvalidated = true;
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      if (_activeRoute != null) _routeInvalidated = true;
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      if (_activeRoute != null) _routeInvalidated = true;
      _lastError = 'Perhitungan rute koridor gagal diproses.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isCalculatingRoute = false;
      notifyListeners();
    }
  }

  Future<CorridorRouteView?> recomputeActiveRoute() {
    final route = _activeRoute;
    final startId = route?.startNodeId ?? _lastRouteStartNodeId;
    final destId = route?.destinationSiteId ?? _lastRouteDestinationSiteId;
    final profile = route?.profile ?? _lastRouteProfile;
    if (startId == null || destId == null) {
      _lastError = 'Belum ada asal dan tujuan rute untuk dihitung ulang.';
      notifyListeners();
      return Future<CorridorRouteView?>.value(null);
    }
    return calculateCorridorRoute(
      startNodeId: startId,
      destinationSiteId: destId,
      profile: profile,
    );
  }

  void clearActiveRoute() {
    if (_activeRoute == null && !_routeInvalidated) return;
    _activeRoute = null;
    _routeInvalidated = false;
    notifyListeners();
  }

  /// WBS 3.13 (`UI43`): Resolves a review conflict case online with explicit
  /// disposition and reason, without auto-merging or losing history.
  Future<ReviewCaseView?> resolveReviewCase({
    required ReviewCaseView review,
    required String disposition,
    required String reason,
    String? selectedEvidenceId,
  }) async {
    if (!canManageGovernance) {
      _lastError = 'Hanya koordinator yang dapat menyelesaikan tinjauan kasus.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    final cleanReason = reason.trim();
    if (disposition.trim().isEmpty || cleanReason.isEmpty) {
      _lastError = 'Pilih keputusan dan isi alasan tinjauan terlebih dahulu.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.resolveReview(
        ResolveReviewCommand(
          reviewId: review.id,
          disposition: disposition.trim(),
          reason: cleanReason,
          selectedEvidenceIds: selectedEvidenceId == null
              ? const <String>[]
              : <String>[selectedEvidenceId],
          operationId: _activeOperation?.id,
          version: review.version,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<ReviewCaseView>(data: final updated):
          return updated;
        case AppError<ReviewCaseView>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Penyelesaian tinjauan kasus gagal diproses.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.13 (`UI43`): Matches or marks a posko visitor explicitly without
  /// automatic merging into resident denominators.
  Future<VisitorMatchResult?> matchVisitor({
    required VisitorView visitor,
    required VisitorMatchDecision decision,
    String? residentId,
    required String reason,
  }) async {
    if (!canMatchVisitors) {
      _lastError = 'Peran Anda tidak berwenang mencocokkan pengunjung posko.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty ||
        (decision == VisitorMatchDecision.match &&
            (residentId == null || residentId.trim().isEmpty))) {
      _lastError = decision == VisitorMatchDecision.match
          ? 'Pilih warga terdaftar dan isi alasan pencocokan terlebih dahulu.'
          : 'Isi alasan pencatatan pengunjung terlebih dahulu.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.matchVisitor(
        MatchVisitorCommand(
          visitorId: visitor.id,
          decision: decision,
          residentId: decision == VisitorMatchDecision.match
              ? residentId
              : null,
          reason: cleanReason,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<VisitorMatchResult>(data: final matched):
          return matched;
        case AppError<VisitorMatchResult>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Pencocokan pengunjung posko gagal diproses.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.12: Records a minimal unidentified shelter visitor observation
  /// offline into the signed outbox tied to an active operation or journal.
  Future<EventLocalReceipt?> recordVisitorObservation({
    required String siteId,
    required String observationCode,
    String? visitorId,
    String? operationId,
    String? journalId,
  }) async {
    if (!canRecordContingencyObservation) {
      _lastError = 'Peran ini tidak dapat mencatat pengunjung posko sementara.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    final cleanCode = observationCode.trim();
    if (cleanCode.isEmpty ||
        cleanCode.length > 32 ||
        siteId.trim().isEmpty ||
        ((operationId == null || operationId.trim().isEmpty) &&
            (journalId == null || journalId.trim().isEmpty))) {
      _lastError = 'Lengkapi posko, rujukan operasi/jurnal, dan kode catatan.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.enqueueVisitorObservation(
        VisitorObservationCommand(
          visitorId: (visitorId != null && visitorId.trim().isNotEmpty)
              ? visitorId.trim()
              : _roadUuid.v4(),
          siteId: siteId.trim(),
          observationCode: cleanCode,
          operationId: operationId?.trim(),
          journalId: journalId?.trim(),
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<EventLocalReceipt>(data: final receipt):
          _upsertRecentReceipt(
            receipt,
            summaryLabel: 'Catatan tamu posko · $cleanCode',
          );
          return receipt;
        case AppError<EventLocalReceipt>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal menyimpan catatan pengunjung ke perangkat.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.13 (`UI44`): Records a provisional contingency observation offline
  /// into the local outbox without activating a formal operation automatically.
  Future<EventLocalReceipt?> recordContingencyObservation({
    required String authorityRef,
    required SubjectKind subjectKind,
    required String subjectId,
    required String observedStatusCode,
    String? siteId,
    String? journalId,
  }) async {
    if (!canRecordContingencyObservation) {
      _lastError =
          'Peran ini tidak dapat mencatat observasi darurat sementara.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    final cleanRef = authorityRef.trim();
    final cleanCode = observedStatusCode.trim();
    if (cleanRef.isEmpty ||
        cleanRef.length > 64 ||
        cleanCode.isEmpty ||
        cleanCode.length > 32 ||
        subjectId.trim().isEmpty) {
      _lastError =
          'Lengkapi rujukan otoritas, subjek, dan kondisi sementara terlebih dahulu.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.enqueueContingencyObservation(
        ContingencyObservationCommand(
          journalId: (journalId != null && journalId.trim().isNotEmpty)
              ? journalId.trim()
              : _roadUuid.v4(),
          authorityRef: cleanRef,
          subjectKind: subjectKind,
          subjectId: subjectId.trim(),
          observedStatusCode: cleanCode,
          siteId: siteId,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<EventLocalReceipt>(data: final receipt):
          _upsertRecentReceipt(
            receipt,
            summaryLabel: 'Darurat sementara · $cleanRef ($cleanCode)',
          );
          return receipt;
        case AppError<EventLocalReceipt>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal menyimpan catatan darurat sementara ke perangkat.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.13 (`UI44`): Maps a provisional contingency journal to an active
  /// operation online with explicit coordinator approval and reason.
  Future<ContingencyJournalView?> mapContingencyJournal({
    required ContingencyJournalView journal,
    required String operationId,
    required String reason,
  }) async {
    if (!canManageGovernance) {
      _lastError =
          'Hanya koordinator yang dapat memetakan jurnal kontingensi ke operasi.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    final cleanReason = reason.trim();
    if (operationId.trim().isEmpty || cleanReason.isEmpty) {
      _lastError = 'Pilih operasi aktif dan isi alasan pemetaan.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.mapContingencyJournal(
        MapContingencyCommand(
          journalId: journal.id,
          operationId: operationId,
          reason: cleanReason,
          mode: activeAppMode,
        ),
      );
      switch (result) {
        case AppSuccess<ContingencyJournalView>(data: final updated):
          return updated;
        case AppError<ContingencyJournalView>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Pemetaan jurnal kontingensi gagal diproses.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.07 (`UI17`): Exports a locally queued event as a signed JAGA2 QR
  /// envelope without clearing it from the outbox or claiming server receipt.
  Future<String?> exportOutboxEventQr(String eventId) async {
    if (!canExportQr) {
      _lastError =
          'Ekspor QR tidak tersedia saat akses terkunci atau peran tidak berwenang.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.exportQr(eventId);
      switch (result) {
        case AppSuccess<String>(data: final envelope):
          return envelope;
        case AppError<String>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal menyiapkan kode QR catatan lokal.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.07 (`UI24`): Inspects a scanned or pasted JAGA2 QR envelope
  /// locally (signature & duplicate status) without importing yet.
  Future<QrPreview?> inspectRelayedQr(String rawEnvelope) async {
    if (!canImportQr) {
      _lastError =
          'Pemindaian estafet QR hanya tersedia untuk Petugas Posko dan Koordinator.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.inspectQr(rawEnvelope.trim());
      switch (result) {
        case AppSuccess<QrPreview>(data: final preview):
          return preview;
        case AppError<QrPreview>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Kode QR tidak dapat diperiksa.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 3.07 (`UI24`): Imports a locally verified peer JAGA2 QR envelope
  /// into the local relay outbox queue without asserting server acceptance.
  Future<RelayReceipt?> importRelayedQr(QrPreview preview) async {
    if (!canImportQr) {
      _lastError =
          'Penerimaan estafet QR hanya tersedia untuk Petugas Posko dan Koordinator.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.importQr(preview);
      switch (result) {
        case AppSuccess<RelayReceipt>(data: final receipt):
          return receipt;
        case AppError<RelayReceipt>(failure: final failure):
          _lastError = failure.code == 'QR_VERIFICATION_UNAVAILABLE'
              ? 'Verifikasi tanda tangan perangkat untuk impor QR belum aktif pada mode latihan ini.'
              : failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.code == 'QR_VERIFICATION_UNAVAILABLE'
          ? 'Verifikasi tanda tangan perangkat untuk impor QR belum aktif pada mode latihan ini.'
          : failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal menyimpan catatan estafet QR ke perangkat.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 4.06 (`UI49`): Loads scoped aggregate counts with small-cell suppression.
  Future<AggregateExportView?> loadAggregateExport({
    int minCellSize = 5,
  }) async {
    if (!canManageAggregateReporting) {
      _lastError = isDrillMode
          ? 'Laporan agregat hanya tersedia pada mode operasi utama.'
          : 'Hanya koordinator yang dapat melihat laporan agregat.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.fetchAggregateExport(
        mode: AppMode.operational,
        minCellSize: minCellSize,
      );
      switch (result) {
        case AppSuccess<AggregateExportView>(data: final export):
          _aggregateExport = export;
          return export;
        case AppError<AggregateExportView>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal memuat ringkasan agregat wilayah.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 4.06: Fetches backend CSV (with `<5` suppression and formula escaping).
  Future<String?> exportAggregateCsvText({int minCellSize = 5}) async {
    if (!canManageAggregateReporting) {
      _lastError =
          'Ekspor CSV agregat hanya tersedia untuk koordinator pada mode operasi utama.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.exportAggregateCsv(
        mode: AppMode.operational,
        minCellSize: minCellSize,
      );
      switch (result) {
        case AppSuccess<String>(data: final csv):
          return csv;
        case AppError<String>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal membuat berkas CSV agregat.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 4.06: Previews and validates pasted CSV rows without mutating registry.
  Future<CsvImportPreviewView?> previewRosterCsv(String csvContent) async {
    if (!canManageAggregateReporting) {
      _lastError = isDrillMode
          ? 'Impor data warga hanya tersedia pada mode operasi utama.'
          : 'Hanya koordinator yang dapat memeriksa impor CSV.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    if (csvContent.trim().isEmpty) {
      _lastError = 'Tempel teks CSV terlebih dahulu sebelum memeriksa data.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    _lastCsvCommit = null;
    notifyListeners();
    try {
      final result = await repository.previewCsvImport(
        csvContent: csvContent,
        mode: AppMode.operational,
      );
      switch (result) {
        case AppSuccess<CsvImportPreviewView>(data: final preview):
          _csvPreview = preview;
          return preview;
        case AppError<CsvImportPreviewView>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal memeriksa isi teks CSV.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// WBS 4.06: Commits previously validated CSV rows idempotently.
  Future<CsvImportCommitResult?> commitRosterCsv({
    required String csvContent,
    required String idempotencyKey,
  }) async {
    if (!canManageAggregateReporting) {
      _lastError =
          'Impor data warga hanya tersedia untuk koordinator pada mode operasi utama.';
      _lastFailureCode = 'FORBIDDEN';
      notifyListeners();
      return null;
    }
    final preview = _csvPreview;
    if (preview == null || !preview.canCommit) {
      _lastError =
          'Periksa CSV terlebih dahulu dan pastikan tidak ada baris tidak valid.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    try {
      final result = await repository.commitCsvImport(
        csvContent: csvContent,
        idempotencyKey: idempotencyKey,
        mode: AppMode.operational,
      );
      switch (result) {
        case AppSuccess<CsvImportCommitResult>(data: final commit):
          _lastCsvCommit = commit;
          _csvPreview = null;
          await repository.bootstrap(mode: activeAppMode);
          return commit;
        case AppError<CsvImportCommitResult>(failure: final failure):
          _lastError = failure.userMessage;
          _lastFailureCode = failure.code;
          return null;
      }
    } on AppFailure catch (failure) {
      _lastError = failure.userMessage;
      _lastFailureCode = failure.code;
      return null;
    } catch (_) {
      _lastError = 'Gagal menyimpan impor data CSV.';
      _lastFailureCode = 'UNEXPECTED';
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  final Map<(String?, AppMode), List<FamilyNameChangeRequest>>
  _familyNameRequests = {};
  final Map<(String?, AppMode, String?, String, String?, String?), String>
  _familyRequestIds = {};
  final Map<String, String> _roadReportPhotoPaths = <String, String>{};

  List<FamilyNameChangeRequest> get familyNameRequests =>
      List<FamilyNameChangeRequest>.unmodifiable(
        isPrivateScopeLocked
            ? const []
            : _familyNameRequests[(_session.accountId, activeAppMode)] ??
                  const <FamilyNameChangeRequest>[],
      );

  Future<List<FamilyNameChangeRequest>?> loadFamilyNameRequests({
    String? householdId,
  }) async {
    final source = repository;
    if (source is! FamilyRosterRepository || isPrivateScopeLocked) return null;
    final scope = (_session.accountId, activeAppMode);
    final result = await (source as FamilyRosterRepository).listFamilyRequests(
      householdId: householdId,
    );
    if (_disposed ||
        isPrivateScopeLocked ||
        scope != (_session.accountId, activeAppMode)) {
      return null;
    }
    final records = result.dataOrNull;
    if (householdId == null && records != null) {
      _familyNameRequests[scope] = records;
      notifyListeners();
    }
    return records;
  }

  Future<bool> reviewFamilyNameRequest(String requestId, bool accept) async {
    final source = repository;
    if (!canManageRoster || source is! FamilyRosterRepository) return false;
    return (await (source as FamilyRosterRepository).reviewFamilyRequest(
      requestId,
      accept,
    )).isSuccess;
  }

  String? roadReportPhotoPath(String reportId) =>
      _roadReportPhotoPaths[reportId];

  void attachRoadReportPhoto(String reportId, String filePath) {
    final trimmed = filePath.trim();
    if (reportId.trim().isEmpty || trimmed.isEmpty) return;
    _roadReportPhotoPaths[reportId] = trimmed;
    notifyListeners();
  }

  Future<AdminResult?> createSite({
    required String label,
    required SiteKind kind,
    required SiteStatus status,
    int? capacity,
    double? latitude,
    double? longitude,
    bool coordsVerified = false,
    bool publicVisible = true,
  }) async {
    final trimmed = label.trim();
    if (trimmed.isEmpty) {
      _lastError = 'Nama posko atau titik kumpul wajib diisi.';
      notifyListeners();
      return null;
    }
    if (!canManageOperation) {
      _lastError = 'Hanya Koordinator Desa yang dapat menambahkan posko baru.';
      notifyListeners();
      return null;
    }
    final kindWire = switch (kind) {
      SiteKind.shelter => 'SHELTER',
      SiteKind.assembly => 'ASSEMBLY',
      SiteKind.health => 'HEALTH',
      SiteKind.coordination => 'COORDINATION',
    };
    final stateWire = switch (status) {
      SiteStatus.open => 'open',
      SiteStatus.limited => 'limited',
      SiteStatus.closed => 'closed',
      SiteStatus.unknown => 'unknown',
    };
    return _runAdmin(
      action: 'CREATE_SITE',
      logicalKey: 'CREATE_SITE:${trimmed.toLowerCase()}:$kindWire',
      payload: <String, dynamic>{
        'kind': kindWire,
        'label': trimmed,
        'state': stateWire,
        if (capacity != null && capacity >= 0) 'capacity': capacity,
        if (latitude != null && longitude != null) 'latitude': latitude,
        if (latitude != null && longitude != null) 'longitude': longitude,
        'coords_verified':
            coordsVerified && latitude != null && longitude != null,
        'public_visible': publicVisible,
        'source': 'Pemetaan Koordinator Desa',
      },
      fallbackError: 'Gagal menambahkan posko baru.',
    );
  }

  Future<bool> submitFamilyNameChange({
    String? residentId,
    String? currentName,
    required String proposedName,
    String? ageBand,
    String? reason,
  }) async {
    final cleanName = proposedName.trim();
    if (cleanName.length < 2) {
      _lastError = 'Masukkan nama lengkap minimal 2 huruf.';
      _lastFailureCode = 'INVALID_INPUT';
      notifyListeners();
      return false;
    }
    final cleanCurrent = currentName?.trim();
    final cleanReason = reason?.trim();
    final identity = (
      _session.accountId,
      activeAppMode,
      residentId,
      cleanName,
      ageBand?.trim(),
      cleanReason,
    );
    final req = FamilyNameChangeRequest(
      id: _familyRequestIds.putIfAbsent(identity, _roadUuid.v4),
      residentId: residentId,
      currentName: cleanCurrent,
      proposedName: cleanName,
      ageBand: ageBand?.trim(),
      reason: cleanReason == null || cleanReason.isEmpty ? null : cleanReason,
      submittedAtUtc: DateTime.now().toUtc(),
      isAddNew: residentId == null,
    );
    final source = repository;
    if (!isAuthenticated ||
        isPrivateScopeLocked ||
        _session.role != UserRole.warga) {
      return false;
    }
    final scope = (_session.accountId, activeAppMode);
    final saved = source is FamilyRosterRepository
        ? (await (source as FamilyRosterRepository).createFamilyRequest(
            req,
          )).dataOrNull
        : isFixtureMode
        ? req
        : null;
    if (_disposed ||
        isPrivateScopeLocked ||
        scope != (_session.accountId, activeAppMode)) {
      return false;
    }
    if (saved == null) {
      _lastError = 'Pengajuan belum terkirim. Coba lagi saat tersambung.';
      notifyListeners();
      return false;
    }
    _familyNameRequests[scope] = [
      saved,
      ...?_familyNameRequests[scope]?.where((item) => item.id != saved.id),
    ];

    _lastError = null;
    _lastFailureCode = null;
    notifyListeners();
    return true;
  }

  void clearCsvPreview() {
    _csvPreview = null;
    _lastCsvCommit = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _roadGraphSub?.cancel();
    _roadReportsSub?.cancel();
    _communityRoadReportsSub?.cancel();
    _handoverSub?.cancel();
    _phaseSub?.cancel();
    _recoveryCasesSub?.cancel();
    _evaluationSub?.cancel();
    _reviewsSub?.cancel();
    _visitorsSub?.cancel();
    _followupsSub?.cancel();
    _contingencySub?.cancel();
    _outboxReceiptsSub?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    super.dispose();
  }
}
