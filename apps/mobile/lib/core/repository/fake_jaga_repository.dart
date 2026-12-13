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

class _StoredRoadReport {
  _StoredRoadReport({
    required this.reportId,
    required this.graphVersion,
    required this.segmentId,
    required this.segmentLabel,
    required this.category,
    required this.observedAtUtc,
    required this.receivedAtUtc,
    required this.state,
    required this.version,
    required this.mode,
    required this.reporterAccountId,
    this.direction,
    this.profile,
    this.note,
  });

  final String reportId;
  final int graphVersion;
  final String segmentId;
  final String segmentLabel;
  final RoadReportCategory category;
  final RoadDirection? direction;
  final RoadTravelProfile? profile;
  final DateTime observedAtUtc;
  final DateTime receivedAtUtc;
  RoadReportState state;
  int version;
  final String? note;
  final AppMode mode;
  final String reporterAccountId;
  String? verifyReason;
  RoadVerifyDecision? verifyDecision;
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
  final _roadChangesCtrl = StreamController<void>.broadcast();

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
  final Map<AppMode, RoadGraphSnapshotView> _roadGraphs =
      <AppMode, RoadGraphSnapshotView>{};
  final Map<AppMode, List<_StoredRoadReport>> _roadReports =
      <AppMode, List<_StoredRoadReport>>{};
  final Map<String, ({String payloadHash, RoadReportView data})>
  _roadCreateReceipts = <String, ({String payloadHash, RoadReportView data})>{};
  final Map<String, ({String payloadHash, VerifyRoadReportResult data})>
  _roadVerifyReceipts =
      <String, ({String payloadHash, VerifyRoadReportResult data})>{};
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

