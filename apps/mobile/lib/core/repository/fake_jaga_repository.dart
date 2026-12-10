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
    required this.receipt,
    required this.subjectId,
    required this.payload,
  });

  EventLocalReceipt receipt;
  final String subjectId;
  final Map<String, dynamic> payload;
}

/// Deterministic, in-memory SIMULASI fixture repository for WBS 1.05.
///
/// NOTE: In-memory only (not restart-durable; Drift SQLite durability is WBS 1.07).
/// Strictly models v0.5 authorization, lease locks, idempotent sync projections,
/// and fail-closed QR import semantics so UI is never built on wrong assumptions.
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
  late List<TaskView> _tasks;
  late List<HelpRequestView> _helpRequests;
  late List<InboxItemView> _inbox;

  final List<_QueuedFakeEvent> _outbox = <_QueuedFakeEvent>[];
  final Map<String, String> _qrEnvelopes = <String, String>{};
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

  void _seedSyntheticFixture() {
    final now = DateTime.utc(2026, 12, 10, 6, 0, 0);
    _lastServerContactUtc = now;

    _volcanoes = <VolcanoView>[
      const VolcanoView(
        id: '10000000-0000-4000-8000-000000000021',
        sourceKey: 'SIM-VOLCANO-01',
        name: 'Gunung Simulasi Merapi',
        dataMode: DataMode.fixture,
        coordsVerified: true,
        latitude: -7.5407,
        longitude: 110.4457,
        latestLevelRaw: 'Level III (Siaga) — SIMULASI',
      ),
    ];

    _latestReport = ReportVersionView(
      id: '10000000-0000-4000-8000-000000000031',
      volcanoId: '10000000-0000-4000-8000-000000000021',
      volcanoName: 'Gunung Simulasi Merapi',
      versionSeq: 1,
      sourceLabel: 'SIMULASI – bukan data resmi PVMBG',
      freshness: FreshnessState.fresh,
      dataMode: DataMode.fixture,
      title: 'Laporan Aktivitas Gunung Simulasi (Fixture v0.5)',
      levelRaw: 'Level III (Siaga) — SIMULASI',
      recommendationRaw:
          'Data contoh sintetis untuk uji aplikasi. Ikuti arahan resmi PVMBG/BPBD.',
      issuedAtUtc: now,
      updatedAtUtc: now,
      fetchedAtUtc: now,
    );

    _guides = <GuideItemView>[
      GuideItemView(
        id: '10000000-0000-4000-8000-000000000201',
        title: 'Panduan Kesiapsiagaan Erupsi (Simulasi)',
        summary: 'Langkah dasar sebelum dan saat hujan abu (contoh fixture).',
        body:
            'Siapkan tas siaga, masker, air minum, dan pantau kanal resmi PVMBG/BPBD.',
        sourceLabel: 'SIMULASI – Panduan Contoh',
        verifiedAtUtc: now,
        dataMode: DataMode.fixture,
      ),
    ];

    _sites = <SiteView>[
      SiteView(
        id: '10000000-0000-4000-8000-000000000301',
        name: 'Posko Balai Desa Simulasi',
        kind: SiteKind.shelter,
        status: SiteStatus.open,
        sourceLabel: 'SIMULASI – Data Posko Contoh',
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
        name: 'Titik Kumpul Lapangan RT 01',
        kind: SiteKind.assembly,
        status: SiteStatus.open,
        sourceLabel: 'SIMULASI – Data Posko Contoh',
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
        areaLabel: isRt1 ? 'RT 01 Simulasi' : 'RT 02 Simulasi',
        localCode: isRt1 ? 'RT01-HH$number' : 'RT02-HH$number',
        memberCount: 2,
        acknowledgedCurrentCycle: i < 7,
        hasPendingLocalAck: false,
        version: 1,
      );
    });

    // 24 synthetic residents (2 per household)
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
        displayName: 'Warga Simulasi $number',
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
      const TaskView(
        id: '10000000-0000-4000-8000-000000000092',
        kind: 'ASSISTANCE',
        subjectKind: 'resident',
        subjectId: '10000000-0000-4000-8000-000000000602',
        subjectLabel: 'Warga Simulasi 02',
        status: 'ASSIGNED',
        version: 1,
        assignedToMe: false,
      ),
    ];

    _helpRequests = <HelpRequestView>[
      const HelpRequestView(
        id: '10000000-0000-4000-8000-000000000701',
        subjectKind: 'resident',
        subjectId: '10000000-0000-4000-8000-000000000602',
        subjectLabel: 'Warga Simulasi 02',
        category: 'mobility',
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

  List<HouseholdView> _scopedHouseholds() {
    if (!_canReadPrivateScope) return const <HouseholdView>[];
    return switch (_session.role) {
      UserRole.guest => const <HouseholdView>[],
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
      UserRole.petugasPosko ||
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
      UserRole.koordinatorRt =>
        _residents
            .where((r) => r.areaId == _session.areaId)
            .toList(growable: false),
      UserRole.petugasPosko ||
      UserRole.koordinatorDesa => List<ResidentView>.unmodifiable(_residents),
    };
  }

  List<TaskView> _scopedTasks(TaskFilter filter) {
    if (!_canReadPrivateScope) return const <TaskView>[];
    if (_session.role == UserRole.warga) return const <TaskView>[];
    return _tasks
        .where((t) {
          if (_session.role == UserRole.relawan && !t.assignedToMe) {
            return false;
          }
          if (filter.onlyAssignedToMe && !t.assignedToMe) return false;
          if (filter.status != null && t.status != filter.status) return false;
          return true;
        })
        .toList(growable: false);
  }

  List<HelpRequestView> _scopedHelpRequests() {
    if (!_canReadPrivateScope) return const <HelpRequestView>[];
    if (_session.role == UserRole.warga) {
      final ownResidentIds = _scopedResidents().map((r) => r.id).toSet();
      return _helpRequests
          .where(
            (r) =>
                r.subjectId == _wargaOwnHouseholdId ||
                ownResidentIds.contains(r.subjectId),
          )
          .toList(growable: false);
    }
    return List<HelpRequestView>.unmodifiable(_helpRequests);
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

    final pendingCount = _outbox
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
          .where((r) => !r.isLocalPending && r.status != 'RESOLVED')
          .length,
      activeTasks: _scopedTasks(
        const TaskFilter(onlyAssignedToMe: false),
      ).where((t) => t.status != 'COMPLETED').length,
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
    return SyncView(
      isSyncing: isSyncing,
      sseConnected: !simulateOffline && _canReadPrivateScope,
      pendingCount: _outbox
          .where((e) => e.receipt.status == OutboxStatus.pending)
          .length,
      relayedCount: _outbox
          .where((e) => e.receipt.status == OutboxStatus.relayed)
          .length,
      conflictCount: _outbox
          .where((e) => e.receipt.status == OutboxStatus.conflict)
          .length,
      rejectedCount: _outbox
          .where((e) => e.receipt.status == OutboxStatus.rejected)
          .length,
      reviewRequiredCount: _outbox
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
    _tasksCtrl.add(
      _canReadPrivateScope
          ? List<TaskView>.unmodifiable(_tasks)
          : const <TaskView>[],
    );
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

    final (role, areaId, capabilities) = switch (normalized) {
      'koor_desa' => (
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
        },
      ),
      'koor_rt' => (
        UserRole.koordinatorRt,
        _rt1AreaId,
        <String>{'manage_roster', 'review_conflict', 'contingency_record'},
      ),
      'posko' => (
        UserRole.petugasPosko,
        null,
        <String>{'verify_whereabouts', 'contingency_record'},
      ),
      'relawan' => (UserRole.relawan, _rt2AreaId, <String>{'assisted_field'}),
      'warga' => (UserRole.warga, _rt2AreaId, <String>{}),
      _ => throw AppFailure.unauthorized(),
    };

    final now = DateTime.now().toUtc();
    _session = SessionState(
      role: role,
      dataMode: DataMode.fixture,
      appMode: AppMode.operational,
      accountId: '10000000-0000-4000-8000-000000000011',
      membershipId: '10000000-0000-4000-8000-000000000012',
      communityId: _communityId,
      communityLabel: 'Desa Simulasi Merapi',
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
    final hasPending = _outbox.any(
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

  EventLocalReceipt _recordFakeEvent(
    Jaga2EventType type, {
    required String subjectId,
    required Map<String, dynamic> payload,
  }) {
    final eventId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final occurredAtIso = '${now.toIso8601String().split('.').first}Z';
    final canonical = jsonEncode(<String, dynamic>{
      'actor_id': _session.accountId,
      'event_id': eventId,
      'occurred_at': occurredAtIso,
      'payload': payload,
      'schema_version': 2,
      'subject_id': subjectId,
      'type': type.wireName,
    });
    final digest = sha256.convert(utf8.encode(canonical)).toString();
    final receipt = EventLocalReceipt(
      eventId: eventId,
      type: type,
      status: OutboxStatus.pending,
      savedAtUtc: now,
      bodySha256Hex: digest,
    );
    _outbox.add(
      _QueuedFakeEvent(
        receipt: receipt,
        subjectId: subjectId,
        payload: payload,
      ),
    );
    final bodyB64 = base64Url
        .encode(utf8.encode(canonical))
        .replaceAll('=', '');
    // Clearly labeled fake non-cryptographic placeholder; real Ed25519 signing is WBS 1.09.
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
      Jaga2EventType.ackReceived,
      subjectId: command.householdId,
      payload: <String, dynamic>{
        'cycle_id': command.cycleId,
        'report_version_id': command.reportVersionId,
        'channel': command.channel,
        'confirmation_method': command.confirmationMethod,
      },
    );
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

    final receipt = _recordFakeEvent(
      Jaga2EventType.helpRequested,
      subjectId: command.subjectId,
      payload: <String, dynamic>{
        'subject_kind': command.subjectKind.wireName,
        'category': command.category,
      },
    );
    _helpRequests = <HelpRequestView>[
      ..._helpRequests,
      HelpRequestView(
        id: receipt.eventId,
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
    return receipt;
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskStart(
    TaskStartCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.relawan,
        UserRole.petugasPosko,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    final task = _scopedTasks(
      const TaskFilter(onlyAssignedToMe: false),
    ).where((t) => t.id == command.taskId).firstOrNull;
    if (task == null) throw AppFailure.notFound();

    final receipt = _recordFakeEvent(
      Jaga2EventType.taskStarted,
      subjectId: command.taskId,
      payload: <String, dynamic>{'expected_version': command.expectedVersion},
    );
    _tasks = _tasks
        .map(
          (t) => t.id == command.taskId
              ? TaskView(
                  id: t.id,
                  kind: t.kind,
                  subjectKind: t.subjectKind,
                  subjectId: t.subjectId,
                  subjectLabel: t.subjectLabel,
                  status: t.status,
                  version: t.version,
                  requestId: t.requestId,
                  assignedToMe: t.assignedToMe,
                  hasPendingLocalUpdate: true,
                )
              : t,
        )
        .toList();
    _emitAll();
    return receipt;
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.relawan,
        UserRole.petugasPosko,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    final task = _scopedTasks(
      const TaskFilter(onlyAssignedToMe: false),
    ).where((t) => t.id == command.taskId).firstOrNull;
    if (task == null) throw AppFailure.notFound();

    return _recordFakeEvent(
      Jaga2EventType.taskOutcome,
      subjectId: command.taskId,
      payload: <String, dynamic>{
        'expected_version': command.expectedVersion,
        'outcome_code': command.outcomeCode,
      },
    );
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
      Jaga2EventType.whereaboutsReported,
      subjectId: command.residentId,
      payload: <String, dynamic>{
        'operation_id': command.operationId,
        'status_code': command.statusCode,
        'report_method': command.reportMethod,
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
      Jaga2EventType.whereaboutsVerified,
      subjectId: command.residentId,
      payload: <String, dynamic>{
        'operation_id': command.operationId,
        'expected_version': command.expectedVersion,
        'verified_kind': command.verifiedKind,
        'site_id': command.siteId,
      },
    );
  });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueContingencyObservation(
    ContingencyObservationCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(capability: 'contingency_record');
    return _recordFakeEvent(
      Jaga2EventType.contingencyObserved,
      subjectId: command.subjectId,
      payload: <String, dynamic>{
        'journal_id': command.journalId,
        'authority_ref': command.authorityRef,
        'observed_status_code': command.observedStatusCode,
      },
    );
  });

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) => guardIo(
    () async {
      _assertCanMutateLocally(
        allowedRoles: const <UserRole>{
          UserRole.koordinatorRt,
          UserRole.koordinatorDesa,
        },
      );
      if (simulateOffline) {
        throw AppFailure.offline(
          message: 'Tindakan administratif hanya dapat dilakukan saat online.',
        );
      }
      return AdminResult(
        resourceId: _uuid.v4(),
        version: (command.expectedVersion ?? 0) + 1,
        requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
      );
    },
  );

  @override
  Future<AppResult<SyncRunResult>> syncNow() => guardIo(() async {
    _assertCanMutateLocally();
    if (simulateOffline) throw AppFailure.offline();

    final now = DateTime.now().toUtc();
    var accepted = 0;
    var duplicate = 0;
    var rejected = 0;
    var pulledChanges = 0;

    for (final entry in _outbox) {
      if (entry.receipt.status != OutboxStatus.pending &&
          entry.receipt.status != OutboxStatus.relayed) {
        continue;
      }

      switch (entry.receipt.type) {
        case Jaga2EventType.ackReceived:
          final idx = _households.indexWhere((h) => h.id == entry.subjectId);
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
          if (!wasAlreadyAcked && _activeCycle != null) {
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
          _helpRequests = _helpRequests
              .map(
                (r) => r.id == entry.receipt.eventId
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
          _tasks[idx] = TaskView(
            id: t.id,
            kind: t.kind,
            subjectKind: t.subjectKind,
            subjectId: t.subjectId,
            subjectLabel: t.subjectLabel,
            status: entry.receipt.type == Jaga2EventType.taskStarted
                ? 'IN_PROGRESS'
                : 'COMPLETED',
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
          final r = _residents[idx];
          final wasVerified =
              r.whereabouts == WhereaboutsStatus.verifiedShelter;
          _residents[idx] = ResidentView(
            id: r.id,
            householdId: r.householdId,
            areaId: r.areaId,
            areaLabel: r.areaLabel,
            displayName: r.displayName,
            ageBand: r.ageBand,
            priorityBand: r.priorityBand,
            needCodes: r.needCodes,
            whereabouts: WhereaboutsStatus.verifiedShelter,
            verifiedSiteId: entry.payload['site_id'] as String?,
            hasConflict: r.hasConflict,
            hasPendingLocalEvent: false,
            version: r.version + 1,
          );
          if (!wasVerified && _activeOperation != null) {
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
      pushedConflict: 0,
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
    final qr = _qrEnvelopes[eventId];
    if (qr == null) throw AppFailure.notFound();
    return qr;
  });

  @override
  Future<AppResult<QrPreview>> inspectQr(
    String rawEnvelope,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.petugasPosko,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    if (!rawEnvelope.startsWith('JAGA2:') || rawEnvelope.length > 1600) {
      throw AppFailure.malformedPayload();
    }
    final parts = rawEnvelope.substring('JAGA2:'.length).split('.');
    if (parts.length != 2 || parts[0].isEmpty || parts[1].length != 86) {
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

    // Strict required field parsing: NEVER invent missing eventId/type/actor/time.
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
    final isDup = _outbox.any((e) => e.receipt.eventId == eventId);

    // Fake repo cannot cryptographically verify Ed25519 (implemented in WBS 1.09/3.05).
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
    // Fail closed: NEVER trust or queue an unverified QR preview.
    if (!preview.signatureVerifiedLocally) {
      throw AppFailure.forbidden(
        code: 'UNVERIFIED_QR_SIGNATURE',
        userMessage:
            'Tanda tangan QR belum terverifikasi secara kriptografis dan tidak dapat diimpor.',
      );
    }
    final now = DateTime.now().toUtc();
    if (preview.isDuplicateLocally) {
      return RelayReceipt(
        eventId: preview.eventId,
        status: OutboxStatus.relayed,
        importedAtUtc: now,
        wasDuplicate: true,
      );
    }
    _outbox.add(
      _QueuedFakeEvent(
        receipt: EventLocalReceipt(
          eventId: preview.eventId,
          type: preview.type,
          status: OutboxStatus.relayed,
          savedAtUtc: now,
          bodySha256Hex: preview.bodySha256Hex,
        ),
        subjectId: preview.subjectId,
        payload: const <String, dynamic>{},
      ),
    );
    _emitAll();
    return RelayReceipt(
      eventId: preview.eventId,
      status: OutboxStatus.relayed,
      importedAtUtc: now,
      wasDuplicate: false,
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
