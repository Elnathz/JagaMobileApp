import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import 'jaga_repository.dart';

class _QueuedFakeEvent {
  _QueuedFakeEvent({
    required this.accountId,
    required this.receipt,
    required this.mode,
    required this.subjectId,
    required this.cycleId,
    required this.reportVersionId,
    required this.operationId,
    required this.expectedVersion,
    required this.payload,
  });

  final String accountId;
  EventLocalReceipt receipt;
  final AppMode mode;
  final String subjectId;
  final String? cycleId;
  final String? reportVersionId;
  final String? operationId;
  final int? expectedVersion;
  final Map<String, dynamic> payload;
}

/// Deterministic, in-memory SIMULASI fixture repository for WBS 1.05.
///
/// NOTE: In-memory only (not restart-durable; Drift SQLite durability is WBS 1.07).
/// Strictly models v0.5 role/area/operation scope, lease locks, backend-aligned
/// task/whereabouts/ACK state machines, account-isolated outbox, and fail-closed
/// QR import until real Ed25519 verification lands in WBS 1.09 / 3.05.
class FakeJagaRepository implements JagaRepository {
  FakeJagaRepository({
    SessionState? initialSession,
    this.simulateOffline = false,
  }) : _session =
           initialSession ?? SessionState.guest(dataMode: DataMode.fixture) {
    _seedSyntheticFixture();
  }

  static const _uuid = Uuid();
  static const _communityId = '10000000-0000-4000-8000-000000000001';
  static const _rt1AreaId = '10000000-0000-4000-8000-0000000000a1';
  static const _rt2AreaId = '10000000-0000-4000-8000-0000000000a2';
  static const _wargaOwnHouseholdId = '10000000-0000-4000-8000-000000000508';
  static const _relawanAssignedHouseholdId =
      '10000000-0000-4000-8000-000000000508';
  static const _poskoGrantedSiteId = '10000000-0000-4000-8000-000000000301';
  static const _rt1VolunteerMembershipId =
      '10000000-0000-4000-8000-000000000016';
  static const _relawanMembershipId = '10000000-0000-4000-8000-000000000014';

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Strict unpadded base64url pattern matching `contracts/qr.schema.json`.
  static final RegExp _strictB64UrlNoPad = RegExp(r'^[A-Za-z0-9_-]+$');

  bool simulateOffline;
  SessionState _session;

  final _sessionCtrl = StreamController<SessionState>.broadcast();
  final _volcanoesCtrl = StreamController<List<VolcanoView>>.broadcast();
  final _reportCtrl = StreamController<ReportVersionView?>.broadcast();
  final _guidesCtrl = StreamController<List<GuideItemView>>.broadcast();
  final _sitesCtrl = StreamController<List<SiteView>>.broadcast();
  final _cycleCtrl = StreamController<CycleView?>.broadcast();
  final _opCtrl = StreamController<OperationView?>.broadcast();
  final _householdsCtrl = StreamController<List<HouseholdView>>.broadcast();
  final _residentsCtrl = StreamController<List<ResidentView>>.broadcast();
  final _tasksCtrl = StreamController<List<TaskView>>.broadcast();
  final _requestsCtrl = StreamController<List<HelpRequestView>>.broadcast();
  final _dashboardCtrl = StreamController<DashboardView>.broadcast();
  final _syncCtrl = StreamController<SyncView>.broadcast();
  final _inboxCtrl = StreamController<List<InboxItemView>>.broadcast();

  late List<VolcanoView> _volcanoes;
  ReportVersionView? _latestReport;
  late List<GuideItemView> _guides;
  late List<SiteView> _sites;
  CycleView? _activeCycle;
  OperationView? _activeOperation;
  late List<HouseholdView> _households;
  late List<ResidentView> _residents;
  late Set<String> _operationTargetResidentIds;
  late List<TaskView> _tasks;
  late List<HelpRequestView> _helpRequests;
  late List<InboxItemView> _inbox;

  final List<_QueuedFakeEvent> _outbox = <_QueuedFakeEvent>[];
  final Map<String, String> _qrEnvelopes = <String, String>{};
  final Map<String, AdminResult> _adminReceiptCache = <String, AdminResult>{};
  DateTime? _lastServerContactUtc;

  /// Test helper to simulate expired/revoked/clock-uncertain offline lease lock.
  void setLeaseStatusForTesting(LeaseStatus status) {
    if (!_session.isAuthenticated) return;
    _session = SessionState(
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
      leaseStatus: status,
      leaseExpiresAtUtc: _session.leaseExpiresAtUtc,
      capabilities: _session.capabilities,
    );
    _emitAll();
  }

  bool get _canReadPrivateScope =>
      _session.isAuthenticated && !_session.isPrivateScopeLocked;

  List<_QueuedFakeEvent> get _currentAccountOutbox => _session.accountId == null
      ? const <_QueuedFakeEvent>[]
      : _outbox.where((e) => e.accountId == _session.accountId).toList();

  static const _fixtureVillage = 'Desa Tanjungreka';
  static const _fixtureNames = [
    'Budi',
    'Sari',
    'Dimas',
    'Nisa',
    'Raka',
    'Lina',
    'Agus',
    'Maya',
    'Bayu',
    'Dewi',
    'Fajar',
    'Rani',
    'Ari',
    'Wulan',
    'Teguh',
    'Fitri',
    'Hadi',
    'Ratna',
    'Yoga',
    'Nanda',
    'Rizki',
    'Intan',
    'Bima',
    'Ayu',
  ];