    _seedRoadGraphs(now);
  }

  void _seedRoadGraphs(DateTime now) {
    RoadGraphSnapshotView buildGraph(AppMode mode) {
      final isDrill = mode == AppMode.drill;
      final nPrefix = isDrill
          ? '20000000-0000-4000-8000-0000000006'
          : '10000000-0000-4000-8000-0000000006';
      final sPrefix = isDrill
          ? '20000000-0000-4000-8000-0000000007'
          : '10000000-0000-4000-8000-0000000007';
      const pA = RoadPointView(latitude: -7.5850, longitude: 110.4380);
      const pB = RoadPointView(latitude: -7.5970, longitude: 110.4365);
      const pC = RoadPointView(latitude: -7.5980, longitude: 110.4310);
      const pD = RoadPointView(latitude: -7.6100, longitude: 110.4300);

      final nodes = <RoadNodeView>[
        RoadNodeView(
          nodeId: '${nPrefix}01',
          label: 'Titik Kumpul Lapangan Tanjungreka',
          kind: 'ASSEMBLY',
          latitude: pA.latitude,
          longitude: pA.longitude,
          siteId: '10000000-0000-4000-8000-000000000302',
        ),
        RoadNodeView(
          nodeId: '${nPrefix}02',
          label: 'Simpang Timur Kali Kuning',
          kind: 'CORRIDOR_JUNCTION',
          latitude: pB.latitude,
          longitude: pB.longitude,
        ),
        RoadNodeView(
          nodeId: '${nPrefix}03',
          label: 'Jalur Barat Dusun Krajan',
          kind: 'CORRIDOR_JUNCTION',
          latitude: pC.latitude,
          longitude: pC.longitude,
        ),
        RoadNodeView(
          nodeId: '${nPrefix}04',
          label: 'Posko Balai Desa Tanjungreka',
          kind: 'SHELTER',
          latitude: pD.latitude,
          longitude: pD.longitude,
          siteId: _poskoGrantedSiteId,
          manualStartAllowed: false,
        ),
      ];

      final segments = <RoadSegmentView>[
        RoadSegmentView(
          segmentId: '${sPrefix}01',
          fromNodeId: nodes[0].nodeId,
          toNodeId: nodes[1].nodeId,
          label: 'Lapangan Tanjungreka - Simpang Kali Kuning',
          geometry: const <RoadPointView>[pA, pB],
          lengthM: 200,
          direction: RoadDirection.oneWay,
          travelProfiles: const <RoadTravelProfile>[
            RoadTravelProfile.walk,
            RoadTravelProfile.wheelchair,
            RoadTravelProfile.motorcycle,
            RoadTravelProfile.car,
            RoadTravelProfile.evacVehicle,
          ],
          sourceRef: isDrill
              ? 'SIMULASI LATIHAN · Koridor contoh'
              : 'SIMULASI · Koridor contoh',
        ),
        RoadSegmentView(
          segmentId: '${sPrefix}02',
          fromNodeId: nodes[1].nodeId,
          toNodeId: nodes[3].nodeId,
          label: 'Simpang Kali Kuning - Posko Balai Desa',
          geometry: const <RoadPointView>[pB, pD],
          lengthM: 300,
          direction: RoadDirection.oneWay,
          travelProfiles: const <RoadTravelProfile>[
            RoadTravelProfile.walk,
            RoadTravelProfile.wheelchair,
            RoadTravelProfile.motorcycle,
            RoadTravelProfile.car,
            RoadTravelProfile.evacVehicle,
          ],
          sourceRef: isDrill
              ? 'SIMULASI LATIHAN · Koridor contoh'
              : 'SIMULASI · Koridor contoh',
        ),
        RoadSegmentView(
          segmentId: '${sPrefix}03',
          fromNodeId: nodes[0].nodeId,
          toNodeId: nodes[2].nodeId,
          label: 'Lapangan Tanjungreka - Jalur Barat Krajan',
          geometry: const <RoadPointView>[pA, pC],
          lengthM: 400,
          direction: RoadDirection.oneWay,
          travelProfiles: const <RoadTravelProfile>[
            RoadTravelProfile.walk,
            RoadTravelProfile.motorcycle,
            RoadTravelProfile.car,
            RoadTravelProfile.evacVehicle,
          ],
          sourceRef: isDrill
              ? 'SIMULASI LATIHAN · Koridor contoh'
              : 'SIMULASI · Koridor contoh',
        ),
        RoadSegmentView(
          segmentId: '${sPrefix}04',
          fromNodeId: nodes[2].nodeId,
          toNodeId: nodes[3].nodeId,
          label: 'Jalur Barat Krajan - Posko Balai Desa',
          geometry: const <RoadPointView>[pC, pD],
          lengthM: 400,
          direction: RoadDirection.oneWay,
          travelProfiles: const <RoadTravelProfile>[
            RoadTravelProfile.walk,
            RoadTravelProfile.motorcycle,
            RoadTravelProfile.car,
            RoadTravelProfile.evacVehicle,
          ],
          sourceRef: isDrill
              ? 'SIMULASI LATIHAN · Koridor contoh'
              : 'SIMULASI · Koridor contoh',
        ),
      ];

      return RoadGraphSnapshotView(
        graphVersion: 1,
        routingRevision: 1,
        asOfUtc: now,
        sourceRef: isDrill
            ? 'SIMULASI LATIHAN · Graf koridor contoh'
            : 'SIMULASI · Graf koridor contoh',
        mode: mode,
        dataMode: DataMode.fixture,
        nodes: nodes,
        segments: segments,
      );
    }

    _roadGraphs[AppMode.operational] = buildGraph(AppMode.operational);
    _roadGraphs[AppMode.drill] = buildGraph(AppMode.drill);

    _roadReports[AppMode.operational] = <_StoredRoadReport>[
      _StoredRoadReport(
        reportId: '10000000-0000-4000-8000-000000000801',
        graphVersion: 1,
        segmentId: '10000000-0000-4000-8000-000000000702',
        segmentLabel: 'Simpang Kali Kuning - Posko Balai Desa',
        category: RoadReportCategory.partial,
        direction: RoadDirection.oneWay,
        profile: RoadTravelProfile.evacVehicle,
        observedAtUtc: now.subtract(const Duration(minutes: 12)),
        receivedAtUtc: now.subtract(const Duration(minutes: 10)),
        state: RoadReportState.pending,
        version: 1,
        note: 'Bahu jalan dekat jembatan menyempit karena material abu.',
        mode: AppMode.operational,
        reporterAccountId: '10000000-0000-4000-8000-000000000014',
      ),
    ];
    _roadReports[AppMode.drill] = <_StoredRoadReport>[];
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
          .where((r) => !r.isLocalPending && r.status != 'RESOLVED')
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
    _roadChangesCtrl.add(null);
  }

  RoadGraphSnapshotView? _visibleRoadGraph(AppMode mode) {
    if (mode == AppMode.drill && !_canReadPrivateScope) {
      return null;
    }
    return _roadGraphs[mode];
  }

  List<RoadReportView> _visibleRoadReports(AppMode mode) {
    if (!_canReadPrivateScope) return const <RoadReportView>[];
    final items = _roadReports[mode] ?? const <_StoredRoadReport>[];
    final canSeeAllQueue =
        _session.role == UserRole.koordinatorDesa ||
        _session.role == UserRole.koordinatorRt ||
        _session.capabilities.contains('verify_road_report');
    final filtered = canSeeAllQueue
        ? items
        : items.where((r) => r.reporterAccountId == _session.accountId);
    return filtered.map(_toRoadReportView).toList(growable: false);
  }

  RoadReportView _toRoadReportView(_StoredRoadReport r) => RoadReportView(
    reportId: r.reportId,
    graphVersion: r.graphVersion,
    segmentId: r.segmentId,
    segmentLabel: r.segmentLabel,
    category: r.category,
    direction: r.direction,
    profile: r.profile,
    observedAtUtc: r.observedAtUtc,
    receivedAtUtc: r.receivedAtUtc,
    state: r.state,
    version: r.version,
    note: r.note,
    mode: r.mode,
    isOwnReport:
        _session.accountId != null && r.reporterAccountId == _session.accountId,
    verifyReason: r.verifyReason,
    verifyDecision: r.verifyDecision,
  );

  /// Test helper to simulate graph publication version drift for CAS testing (T38/T40).
  void setRoadGraphVersionForTesting(AppMode mode, int graphVersion) {
    final current = _roadGraphs[mode];
    if (current == null) return;
    _roadGraphs[mode] = RoadGraphSnapshotView(
      graphVersion: graphVersion,
      routingRevision: current.routingRevision + 1,
      asOfUtc: DateTime.now().toUtc(),
      sourceRef: current.sourceRef,
      mode: current.mode,
      dataMode: current.dataMode,
      nodes: current.nodes,
      segments: current.segments,
    );
    _emitAll();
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
  Future<AppResult<AdminResult>> executeAdmin(
    AdminCommand command,
  ) => guardIo(() async {
    final requiredCapability = switch (command.action) {
      'OPEN_CYCLE' ||
      'CLOSE_CYCLE' ||
      'SUPERSEDE_CYCLE' ||
      'OPEN_OPERATION' ||
      'CLOSE_OPERATION' ||
      'AMEND_TARGETS' => 'manage_operation',
      'MANAGE_ROSTER' || 'ASSIGN_TASK' || 'RESOLVE_REQUEST' => 'manage_roster',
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
    return AdminResult(
      resourceId: _uuid.v4(),
      version: (command.expectedVersion ?? 0) + 1,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  });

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
  bool get supportsRoadReports => true;

  @override
  Stream<RoadGraphSnapshotView?> watchRoadGraph(AppMode mode) => _seeded(
    () => _visibleRoadGraph(mode),
    _roadChangesCtrl.stream.map((_) => _visibleRoadGraph(mode)),
  );

  @override
  Stream<List<RoadReportView>> watchRoadReports(AppMode mode) => _seeded(
    () => _visibleRoadReports(mode),
    _roadChangesCtrl.stream.map((_) => _visibleRoadReports(mode)),
  );

  @override
  Future<AppResult<RoadReportView>> submitRoadReport(
    CreateRoadReportCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    if (simulateOffline) {
      throw AppFailure.offline(
        message:
            'Koneksi terputus. Draf laporan tersimpan sementara dan dapat dikirim ulang dengan ID yang sama saat online.',
      );
    }
    final idemClean = command.idempotencyKey.trim();
    if (idemClean.isEmpty) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Idempotency-Key laporan wajib diisi.',
      );
    }
    final noteClean = command.note?.trim();
    if (noteClean != null && noteClean.length > 240) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Catatan laporan maksimal 240 karakter.',
      );
    }
    final now = DateTime.now().toUtc();
    if (command.observedAtUtc.isAfter(now.add(const Duration(minutes: 5)))) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Waktu pengamatan tidak boleh melampaui waktu sekarang.',
      );
    }

    final payloadHash = sha256
        .convert(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'mode': command.mode.wireName,
              'graph_version': command.graphVersion,
              'segment_id': command.segmentId,
              'category': command.category.wireName,
              'direction': command.direction?.wireName,
              'profile': command.profile?.wireName,
              'observed_at': command.observedAtUtc.toIso8601String(),
              'note': noteClean?.isEmpty == true ? null : noteClean,
            }),
          ),
        )
        .toString();

    final receiptKey =
        '${_session.accountId ?? ''}:${command.mode.wireName}:$idemClean';
    final cached = _roadCreateReceipts[receiptKey];
    if (cached != null) {
      if (cached.payloadHash == payloadHash) {
        return cached.data;
      }
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'IDEMPOTENCY_KEY_REUSE',
        userMessage:
            'Idempotency-Key laporan sudah dipakai dengan isi berbeda.',
      );
    }

    final graph = _roadGraphs[command.mode];
    if (graph == null) {
      throw AppFailure.notFound();
    }
    if (graph.graphVersion != command.graphVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'GRAPH_VERSION_STALE',
        userMessage:
            'Versi peta koridor telah berubah. Muat ulang daftar ruas sebelum melapor.',
      );
    }
    final segment = graph.segments
        .where((s) => s.segmentId == command.segmentId)
        .firstOrNull;
    if (segment == null) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Ruas jalan tidak ditemukan pada versi graf aktif.',
      );
    }

    final stored = _StoredRoadReport(
      reportId: _uuid.v4(),
      graphVersion: graph.graphVersion,
      segmentId: segment.segmentId,
      segmentLabel: segment.label,
      category: command.category,
      direction: command.direction,
      profile: command.profile,
      observedAtUtc: command.observedAtUtc.toUtc(),
      receivedAtUtc: now,
      state: RoadReportState.pending,
      version: 1,
      note: noteClean?.isEmpty == true ? null : noteClean,
      mode: command.mode,
      reporterAccountId: _session.accountId!,
    );
    _roadReports
        .putIfAbsent(command.mode, () => <_StoredRoadReport>[])
        .insert(0, stored);

    final view = _toRoadReportView(stored);
    _roadCreateReceipts[receiptKey] = (payloadHash: payloadHash, data: view);
    _lastServerContactUtc = now;
    _emitAll();
    return view;
  });

  bool _hasRoadVerifyAuthority() {
    if (_session.role == UserRole.koordinatorDesa && _session.areaId == null) {
      return true;
    }
    if (_session.capabilities.contains('verify_road_report') &&
        _session.areaId == null) {
      return true;
    }
    return false;
  }

  @override
  Future<AppResult<VerifyRoadReportResult>> verifyRoadReport(
    VerifyRoadReportCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Verifikasi akses jalan hanya dapat dilakukan saat online.',
      );
    }
    final reasonClean = command.reason.trim();
    if (reasonClean.isEmpty || reasonClean.length > 240) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Alasan verifikasi wajib diisi (1–240 karakter).',
      );
    }
    final sourceRefClean = command.sourceRef?.trim();
    if (sourceRefClean != null && sourceRefClean.length > 120) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Sumber verifikasi maksimal 120 karakter.',
      );
    }
    if (command.decision == RoadVerifyDecision.openReviewed &&
        command.reviewDueUtc == null) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage:
            'Batas waktu tinjau ulang wajib diisi saat membuka kembali ruas jalan.',
      );
    }
    if (!_hasRoadVerifyAuthority()) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Hanya koordinator desa atau petugas dengan izin verifikasi jalan desa yang berwenang.',
      );
    }

    final list = _roadReports[command.mode];
    final idx = list?.indexWhere((r) => r.reportId == command.reportId) ?? -1;
    if (list == null || idx < 0) {
      throw AppFailure.notFound();
    }
    final report = list[idx];
    if (report.reporterAccountId == _session.accountId) {
      throw AppFailure.forbidden(
        code: 'SELF_APPROVAL_FORBIDDEN',
        userMessage:
            'Pelapor tidak diizinkan memverifikasi atau menyetujui laporannya sendiri.',
      );
    }

    final payloadHash = sha256
        .convert(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'report_id': command.reportId,
              'decision': command.decision.wireName,
              'expected_version': command.expectedVersion,
              'expected_routing_revision': command.expectedRoutingRevision,
              'reason': reasonClean,
              'review_due': command.reviewDueUtc?.toUtc().toIso8601String(),
              'source_ref': sourceRefClean?.isEmpty == true
                  ? null
                  : sourceRefClean,
            }),
          ),
        )
        .toString();
    final idemClean = command.idempotencyKey.trim();
    final verifyReceiptKey =
        '${_session.accountId ?? ''}:${command.mode.wireName}:${command.reportId}:$idemClean';
    final cached = _roadVerifyReceipts[verifyReceiptKey];
    if (cached != null) {
      if (cached.payloadHash == payloadHash) {
        return cached.data;
      }
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'IDEMPOTENCY_KEY_REUSE',
        userMessage:
            'Idempotency-Key verifikasi sudah dipakai dengan keputusan berbeda.',
      );
    }

    final graph = _roadGraphs[command.mode];
    if (graph == null) {
      throw AppFailure.notFound();
    }
    if (report.version != command.expectedVersion ||
        report.state != RoadReportState.pending) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Versi laporan jalan telah berubah atau sudah diproses.',
      );
    }
    if (graph.routingRevision != command.expectedRoutingRevision) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'ROUTING_REVISION_STALE',
        userMessage:
            'Revisi kondisi jalan telah berubah. Muat ulang antrean sebelum memverifikasi.',
      );
    }
    if (command.decision != RoadVerifyDecision.rejected &&
        report.graphVersion != graph.graphVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'GRAPH_VERSION_STALE',
        userMessage:
            'Laporan berasal dari versi peta koridor lama. Muat ulang ruas terbaru.',
      );
    }

    final now = DateTime.now().toUtc();
    final newVersion = report.version + 1;
    report.version = newVersion;
    report.verifyReason = reasonClean;
    report.verifyDecision = command.decision;

    if (command.decision == RoadVerifyDecision.rejected) {
      report.state = RoadReportState.rejected;
      final out = VerifyRoadReportResult(
        reportId: report.reportId,
        reportState: RoadReportState.rejected,
        reportVersion: newVersion,
        routingRevision: graph.routingRevision,
        reason: reasonClean,
        sourceRef: sourceRefClean,
      );
      _roadVerifyReceipts[verifyReceiptKey] = (
        payloadHash: payloadHash,
        data: out,
      );
      _lastServerContactUtc = now;
      _emitAll();
      return out;
    }

    final restrictionState = switch (command.decision) {
      RoadVerifyDecision.closed => RoadRestrictionStatus.closed,
      RoadVerifyDecision.limited => RoadRestrictionStatus.limited,
      RoadVerifyDecision.unknown => RoadRestrictionStatus.unknown,
      RoadVerifyDecision.openReviewed => RoadRestrictionStatus.openReviewed,
      RoadVerifyDecision.rejected => throw StateError('Unreachable'),
    };

    report.state = RoadReportState.verified;
    final newRevision = graph.routingRevision + 1;
    final effectiveSource = (sourceRefClean == null || sourceRefClean.isEmpty)
        ? graph.sourceRef
        : sourceRefClean;
    final updatedSegments = graph.segments
        .map(
          (s) => s.segmentId == report.segmentId
              ? s.copyWith(
                  status: () => restrictionState,
                  reviewDueUtc: () => command.reviewDueUtc?.toUtc(),
                  restrictionReason: () => reasonClean,
                  sourceRef: effectiveSource,
                )
              : s,
        )
        .toList(growable: false);
    _roadGraphs[command.mode] = graph.copyWith(
      routingRevision: newRevision,
      asOfUtc: now,
      segments: updatedSegments,
    );

    _inbox.insert(
      0,
      InboxItemView(
        id: 'road-restriction:${report.segmentId}:$newRevision',
        kind: 'road_restriction',
        title: 'Status akses jalan diperbarui',
        body: '${report.segmentLabel}: $reasonClean',
        createdAtUtc: now,
        isRead: false,
      ),
    );

    final out = VerifyRoadReportResult(
      reportId: report.reportId,
      reportState: RoadReportState.verified,
      reportVersion: newVersion,
      routingRevision: newRevision,
      restrictionStatus: restrictionState,
      reviewDueUtc: command.reviewDueUtc?.toUtc(),
      reason: reasonClean,
      sourceRef: effectiveSource,
    );
    _roadVerifyReceipts[verifyReceiptKey] = (
      payloadHash: payloadHash,
      data: out,
    );
    _lastServerContactUtc = now;
    _emitAll();
    return out;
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
    _roadChangesCtrl.close();
  }
}