  void _seedSyntheticFixture() {
    final now = DateTime.utc(2026, 12, 10, 6, 0, 0);
    _lastServerContactUtc = now;

    _volcanoes = <VolcanoView>[
      const VolcanoView(
        id: '10000000-0000-4000-8000-000000000021',
        sourceKey: 'SIM-VOLCANO-01',
        name: 'Gunung Merapi',
        dataMode: DataMode.fixture,
        coordsVerified: true,
        latitude: -7.5407,
        longitude: 110.4457,
      ),
    ];

    _latestReport = ReportVersionView(
      id: '10000000-0000-4000-8000-000000000031',
      volcanoId: '10000000-0000-4000-8000-000000000021',
      volcanoName: 'Gunung Merapi',
      versionSeq: 1,
      sourceLabel: 'SIMULASI. Bukan data resmi PVMBG.',
      freshness: FreshnessState.unavailable,
      dataMode: DataMode.fixture,
      title: 'Aktivitas Gunung Merapi',
      recommendationRaw:
          'Data contoh sintetis untuk uji aplikasi. Ikuti arahan resmi PVMBG/BPBD.',
    );

    _guides = <GuideItemView>[
      GuideItemView(
        id: '10000000-0000-4000-8000-000000000201',
        title: 'Panduan Kesiapsiagaan Erupsi',
        summary: 'Langkah dasar sebelum dan saat hujan abu.',
        body:
            'Siapkan tas siaga, masker, air minum, dan pantau kanal resmi PVMBG/BPBD.',
        sourceLabel: 'SIMULASI. Panduan contoh.',
        verifiedAtUtc: now,
        dataMode: DataMode.fixture,
      ),
    ];

    _sites = <SiteView>[
      SiteView(
        id: '10000000-0000-4000-8000-000000000301',
        name: 'Posko Balai Desa Tanjungreka',
        kind: SiteKind.shelter,
        status: SiteStatus.open,
        sourceLabel: 'SIMULASI. Lokasi fiktif.',
        dataMode: DataMode.fixture,
        latitude: -7.6100,
        longitude: 110.4300,
        coordsVerified: true,
        capacity: 60,
        observedOccupancy: 8,
        reviewedAtUtc: now,
      ),
      SiteView(
        id: '10000000-0000-4000-8000-000000000302',
        name: 'Titik Kumpul Lapangan Tanjungreka',
        kind: SiteKind.assembly,
        status: SiteStatus.open,
        sourceLabel: 'SIMULASI. Lokasi fiktif.',
        dataMode: DataMode.fixture,
        latitude: -7.5850,
        longitude: 110.4380,
        coordsVerified: true,
        capacity: null,
        observedOccupancy: 0,
        reviewedAtUtc: now,
      ),
    ];

    _activeCycle = CycleView(
      id: '10000000-0000-4000-8000-000000000041',
      communityId: _communityId,
      mode: AppMode.operational,
      reportVersionId: '10000000-0000-4000-8000-000000000031',
      status: 'OPEN',
      snapshotHouseholdCount: 12,
      confirmedHouseholdCount: 7,
      version: 1,
      openedAtUtc: now,
    );

    _activeOperation = OperationView(
      id: '10000000-0000-4000-8000-000000000401',
      communityId: _communityId,
      mode: AppMode.operational,
      volcanoId: '10000000-0000-4000-8000-000000000021',
      authorityRef: 'SIMULASI-OP-01',
      authoritySource: 'fixture',
      status: 'OPEN',
      targetPersonCount: 16,
      verifiedCount: 8,
      conflictCount: 0,
      version: 1,
      issuedAtUtc: now,
    );

    // 12 synthetic households across 2 RTs (6 per RT)
    _households = List<HouseholdView>.generate(12, (i) {
      final isRt1 = i < 6;
      final number = (i + 1).toString().padLeft(2, '0');
      return HouseholdView(
        id: '10000000-0000-4000-8000-0000000005$number',
        areaId: isRt1 ? _rt1AreaId : _rt2AreaId,
        areaLabel: isRt1
            ? 'RT 01, $_fixtureVillage'
            : 'RT 02, $_fixtureVillage',
        localCode: isRt1 ? 'RT01-HH$number' : 'RT02-HH$number',
        memberCount: 2,
        acknowledgedCurrentCycle: i < 7,
        hasPendingLocalAck: false,
        version: 1,
      );
    });

    // 24 synthetic residents (2 per household); first 16 are active operation targets.
    _residents = List<ResidentView>.generate(24, (i) {
      final hh = _households[i ~/ 2];
      final number = (i + 1).toString().padLeft(2, '0');
      final band = switch (i % 5) {
        0 => PriorityBand.urgentReview,
        1 => PriorityBand.assistancePriority,
        2 => PriorityBand.unassessed,
        3 => PriorityBand.followUp,
        _ => PriorityBand.routine,
      };
      return ResidentView(
        id: '10000000-0000-4000-8000-0000000006$number',
        householdId: hh.id,
        areaId: hh.areaId,
        areaLabel: hh.areaLabel,
        displayName: _fixtureNames[i],
        ageBand: i % 4 == 0 ? '60+' : '18-59',
        priorityBand: band,
        needCodes: band == PriorityBand.assistancePriority
            ? const <String>['mobility_support']
            : const <String>[],
        whereabouts: i < 8
            ? WhereaboutsStatus.verifiedShelter
            : WhereaboutsStatus.unknown,
        verifiedSiteId: i < 8 ? '10000000-0000-4000-8000-000000000301' : null,
        version: 1,
      );
    });
    _operationTargetResidentIds = _residents.take(16).map((r) => r.id).toSet();

    // Task 91 is in RT 02 (assigned to relawan); Task 92 is in RT 01 (not assigned to relawan).
    _tasks = <TaskView>[
      const TaskView(
        id: '10000000-0000-4000-8000-000000000091',
        kind: 'OUTREACH',
        subjectKind: 'household',
        subjectId: _relawanAssignedHouseholdId,
        subjectLabel: 'RT02-HH08',
        status: 'ASSIGNED',
        version: 1,
        assignedToMe: true,
      ),
      TaskView(
        id: '10000000-0000-4000-8000-000000000092',
        kind: 'ASSISTANCE',
        subjectKind: 'resident',
        subjectId: '10000000-0000-4000-8000-000000000602',
        subjectLabel: _fixtureNames[1],
        status: 'ASSIGNED',
        version: 1,
        assignedToMe: false,
      ),
    ];

    // Request 701 is in RT 01 (resident 602); Request 702 is in RT 02 (HH08 / assigned to relawan).
    _helpRequests = <HelpRequestView>[
      HelpRequestView(
        id: '10000000-0000-4000-8000-000000000701',
        subjectKind: 'resident',
        subjectId: '10000000-0000-4000-8000-000000000602',
        subjectLabel: _fixtureNames[1],
        category: 'mobility',
        status: 'OPEN',
        version: 1,
        isLocalPending: false,
      ),
      const HelpRequestView(
        id: '10000000-0000-4000-8000-000000000702',
        subjectKind: 'household',
        subjectId: _relawanAssignedHouseholdId,
        subjectLabel: 'RT02-HH08',
        category: 'information_access',
        status: 'OPEN',
        version: 1,
        isLocalPending: false,
      ),
    ];

    _inbox = <InboxItemView>[
      InboxItemView(
        id: 'report:10000000-0000-4000-8000-000000000031',
        kind: 'report_version',
        title: 'Versi Laporan Simulasi #1',
        body: 'Data simulasi tersedia. Membaca inbox bukan konfirmasi warga.',
        createdAtUtc: now,
        isRead: false,
      ),
    ];
  }

  String? _areaIdForSubject(String subjectKind, String subjectId) {
    if (subjectKind == 'household') {
      return _households
          .where((h) => h.id == subjectId)
          .map((h) => h.areaId)
          .firstOrNull;
    }
    if (subjectKind == 'resident') {
      return _residents
          .where((r) => r.id == subjectId)
          .map((r) => r.areaId)
          .firstOrNull;
    }
    return null;
  }

  List<HouseholdView> _scopedHouseholds() {
    if (!_canReadPrivateScope) return const <HouseholdView>[];
    return switch (_session.role) {
      UserRole.guest || UserRole.petugasPosko => const <HouseholdView>[],
      UserRole.warga =>
        _households
            .where((h) => h.id == _wargaOwnHouseholdId)
            .toList(growable: false),
      UserRole.relawan =>
        _households
            .where((h) => h.id == _relawanAssignedHouseholdId)
            .toList(growable: false),
      UserRole.koordinatorRt =>
        _households
            .where((h) => h.areaId == _session.areaId)
            .toList(growable: false),
      UserRole.koordinatorDesa => List<HouseholdView>.unmodifiable(_households),
    };
  }

  List<ResidentView> _scopedResidents() {
    if (!_canReadPrivateScope) return const <ResidentView>[];
    return switch (_session.role) {
      UserRole.guest => const <ResidentView>[],
      UserRole.warga =>
        _residents
            .where((r) => r.householdId == _wargaOwnHouseholdId)
            .toList(growable: false),
      UserRole.relawan =>
        _residents
            .where((r) => r.householdId == _relawanAssignedHouseholdId)
            .toList(growable: false),
      UserRole.petugasPosko =>
        _residents
            .where((r) => _operationTargetResidentIds.contains(r.id))
            .toList(growable: false),
      UserRole.koordinatorRt =>
        _residents
            .where((r) => r.areaId == _session.areaId)
            .toList(growable: false),
      UserRole.koordinatorDesa => List<ResidentView>.unmodifiable(_residents),
    };
  }

  List<TaskView> _scopedTasks(TaskFilter filter) {
    if (!_canReadPrivateScope) return const <TaskView>[];
    if (_session.role == UserRole.warga ||
        _session.role == UserRole.petugasPosko) {
      return const <TaskView>[];
    }
    return _tasks
        .where((t) {
          if (_session.role == UserRole.relawan && !t.assignedToMe) {
            return false;
          }
          if (_session.role == UserRole.koordinatorRt) {
            final taskArea = _areaIdForSubject(t.subjectKind, t.subjectId);
            if (taskArea != _session.areaId) return false;
          }
          if (filter.onlyAssignedToMe && !t.assignedToMe) return false;
          if (filter.status != null && t.status != filter.status) return false;
          return true;
        })
        .toList(growable: false);
  }

  List<HelpRequestView> _scopedHelpRequests() {
    if (!_canReadPrivateScope) return const <HelpRequestView>[];
    return switch (_session.role) {
      UserRole.guest || UserRole.petugasPosko => const <HelpRequestView>[],
      UserRole.warga => () {
        final ownResidentIds = _scopedResidents().map((r) => r.id).toSet();
        return _helpRequests
            .where(
              (r) =>
                  r.subjectId == _wargaOwnHouseholdId ||
                  ownResidentIds.contains(r.subjectId),
            )
            .toList(growable: false);
      }(),
      UserRole.relawan => () {
        final assignedSubjects = _tasks
            .where((t) => t.assignedToMe)
            .map((t) => t.subjectId)
            .toSet();
        return _helpRequests
            .where((r) => assignedSubjects.contains(r.subjectId))
            .toList(growable: false);
      }(),
      UserRole.koordinatorRt =>
        _helpRequests
            .where(
              (r) =>
                  _areaIdForSubject(r.subjectKind, r.subjectId) ==
                  _session.areaId,
            )
            .toList(growable: false),
      UserRole.koordinatorDesa => List<HelpRequestView>.unmodifiable(
        _helpRequests,
      ),
    };
  }

  DashboardView _buildDashboard() {
    if (!_canReadPrivateScope) {
      return DashboardView(
        dataMode: DataMode.fixture,
        appMode: _session.appMode,
        snapshotHouseholds: 0,
        confirmedHouseholds: 0,
        openHelpRequests: 0,
        activeTasks: 0,
        operationTargetPersons: 0,
        verifiedArrivals: 0,
        unresolvedConflicts: 0,
        localPendingEvents: 0,
      );
    }

    final pendingCount = _currentAccountOutbox
        .where(
          (e) =>
              e.receipt.status == OutboxStatus.pending ||
              e.receipt.status == OutboxStatus.relayed,
        )
        .length;
    final scopedHh = _scopedHouseholds();
    return DashboardView(
      dataMode: DataMode.fixture,
      appMode: _session.appMode,
      snapshotHouseholds: _session.role == UserRole.koordinatorDesa
          ? (_activeCycle?.snapshotHouseholdCount ?? 0)
          : scopedHh.length,
      confirmedHouseholds: _session.role == UserRole.koordinatorDesa
          ? (_activeCycle?.confirmedHouseholdCount ?? 0)
          : scopedHh.where((h) => h.acknowledgedCurrentCycle).length,
      openHelpRequests: _scopedHelpRequests()
          .where(
            (r) =>
                !r.isLocalPending &&
                r.status != 'RESOLVED' &&
                r.status != 'CANCELLED',
          )
          .length,
      activeTasks: _scopedTasks(const TaskFilter(onlyAssignedToMe: false))
          .where((t) => t.status == 'ASSIGNED' || t.status == 'IN_PROGRESS')
          .length,
      operationTargetPersons: _activeOperation?.targetPersonCount ?? 0,
      verifiedArrivals: _activeOperation?.verifiedCount ?? 0,
      unresolvedConflicts: _activeOperation?.conflictCount ?? 0,
      localPendingEvents: pendingCount,
      asOfUtc: _lastServerContactUtc,
    );
  }

  SyncView _buildSyncView({bool isSyncing = false, String? lastError}) {
    if (!_session.isAuthenticated) {
      return const SyncView(
        isSyncing: false,
        sseConnected: false,
        pendingCount: 0,
        relayedCount: 0,
        conflictCount: 0,
        rejectedCount: 0,
        reviewRequiredCount: 0,
      );
    }
    final ownOutbox = _currentAccountOutbox;
    return SyncView(
      isSyncing: isSyncing,
      sseConnected: !simulateOffline && _canReadPrivateScope,
      pendingCount: ownOutbox
          .where((e) => e.receipt.status == OutboxStatus.pending)
          .length,
      relayedCount: ownOutbox
          .where((e) => e.receipt.status == OutboxStatus.relayed)
          .length,
      conflictCount: ownOutbox
          .where((e) => e.receipt.status == OutboxStatus.conflict)
          .length,
      rejectedCount: ownOutbox
          .where((e) => e.receipt.status == OutboxStatus.rejected)
          .length,
      reviewRequiredCount: ownOutbox
          .where((e) => e.receipt.status == OutboxStatus.reviewRequired)
          .length,
      lastServerContactUtc: _lastServerContactUtc,
      lastErrorMessage: lastError,
    );
  }

  void _emitAll() {
    if (_sessionCtrl.isClosed) return;
    _sessionCtrl.add(_session);
    _volcanoesCtrl.add(List<VolcanoView>.unmodifiable(_volcanoes));
    _reportCtrl.add(_latestReport);
    _guidesCtrl.add(List<GuideItemView>.unmodifiable(_guides));
    _sitesCtrl.add(List<SiteView>.unmodifiable(_sites));
    _cycleCtrl.add(_canReadPrivateScope ? _activeCycle : null);
    _opCtrl.add(_canReadPrivateScope ? _activeOperation : null);
    _householdsCtrl.add(_scopedHouseholds());
    _residentsCtrl.add(_scopedResidents());
    _tasksCtrl.add(_scopedTasks(const TaskFilter(onlyAssignedToMe: false)));
    _requestsCtrl.add(_scopedHelpRequests());
    _dashboardCtrl.add(_buildDashboard());
    _syncCtrl.add(_buildSyncView());
    _inboxCtrl.add(
      _canReadPrivateScope
          ? List<InboxItemView>.unmodifiable(_inbox)
          : const <InboxItemView>[],
    );
  }

  void _assertCanMutateLocally({
    Set<UserRole>? allowedRoles,
    String? capability,
  }) {
    if (_session.isGuest) {
      throw AppFailure.forbidden(
        code: 'GUEST_READ_ONLY',
        userMessage: 'Mode tamu hanya dapat membaca informasi publik.',
      );
    }
    if (_session.isPrivateScopeLocked) {
      throw AppFailure.forbidden(
        code: 'LEASE_LOCKED',
        userMessage:
            'Akses offline terkunci karena lease kedaluwarsa atau jam perangkat tidak tepercaya.',
      );
    }
    if (allowedRoles != null && !allowedRoles.contains(_session.role)) {
      throw AppFailure.forbidden(
        code: 'ROLE_FORBIDDEN',
        userMessage: 'Peran ini tidak memiliki izin untuk tindakan tersebut.',
      );
    }
    if (capability != null && !_session.capabilities.contains(capability)) {
      throw AppFailure.forbidden(
        code: 'CAPABILITY_REQUIRED',
        userMessage: 'Izin khusus ($capability) diperlukan untuk tindakan ini.',
      );
    }
  }

  Stream<T> _seeded<T>(T Function() current, Stream<T> updates) async* {
    yield current();
    yield* updates;
  }

  @override
  Stream<SessionState> watchSession() =>
      _seeded(() => _session, _sessionCtrl.stream);

  @override
  Stream<List<VolcanoView>> watchPublicVolcanoes() =>
      _seeded(() => List.unmodifiable(_volcanoes), _volcanoesCtrl.stream);

  @override
  Stream<ReportVersionView?> watchLatestReport() =>
      _seeded(() => _latestReport, _reportCtrl.stream);

  @override
  Stream<List<ReportVersionView>> watchCurrentReports() => _seeded(
    () {
      final report = _latestReport;
      return report == null
          ? const <ReportVersionView>[]
          : <ReportVersionView>[report];
    },
    _reportCtrl.stream.map(
      (report) => report == null
          ? const <ReportVersionView>[]
          : <ReportVersionView>[report],
    ),
  );

  @override
  Stream<ReportVersionView?> watchCurrentReportFor(String volcanoId) => _seeded(
    () => _latestReport?.volcanoId == volcanoId ? _latestReport : null,
    _reportCtrl.stream.map(
      (report) => report?.volcanoId == volcanoId ? report : null,
    ),
  );

  @override
  Stream<List<GuideItemView>> watchPublicGuides() =>
      _seeded(() => List.unmodifiable(_guides), _guidesCtrl.stream);

  @override
  Stream<List<SiteView>> watchPublicSites() =>
      _seeded(() => List.unmodifiable(_sites), _sitesCtrl.stream);

  @override
  Stream<CycleView?> watchActiveCycle() => _seeded(
    () => _canReadPrivateScope ? _activeCycle : null,
    _cycleCtrl.stream,
  );

  @override
  Stream<OperationView?> watchActiveOperation() => _seeded(
    () => _canReadPrivateScope ? _activeOperation : null,
    _opCtrl.stream,
  );

  @override
  Stream<List<HouseholdView>> watchHouseholds() =>
      _seeded(_scopedHouseholds, _householdsCtrl.stream);

  @override
  Stream<List<ResidentView>> watchResidents() =>
      _seeded(_scopedResidents, _residentsCtrl.stream);

  @override
  Stream<List<TaskView>> watchTasks(TaskFilter filter) => _seeded(
    () => _scopedTasks(filter),
    _tasksCtrl.stream.map((_) => _scopedTasks(filter)),
  );

  @override
  Stream<List<HelpRequestView>> watchHelpRequests() =>
      _seeded(_scopedHelpRequests, _requestsCtrl.stream);

  @override
  Stream<DashboardView> watchDashboard() =>
      _seeded(_buildDashboard, _dashboardCtrl.stream);

  @override
  Stream<SyncView> watchSync() => _seeded(_buildSyncView, _syncCtrl.stream);

  @override
  Stream<List<InboxItemView>> watchInbox() => _seeded(
    () => _canReadPrivateScope
        ? List<InboxItemView>.unmodifiable(_inbox)
        : const <InboxItemView>[],
    _inboxCtrl.stream,
  );

  @override
  Future<AppResult<SessionState>> login({
    required String username,
    required String password,
    required String deviceLabel,
  }) => guardIo(() async {
    if (simulateOffline) {
      throw AppFailure.offline(
        message:
            'Login membutuhkan koneksi internet. Mode tamu tetap tersedia.',
      );
    }
    final normalized = username.trim().toLowerCase();
    if (normalized.isEmpty || password.length < 12) {
      throw AppFailure.unauthorized();
    }

    // Only backend-normative VALID_CAPABILITIES are used here.
    final (accountId, role, areaId, capabilities) = switch (normalized) {
      'koor_desa' => (
        '10000000-0000-4000-8000-000000000011',
        UserRole.koordinatorDesa,
        null,
        <String>{
          'manage_operation',
          'manage_roster',
          'manage_sites',
          'issue_grants',
          'review_conflict',
          'verify_whereabouts',
          'contingency_record',
          'review_priority',
        },
      ),
      'koor_rt' => (
        '10000000-0000-4000-8000-000000000012',
        UserRole.koordinatorRt,
        _rt1AreaId,
        <String>{'manage_roster', 'review_conflict', 'contingency_record'},
      ),
      'posko' => (
        '10000000-0000-4000-8000-000000000013',
        UserRole.petugasPosko,
        null,
        <String>{'verify_whereabouts', 'contingency_record'},
      ),
      'relawan' => (
        '10000000-0000-4000-8000-000000000014',
        UserRole.relawan,
        _rt2AreaId,
        <String>{},
      ),
      'warga' => (
        '10000000-0000-4000-8000-000000000015',
        UserRole.warga,
        _rt2AreaId,
        <String>{},
      ),
      _ => throw AppFailure.unauthorized(),
    };

    final now = DateTime.now().toUtc();
    _session = SessionState(
      role: role,
      dataMode: DataMode.fixture,
      appMode: AppMode.operational,
      accountId: accountId,
      membershipId: accountId,
      communityId: _communityId,
      communityLabel: _fixtureVillage,
      areaId: areaId,
      deviceId: '10000000-0000-4000-8000-000000000061',
      keyId: '10000000-0000-4000-8000-000000000071',
      leaseId: '10000000-0000-4000-8000-000000000081',
      scopeEpoch: 1,
      leaseStatus: LeaseStatus.active,
      leaseExpiresAtUtc: now.add(const Duration(hours: 72)),
      capabilities: capabilities,
    );
    _lastServerContactUtc = now;
    _emitAll();
    return _session;
  });

  @override
  Future<AppResult<void>> logout({
    bool discardPendingConfirmed = false,
  }) => guardIo(() async {
    final hasPending = _currentAccountOutbox.any(
      (e) =>
          e.receipt.status == OutboxStatus.pending ||
          e.receipt.status == OutboxStatus.relayed,
    );
    if (hasPending && !discardPendingConfirmed) {
      throw AppFailure.conflict(
        code: 'PENDING_OUTBOX_EXISTS',
        userMessage:
            'Masih ada catatan lokal yang belum tersinkron. Sinkronkan atau ekspor QR dulu sebelum keluar.',
      );
    }
    _session = SessionState.guest(dataMode: DataMode.fixture);
    _emitAll();
  });

  @override
  Future<AppResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) => guardIo(() async {
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Ganti kata sandi memerlukan koneksi internet.',
      );
    }
    if (!_session.isAuthenticated) throw AppFailure.unauthorized();
    if (newPassword.length < 12 || newPassword == currentPassword) {
      throw AppFailure.validation(
        code: 'INVALID_NEW_PASSWORD',
        userMessage:
            'Kata sandi baru minimal 12 karakter dan harus berbeda dari sandi sementara.',
      );
    }
    _session = SessionState(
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
      mustChangePassword: false,
      leaseStatus: _session.leaseStatus,
      leaseExpiresAtUtc: _session.leaseExpiresAtUtc,
      capabilities: _session.capabilities,
    );
    _emitAll();
  });

  @override
  Future<AppResult<BootstrapSnapshot>> bootstrap() => guardIo(() async {
    if (simulateOffline) throw AppFailure.offline();
    final now = DateTime.now().toUtc();
    _lastServerContactUtc = now;
    _emitAll();
    return BootstrapSnapshot(
      session: _session,
      cursor: 'fixture-cursor-1',
      serverTimeUtc: now,
      dataMode: DataMode.fixture,
    );
  });

  /// Builds a schema-aligned 18-field JAGA2 body (matching `contracts/events.schema.json`)
  /// and queues it under the current account's isolated outbox.
  EventLocalReceipt _recordFakeEvent({
    required Jaga2EventType type,
    required AppMode mode,
    required SubjectKind subjectKind,
    required String subjectId,
    required Map<String, dynamic> payload,
    String? cycleId,
    String? reportVersionId,
    String? operationId,
    String? journalId,
    int? expectedVersion,
  }) {
    final eventId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final occurredAtIso = '${now.toIso8601String().split('.').first}Z';
    final accountId = _session.accountId!;

    // Exact 18 top-level keys required by `contracts/events.schema.json`.
    final canonicalBody = <String, dynamic>{
      'actor_id': accountId,
      'community_id': _session.communityId ?? _communityId,
      'cycle_id': cycleId,
      'device_id': _session.deviceId,
      'event_id': eventId,
      'expected_version': expectedVersion,
      'journal_id': journalId,
      'key_id': _session.keyId,
      'lease_id': _session.leaseId,
      'mode': mode.wireName,
      'occurred_at': occurredAtIso,
      'operation_id': operationId,
      'payload': payload,
      'report_version_id': reportVersionId,
      'schema_version': 2,
      'subject_id': subjectId,
      'subject_kind': subjectKind.wireName,
      'type': type.wireName,
    };

    final bodyBytes = utf8.encode(jsonEncode(canonicalBody));
    final digest = sha256.convert(bodyBytes).toString();
    final receipt = EventLocalReceipt(
      eventId: eventId,
      type: type,
      status: OutboxStatus.pending,
      savedAtUtc: now,
      bodySha256Hex: digest,
    );
    _outbox.add(
      _QueuedFakeEvent(
        accountId: accountId,
        receipt: receipt,
        mode: mode,
        subjectId: subjectId,
        cycleId: cycleId,
        reportVersionId: reportVersionId,
        operationId: operationId,
        expectedVersion: expectedVersion,
        payload: payload,
      ),
    );
    final bodyB64 = base64Url.encode(bodyBytes).replaceAll('=', '');
    // Non-cryptographic 64-byte placeholder for fixture preview only;
    // real Ed25519 signing/verification lands in WBS 1.09 / 3.05.
    final fakeSigB64 = base64Url
        .encode(List<int>.filled(64, 0))
        .replaceAll('=', '');
    _qrEnvelopes[eventId] = 'JAGA2:$bodyB64.$fakeSigB64';
    _emitAll();
    return receipt;
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    final scopedIds = _scopedHouseholds().map((h) => h.id).toSet();
    if (!scopedIds.contains(command.householdId)) {
      throw AppFailure.notFound();
    }
    final receipt = _recordFakeEvent(
      type: Jaga2EventType.ackReceived,
      mode: command.mode,
      subjectKind: SubjectKind.household,
      subjectId: command.householdId,
      cycleId: command.cycleId,
      reportVersionId: command.reportVersionId,
      payload: <String, dynamic>{
        'channel': command.channel,
        'confirmation_method': command.confirmationMethod,
        'task_id': command.taskId,
      },
    );
    final matchesActiveCycle =
        _activeCycle != null &&
        command.mode == _activeCycle!.mode &&
        command.cycleId == _activeCycle!.id &&
        command.reportVersionId == _activeCycle!.reportVersionId;
    if (matchesActiveCycle) {
      _households = _households
          .map(
            (h) => h.id == command.householdId
                ? HouseholdView(
                    id: h.id,
                    areaId: h.areaId,
                    areaLabel: h.areaLabel,
                    localCode: h.localCode,
                    memberCount: h.memberCount,
                    acknowledgedCurrentCycle: h.acknowledgedCurrentCycle,
                    hasPendingLocalAck: true,
                    version: h.version,
                  )
                : h,
          )
          .toList();
      _emitAll();
    }
    return receipt;
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueHelpRequest(
    HelpRequestCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    final validSubject = command.subjectKind == SubjectKind.household
        ? _scopedHouseholds().any((h) => h.id == command.subjectId)
        : _scopedResidents().any((r) => r.id == command.subjectId);
    if (!validSubject) throw AppFailure.notFound();

    final requestId = _uuid.v4();
    final receipt = _recordFakeEvent(
      type: Jaga2EventType.helpRequested,
      mode: command.mode,
      subjectKind: SubjectKind.request,
      subjectId: requestId,
      cycleId: command.cycleId,
      operationId: command.operationId,
      payload: <String, dynamic>{
        'category': command.category,
        'subject_ref_id': command.subjectId,
      },
    );
    // Strict operational vs drill isolation (FR24): never add drill pending overlay to operational list.
    if (command.mode == _session.appMode) {
      _helpRequests = <HelpRequestView>[
        ..._helpRequests,
        HelpRequestView(
          id: requestId,
          subjectKind: command.subjectKind.wireName,
          subjectId: command.subjectId,
          subjectLabel: command.subjectId,
          category: command.category,
          status: 'PENDING_LOCAL',
          version: 1,
          isLocalPending: true,
        ),
      ];
      _emitAll();
    }
    return receipt;
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskStart(
    TaskStartCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.relawan,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    final task = _scopedTasks(
      const TaskFilter(onlyAssignedToMe: false),
    ).where((t) => t.id == command.taskId).firstOrNull;
    if (task == null) throw AppFailure.notFound();

    final receipt = _recordFakeEvent(
      type: Jaga2EventType.taskStarted,
      mode: command.mode,
      subjectKind: SubjectKind.task,
      subjectId: command.taskId,
      expectedVersion: command.expectedVersion,
      payload: const <String, dynamic>{},
    );
    if (command.mode == _session.appMode) _markTaskPending(task);
    return receipt;
  });

  void _markTaskPending(TaskView task) {
    final index = _tasks.indexWhere((entry) => entry.id == task.id);
    _tasks[index] = TaskView(
      id: task.id,
      kind: task.kind,
      subjectKind: task.subjectKind,
      subjectId: task.subjectId,
      subjectLabel: task.subjectLabel,
      status: task.status,
      version: task.version,
      requestId: task.requestId,
      assignedToMe: task.assignedToMe,
      hasPendingLocalUpdate: true,
    );
    _emitAll();
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.relawan,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    final task = _scopedTasks(
      const TaskFilter(onlyAssignedToMe: false),
    ).where((t) => t.id == command.taskId).firstOrNull;
    if (task == null) throw AppFailure.notFound();

    final hasPendingTaskEvent = _currentAccountOutbox.any(
      (entry) =>
          entry.mode == command.mode &&
          entry.subjectId == command.taskId &&
          (entry.receipt.type == Jaga2EventType.taskStarted ||
              entry.receipt.type == Jaga2EventType.taskOutcome) &&
          (entry.receipt.status == OutboxStatus.pending ||
              entry.receipt.status == OutboxStatus.relayed),
    );
    // Other modes stay isolated and are staged for review by fixture sync.
    if (command.mode == _session.appMode &&
        (task.status != 'IN_PROGRESS' ||
            task.version != command.expectedVersion ||
            hasPendingTaskEvent)) {
      throw AppFailure.conflict(
        code: 'TASK_NOT_READY',
        userMessage: 'Tugas belum bisa diperbarui. Sinkronkan dulu.',
      );
    }
    final receipt = _recordFakeEvent(
      type: Jaga2EventType.taskOutcome,
      mode: command.mode,
      subjectKind: SubjectKind.task,
      subjectId: command.taskId,
      expectedVersion: command.expectedVersion,
      payload: <String, dynamic>{'outcome': command.outcomeCode},
    );
    if (command.mode == _session.appMode) _markTaskPending(task);
    return receipt;
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsReport(
    WhereaboutsReportCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    if (!_scopedResidents().any((r) => r.id == command.residentId)) {
      throw AppFailure.notFound();
    }
    return _recordFakeEvent(
      type: Jaga2EventType.whereaboutsReported,
      mode: command.mode,
      subjectKind: SubjectKind.resident,
      subjectId: command.residentId,
      operationId: command.operationId,
      payload: <String, dynamic>{
        'report_method': command.reportMethod,
        'site_id': command.siteId,
        'status': command.statusCode,
      },
    );
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsVerification(
    WhereaboutsVerifyCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(capability: 'verify_whereabouts');
    if (!_scopedResidents().any((r) => r.id == command.residentId)) {
      throw AppFailure.notFound();
    }
    return _recordFakeEvent(
      type: Jaga2EventType.whereaboutsVerified,
      mode: command.mode,
      subjectKind: SubjectKind.resident,
      subjectId: command.residentId,
      operationId: command.operationId,
      expectedVersion: command.expectedVersion,
      payload: <String, dynamic>{
        'evidence_ref': command.evidenceRef,
        'method': command.methodCode,
        'site_id': command.siteId,
        'verified_kind': command.verifiedKind,
      },
    );
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueContingencyObservation(
    ContingencyObservationCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(capability: 'contingency_record');
    return _recordFakeEvent(
      type: Jaga2EventType.contingencyObserved,
      mode: command.mode,
      subjectKind: command.subjectKind,
      subjectId: command.subjectId,
      journalId: command.journalId,
      payload: <String, dynamic>{
        'authority_ref': command.authorityRef,
        'kind': command.observedStatusCode,
        'site_id': command.siteId,
      },
    );
  });

  @override
  bool get supportsOnlineAdmin => true;

  @override
  bool get supportsTaskReassignment => true;

  @override
  List<VolunteerCandidateView> volunteerCandidates() {
    if (!_session.isAuthenticated ||
        _session.isPrivateScopeLocked ||
        !_session.capabilities.contains('manage_roster')) {
      return const <VolunteerCandidateView>[];
    }
    return <VolunteerCandidateView>[
      if (_session.areaId == null || _session.areaId == _rt1AreaId)
        const VolunteerCandidateView(
          membershipId: _rt1VolunteerMembershipId,
          displayLabel: 'Relawan Lapangan RT 01',
          areaLabel: 'RT 01, Desa Tanjungreka',
          areaId: _rt1AreaId,
        ),
      if (_session.areaId == null || _session.areaId == _rt2AreaId)
        const VolunteerCandidateView(
          membershipId: _relawanMembershipId,
          displayLabel: 'Relawan Lapangan RT 02',
          areaLabel: 'RT 02, Desa Tanjungreka',
          areaId: _rt2AreaId,
        ),
    ];
  }

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) => guardIo(
    () async {
      final requiredCapability = switch (command.action) {
        'OPEN_CYCLE' ||
        'CLOSE_CYCLE' ||
        'SUPERSEDE_CYCLE' ||
        'OPEN_OPERATION' ||
        'CLOSE_OPERATION' ||
        'AMEND_TARGETS' => 'manage_operation',
        'MANAGE_ROSTER' ||
        'ASSIGN_TASK' ||
        'REASSIGN_TASK' ||
        'RESOLVE_REQUEST' ||
        'REVIEW_TASK' => 'manage_roster',
        _ => null,
      };
      if (requiredCapability == null) {
        throw AppFailure.validation(
          code: 'UNSUPPORTED_ADMIN_ACTION',
          userMessage: 'Aksi administratif belum didukung pada mode simulasi.',
        );
      }
      _assertCanMutateLocally(capability: requiredCapability);
      if (simulateOffline) {
        throw AppFailure.offline(
          message: 'Tindakan administratif hanya dapat dilakukan saat online.',
        );
      }

      final cacheKey = '${command.action}:${command.idempotencyKey}';
      final cached = _adminReceiptCache[cacheKey];
      if (cached != null) return cached;

      late final AdminResult result;
      switch (command.action) {
        case 'ASSIGN_TASK':
          result = _handleAssignTaskAdmin(command);
        case 'REASSIGN_TASK':
          result = _handleReassignTaskAdmin(command);
        case 'RESOLVE_REQUEST':
          result = _handleResolveRequestAdmin(command);
        case 'REVIEW_TASK':
          result = _handleReviewTaskAdmin(command);
        default:
          result = AdminResult(
            resourceId: _uuid.v4(),
            version: (command.expectedVersion ?? 0) + 1,
            requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
          );
      }
      _adminReceiptCache[cacheKey] = result;
      _emitAll();
      return result;
    },
  );

  AdminResult _handleAssignTaskAdmin(AdminCommand command) {
    final p = command.payload;
    if (p.containsKey('subject_id') ||
        p.containsKey('subject_label') ||
        p.containsKey('task_id') ||
        p.containsKey('reason')) {
      throw AppFailure.validation(
        code: 'INVALID_TASK_CONTRACT',
        userMessage:
            'Payload penugasan harus mengikuti kontrak CreateTaskRequest.',
      );
    }
    final kind = (p['kind'] as String? ?? '').trim().toUpperCase();
    if (!const {'ASSISTANCE', 'OUTREACH', 'EVAC_SUPPORT'}.contains(kind)) {
      throw AppFailure.validation(
        code: 'INVALID_TASK_KIND',
        userMessage:
            'Jenis tugas harus pendampingan, kunjungan, atau dukungan evakuasi.',
      );
    }
    final requestId = (p['request_id'] as String?)?.trim();
    if (kind == 'ASSISTANCE' && (requestId == null || requestId.isEmpty)) {
      throw AppFailure.validation(
        code: 'REQUEST_ID_REQUIRED',
        userMessage: 'Penugasan bantuan wajib terhubung ke permintaan bantuan.',
      );
    }
    if (kind != 'ASSISTANCE' && requestId != null && requestId.isNotEmpty) {
      throw AppFailure.validation(
        code: 'UNEXPECTED_REQUEST_ID',
        userMessage:
            'Penugasan kunjungan proaktif tidak memakai permintaan bantuan.',
      );
    }
    final assigneeId = (p['assignee_membership_id'] as String?)?.trim() ?? '';
    if (assigneeId.isEmpty || !_uuidRegex.hasMatch(assigneeId)) {
      throw AppFailure.validation(
        code: 'ASSIGNEE_UUID_REQUIRED',
        userMessage: 'ID keanggotaan relawan harus berupa UUID yang sah.',
      );
    }
    final subjectKind = (p['subject_kind'] as String? ?? '')
        .trim()
        .toLowerCase();
    final householdId = (p['household_id'] as String?)?.trim();
    final residentId = (p['resident_id'] as String?)?.trim();
    late final String subjectId;
    late final String subjectLabel;
    if (subjectKind == 'household') {
      if (householdId == null ||
          householdId.isEmpty ||
          (residentId != null && residentId.isNotEmpty)) {
        throw AppFailure.validation(
          code: 'INVALID_SUBJECT',
          userMessage: 'Subjek keluarga wajib menyertakan household_id saja.',
        );
      }
      final hh = _scopedHouseholds()
          .where((h) => h.id == householdId)
          .firstOrNull;
      if (hh == null) {
        throw AppFailure.validation(
          code: 'NOT_FOUND',
          userMessage: 'Keluarga tujuan tidak ditemukan dalam cakupan.',
        );
      }
      subjectId = hh.id;
      subjectLabel = hh.localCode;
    } else if (subjectKind == 'resident') {
      if (residentId == null ||
          residentId.isEmpty ||
          (householdId != null && householdId.isNotEmpty)) {
        throw AppFailure.validation(
          code: 'INVALID_SUBJECT',
          userMessage: 'Subjek individu wajib menyertakan resident_id saja.',
        );
      }
      final res = _scopedResidents()
          .where((r) => r.id == residentId)
          .firstOrNull;
      if (res == null) {
        throw AppFailure.validation(
          code: 'NOT_FOUND',
          userMessage: 'Warga tujuan tidak ditemukan dalam cakupan.',
        );
      }
      subjectId = res.id;
      subjectLabel = res.displayName;
    } else {
      throw AppFailure.validation(
        code: 'INVALID_SUBJECT',
        userMessage: 'Subjek penugasan tidak valid.',
      );
    }

    if (requestId != null && requestId.isNotEmpty) {
      final rIdx = _helpRequests.indexWhere((r) => r.id == requestId);
      if (rIdx == -1) {
        throw AppFailure.validation(
          code: 'NOT_FOUND',
          userMessage: 'Permintaan bantuan tidak ditemukan.',
        );
      }
      final req = _helpRequests[rIdx];
      if (_session.role == UserRole.koordinatorRt &&
          _areaIdForSubject(req.subjectKind, req.subjectId) !=
              _session.areaId) {
        throw AppFailure.forbidden(
          code: 'OUT_OF_SCOPE',
          userMessage:
              'Tidak berwenang menugaskan permintaan bantuan dari wilayah RT lain.',
        );
      }
      if (req.subjectKind != subjectKind || req.subjectId != subjectId) {
        throw AppFailure.validation(
          code: 'SUBJECT_MISMATCH',
          userMessage:
              'Target penugasan harus sama dengan subjek permintaan bantuan terkait.',
        );
      }
      if (command.expectedVersion != null &&
          req.version != command.expectedVersion) {
        throw const AppFailure(
          kind: AppFailureKind.conflict,
          code: 'VERSION_CONFLICT',
          userMessage: 'Status permintaan telah berubah.',
        );
      }
      if (req.status == 'RESOLVED' || req.status == 'CANCELLED') {
        throw AppFailure.validation(
          code: 'REQUEST_CLOSED',
          userMessage: 'Permintaan bantuan sudah ditutup.',
        );
      }
      _helpRequests[rIdx] = HelpRequestView(
        id: req.id,
        subjectKind: req.subjectKind,
        subjectId: req.subjectId,
        subjectLabel: req.subjectLabel,
        category: req.category,
        status: 'ASSIGNED',
        version: req.version + 1,
        isLocalPending: false,
      );
    }

    final newId = _uuid.v4();
    _tasks.insert(
      0,
      TaskView(
        id: newId,
        kind: kind,
        subjectKind: subjectKind,
        subjectId: subjectId,
        subjectLabel: subjectLabel,
        status: 'ASSIGNED',
        version: 1,
        requestId: requestId?.isNotEmpty == true ? requestId : null,
        assignedToMe: assigneeId == _relawanMembershipId,
      ),
    );
    return AdminResult(
      resourceId: newId,
      version: 1,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleReassignTaskAdmin(AdminCommand command) {
    final p = command.payload;
    final taskId = (p['task_id'] as String?)?.trim() ?? '';
    final assigneeId = (p['assignee_membership_id'] as String?)?.trim() ?? '';
    if (taskId.isEmpty) {
      throw AppFailure.validation(
        code: 'TASK_ID_REQUIRED',
        userMessage: 'Tugas tujuan tidak ditemukan.',
      );
    }
    if (assigneeId.isEmpty || !_uuidRegex.hasMatch(assigneeId)) {
      throw AppFailure.validation(
        code: 'ASSIGNEE_UUID_REQUIRED',
        userMessage: 'ID keanggotaan relawan harus berupa UUID yang sah.',
      );
    }
    final tIdx = _tasks.indexWhere((t) => t.id == taskId);
    if (tIdx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Tugas tidak ditemukan.',
      );
    }
    final current = _tasks[tIdx];
    if (_session.role == UserRole.koordinatorRt &&
        _areaIdForSubject(current.subjectKind, current.subjectId) !=
            _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage:
            'Tidak berwenang mengubah petugas tugas di wilayah RT lain.',
      );
    }
    if (command.expectedVersion != null &&
        current.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage:
            'Versi tugas berubah. Muat ulang sebelum menugaskan ulang.',
      );
    }
    final nextVer = current.version + 1;
    _tasks[tIdx] = TaskView(
      id: current.id,
      kind: current.kind,
      subjectKind: current.subjectKind,
      subjectId: current.subjectId,
      subjectLabel: current.subjectLabel,
      status: current.status,
      version: nextVer,
      requestId: current.requestId,
      assignedToMe: assigneeId == _relawanMembershipId,
      hasPendingLocalUpdate: current.hasPendingLocalUpdate,
    );
    return AdminResult(
      resourceId: current.id,
      version: nextVer,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleResolveRequestAdmin(AdminCommand command) {
    final p = command.payload;
    final requestId = (p['request_id'] as String?)?.trim() ?? '';
    final status = (p['status'] as String?)?.trim().toUpperCase() ?? '';
    final reason = (p['reason'] as String?)?.trim() ?? '';
    if (!const {'RESOLVED', 'CANCELLED'}.contains(status)) {
      throw AppFailure.validation(
        code: 'INVALID_STATUS',
        userMessage: 'Status akhir harus selesai atau dibatalkan.',
      );
    }
    if (reason.isEmpty || reason.length > 240) {
      throw AppFailure.validation(
        code: 'REASON_REQUIRED',
        userMessage:
            'Alasan penyelesaian atau pembatalan wajib diisi (1-240 karakter).',
      );
    }
    final idx = _helpRequests.indexWhere((r) => r.id == requestId);
    if (idx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Permintaan bantuan tidak ditemukan.',
      );
    }
    final req = _helpRequests[idx];
    if (_session.role == UserRole.koordinatorRt &&
        _areaIdForSubject(req.subjectKind, req.subjectId) != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage:
            'Tidak berwenang menutup permintaan bantuan dari wilayah RT lain.',
      );
    }
    if (command.expectedVersion != null &&
        req.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Versi permintaan telah berubah.',
      );
    }
    final nextVer = req.version + 1;
    _helpRequests[idx] = HelpRequestView(
      id: req.id,
      subjectKind: req.subjectKind,
      subjectId: req.subjectId,
      subjectLabel: req.subjectLabel,
      category: req.category,
      status: status,
      version: nextVer,
      isLocalPending: false,
    );
    return AdminResult(
      resourceId: req.id,
      version: nextVer,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleReviewTaskAdmin(AdminCommand command) {
    final p = command.payload;
    final taskId = (p['task_id'] as String?)?.trim() ?? '';
    final resolveRequest = p['resolve_request'] == true;
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Tugas tidak ditemukan.',
      );
    }
    final task = _tasks[idx];
    if (_session.role == UserRole.koordinatorRt &&
        _areaIdForSubject(task.subjectKind, task.subjectId) !=
            _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage: 'Tidak berwenang meninjau tugas di wilayah RT lain.',
      );
    }
    if (task.status != 'OUTCOME_RECORDED') {
      throw AppFailure.validation(
        code: 'TASK_NOT_READY_FOR_REVIEW',
        userMessage: 'Hanya tugas dengan hasil tercatat yang dapat ditinjau.',
      );
    }
    if (command.expectedVersion != null &&
        task.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Versi tugas berubah. Muat ulang sebelum meninjau.',
      );
    }
    final nextVer = task.version + 1;
    _tasks[idx] = TaskView(
      id: task.id,
      kind: task.kind,
      subjectKind: task.subjectKind,
      subjectId: task.subjectId,
      subjectLabel: task.subjectLabel,
      status: 'REVIEWED',
      version: nextVer,
      requestId: task.requestId,
      assignedToMe: task.assignedToMe,
      hasPendingLocalUpdate: false,
    );
    if (resolveRequest && task.requestId != null) {
      final rIdx = _helpRequests.indexWhere((r) => r.id == task.requestId);
      if (rIdx != -1) {
        final req = _helpRequests[rIdx];
        _helpRequests[rIdx] = HelpRequestView(
          id: req.id,
          subjectKind: req.subjectKind,
          subjectId: req.subjectId,
          subjectLabel: req.subjectLabel,
          category: req.category,
          status: 'RESOLVED',
          version: req.version + 1,
          isLocalPending: false,
        );
      }
    }
    return AdminResult(
      resourceId: task.id,
      version: nextVer,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  WhereaboutsStatus? _mapVerifiedKind(String? kind) => switch (kind) {
    'VERIFIED_SHELTER' => WhereaboutsStatus.verifiedShelter,
    'VERIFIED_ASSEMBLY' => WhereaboutsStatus.verifiedAssembly,
    'VERIFIED_DEPARTED' => WhereaboutsStatus.verifiedDeparted,
    'VERIFIED_ELSEWHERE' => WhereaboutsStatus.verifiedElsewhere,
    'VERIFIED_RETURNED' => WhereaboutsStatus.verifiedReturned,
    _ => null,
  };

  @override
  Future<AppResult<SyncRunResult>> syncNow() => guardIo(() async {
    _assertCanMutateLocally();
    if (simulateOffline) throw AppFailure.offline();

    final now = DateTime.now().toUtc();
    var accepted = 0;
    var duplicate = 0;
    var conflict = 0;
    var rejected = 0;
    var pulledChanges = 0;

    for (final entry in _currentAccountOutbox) {
      if (entry.receipt.status != OutboxStatus.pending &&
          entry.receipt.status != OutboxStatus.relayed) {
        continue;
      }

      switch (entry.receipt.type) {
        case Jaga2EventType.ackReceived:
          final validContext =
              _activeCycle != null &&
              entry.mode == _activeCycle!.mode &&
              entry.cycleId == _activeCycle!.id &&
              entry.reportVersionId == _activeCycle!.reportVersionId;
          final idx = _households.indexWhere((h) => h.id == entry.subjectId);
          if (!validContext || idx == -1) {
            entry.receipt = EventLocalReceipt(
              eventId: entry.receipt.eventId,
              type: entry.receipt.type,
              status: validContext
                  ? OutboxStatus.rejected
                  : OutboxStatus.reviewRequired,
              savedAtUtc: entry.receipt.savedAtUtc,
              bodySha256Hex: entry.receipt.bodySha256Hex,
            );
            if (validContext) rejected++;
            continue;
          }
          final hh = _households[idx];
          final wasAlreadyAcked = hh.acknowledgedCurrentCycle;
          _households[idx] = HouseholdView(
            id: hh.id,
            areaId: hh.areaId,
            areaLabel: hh.areaLabel,
            localCode: hh.localCode,
            memberCount: hh.memberCount,
            acknowledgedCurrentCycle: true,
            hasPendingLocalAck: false,
            version: hh.version + (wasAlreadyAcked ? 0 : 1),
          );
          if (!wasAlreadyAcked) {
            _activeCycle = CycleView(
              id: _activeCycle!.id,
              communityId: _activeCycle!.communityId,
              mode: _activeCycle!.mode,
              reportVersionId: _activeCycle!.reportVersionId,
              status: _activeCycle!.status,
              snapshotHouseholdCount: _activeCycle!.snapshotHouseholdCount,
              confirmedHouseholdCount:
                  _activeCycle!.confirmedHouseholdCount + 1,
              version: _activeCycle!.version,
              openedAtUtc: _activeCycle!.openedAtUtc,
            );
            accepted++;
            pulledChanges++;
          } else {
            duplicate++;
          }
          entry.receipt = EventLocalReceipt(
            eventId: entry.receipt.eventId,
            type: entry.receipt.type,
            status: OutboxStatus.synced,
            savedAtUtc: entry.receipt.savedAtUtc,
            bodySha256Hex: entry.receipt.bodySha256Hex,
          );

        case Jaga2EventType.helpRequested:
          if (entry.mode != _session.appMode) {
            entry.receipt = EventLocalReceipt(
              eventId: entry.receipt.eventId,
              type: entry.receipt.type,
              status: OutboxStatus.reviewRequired,
              savedAtUtc: entry.receipt.savedAtUtc,
              bodySha256Hex: entry.receipt.bodySha256Hex,
            );
            continue;
          }
          _helpRequests = _helpRequests
              .map(
                (r) => r.id == entry.subjectId
                    ? HelpRequestView(
                        id: r.id,
                        subjectKind: r.subjectKind,
                        subjectId: r.subjectId,
                        subjectLabel: r.subjectLabel,
                        category: r.category,
                        status: 'OPEN',
                        version: r.version,
                        isLocalPending: false,
                      )
                    : r,
              )
              .toList();
          entry.receipt = EventLocalReceipt(
            eventId: entry.receipt.eventId,
            type: entry.receipt.type,
            status: OutboxStatus.synced,
            savedAtUtc: entry.receipt.savedAtUtc,
            bodySha256Hex: entry.receipt.bodySha256Hex,
          );
          accepted++;
          pulledChanges++;

        case Jaga2EventType.taskStarted:
        case Jaga2EventType.taskOutcome:
          if (entry.mode != _session.appMode) {
            entry.receipt = EventLocalReceipt(
              eventId: entry.receipt.eventId,
              type: entry.receipt.type,
              status: OutboxStatus.reviewRequired,
              savedAtUtc: entry.receipt.savedAtUtc,
              bodySha256Hex: entry.receipt.bodySha256Hex,
            );
            continue;
          }
          final idx = _tasks.indexWhere((t) => t.id == entry.subjectId);
          if (idx == -1) {
            entry.receipt = EventLocalReceipt(
              eventId: entry.receipt.eventId,
              type: entry.receipt.type,
              status: OutboxStatus.rejected,
              savedAtUtc: entry.receipt.savedAtUtc,
              bodySha256Hex: entry.receipt.bodySha256Hex,
            );
            rejected++;
            continue;
          }
          final t = _tasks[idx];
          final expectedStatus =
              entry.receipt.type == Jaga2EventType.taskStarted
              ? 'ASSIGNED'
              : 'IN_PROGRESS';
          if (entry.expectedVersion != t.version ||
              t.status != expectedStatus) {
            entry.receipt = EventLocalReceipt(
              eventId: entry.receipt.eventId,
              type: entry.receipt.type,
              status: OutboxStatus.conflict,
              savedAtUtc: entry.receipt.savedAtUtc,
              bodySha256Hex: entry.receipt.bodySha256Hex,
            );
            _tasks[idx] = TaskView(
              id: t.id,
              kind: t.kind,
              subjectKind: t.subjectKind,
              subjectId: t.subjectId,
              subjectLabel: t.subjectLabel,
              status: t.status,
              version: t.version,
              requestId: t.requestId,
              assignedToMe: t.assignedToMe,
              hasPendingLocalUpdate: false,
            );
            conflict++;
            continue;
          }
          _tasks[idx] = TaskView(
            id: t.id,
            kind: t.kind,
            subjectKind: t.subjectKind,
            subjectId: t.subjectId,
            subjectLabel: t.subjectLabel,
            status: entry.receipt.type == Jaga2EventType.taskStarted
                ? 'IN_PROGRESS'
                : 'OUTCOME_RECORDED',
            version: t.version + 1,
            requestId: t.requestId,
            assignedToMe: t.assignedToMe,
            hasPendingLocalUpdate: false,
          );
          entry.receipt = EventLocalReceipt(
            eventId: entry.receipt.eventId,
            type: entry.receipt.type,
            status: OutboxStatus.synced,
            savedAtUtc: entry.receipt.savedAtUtc,
            bodySha256Hex: entry.receipt.bodySha256Hex,
          );
          accepted++;
          pulledChanges++;

        case Jaga2EventType.whereaboutsVerified:
          final idx = _residents.indexWhere((r) => r.id == entry.subjectId);
          final mappedStatus = _mapVerifiedKind(
            entry.payload['verified_kind'] as String?,
          );
          final siteId = entry.payload['site_id'] as String?;
          final site = siteId == null
              ? null
              : _sites.where((s) => s.id == siteId).firstOrNull;
          final bool validSiteKind = switch (mappedStatus) {
            WhereaboutsStatus.verifiedShelter =>
              site != null && site.kind == SiteKind.shelter,
            WhereaboutsStatus.verifiedAssembly =>
              site != null && site.kind == SiteKind.assembly,
            _ => siteId == null || site != null,
          };
          final bool validPoskoGrant =
              _session.role != UserRole.petugasPosko ||
              siteId == null ||
              siteId == _poskoGrantedSiteId;
          final validSite = validSiteKind && validPoskoGrant;
          final validOp =
              _activeOperation != null &&
              entry.mode == _activeOperation!.mode &&
              entry.operationId == _activeOperation!.id &&
              _operationTargetResidentIds.contains(entry.subjectId);

          if (idx == -1 || mappedStatus == null || !validSite || !validOp) {
            entry.receipt = EventLocalReceipt(
              eventId: entry.receipt.eventId,
              type: entry.receipt.type,
              status: OutboxStatus.rejected,
              savedAtUtc: entry.receipt.savedAtUtc,
              bodySha256Hex: entry.receipt.bodySha256Hex,
            );
            rejected++;
            continue;
          }
          final r = _residents[idx];
          if (entry.expectedVersion != r.version) {
            entry.receipt = EventLocalReceipt(
              eventId: entry.receipt.eventId,
              type: entry.receipt.type,
              status: OutboxStatus.conflict,
              savedAtUtc: entry.receipt.savedAtUtc,
              bodySha256Hex: entry.receipt.bodySha256Hex,
            );
            conflict++;
            continue;
          }
          final wasAlreadyVerified = r.whereabouts.wireName.startsWith(
            'VERIFIED_',
          );
          _residents[idx] = ResidentView(
            id: r.id,
            householdId: r.householdId,
            areaId: r.areaId,
            areaLabel: r.areaLabel,
            displayName: r.displayName,
            ageBand: r.ageBand,
            priorityBand: r.priorityBand,
            needCodes: r.needCodes,
            whereabouts: mappedStatus,
            verifiedSiteId: siteId,
            hasConflict: r.hasConflict,
            hasPendingLocalEvent: false,
            version: r.version + 1,
          );
          if (!wasAlreadyVerified) {
            _activeOperation = OperationView(
              id: _activeOperation!.id,
              communityId: _activeOperation!.communityId,
              mode: _activeOperation!.mode,
              volcanoId: _activeOperation!.volcanoId,
              authorityRef: _activeOperation!.authorityRef,
              authoritySource: _activeOperation!.authoritySource,
              status: _activeOperation!.status,
              targetPersonCount: _activeOperation!.targetPersonCount,
              verifiedCount: _activeOperation!.verifiedCount + 1,
              conflictCount: _activeOperation!.conflictCount,
              version: _activeOperation!.version,
              issuedAtUtc: _activeOperation!.issuedAtUtc,
            );
          }
          entry.receipt = EventLocalReceipt(
            eventId: entry.receipt.eventId,
            type: entry.receipt.type,
            status: OutboxStatus.synced,
            savedAtUtc: entry.receipt.savedAtUtc,
            bodySha256Hex: entry.receipt.bodySha256Hex,
          );
          accepted++;
          pulledChanges++;

        default:
          // Other event types explicitly require review in fake repo until wired.
          entry.receipt = EventLocalReceipt(
            eventId: entry.receipt.eventId,
            type: entry.receipt.type,
            status: OutboxStatus.reviewRequired,
            savedAtUtc: entry.receipt.savedAtUtc,
            bodySha256Hex: entry.receipt.bodySha256Hex,
          );
      }
    }

    _lastServerContactUtc = now;
    _emitAll();
    return SyncRunResult(
      pushedAccepted: accepted,
      pushedDuplicate: duplicate,
      pushedConflict: conflict,
      pushedRejected: rejected,
      pulledChanges: pulledChanges,
      ranAtUtc: now,
    );
  });

  @override
  Future<AppResult<void>> markInboxRead(String itemId) => guardIo(() async {
    _assertCanMutateLocally();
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
                )
              : item,
        )
        .toList();
    _emitAll();
  });

  @override
  Future<AppResult<String>> exportQr(String eventId) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.relawan,
        UserRole.petugasPosko,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    final belongsToAccount = _currentAccountOutbox.any(
      (e) => e.receipt.eventId == eventId,
    );
    final qr = belongsToAccount ? _qrEnvelopes[eventId] : null;
    if (qr == null) throw AppFailure.notFound();
    return qr;
  });

  @override
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope) =>
      guardIo(() async {
        _assertCanMutateLocally(
          allowedRoles: const <UserRole>{
            UserRole.petugasPosko,
            UserRole.koordinatorRt,
            UserRole.koordinatorDesa,
          },
        );
        // Strict ASCII-only & length check matching contracts/qr.schema.json.
        if (rawEnvelope.length > 1600 ||
            rawEnvelope.codeUnits.any((c) => c < 0x20 || c > 0x7E)) {
          throw AppFailure.malformedPayload();
        }
        if (!rawEnvelope.startsWith('JAGA2:')) {
          throw AppFailure.malformedPayload();
        }
        final parts = rawEnvelope.substring('JAGA2:'.length).split('.');
        if (parts.length != 2 ||
            parts[0].isEmpty ||
            parts[0].length > 1366 ||
            parts[1].length != 86 ||
            !_strictB64UrlNoPad.hasMatch(parts[0]) ||
            !_strictB64UrlNoPad.hasMatch(parts[1])) {
          throw AppFailure.malformedPayload();
        }

        final bodyBytes = base64Url.decode(base64Url.normalize(parts[0]));
        if (bodyBytes.isEmpty || bodyBytes.length > 1024) {
          throw AppFailure.malformedPayload();
        }
        final decoded = jsonDecode(utf8.decode(bodyBytes));
        if (decoded is! Map<String, dynamic>) {
          throw AppFailure.malformedPayload();
        }

        final eventId = decoded['event_id'];
        final typeWire = decoded['type'];
        final subjectId = decoded['subject_id'];
        final actorId = decoded['actor_id'];
        final occurredAtRaw = decoded['occurred_at'];
        if (eventId is! String ||
            eventId.isEmpty ||
            typeWire is! String ||
            subjectId is! String ||
            subjectId.isEmpty ||
            actorId is! String ||
            actorId.isEmpty ||
            occurredAtRaw is! String) {
          throw AppFailure.malformedPayload();
        }

        final parsedType = Jaga2EventType.values
            .where((t) => t.wireName == typeWire)
            .firstOrNull;
        final occurredAt = DateTime.tryParse(occurredAtRaw)?.toUtc();
        if (parsedType == null || occurredAt == null) {
          throw AppFailure.malformedPayload();
        }

        final digest = sha256.convert(bodyBytes).toString();
        final isDup = _currentAccountOutbox.any(
          (e) => e.receipt.eventId == eventId,
        );

        // Fake repo has no Ed25519 verifier (WBS 1.09 / 3.05); always false.
        return QrPreview(
          rawEnvelope: rawEnvelope,
          eventId: eventId,
          type: parsedType,
          subjectId: subjectId,
          actorId: actorId,
          occurredAtUtc: occurredAt,
          bodySha256Hex: digest,
          signatureVerifiedLocally: false,
          isDuplicateLocally: isDup,
        );
      });

  @override
  Future<AppResult<RelayReceipt>> importQr(
    QrPreview preview,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.petugasPosko,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    // Unconditionally fail closed in FakeJagaRepository regardless of
    // caller-constructed preview.signatureVerifiedLocally until real
    // Ed25519 + trust-roster verification is wired in WBS 1.09 / 3.05.
    throw AppFailure.forbidden(
      code: 'QR_VERIFICATION_UNAVAILABLE',
      userMessage:
          'Impor QR JAGA2 dinonaktifkan pada mode simulasi sampai verifikasi Ed25519 aktif.',
    );
  });

  @override
  void dispose() {
    _sessionCtrl.close();
    _volcanoesCtrl.close();
    _reportCtrl.close();
    _guidesCtrl.close();
    _sitesCtrl.close();
    _cycleCtrl.close();
    _opCtrl.close();
    _householdsCtrl.close();
    _residentsCtrl.close();
    _tasksCtrl.close();
    _requestsCtrl.close();
    _dashboardCtrl.close();
    _syncCtrl.close();
    _inboxCtrl.close();
  }
}
