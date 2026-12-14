import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../maps/corridor_router.dart';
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
    this.photoDataUrl,
    Set<String>? endorserAccountIds,
  }) : endorserAccountIds = endorserAccountIds ?? <String>{};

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
  final String? photoDataUrl;
  final Set<String> endorserAccountIds;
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
  final _areasCtrl = StreamController<List<AreaView>>.broadcast();
  final _householdsCtrl = StreamController<List<HouseholdView>>.broadcast();
  final _residentsCtrl = StreamController<List<ResidentView>>.broadcast();
  final _accountsCtrl = StreamController<List<ManagedAccountView>>.broadcast();
  final _tasksCtrl = StreamController<List<TaskView>>.broadcast();
  final _requestsCtrl = StreamController<List<HelpRequestView>>.broadcast();
  final _dashboardCtrl = StreamController<DashboardView>.broadcast();
  final _syncCtrl = StreamController<SyncView>.broadcast();
  final _inboxCtrl = StreamController<List<InboxItemView>>.broadcast();
  final _roadChangesCtrl = StreamController<void>.broadcast();
  final _handoverChangesCtrl = StreamController<void>.broadcast();
  final _recoveryChangesCtrl = StreamController<void>.broadcast();
  final _governanceCtrl = StreamController<void>.broadcast();

  late List<VolcanoView> _volcanoes;
  ReportVersionView? _latestReport;
  late List<GuideItemView> _guides;
  late List<SiteView> _sites;
  CycleView? _activeCycle;
  OperationView? _activeOperation;
  late List<AreaView> _areas;
  late List<HouseholdView> _households;
  late List<ResidentView> _residents;
  late List<ManagedAccountView> _managedAccounts;
  late Set<String> _operationTargetResidentIds;
  late List<TaskView> _tasks;
  late List<HelpRequestView> _helpRequests;
  late List<InboxItemView> _inbox;

  final List<HandoverRecordView> _handovers = <HandoverRecordView>[];
  final List<ReviewCaseView> _reviews = <ReviewCaseView>[];
  final List<VisitorView> _visitors = <VisitorView>[];
  final List<FollowupCaseView> _followups = <FollowupCaseView>[];
  final List<ContingencyJournalView> _contingencyJournals =
      <ContingencyJournalView>[];
  final Map<String, CsvImportCommitResult> _csvImportIdempotency =
      <String, CsvImportCommitResult>{};
  final Map<String, ({String payloadHash, HandoverRecordView data})>
  _handoverReceipts =
      <String, ({String payloadHash, HandoverRecordView data})>{};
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
  final Map<AppMode, LifecyclePhaseView> _phasesByMode =
      <AppMode, LifecyclePhaseView>{};
  final Map<AppMode, List<RecoveryCaseView>> _recoveryCasesByMode =
      <AppMode, List<RecoveryCaseView>>{};
  final Map<AppMode, Map<String, List<RecoveryCaseHistoryEntry>>>
  _recoveryHistoryByMode =
      <AppMode, Map<String, List<RecoveryCaseHistoryEntry>>>{};
  final Map<AppMode, List<OperationEvaluationView>> _evaluationsByMode =
      <AppMode, List<OperationEvaluationView>>{};
  final Map<String, ({String payloadHash, Object data})> _recoveryReceipts =
      <String, ({String payloadHash, Object data})>{};
  int _evaluationSeq = 0;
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
        summary:
            'Tas Siaga 72 jam & daftar barang wajib agar keluarga siap bergerak cepat saat ada arahan evakuasi.',
        body:
            'Siapkan satu tas tahan air di tempat yang mudah dijangkau semua anggota keluarga:\n'
            '• Air minum kemasan minimal 3 liter per orang untuk kebutuhan 3 hari.\n'
            '• Makanan tahan lama (biskuit, makanan kaleng, susu kotak, makanan bayi/lansia).\n'
            '• Obat rutin pribadi untuk minimal 7 hari, kotak P3K, dan resep dokter.\n'
            '• Masker N95/KN95 atau masker medis berlapis serta kacamata pelindung debu.\n'
            '• Dokumen penting dalam plastik kedap air (KTP, KK, akta, buku tabungan).\n'
            '• Senter, baterai cadangan, powerbank terisi penuh, peluit, dan uang tunai secukupnya.\n'
            '• Pakaian ganti hangat, selimut tipis, jas hujan, dan perlengkapan bayi/lansia.',
        sourceLabel: 'SIMULASI. Panduan latihan.',
        verifiedAtUtc: now,
        dataMode: DataMode.fixture,
      ),
      GuideItemView(
        id: '10000000-0000-4000-8000-000000000202',
        title: 'Perlindungan Saat Hujan Abu Vulkanik',
        summary:
            'Cara menjaga pernapasan, mata, air bersih, dan atap rumah ketika abu mulai turun.',
        body:
            'Abu vulkanik bersifat tajam dan dapat mengiritasi saluran napas maupun mata:\n'
            '• Kurangi aktivitas di luar rumah. Tutup rapat pintu, jendela, dan celah ventilasi dengan kain basah.\n'
            '• Pakai masker N95/KN95 dan kacamata pelindung jika terpaksa keluar rumah; jangan pakai lensa kontak.\n'
            '• Tutup bak penampungan air, sumur terbuka, dan makanan agar tidak tercemar abu.\n'
            '• Gunakan pakaian lengan panjang dan celana panjang untuk mencegah iritasi kulit.\n'
            '• Jika berkendara di jalan berabu, nyalakan lampu utama, jaga jarak aman, dan hindari menyalakan wiper kaca dalam kondisi kering agar kaca tidak tergores.\n'
            '• Bersihkan abu di atap rumah secara berkala jika aman dilakukan agar atap tidak ambruk.',
        sourceLabel: 'SIMULASI. Panduan latihan.',
        verifiedAtUtc: now,
        dataMode: DataMode.fixture,
      ),
      GuideItemView(
        id: '10000000-0000-4000-8000-000000000203',
        title: 'Evakuasi Lansia, Anak & Warga Rentan',
        summary:
            'Langkah praktis mendampingi anggota keluarga yang butuh bantuan mobilitas saat berangkat ke posko.',
        body:
            'Pastikan rencana evakuasi disepakati bersama sebelum situasi darurat:\n'
            '• Tentukan satu titik kumpul keluarga yang disepakati bersama dan catat nomor keluarga di luar zona rawan.\n'
            '• Siapkan alat bantu (kursi roda, tongkat, kacamata, alat bantu dengar) di dekat pintu keluar.\n'
            '• Jika membutuhkan kendaraan atau pendamping relawan, segera ajukan lewat menu Ajukan Pendampingan di JAGA.\n'
            '• Pasangkan catatan identitas dan daftar alergi/obat rutin di saku lansia atau anak kecil.\n'
            '• Matikan kompor, cabut regulator gas, dan matikan saklar listrik utama sebelum meninggalkan rumah.\n'
            '• Pantau kondisi jalan di menu Kondisi & Laporan Jalan sebelum berangkat dan ikuti arahan petugas.',
        sourceLabel: 'SIMULASI. Panduan latihan.',
        verifiedAtUtc: now,
        dataMode: DataMode.fixture,
      ),
      GuideItemView(
        id: '10000000-0000-4000-8000-000000000204',
        title: 'Kesehatan & Kontak Darurat di Posko',
        summary:
            'Hal yang perlu diperhatikan setibanya di posko serta kanal resmi yang wajib dirujuk.',
        body:
            'Setelah tiba di titik kumpul atau posko pengungsian:\n'
            '• Laporkan kedatangan seluruh anggota keluarga ke petugas posko agar tercatat rapi dan tidak terjadi pencarian ganda.\n'
            '• Segera sampaikan ke petugas bila ada anggota keluarga yang sesak napas, luka, demam, atau kehabisan obat rutin.\n'
            '• Gunakan air bersih kemasan atau air yang sudah dimasak mendidih untuk minum dan menyiapkan susu.\n'
            '• Hubungi 112 untuk keadaan gawat darurat jiwa, dan selalu pantau status resmi PVMBG (MAGMA Indonesia) serta BPBD setempat.',
        sourceLabel: 'SIMULASI. Panduan latihan.',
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

    // 2 synthetic RT areas in Desa Tanjungreka
    _areas = <AreaView>[
      const AreaView(
        id: _rt1AreaId,
        name: 'RT 01, $_fixtureVillage',
        code: 'RT01',
      ),
      const AreaView(
        id: _rt2AreaId,
        name: 'RT 02, $_fixtureVillage',
        code: 'RT02',
      ),
    ];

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
        rosterSource: 'Data latihan komunitas',
        rosterVerifiedAtUtc: now,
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
        assessedSource: band == PriorityBand.unassessed
            ? null
            : 'Pendataan koordinator RT',
        assessedAtUtc: band == PriorityBand.unassessed ? null : now,
        hasLinkedAccount: i == 14,
      );
    });
    _operationTargetResidentIds = _residents.take(16).map((r) => r.id).toSet();

    _managedAccounts = <ManagedAccountView>[
      const ManagedAccountView(
        accountId: '10000000-0000-4000-8000-000000000011',
        membershipId: '10000000-0000-4000-8000-000000000011',
        username: 'koor_desa',
        role: UserRole.koordinatorDesa,
        areaLabel: 'Desa Tanjungreka (Seluruh RT)',
        residentName: 'Hendra Wijaya',
        disabled: false,
        mustChangePassword: false,
        scopeEpoch: 1,
      ),
      const ManagedAccountView(
        accountId: '10000000-0000-4000-8000-000000000012',
        membershipId: '10000000-0000-4000-8000-000000000012',
        username: 'koor_rt',
        role: UserRole.koordinatorRt,
        areaId: _rt1AreaId,
        areaLabel: 'RT 01, $_fixtureVillage',
        residentName: 'Rina Kusuma',
        disabled: false,
        mustChangePassword: false,
        scopeEpoch: 1,
      ),
      const ManagedAccountView(
        accountId: '10000000-0000-4000-8000-000000000013',
        membershipId: '10000000-0000-4000-8000-000000000013',
        username: 'posko',
        role: UserRole.petugasPosko,
        areaLabel: 'Posko Balai Desa Tanjungreka',
        residentName: 'Nadia Putri',
        disabled: false,
        mustChangePassword: false,
        scopeEpoch: 1,
      ),
      const ManagedAccountView(
        accountId: '10000000-0000-4000-8000-000000000014',
        membershipId: '10000000-0000-4000-8000-000000000014',
        username: 'relawan',
        role: UserRole.relawan,
        areaId: _rt2AreaId,
        areaLabel: 'RT 02, $_fixtureVillage',
        residentName: 'Bagas Pratama',
        disabled: false,
        mustChangePassword: false,
        scopeEpoch: 1,
      ),
      const ManagedAccountView(
        accountId: '10000000-0000-4000-8000-000000000016',
        membershipId: _rt1VolunteerMembershipId,
        username: 'relawan_rt1',
        role: UserRole.relawan,
        areaId: _rt1AreaId,
        areaLabel: 'RT 01, $_fixtureVillage',
        residentName: 'Fikri Ramadhan',
        disabled: false,
        mustChangePassword: false,
        scopeEpoch: 1,
      ),
      const ManagedAccountView(
        accountId: '10000000-0000-4000-8000-000000000015',
        membershipId: '10000000-0000-4000-8000-000000000015',
        username: 'warga',
        role: UserRole.warga,
        areaId: _rt2AreaId,
        areaLabel: 'RT 02, $_fixtureVillage',
        householdId: _wargaOwnHouseholdId,
        householdCode: 'RT02-HH08',
        residentId: '10000000-0000-4000-8000-000000000615',
        residentName: 'Teguh',
        disabled: false,
        mustChangePassword: false,
        scopeEpoch: 1,
      ),
    ];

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
        assigneeMembershipId: _relawanMembershipId,
        assigneeLabel: 'Bagas Pratama',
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
        assigneeMembershipId: _rt1VolunteerMembershipId,
        assigneeLabel: 'Fikri Ramadhan',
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
        title: 'Pembaruan laporan aktivitas gunung api',
        body:
            'Pembaruan catatan latihan tersedia. Membaca pesan bukan konfirmasi penerimaan informasi.',
        createdAtUtc: now,
        isRead: false,
        refEntityKind: 'report_version',
        refEntityId: '10000000-0000-4000-8000-000000000031',
      ),
    ];

    _seedRoadGraphs(now);
    _seedRecoveryFixtures(now);
    // Operational shift handover sample; drill namespace starts isolated/empty.
    _handovers
      ..clear()
      ..add(
        HandoverRecordView(
          id: '10000000-0000-4000-8000-000000000901',
          mode: AppMode.operational,
          kind: HandoverKind.shiftChange,
          outgoingAccountId: '10000000-0000-4000-8000-000000000014',
          outgoingActorLabel: 'Relawan Jaga Sebelumnya',
          incomingRoleLabel: 'Petugas Posko / Koordinator',
          siteOrAreaLabel: 'Posko Balai Desa Tanjungreka',
          outgoingPendingCount: 1,
          unresolvedCaseCount: 2,
          requiresDeviceRevoke: false,
          note:
              'Lanjutkan pantauan antrean mobilitas RT 01 dan cek kedatangan.',
          createdAtUtc: now.subtract(const Duration(minutes: 25)),
          status: HandoverStatus.waitingAck,
        ),
      );

    _reviews
      ..clear()
      ..add(
        ReviewCaseView(
          id: '10000000-0000-4000-8000-000000000911',
          communityId: _communityId,
          mode: AppMode.operational,
          kind: 'whereabouts_conflict',
          subjectKind: 'resident',
          subjectId: '10000000-0000-4000-8000-000000000105',
          expectedVersion: 1,
          status: 'OPEN',
          version: 1,
          createdAtUtc: now.subtract(const Duration(minutes: 18)),
        ),
      );
    _visitors
      ..clear()
      ..add(
        VisitorView(
          id: '10000000-0000-4000-8000-000000000921',
          communityId: _communityId,
          operationId: _activeOperation?.id,
          siteId: _poskoGrantedSiteId,
          minimalLabel: 'Tamu Posko Tanpa KTP',
          observationCode: 'VISITOR_UNIDENTIFIED',
          observerId: '10000000-0000-4000-8000-000000000014',
          observedAtUtc: now.subtract(const Duration(minutes: 12)),
          status: 'PENDING_MATCH',
        ),
      );
    _followups
      ..clear()
      ..add(
        FollowupCaseView(
          id: '10000000-0000-4000-8000-000000000931',
          communityId: _communityId,
          mode: AppMode.operational,
          contextId: _activeOperation?.id ?? _communityId,
          subjectKind: 'resident',
          subjectId: '10000000-0000-4000-8000-000000000105',
          reasonKind: 'unreachable',
          status: 'OPEN',
          version: 1,
          createdAtUtc: now.subtract(const Duration(minutes: 10)),
        ),
      );
    _contingencyJournals
      ..clear()
      ..add(
        ContingencyJournalView(
          id: '10000000-0000-4000-8000-000000000941',
          communityId: _communityId,
          mode: AppMode.operational,
          authorityRef: 'SK-CAMAT-DARURAT-01',
          authoritySource: 'Kecamatan setempat',
          authorityObservedAtUtc: now.subtract(const Duration(minutes: 40)),
          actorId: '10000000-0000-4000-8000-000000000011',
          status: 'PROVISIONAL',
          createdAtUtc: now.subtract(const Duration(minutes: 40)),
        ),
      );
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
              ? 'SIMULASI LATIHAN Â· Koridor contoh'
              : 'SIMULASI Â· Koridor contoh',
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
              ? 'SIMULASI LATIHAN Â· Koridor contoh'
              : 'SIMULASI Â· Koridor contoh',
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
              ? 'SIMULASI LATIHAN Â· Koridor contoh'
              : 'SIMULASI Â· Koridor contoh',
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
              ? 'SIMULASI LATIHAN Â· Koridor contoh'
              : 'SIMULASI Â· Koridor contoh',
        ),
      ];

      return RoadGraphSnapshotView(
        graphVersion: 1,
        routingRevision: 1,
        asOfUtc: now,
        sourceRef: isDrill
            ? 'SIMULASI LATIHAN Â· Graf koridor contoh'
            : 'SIMULASI Â· Graf koridor contoh',
        mode: mode,
        dataMode: DataMode.fixture,
        nodes: nodes,
        segments: segments,
        destinations: <RoadDestinationView>[
          RoadDestinationView(
            siteId: _poskoGrantedSiteId,
            nodeId: nodes[3].nodeId,
            label: 'Posko Balai Desa Tanjungreka',
            kind: 'SHELTER',
            state: 'open',
            eligible: true,
          ),
        ],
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

  List<AreaView> _scopedAreas() {
    if (!_canReadPrivateScope) return const <AreaView>[];
    return switch (_session.role) {
      UserRole.koordinatorDesa => List<AreaView>.unmodifiable(_areas),
      UserRole.koordinatorRt =>
        _areas.where((a) => a.id == _session.areaId).toList(growable: false),
      _ => const <AreaView>[],
    };
  }

  List<ManagedAccountView> _scopedManagedAccounts() {
    if (!_canReadPrivateScope) return const <ManagedAccountView>[];
    return switch (_session.role) {
      UserRole.koordinatorDesa => List<ManagedAccountView>.unmodifiable(
        _managedAccounts,
      ),
      UserRole.koordinatorRt =>
        _managedAccounts
            .where(
              (a) =>
                  a.areaId == _session.areaId &&
                  a.role != UserRole.koordinatorDesa,
            )
            .toList(growable: false),
      _ => const <ManagedAccountView>[],
    };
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
            .where(
              (r) =>
                  r.householdId == _relawanAssignedHouseholdId ||
                  _operationTargetResidentIds.contains(r.id),
            )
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
    _areasCtrl.add(_scopedAreas());
    _householdsCtrl.add(_scopedHouseholds());
    _residentsCtrl.add(_scopedResidents());
    _accountsCtrl.add(_scopedManagedAccounts());
    _tasksCtrl.add(_scopedTasks(const TaskFilter(onlyAssignedToMe: false)));
    _requestsCtrl.add(_scopedHelpRequests());
    _dashboardCtrl.add(_buildDashboard());
    _syncCtrl.add(_buildSyncView());
    _inboxCtrl.add(
      _canReadPrivateScope
          ? List<InboxItemView>.unmodifiable(_inbox)
          : const <InboxItemView>[],
    );
    _roadChangesCtrl.add(null);
    _handoverChangesCtrl.add(null);
    _recoveryChangesCtrl.add(null);
    _governanceCtrl.add(null);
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

  List<RoadReportView> _visibleCommunityRoadReports(AppMode mode) {
    if (!_canReadPrivateScope) return const <RoadReportView>[];
    final items = _roadReports[mode] ?? const <_StoredRoadReport>[];
    return items.map(_toRoadReportView).toList(growable: false);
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
    photoDataUrl: r.photoDataUrl,
    endorsementCount: r.endorserAccountIds.length,
    requiredEndorsements: 2,
    hasOwnEndorsement:
        _session.accountId != null &&
        r.endorserAccountIds.contains(_session.accountId),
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
        userMessage: friendlyCapabilityMessage(capability),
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
  Stream<List<AreaView>> watchAreas() =>
      _seeded(_scopedAreas, _areasCtrl.stream);

  @override
  Stream<List<HouseholdView>> watchHouseholds() =>
      _seeded(_scopedHouseholds, _householdsCtrl.stream);

  @override
  Stream<List<ResidentView>> watchResidents() =>
      _seeded(_scopedResidents, _residentsCtrl.stream);

  @override
  Stream<List<ManagedAccountView>> watchManagedAccounts() =>
      _seeded(_scopedManagedAccounts, _accountsCtrl.stream);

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
  bool get supportsInbox => true;

  @override
  Stream<SyncView> watchSync() => _seeded(_buildSyncView, _syncCtrl.stream);

  @override
  Stream<List<EventLocalReceipt>> watchOutboxReceipts(AppMode mode) => _seeded(
    () => _canReadPrivateScope
        ? List<EventLocalReceipt>.unmodifiable(
            _currentAccountOutbox.reversed
                .where((e) => e.mode == mode)
                .map((e) => e.receipt),
          )
        : const <EventLocalReceipt>[],
    _syncCtrl.stream.map(
      (_) => _canReadPrivateScope
          ? List<EventLocalReceipt>.unmodifiable(
              _currentAccountOutbox.reversed
                  .where((e) => e.mode == mode)
                  .map((e) => e.receipt),
            )
          : const <EventLocalReceipt>[],
    ),
  );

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
  Future<AppResult<BootstrapSnapshot>> bootstrap({AppMode? mode}) =>
      guardIo(() async {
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

  @override
  Future<AppResult<SessionState>> reverifySession() => guardIo(() async {
    if (simulateOffline) throw AppFailure.offline();
    if (!_session.isAuthenticated) throw AppFailure.unauthorized();
    if (_session.leaseStatus == LeaseStatus.revoked) {
      throw AppFailure.forbidden(code: 'SCOPE_REVERIFICATION_REQUIRED');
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
      mustChangePassword: _session.mustChangePassword,
      leaseStatus: LeaseStatus.active,
      leaseExpiresAtUtc: DateTime.now().toUtc().add(const Duration(hours: 72)),
      capabilities: _session.capabilities,
    );
    _emitAll();
    return _session;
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
  Future<AppResult<EventLocalReceipt>> enqueueVisitorObservation(
    VisitorObservationCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.koordinatorDesa,
        UserRole.koordinatorRt,
        UserRole.petugasPosko,
        UserRole.relawan,
      },
    );
    final code = command.observationCode.trim();
    if (code.isEmpty ||
        code.length > 32 ||
        command.siteId.trim().isEmpty ||
        ((command.operationId == null || command.operationId!.trim().isEmpty) &&
            (command.journalId == null || command.journalId!.trim().isEmpty))) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_EVENT_CONTEXT',
        userMessage: 'Data catatan pengunjung posko belum lengkap.',
      );
    }
    return _recordFakeEvent(
      type: Jaga2EventType.visitorObserved,
      mode: command.mode,
      subjectKind: SubjectKind.visitor,
      subjectId: command.visitorId,
      operationId: command.operationId,
      journalId: command.journalId,
      payload: <String, dynamic>{
        'site_id': command.siteId.trim(),
        'observation_code': code,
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
    return _managedAccounts
        .where((acc) {
          if (acc.disabled) return false;
          if (acc.role != UserRole.relawan &&
              acc.role != UserRole.petugasPosko) {
            return false;
          }
          if (_session.areaId != null &&
              acc.areaId != null &&
              acc.areaId != _session.areaId) {
            return false;
          }
          return true;
        })
        .map(
          (acc) => VolunteerCandidateView(
            membershipId: acc.membershipId,
            displayLabel: _accountDisplayLabel(acc),
            areaLabel: acc.areaLabel ?? _fixtureVillage,
            areaId: acc.areaId,
          ),
        )
        .toList(growable: false);
  }

  String _accountDisplayLabel(ManagedAccountView acc) {
    final name = acc.residentName?.trim();
    if (name != null && name.isNotEmpty) {
      return name;
    }
    return acc.username;
  }

  @override
  bool get supportsRosterAccountAdmin => true;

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
        'REVIEW_TASK' ||
        'CREATE_AREA' ||
        'CREATE_HOUSEHOLD' ||
        'DEACTIVATE_HOUSEHOLD' ||
        'CREATE_RESIDENT' ||
        'DEACTIVATE_RESIDENT' ||
        'CREATE_ACCOUNT' ||
        'RESET_ACCOUNT_PASSWORD' ||
        'DISABLE_ACCOUNT' => 'manage_roster',
        'ISSUE_GRANT' || 'REVOKE_GRANT' => 'issue_grants',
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
        case 'CLOSE_OPERATION':
          result = _handleCloseOperationAdmin(command);
        case 'ASSIGN_TASK':
          result = _handleAssignTaskAdmin(command);
        case 'REASSIGN_TASK':
          result = _handleReassignTaskAdmin(command);
        case 'RESOLVE_REQUEST':
          result = _handleResolveRequestAdmin(command);
        case 'REVIEW_TASK':
          result = _handleReviewTaskAdmin(command);
        case 'CREATE_SITE':
          final label = (command.payload['label'] as String? ?? '').trim();
          if (label.isEmpty) {
            throw AppFailure.validation(
              code: 'INVALID_INPUT',
              userMessage: 'Nama posko wajib diisi.',
            );
          }
          final kindWire = (command.payload['kind'] as String? ?? 'SHELTER')
              .toUpperCase();
          final kind = switch (kindWire) {
            'ASSEMBLY' => SiteKind.assembly,
            'HEALTH' => SiteKind.health,
            'COORDINATION' => SiteKind.coordination,
            _ => SiteKind.shelter,
          };
          final stateWire = (command.payload['state'] as String? ?? 'open')
              .toLowerCase();
          final status = switch (stateWire) {
            'limited' => SiteStatus.limited,
            'closed' => SiteStatus.closed,
            'unknown' => SiteStatus.unknown,
            _ => SiteStatus.open,
          };
          final siteId = _uuid.v4();
          _sites.add(
            SiteView(
              id: siteId,
              name: label,
              kind: kind,
              status: status,
              capacity: (command.payload['capacity'] as num?)?.toInt(),
              sourceLabel:
                  (command.payload['source'] as String?) ??
                  'Pemetaan Koordinator Desa',
              dataMode: _session.dataMode,
              latitude: (command.payload['latitude'] as num?)?.toDouble(),
              longitude: (command.payload['longitude'] as num?)?.toDouble(),
              coordsVerified: command.payload['coords_verified'] == true,
              reviewedAtUtc: DateTime.now().toUtc(),
            ),
          );
          result = AdminResult(
            resourceId: siteId,
            version: 1,
            requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
          );
        case 'CREATE_AREA':
          result = _handleCreateAreaAdmin(command);
        case 'CREATE_HOUSEHOLD':
          result = _handleCreateHouseholdAdmin(command);
        case 'DEACTIVATE_HOUSEHOLD':
          result = _handleDeactivateHouseholdAdmin(command);
        case 'CREATE_RESIDENT':
          result = _handleCreateResidentAdmin(command);
        case 'MANAGE_ROSTER':
          result = _handleUpdateResidentProfile(command);
        case 'DEACTIVATE_RESIDENT':
          result = _handleDeactivateResidentAdmin(command);
        case 'CREATE_ACCOUNT':
          result = _handleCreateAccountAdmin(command);
        case 'RESET_ACCOUNT_PASSWORD':
          result = _handleResetAccountPasswordAdmin(command);
        case 'DISABLE_ACCOUNT':
          result = _handleDisableAccountAdmin(command);
        case 'ISSUE_GRANT':
          result = _handleIssueGrantAdmin(command);
        case 'REVOKE_GRANT':
          result = _handleRevokeGrantAdmin(command);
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

  AdminResult _handleUpdateResidentProfile(AdminCommand command) {
    final p = command.payload;
    final id = p['resident_id'];
    final index = _residents.indexWhere((resident) => resident.id == id);
    if (index < 0) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Warga tidak ditemukan.',
      );
    }
    final resident = _residents[index];
    if (_session.role == UserRole.koordinatorRt &&
        resident.areaId != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage: 'Warga ini berada di luar wilayah tugas kamu.',
      );
    }
    if (resident.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Data warga berubah. Buka kembali profil.',
      );
    }
    final name = (p['display_name'] as String).trim();
    if (name.isEmpty || name.runes.length > 120) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Isi nama warga, maksimal 120 karakter.',
      );
    }
    final assessed = p['mark_assessed'] == true;
    final needs = assessed
        ? (p['need_codes'] as List<dynamic>).cast<String>()
        : resident.needCodes;
    final override = PriorityBand.values
        .where((band) => band.name == p['priority_override_band'])
        .firstOrNull;
    final band =
        override ??
        (assessed
            ? (needs.isEmpty
                  ? PriorityBand.routine
                  : PriorityBand.assistancePriority)
            : resident.priorityBand);
    _residents[index] = ResidentView(
      id: resident.id,
      householdId: resident.householdId,
      areaId: resident.areaId,
      areaLabel: resident.areaLabel,
      displayName: name,
      priorityBand: band,
      whereabouts: resident.whereabouts,
      version: resident.version + 1,
      ageBand: (p['age_band'] as String?)?.isNotEmpty == true
          ? p['age_band'] as String
          : null,
      needCodes: needs,
      verifiedSiteId: resident.verifiedSiteId,
      hasConflict: resident.hasConflict,
      hasPendingLocalEvent: resident.hasPendingLocalEvent,
      active: resident.active,
      assessedSource: assessed
          ? 'Pendataan koordinator'
          : resident.assessedSource,
      assessedAtUtc: assessed ? DateTime.now().toUtc() : resident.assessedAtUtc,
      hasLinkedAccount: resident.hasLinkedAccount,
    );
    return AdminResult(
      resourceId: resident.id,
      version: resident.version + 1,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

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
    final assigneeAccount = _managedAccounts
        .where((a) => a.membershipId == assigneeId)
        .firstOrNull;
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
        assigneeMembershipId: assigneeId,
        assigneeLabel: assigneeAccount != null
            ? _accountDisplayLabel(assigneeAccount)
            : null,
        assignedToMe: assigneeId == _relawanMembershipId,
      ),
    );
    return AdminResult(
      resourceId: newId,
      version: 1,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleCreateAreaAdmin(AdminCommand command) {
    if (_session.role != UserRole.koordinatorDesa || _session.areaId != null) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Hanya Koordinator Desa yang dapat menambahkan wilayah RT baru.',
      );
    }
    final p = command.payload;
    final name = (p['name'] as String? ?? '').trim();
    final code = (p['code'] as String? ?? '').trim().toUpperCase();
    if (name.isEmpty || code.isEmpty || code.length > 24) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Nama wilayah dan kode RT (1-24 karakter) wajib diisi.',
      );
    }
    if (_areas.any((a) => a.code.toUpperCase() == code)) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'AREA_CODE_TAKEN',
        userMessage: 'Kode RT sudah terdaftar di komunitas ini.',
      );
    }
    final areaId = _uuid.v4();
    _areas.add(AreaView(id: areaId, name: name, code: code));
    return AdminResult(
      resourceId: areaId,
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
    final assigneeAccount = _managedAccounts
        .where((a) => a.membershipId == assigneeId)
        .firstOrNull;
    _tasks[tIdx] = TaskView(
      id: current.id,
      kind: current.kind,
      subjectKind: current.subjectKind,
      subjectId: current.subjectId,
      subjectLabel: current.subjectLabel,
      status: current.status,
      version: nextVer,
      requestId: current.requestId,
      assigneeMembershipId: assigneeId,
      assigneeLabel: assigneeAccount != null
          ? _accountDisplayLabel(assigneeAccount)
          : current.assigneeLabel,
      assignedToMe: assigneeId == _relawanMembershipId,
      hasPendingLocalUpdate: current.hasPendingLocalUpdate,
    );
    return AdminResult(
      resourceId: current.id,
      version: nextVer,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleCreateHouseholdAdmin(AdminCommand command) {
    final p = command.payload;
    final areaId = (p['area_id'] as String? ?? '').trim();
    final localCode = (p['local_code'] as String? ?? '').trim().toUpperCase();
    final rosterSource = (p['roster_source'] as String?)?.trim();
    if (areaId.isEmpty || localCode.isEmpty || localCode.length > 60) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Wilayah RT dan nomor rumah tangga wajib diisi.',
      );
    }
    if (_session.role == UserRole.koordinatorRt && _session.areaId != areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage:
            'Koordinator RT hanya dapat menambah keluarga di wilayah RT sendiri.',
      );
    }
    final area = _areas.where((a) => a.id == areaId && a.active).firstOrNull;
    if (area == null) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Wilayah RT tidak ditemukan atau sudah tidak aktif.',
      );
    }
    if (_households.any((h) => h.localCode.toUpperCase() == localCode)) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'HOUSEHOLD_DUPLICATE',
        userMessage: 'Kode rumah tangga tersebut sudah terdaftar.',
      );
    }
    final hhId = _uuid.v4();
    _households.add(
      HouseholdView(
        id: hhId,
        areaId: area.id,
        areaLabel: area.name,
        localCode: localCode,
        memberCount: 0,
        acknowledgedCurrentCycle: false,
        hasPendingLocalAck: false,
        version: 1,
        rosterSource: rosterSource?.isNotEmpty == true
            ? rosterSource
            : 'Pendataan koordinator',
        rosterVerifiedAtUtc: DateTime.now().toUtc(),
      ),
    );
    return AdminResult(
      resourceId: hhId,
      version: 1,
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

  AdminResult _handleDeactivateHouseholdAdmin(AdminCommand command) {
    final p = command.payload;
    final hhId = (p['household_id'] as String? ?? '').trim();
    final reason = (p['reason'] as String? ?? '').trim();
    if (reason.isEmpty) {
      throw AppFailure.validation(
        code: 'REASON_REQUIRED',
        userMessage: 'Alasan penonaktifan keluarga wajib diisi.',
      );
    }
    final idx = _households.indexWhere((h) => h.id == hhId);
    if (idx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Rumah tangga tidak ditemukan.',
      );
    }
    final hh = _households[idx];
    if (_session.role == UserRole.koordinatorRt &&
        hh.areaId != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage: 'Tidak berwenang mengubah keluarga di wilayah RT lain.',
      );
    }
    if (_activeCycle?.status == 'OPEN' &&
        _households
            .take(_activeCycle!.snapshotHouseholdCount)
            .any((h) => h.id == hh.id)) {
      throw AppFailure.validation(
        code: 'SNAPSHOT_PROTECTED',
        userMessage:
            'Keluarga yang tercatat pada snapshot siklus aktif tidak boleh dihapus dari riwayat siklus.',
      );
    }
    if (_residents.any((r) => r.householdId == hh.id && r.active)) {
      throw AppFailure.validation(
        code: 'ACTIVE_MEMBERS_EXIST',
        userMessage:
            'Nonaktifkan seluruh anggota aktif di keluarga ini terlebih dahulu.',
      );
    }
    if (command.expectedVersion != null &&
        hh.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Versi rumah tangga berubah. Muat ulang sebelum mengubah.',
      );
    }
    final nextVer = hh.version + 1;
    _households[idx] = HouseholdView(
      id: hh.id,
      areaId: hh.areaId,
      areaLabel: hh.areaLabel,
      localCode: hh.localCode,
      memberCount: hh.memberCount,
      acknowledgedCurrentCycle: hh.acknowledgedCurrentCycle,
      hasPendingLocalAck: hh.hasPendingLocalAck,
      version: nextVer,
      active: false,
      rosterSource: hh.rosterSource,
      rosterVerifiedAtUtc: hh.rosterVerifiedAtUtc,
    );
    return AdminResult(
      resourceId: hh.id,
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
      assigneeMembershipId: task.assigneeMembershipId,
      assigneeLabel: task.assigneeLabel,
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

  AdminResult _handleCreateResidentAdmin(AdminCommand command) {
    final p = command.payload;
    final householdId = (p['household_id'] as String? ?? '').trim();
    final displayName = (p['display_name'] as String? ?? '').trim();
    final ageBand = (p['age_band'] as String?)?.trim();
    final assessedSource = (p['assessed_source'] as String?)?.trim();
    final markAssessed = p['mark_assessed'] == true;
    final needCodes = (p['need_codes'] as List<dynamic>? ?? const <dynamic>[])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    if (displayName.isEmpty || displayName.length > 120) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Nama warga wajib diisi (1-120 karakter).',
      );
    }
    const validAgeBands = <String>{
      'INFANT',
      'CHILD',
      'ADULT',
      'ELDERLY',
      '0-17',
      '18-59',
      '60+',
    };
    if (ageBand != null &&
        ageBand.isNotEmpty &&
        !validAgeBands.contains(ageBand)) {
      throw AppFailure.validation(
        code: 'INVALID_AGE_BAND',
        userMessage: 'Kelompok usia harus memakai kategori kelompok resmi.',
      );
    }
    final hhIdx = _households.indexWhere(
      (h) => h.id == householdId && h.active,
    );
    if (hhIdx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Rumah tangga tujuan tidak ditemukan atau tidak aktif.',
      );
    }
    final hh = _households[hhIdx];
    if (_session.role == UserRole.koordinatorRt &&
        hh.areaId != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage: 'Tidak berwenang menambah warga di luar wilayah RT Anda.',
      );
    }

    final band = !markAssessed
        ? PriorityBand.unassessed
        : needCodes.isNotEmpty
        ? PriorityBand.assistancePriority
        : PriorityBand.routine;
    final resId = _uuid.v4();
    final now = DateTime.now().toUtc();
    _residents.insert(
      0,
      ResidentView(
        id: resId,
        householdId: hh.id,
        areaId: hh.areaId,
        areaLabel: hh.areaLabel,
        displayName: displayName,
        ageBand: ageBand?.isNotEmpty == true ? ageBand : null,
        priorityBand: band,
        needCodes: needCodes,
        whereabouts: WhereaboutsStatus.unknown,
        version: 1,
        assessedSource: assessedSource?.isNotEmpty == true
            ? assessedSource
            : 'Pendataan koordinator',
        assessedAtUtc: markAssessed ? now : null,
        hasLinkedAccount: false,
      ),
    );
    _households[hhIdx] = HouseholdView(
      id: hh.id,
      areaId: hh.areaId,
      areaLabel: hh.areaLabel,
      localCode: hh.localCode,
      memberCount: hh.memberCount + 1,
      acknowledgedCurrentCycle: hh.acknowledgedCurrentCycle,
      hasPendingLocalAck: hh.hasPendingLocalAck,
      version: hh.version + 1,
      active: hh.active,
      rosterSource: hh.rosterSource,
      rosterVerifiedAtUtc: hh.rosterVerifiedAtUtc,
    );
    return AdminResult(
      resourceId: resId,
      version: 1,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleDeactivateResidentAdmin(AdminCommand command) {
    final p = command.payload;
    final residentId = (p['resident_id'] as String? ?? '').trim();
    final reason = (p['reason'] as String? ?? '').trim();
    if (reason.isEmpty) {
      throw AppFailure.validation(
        code: 'REASON_REQUIRED',
        userMessage: 'Alasan penonaktifan warga wajib diisi.',
      );
    }
    final idx = _residents.indexWhere((r) => r.id == residentId);
    if (idx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Warga tidak ditemukan.',
      );
    }
    final res = _residents[idx];
    if (_session.role == UserRole.koordinatorRt &&
        res.areaId != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage: 'Tidak berwenang mengubah warga di wilayah RT lain.',
      );
    }
    if (_activeOperation?.status == 'OPEN' &&
        _operationTargetResidentIds.contains(res.id)) {
      throw AppFailure.validation(
        code: 'ACTIVE_OPERATION_TARGET',
        userMessage:
            'Warga tercatat pada sasaran operasi aktif. Gunakan amandemen operasi sebelum mengarsipkan.',
      );
    }
    if (command.expectedVersion != null &&
        res.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Versi profil warga berubah. Muat ulang sebelum mengubah.',
      );
    }
    final nextVer = res.version + 1;
    _residents[idx] = ResidentView(
      id: res.id,
      householdId: res.householdId,
      areaId: res.areaId,
      areaLabel: res.areaLabel,
      displayName: res.displayName,
      ageBand: res.ageBand,
      priorityBand: res.priorityBand,
      needCodes: res.needCodes,
      whereabouts: res.whereabouts,
      verifiedSiteId: res.verifiedSiteId,
      hasConflict: res.hasConflict,
      hasPendingLocalEvent: res.hasPendingLocalEvent,
      version: nextVer,
      active: false,
      assessedSource: res.assessedSource,
      assessedAtUtc: res.assessedAtUtc,
      hasLinkedAccount: res.hasLinkedAccount,
    );
    return AdminResult(
      resourceId: res.id,
      version: nextVer,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleCreateAccountAdmin(AdminCommand command) {
    final p = command.payload;
    final username = (p['username'] as String? ?? '').trim().toLowerCase();
    final initialPassword = p['initial_password'] as String? ?? '';
    final roleWire = (p['role'] as String? ?? '').trim().toLowerCase();
    final requestedAreaId = (p['area_id'] as String?)?.trim();
    final householdId = (p['household_id'] as String?)?.trim();
    final residentId = (p['resident_id'] as String?)?.trim();

    if (username.length < 3) {
      throw AppFailure.validation(
        code: 'INVALID_USERNAME',
        userMessage: 'Nama pengguna akun minimal 3 karakter.',
      );
    }
    if (initialPassword.length < 12) {
      throw AppFailure.validation(
        code: 'PASSWORD_POLICY_FAILED',
        userMessage: 'Sandi sementara wajib minimal 12 karakter.',
      );
    }
    if (_managedAccounts.any((a) => a.username.toLowerCase() == username)) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'USERNAME_TAKEN',
        userMessage: 'Nama pengguna sudah digunakan akun lain.',
      );
    }

    final parsedRole = switch (roleWire) {
      'resident' => UserRole.warga,
      'volunteer' => UserRole.relawan,
      'coordinator' => UserRole.koordinatorRt,
      _ => null,
    };
    if (parsedRole == null) {
      throw AppFailure.validation(
        code: 'INVALID_ROLE',
        userMessage: 'Peran akun tidak valid.',
      );
    }
    if (parsedRole == UserRole.koordinatorRt) {
      if (_session.role != UserRole.koordinatorDesa ||
          _session.areaId != null) {
        throw AppFailure.forbidden(
          code: 'FORBIDDEN',
          userMessage:
              'Hanya Koordinator Desa yang dapat membuat akun Koordinator RT.',
        );
      }
      if (requestedAreaId == null || requestedAreaId.isEmpty) {
        throw AppFailure.validation(
          code: 'AREA_REQUIRED',
          userMessage: 'Akun Koordinator RT wajib terikat ke wilayah RT.',
        );
      }
    }

    final effectiveAreaId = _session.role == UserRole.koordinatorRt
        ? _session.areaId
        : (requestedAreaId?.isNotEmpty == true ? requestedAreaId : null);
    if (_session.role == UserRole.koordinatorRt &&
        requestedAreaId != null &&
        requestedAreaId.isNotEmpty &&
        requestedAreaId != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Koordinator RT tidak dapat membuat akun untuk wilayah RT lain.',
      );
    }

    HouseholdView? linkedHh;
    ResidentView? linkedRes;
    var resolvedAreaId = effectiveAreaId;
    if (parsedRole == UserRole.warga) {
      if (householdId == null || householdId.isEmpty) {
        throw AppFailure.validation(
          code: 'HOUSEHOLD_REQUIRED',
          userMessage: 'Akun warga wajib terhubung ke satu rumah tangga.',
        );
      }
      linkedHh = _households
          .where((h) => h.id == householdId && h.active)
          .firstOrNull;
      if (linkedHh == null) {
        throw AppFailure.validation(
          code: 'NOT_FOUND',
          userMessage: 'Rumah tangga tidak ditemukan atau tidak aktif.',
        );
      }
      if (resolvedAreaId != null && resolvedAreaId != linkedHh.areaId) {
        throw AppFailure.forbidden(
          code: 'FORBIDDEN',
          userMessage: 'Rumah tangga berada di luar cakupan RT akun.',
        );
      }
      resolvedAreaId ??= linkedHh.areaId;
      if (residentId != null && residentId.isNotEmpty) {
        final rIdx = _residents.indexWhere(
          (r) =>
              r.id == residentId && r.householdId == linkedHh!.id && r.active,
        );
        if (rIdx == -1) {
          throw AppFailure.validation(
            code: 'INVALID_SUBJECT',
            userMessage: 'Warga terpilih tidak cocok dengan rumah tangga ini.',
          );
        }
        linkedRes = _residents[rIdx];
        if (linkedRes.hasLinkedAccount ||
            _managedAccounts.any(
              (a) => !a.disabled && a.residentId == linkedRes!.id,
            )) {
          throw const AppFailure(
            kind: AppFailureKind.conflict,
            code: 'RESIDENT_ALREADY_LINKED',
            userMessage: 'Warga ini sudah terhubung ke akun aktif lain.',
          );
        }
        _residents[rIdx] = ResidentView(
          id: linkedRes.id,
          householdId: linkedRes.householdId,
          areaId: linkedRes.areaId,
          areaLabel: linkedRes.areaLabel,
          displayName: linkedRes.displayName,
          ageBand: linkedRes.ageBand,
          priorityBand: linkedRes.priorityBand,
          needCodes: linkedRes.needCodes,
          whereabouts: linkedRes.whereabouts,
          verifiedSiteId: linkedRes.verifiedSiteId,
          hasConflict: linkedRes.hasConflict,
          hasPendingLocalEvent: linkedRes.hasPendingLocalEvent,
          version: linkedRes.version,
          active: linkedRes.active,
          assessedSource: linkedRes.assessedSource,
          assessedAtUtc: linkedRes.assessedAtUtc,
          hasLinkedAccount: true,
        );
      }
    } else if (householdId != null && householdId.isNotEmpty) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Penautan rumah tangga hanya berlaku untuk akun warga.',
      );
    }

    final areaLabel = resolvedAreaId == null
        ? null
        : _areas.where((a) => a.id == resolvedAreaId).firstOrNull?.name;
    final accountId = _uuid.v4();
    final membershipId = _uuid.v4();
    // Password is NEVER persisted on ManagedAccountView.
    _managedAccounts.insert(
      0,
      ManagedAccountView(
        accountId: accountId,
        membershipId: membershipId,
        username: username,
        role: parsedRole,
        areaId: resolvedAreaId,
        areaLabel: areaLabel ?? linkedHh?.areaLabel,
        householdId: linkedHh?.id,
        householdCode: linkedHh?.localCode,
        residentId: linkedRes?.id,
        residentName: linkedRes?.displayName,
        disabled: false,
        mustChangePassword: true,
        scopeEpoch: 1,
      ),
    );
    return AdminResult(
      resourceId: accountId,
      version: 1,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  int _authorizeTargetAccountIndex(String accountId) {
    if (accountId == _session.accountId) {
      throw AppFailure.validation(
        code: 'SELF_TARGET_FORBIDDEN',
        userMessage:
            'Tidak dapat mereset atau menonaktifkan akun sendiri lewat panel admin.',
      );
    }
    final idx = _managedAccounts.indexWhere((a) => a.accountId == accountId);
    if (idx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Akun tidak ditemukan.',
      );
    }
    final target = _managedAccounts[idx];
    if (target.role == UserRole.koordinatorDesa && target.areaId == null) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Akun Koordinator Desa hanya dapat direset lewat CLI terotorisasi.',
      );
    }
    if (_session.role == UserRole.koordinatorRt &&
        (target.role == UserRole.koordinatorRt ||
            target.role == UserRole.koordinatorDesa ||
            target.areaId != _session.areaId)) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Koordinator RT hanya dapat mengelola akun warga/relawan di RT sendiri.',
      );
    }
    return idx;
  }

  AdminResult _handleResetAccountPasswordAdmin(AdminCommand command) {
    final p = command.payload;
    final accountId = (p['account_id'] as String? ?? '').trim();
    final tempPassword = p['temporary_password'] as String? ?? '';
    if (tempPassword.length < 12) {
      throw AppFailure.validation(
        code: 'PASSWORD_POLICY_FAILED',
        userMessage: 'Sandi sementara baru wajib minimal 12 karakter.',
      );
    }
    final idx = _authorizeTargetAccountIndex(accountId);
    final target = _managedAccounts[idx];
    final nextEpoch = target.scopeEpoch + 1;
    // Password is NEVER persisted; existing sessions/devices are revoked by epoch bump.
    _managedAccounts[idx] = ManagedAccountView(
      accountId: target.accountId,
      membershipId: target.membershipId,
      username: target.username,
      role: target.role,
      areaId: target.areaId,
      areaLabel: target.areaLabel,
      householdId: target.householdId,
      householdCode: target.householdCode,
      residentId: target.residentId,
      residentName: target.residentName,
      disabled: target.disabled,
      mustChangePassword: true,
      scopeEpoch: nextEpoch,
      activeGrants: target.activeGrants,
    );
    return AdminResult(
      resourceId: target.accountId,
      version: nextEpoch,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleDisableAccountAdmin(AdminCommand command) {
    final p = command.payload;
    final accountId = (p['account_id'] as String? ?? '').trim();
    final reason = (p['reason'] as String? ?? '').trim();
    if (reason.isEmpty) {
      throw AppFailure.validation(
        code: 'REASON_REQUIRED',
        userMessage: 'Alasan penonaktifan akun wajib dicantumkan.',
      );
    }
    final idx = _authorizeTargetAccountIndex(accountId);
    final target = _managedAccounts[idx];
    final nextEpoch = target.scopeEpoch + 1;
    _managedAccounts[idx] = ManagedAccountView(
      accountId: target.accountId,
      membershipId: target.membershipId,
      username: target.username,
      role: target.role,
      areaId: target.areaId,
      areaLabel: target.areaLabel,
      householdId: target.householdId,
      householdCode: target.householdCode,
      residentId: target.residentId,
      residentName: target.residentName,
      disabled: true,
      mustChangePassword: target.mustChangePassword,
      scopeEpoch: nextEpoch,
      activeGrants: const <StaffGrantView>[],
    );
    if (target.residentId != null) {
      final rIdx = _residents.indexWhere((r) => r.id == target.residentId);
      if (rIdx != -1) {
        final res = _residents[rIdx];
        _residents[rIdx] = ResidentView(
          id: res.id,
          householdId: res.householdId,
          areaId: res.areaId,
          areaLabel: res.areaLabel,
          displayName: res.displayName,
          ageBand: res.ageBand,
          priorityBand: res.priorityBand,
          needCodes: res.needCodes,
          whereabouts: res.whereabouts,
          verifiedSiteId: res.verifiedSiteId,
          hasConflict: res.hasConflict,
          hasPendingLocalEvent: res.hasPendingLocalEvent,
          version: res.version,
          active: res.active,
          assessedSource: res.assessedSource,
          assessedAtUtc: res.assessedAtUtc,
          hasLinkedAccount: _managedAccounts.any(
            (a) => !a.disabled && a.residentId == res.id,
          ),
        );
      }
    }
    return AdminResult(
      resourceId: target.accountId,
      version: nextEpoch,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  /// Test helper to force an issued staff grant into an expired timestamp.
  void expireGrantForTesting(String grantId) {
    final past = DateTime.now().toUtc().subtract(const Duration(minutes: 5));
    for (var i = 0; i < _managedAccounts.length; i++) {
      final acc = _managedAccounts[i];
      if (!acc.activeGrants.any((g) => g.id == grantId)) continue;
      _managedAccounts[i] = ManagedAccountView(
        accountId: acc.accountId,
        membershipId: acc.membershipId,
        username: acc.username,
        role: acc.role,
        areaId: acc.areaId,
        areaLabel: acc.areaLabel,
        householdId: acc.householdId,
        householdCode: acc.householdCode,
        residentId: acc.residentId,
        residentName: acc.residentName,
        disabled: acc.disabled,
        mustChangePassword: acc.mustChangePassword,
        scopeEpoch: acc.scopeEpoch,
        activeGrants: acc.activeGrants
            .map(
              (g) => g.id == grantId
                  ? StaffGrantView(
                      id: g.id,
                      membershipId: g.membershipId,
                      capability: g.capability,
                      mode: g.mode,
                      areaId: g.areaId,
                      areaLabel: g.areaLabel,
                      siteId: g.siteId,
                      siteLabel: g.siteLabel,
                      operationId: g.operationId,
                      expiresAtUtc: past,
                      revokedAtUtc: g.revokedAtUtc,
                    )
                  : g,
            )
            .toList(growable: false),
      );
      _emitAll();
      return;
    }
  }

  AdminResult _handleIssueGrantAdmin(AdminCommand command) {
    final p = command.payload;
    final membershipId = (p['membership_id'] as String? ?? '').trim();
    final capability = (p['capability'] as String? ?? '').trim();
    final modeWire = (p['mode'] as String? ?? 'operational')
        .trim()
        .toLowerCase();
    final areaId = (p['area_id'] as String?)?.trim();
    final siteId = (p['site_id'] as String?)?.trim();
    final expiryHours = p['expiry_hours'] as int? ?? 24;

    if (membershipId == _session.membershipId) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Tidak dapat menerbitkan izin delegasi untuk diri sendiri.',
      );
    }
    const validCapabilities = <String>{
      'verify_whereabouts',
      'review_conflict',
      'manage_sites',
      'manage_operation',
      'manage_roster',
      'issue_grants',
      'transcribe_paper',
      'contingency_record',
      'review_priority',
    };
    if (!validCapabilities.contains(capability)) {
      throw AppFailure.validation(
        code: 'INVALID_CAPABILITY',
        userMessage: 'Jenis izin delegasi tidak valid.',
      );
    }
    if (expiryHours <= 0 || expiryHours > 720) {
      throw AppFailure.validation(
        code: 'INVALID_EXPIRY',
        userMessage: 'Masa berlaku izin harus antara 1 sampai 720 jam.',
      );
    }
    final idx = _managedAccounts.indexWhere(
      (a) => a.membershipId == membershipId && !a.disabled,
    );
    if (idx == -1) {
      throw AppFailure.validation(
        code: 'NOT_FOUND',
        userMessage: 'Akun petugas target tidak ditemukan atau nonaktif.',
      );
    }
    final target = _managedAccounts[idx];
    if (target.role == UserRole.warga) {
      throw AppFailure.validation(
        code: 'RESIDENT_GRANT_FORBIDDEN',
        userMessage: 'Izin delegasi staf tidak dapat diberikan ke akun warga.',
      );
    }
    if (_session.role != UserRole.koordinatorDesa &&
        (capability == 'issue_grants' ||
            target.role == UserRole.koordinatorRt ||
            target.role == UserRole.koordinatorDesa ||
            target.areaId != _session.areaId ||
            (areaId != null && areaId != _session.areaId))) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Tidak memiliki wewenang menerbitkan izin untuk cakupan ini.',
      );
    }

    final grantId = _uuid.v4();
    final mode = modeWire == 'drill' ? AppMode.drill : AppMode.operational;
    final areaLabel = areaId == null || areaId.isEmpty
        ? null
        : _areas.where((a) => a.id == areaId).firstOrNull?.name;
    final siteLabel = siteId == null || siteId.isEmpty
        ? null
        : _sites.where((s) => s.id == siteId).firstOrNull?.name;
    final grant = StaffGrantView(
      id: grantId,
      membershipId: target.membershipId,
      capability: capability,
      mode: mode,
      areaId: areaId?.isNotEmpty == true ? areaId : null,
      areaLabel: areaLabel,
      siteId: siteId?.isNotEmpty == true ? siteId : null,
      siteLabel: siteLabel,
      expiresAtUtc: DateTime.now().toUtc().add(Duration(hours: expiryHours)),
    );
    final nextEpoch = target.scopeEpoch + 1;
    _managedAccounts[idx] = ManagedAccountView(
      accountId: target.accountId,
      membershipId: target.membershipId,
      username: target.username,
      role: target.role,
      areaId: target.areaId,
      areaLabel: target.areaLabel,
      householdId: target.householdId,
      householdCode: target.householdCode,
      residentId: target.residentId,
      residentName: target.residentName,
      disabled: target.disabled,
      mustChangePassword: target.mustChangePassword,
      scopeEpoch: nextEpoch,
      activeGrants: <StaffGrantView>[...target.activeGrants, grant],
    );
    return AdminResult(
      resourceId: grantId,
      version: nextEpoch,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  AdminResult _handleRevokeGrantAdmin(AdminCommand command) {
    final p = command.payload;
    final grantId = (p['grant_id'] as String? ?? '').trim();
    for (var i = 0; i < _managedAccounts.length; i++) {
      final target = _managedAccounts[i];
      final hasGrant = target.activeGrants.any((g) => g.id == grantId);
      if (!hasGrant) continue;
      if (target.membershipId == _session.membershipId) {
        throw AppFailure.forbidden(
          code: 'FORBIDDEN',
          userMessage: 'Tidak dapat mencabut izin milik sendiri.',
        );
      }
      if (_session.role != UserRole.koordinatorDesa &&
          (target.role == UserRole.koordinatorRt ||
              target.role == UserRole.koordinatorDesa ||
              target.areaId != _session.areaId)) {
        throw AppFailure.forbidden(
          code: 'FORBIDDEN',
          userMessage: 'Tidak memiliki izin mencabut delegasi lintas wilayah.',
        );
      }
      final nextEpoch = target.scopeEpoch + 1;
      _managedAccounts[i] = ManagedAccountView(
        accountId: target.accountId,
        membershipId: target.membershipId,
        username: target.username,
        role: target.role,
        areaId: target.areaId,
        areaLabel: target.areaLabel,
        householdId: target.householdId,
        householdCode: target.householdCode,
        residentId: target.residentId,
        residentName: target.residentName,
        disabled: target.disabled,
        mustChangePassword: target.mustChangePassword,
        scopeEpoch: nextEpoch,
        activeGrants: target.activeGrants
            .where((g) => g.id != grantId)
            .toList(growable: false),
      );
      return AdminResult(
        resourceId: grantId,
        version: nextEpoch,
        requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
      );
    }
    throw AppFailure.validation(
      code: 'NOT_FOUND',
      userMessage: 'Izin delegasi tidak ditemukan.',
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
  Future<AppResult<SyncRunResult>> syncNow({
    AppMode? mode,
  }) => guardIo(() async {
    _assertCanMutateLocally();
    if (simulateOffline) throw AppFailure.offline();

    final now = DateTime.now().toUtc();
    var accepted = 0;
    var duplicate = 0;
    var conflict = 0;
    var rejected = 0;
    var pulledChanges = 0;

    for (final entry in _currentAccountOutbox) {
      if (mode != null && entry.mode != mode) continue;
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
                  refEntityKind: item.refEntityKind,
                  refEntityId: item.refEntityId,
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
  Stream<List<RoadReportView>> watchCommunityRoadReports(AppMode mode) =>
      _seeded(
        () => _visibleCommunityRoadReports(mode),
        _roadChangesCtrl.stream.map((_) => _visibleCommunityRoadReports(mode)),
      );

  @override
  Future<AppResult<EndorseRoadReportResult>> endorseRoadReport({
    required String reportId,
    required AppMode mode,
  }) => guardIo(() async {
    _assertCanMutateLocally();
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Persetujuan laporan jalan memerlukan koneksi aktif.',
      );
    }
    final list = _roadReports[mode] ?? const <_StoredRoadReport>[];
    final report = list.where((r) => r.reportId == reportId).firstOrNull;
    if (report == null) {
      throw AppFailure.notFound();
    }
    final actorId = _session.accountId!;
    if (report.reporterAccountId == actorId) {
      throw const AppFailure(
        kind: AppFailureKind.forbidden,
        code: 'SELF_APPROVAL_FORBIDDEN',
        userMessage: 'Pelapor tidak dapat menyetujui laporannya sendiri.',
      );
    }
    if (report.state == RoadReportState.rejected) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'ROAD_REPORT_ALREADY_RESOLVED',
        userMessage: 'Laporan ini sudah ditolak oleh koordinator.',
      );
    }
    final graph = _roadGraphs[mode];
    if (graph == null) {
      throw AppFailure.notFound();
    }
    if (report.state == RoadReportState.pending) {
      final added = report.endorserAccountIds.add(actorId);
      final now = DateTime.now().toUtc();
      if (added) {
        report.version += 1;
      }
      if (report.endorserAccountIds.length >= 2) {
        report.state = RoadReportState.verified;
        final restrictionState = report.category == RoadReportCategory.closed
            ? RoadRestrictionStatus.closed
            : RoadRestrictionStatus.limited;
        final reasonText =
            'Terverifikasi kolektif oleh 2 persetujuan warga/relawan (${report.category.label}).';
        report.verifyReason = reasonText;
        report.verifyDecision =
            report.category == RoadReportCategory.closed
            ? RoadVerifyDecision.closed
            : RoadVerifyDecision.limited;
        final newRevision = graph.routingRevision + 1;
        final updatedSegments = graph.segments
            .map(
              (s) => s.segmentId == report.segmentId
                  ? s.copyWith(
                      status: () => restrictionState,
                      restrictionReason: () => reasonText,
                    )
                  : s,
            )
            .toList(growable: false);
        _roadGraphs[mode] = graph.copyWith(
          routingRevision: newRevision,
          asOfUtc: now,
          segments: updatedSegments,
        );
        _inbox.insert(
          0,
          InboxItemView(
            id: 'road-restriction:${report.segmentId}:$newRevision',
            kind: 'road_restriction',
            title: 'Status akses jalan terverifikasi kolektif',
            body: '${report.segmentLabel}: $reasonText',
            createdAtUtc: now,
            isRead: false,
          ),
        );
        _lastServerContactUtc = now;
        _emitAll();
        return EndorseRoadReportResult(
          report: _toRoadReportView(report),
          routingRevision: newRevision,
          restrictionStatus: restrictionState,
          reason: reasonText,
        );
      }
      _lastServerContactUtc = now;
      _emitAll();
      return EndorseRoadReportResult(
        report: _toRoadReportView(report),
        routingRevision: graph.routingRevision,
      );
    }
    return EndorseRoadReportResult(
      report: _toRoadReportView(report),
      routingRevision: graph.routingRevision,
    );
  });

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
      photoDataUrl: command.photoDataUrl?.trim().isEmpty == true
          ? null
          : command.photoDataUrl?.trim(),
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
        userMessage: 'Alasan verifikasi wajib diisi (1â€“240 karakter).',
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
  Future<AppResult<CorridorRouteView>> calculateCorridorRoute({
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
    AppMode? mode,
  }) => guardIo(() async {
    final targetMode = mode ?? _session.appMode;
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Perhitungan rute membutuhkan koneksi ke server.',
      );
    }
    final snapshot = _roadGraphs[targetMode];
    if (snapshot == null) {
      throw AppFailure.notFound();
    }
    return CorridorRouter.calculate(
      snapshot: snapshot,
      sites: _sites,
      startNodeId: startNodeId,
      destinationSiteId: destinationSiteId,
      profile: profile,
      nowUtc: DateTime.now().toUtc(),
    );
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
  void setForeground(bool isForeground) {
    // SIMULASI has no server wake stream, so a foreground flag changes nothing
    // here; reporting a connected stream would be a lie.
  }

  @override
  bool get supportsHandovers => true;

  List<HandoverRecordView> _visibleHandovers(AppMode mode) {
    if (!_canReadPrivateScope ||
        _session.role == UserRole.guest ||
        _session.role == UserRole.warga) {
      return const <HandoverRecordView>[];
    }
    return _handovers
        .where((item) => item.mode == mode)
        .toList(growable: false);
  }

  @override
  Stream<List<HandoverRecordView>> watchHandovers(AppMode mode) => _seeded(
    () => _visibleHandovers(mode),
    _handoverChangesCtrl.stream.map((_) => _visibleHandovers(mode)),
  );

  @override
  Future<AppResult<List<HandoverRecipientView>>> fetchHandoverRecipients() =>
      guardIo(() async {
        if (!_canReadPrivateScope || _session.role == UserRole.warga) {
          return const <HandoverRecipientView>[];
        }
        final selfId = _session.accountId;
        final isDesa = _session.role == UserRole.koordinatorDesa;
        final isRt = _session.role == UserRole.koordinatorRt;
        return _managedAccounts
            .where((a) {
              if (a.disabled || a.accountId == selfId) return false;
              if (a.role == UserRole.warga || a.role == UserRole.guest) {
                return false;
              }
              if (!isDesa && a.role == UserRole.koordinatorDesa) return false;
              if (isRt &&
                  _session.areaId != null &&
                  a.areaId != null &&
                  a.areaId != _session.areaId) {
                return false;
              }
              return true;
            })
            .map(
              (a) => HandoverRecipientView(
                accountId: a.accountId,
                username: a.username,
                role: a.role,
                areaId: a.areaId,
                areaLabel: a.areaLabel ?? 'Posko / Lintas RT',
              ),
            )
            .toList(growable: false);
      });

  @override
  Future<AppResult<HandoverRecordView>> createHandover(
    CreateHandoverCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.relawan,
        UserRole.petugasPosko,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    if (simulateOffline) {
      throw AppFailure.offline(
        message:
            'Koneksi terputus. Catatan lokal tetap aman di perangkat sampai serah terima dikirim online.',
      );
    }
    final idemClean = command.idempotencyKey.trim();
    if (idemClean.isEmpty) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Idempotency-Key serah terima wajib diisi.',
      );
    }
    final siteClean = command.siteOrAreaLabel.trim();
    final roleClean = command.incomingRoleLabel.trim();
    final noteClean = command.note?.trim();
    if (siteClean.isEmpty || roleClean.isEmpty) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Lokasi dan peran penerima serah terima wajib diisi.',
      );
    }
    final incomingAcc = command.incomingActorId == null
        ? null
        : _managedAccounts
              .where((a) => a.accountId == command.incomingActorId)
              .firstOrNull;
    final targetingDesa =
        incomingAcc?.role == UserRole.koordinatorDesa ||
        roleClean.toLowerCase().contains('koordinator desa');
    if (_session.role != UserRole.koordinatorDesa && targetingDesa) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Hanya Koordinator Desa yang dapat menyerahkan wewenang Koordinator Desa.',
      );
    }
    if ((_session.role == UserRole.relawan ||
            _session.role == UserRole.petugasPosko) &&
        (incomingAcc?.role == UserRole.koordinatorDesa ||
            (incomingAcc?.role == UserRole.koordinatorRt &&
                _session.role == UserRole.relawan) ||
            roleClean.toLowerCase().contains('koordinator desa') ||
            (roleClean.toLowerCase().contains('koordinator rt') &&
                _session.role == UserRole.relawan))) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Relawan hanya dapat melakukan serah terima ke sesama relawan atau petugas posko.',
      );
    }
    if (command.kind == HandoverKind.lostDevice &&
        (noteClean == null || noteClean.length < 5)) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage:
            'Isi keterangan ringkas perangkat hilang sebelum mencatat pencabutan akses.',
      );
    }
    final payloadHash = sha256
        .convert(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'action': 'create_handover',
              'mode': command.mode.wireName,
              'kind': command.kind.name,
              'incoming_role': roleClean,
              'site': siteClean,
              'note': noteClean?.isEmpty == true ? null : noteClean,
              'revoke': command.requiresDeviceRevoke,
            }),
          ),
        )
        .toString();
    final receiptKey =
        '${_session.accountId ?? ''}:${command.mode.wireName}:create:$idemClean';
    final cached = _handoverReceipts[receiptKey];
    if (cached != null) {
      if (cached.payloadHash == payloadHash) return cached.data;
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'IDEMPOTENCY_KEY_REUSE',
        userMessage:
            'Idempotency-Key serah terima sudah dipakai dengan isi berbeda.',
      );
    }

    final outgoingAcc = _managedAccounts
        .where((a) => a.accountId == _session.accountId)
        .firstOrNull;
    final outgoingRoleLabel = switch (_session.role) {
      UserRole.koordinatorDesa => 'Koordinator Desa',
      UserRole.koordinatorRt => 'Koordinator RT',
      UserRole.petugasPosko => 'Petugas Posko',
      UserRole.relawan => 'Relawan Lapangan',
      _ => 'Petugas Jaga',
    };
    final outgoingLabel = outgoingAcc != null
        ? '${_accountDisplayLabel(outgoingAcc)} ($outgoingRoleLabel)'
        : outgoingRoleLabel;
    final incomingActorLabel =
        command.incomingActorLabel?.trim().isNotEmpty == true
        ? command.incomingActorLabel!.trim()
        : incomingAcc != null
        ? _accountDisplayLabel(incomingAcc)
        : null;
    final now = DateTime.now().toUtc();
    final created = HandoverRecordView(
      id: _uuid.v4(),
      mode: command.mode,
      kind: command.kind,
      outgoingAccountId: _session.accountId ?? '',
      outgoingActorLabel: outgoingLabel,
      incomingRoleLabel: roleClean,
      siteOrAreaLabel: siteClean,
      outgoingPendingCount: command.outgoingPendingCount,
      unresolvedCaseCount: command.unresolvedCaseCount,
      requiresDeviceRevoke: command.requiresDeviceRevoke,
      createdAtUtc: now,
      status: HandoverStatus.waitingAck,
      note: noteClean?.isEmpty == true ? null : noteClean,
      operationId: command.operationId,
      siteId: command.siteId,
      incomingActorId: command.incomingActorId,
      incomingActorLabel: incomingActorLabel,
      targetActorLabel: command.targetActorLabel,
      targetDeviceLabel: command.targetDeviceLabel,
    );
    _handovers.insert(0, created);
    _handoverReceipts[receiptKey] = (payloadHash: payloadHash, data: created);
    _lastServerContactUtc = now;
    _emitAll();
    return created;
  });

  @override
  Future<AppResult<HandoverRecordView>> acknowledgeHandover(
    AckHandoverCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.petugasPosko,
        UserRole.koordinatorRt,
        UserRole.koordinatorDesa,
      },
    );
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Konfirmasi serah terima memerlukan koneksi internet.',
      );
    }
    final idemClean = command.idempotencyKey.trim();
    if (idemClean.isEmpty) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Idempotency-Key konfirmasi serah terima wajib diisi.',
      );
    }
    final payloadHash = sha256
        .convert(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'action': 'ack_handover',
              'mode': command.mode.wireName,
              'handover_id': command.handoverId,
            }),
          ),
        )
        .toString();
    final receiptKey =
        '${_session.accountId ?? ''}:${command.mode.wireName}:ack:$idemClean';
    final cached = _handoverReceipts[receiptKey];
    if (cached != null) {
      if (cached.payloadHash == payloadHash) return cached.data;
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'IDEMPOTENCY_KEY_REUSE',
        userMessage:
            'Idempotency-Key konfirmasi serah terima sudah dipakai untuk catatan lain.',
      );
    }

    final idx = _handovers.indexWhere(
      (h) => h.id == command.handoverId && h.mode == command.mode,
    );
    if (idx == -1) {
      throw AppFailure.notFound();
    }
    final current = _handovers[idx];
    if (current.outgoingAccountId == _session.accountId) {
      throw AppFailure.forbidden(
        code: 'SELF_HANDOVER_ACK_FORBIDDEN',
        userMessage:
            'Penerima serah terima harus petugas atau koordinator lain.',
      );
    }
    if (current.status == HandoverStatus.acknowledged) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'HANDOVER_ALREADY_ACKNOWLEDGED',
        userMessage: 'Serah terima ini sudah diterima petugas sebelumnya.',
      );
    }
    final now = DateTime.now().toUtc();
    final ackLabel = switch (_session.role) {
      UserRole.koordinatorDesa => 'Koordinator Desa',
      UserRole.koordinatorRt => 'Koordinator RT',
      UserRole.petugasPosko => 'Petugas Posko',
      _ => 'Petugas Penerima',
    };
    final updated = HandoverRecordView(
      id: current.id,
      mode: current.mode,
      kind: current.kind,
      outgoingAccountId: current.outgoingAccountId,
      outgoingActorLabel: current.outgoingActorLabel,
      incomingRoleLabel: current.incomingRoleLabel,
      siteOrAreaLabel: current.siteOrAreaLabel,
      outgoingPendingCount: current.outgoingPendingCount,
      unresolvedCaseCount: current.unresolvedCaseCount,
      requiresDeviceRevoke: current.requiresDeviceRevoke,
      createdAtUtc: current.createdAtUtc,
      status: HandoverStatus.acknowledged,
      note: current.note,
      acknowledgedAtUtc: now,
      acknowledgedByLabel: ackLabel,
    );
    _handovers[idx] = updated;
    _handoverReceipts[receiptKey] = (payloadHash: payloadHash, data: updated);
    _lastServerContactUtc = now;
    _emitAll();
    return updated;
  });

  @override
  bool get supportsRecoveryLifecycle => true;

  @override
  bool get supportsRecovery => supportsRecoveryLifecycle;

  void _seedRecoveryFixtures(DateTime now) {
    _phasesByMode
      ..clear()
      ..[AppMode.operational] = LifecyclePhaseView(
        communityId: _communityId,
        mode: AppMode.operational,
        dataMode: DataMode.fixture,
        phase: DisasterPhase.preparedness,
        authorityRef: 'SK-BPBD-2026-04',
        authoritySource: 'BPBD Kabupaten Sleman',
        authorityIssuedAtUtc: now.subtract(const Duration(hours: 6)),
        operationId: '10000000-0000-4000-8000-000000000401',
        version: 1,
        updatedAtUtc: now.subtract(const Duration(hours: 6)),
        manualAuthorityOnly: true,
      )
      ..[AppMode.drill] = const LifecyclePhaseView(
        communityId: _communityId,
        mode: AppMode.drill,
        dataMode: DataMode.fixture,
        phase: DisasterPhase.preparedness,
        version: 0,
        manualAuthorityOnly: true,
      );

    final rt2Case = RecoveryCaseView(
      caseId: '10000000-0000-4000-8000-000000000c01',
      mode: AppMode.operational,
      dataMode: DataMode.fixture,
      sourceOperationId: '10000000-0000-4000-8000-000000000401',
      originalHelpId: '10000000-0000-4000-8000-000000000702',
      subjectKind: 'household',
      subjectRef: _wargaOwnHouseholdId,
      subjectLabel: 'Keluarga RT 02',
      areaId: _rt2AreaId,
      category: 'information_access',
      status: RecoveryCaseStatus.open,
      assigneeMembershipId: _relawanMembershipId,
      assigneeRef: 'Relawan Lapangan RT 02',
      assigneeLabel: 'Relawan Lapangan RT 02',
      nextReviewAtUtc: now.add(const Duration(days: 1)),
      version: 1,
      createdAtUtc: now.subtract(const Duration(hours: 3)),
      updatedAtUtc: now.subtract(const Duration(hours: 3)),
    );
    final rt1Case = RecoveryCaseView(
      caseId: '10000000-0000-4000-8000-000000000c02',
      mode: AppMode.operational,
      dataMode: DataMode.fixture,
      sourceOperationId: '10000000-0000-4000-8000-000000000401',
      originalHelpId: '10000000-0000-4000-8000-000000000701',
      subjectKind: 'resident',
      subjectRef: '10000000-0000-4000-8000-000000000602',
      subjectLabel: _fixtureNames[1],
      areaId: _rt1AreaId,
      category: 'mobility',
      status: RecoveryCaseStatus.inProgress,
      assigneeLabel: 'Belum ditugaskan',
      nextReviewAtUtc: now.add(const Duration(days: 2)),
      version: 1,
      createdAtUtc: now.subtract(const Duration(hours: 4)),
      updatedAtUtc: now.subtract(const Duration(hours: 2)),
    );

    _recoveryCasesByMode
      ..clear()
      ..[AppMode.operational] = <RecoveryCaseView>[rt2Case, rt1Case]
      ..[AppMode.drill] = <RecoveryCaseView>[];

    _recoveryHistoryByMode
      ..clear()
      ..[AppMode.operational] = <String, List<RecoveryCaseHistoryEntry>>{
        rt2Case.caseId: <RecoveryCaseHistoryEntry>[
          RecoveryCaseHistoryEntry(
            id: '10000000-0000-4000-8000-000000000d01',
            caseId: rt2Case.caseId,
            action: 'CREATED',
            oldStatus: null,
            newStatus: RecoveryCaseStatus.open,
            oldVersion: null,
            newVersion: 1,
            reason:
                'Pembukaan tindak lanjut akses informasi dari permintaan bantuan.',
            actorLabel: 'Koordinator Desa',
            createdAtUtc: now.subtract(const Duration(hours: 3)),
          ),
        ],
        rt1Case.caseId: <RecoveryCaseHistoryEntry>[
          RecoveryCaseHistoryEntry(
            id: '10000000-0000-4000-8000-000000000d02',
            caseId: rt1Case.caseId,
            action: 'CREATED',
            oldStatus: null,
            newStatus: RecoveryCaseStatus.open,
            oldVersion: null,
            newVersion: 1,
            reason: 'Tindak lanjut mobilitas warga RT 01.',
            actorLabel: 'Koordinator Desa',
            createdAtUtc: now.subtract(const Duration(hours: 4)),
          ),
          RecoveryCaseHistoryEntry(
            id: '10000000-0000-4000-8000-000000000d03',
            caseId: rt1Case.caseId,
            action: 'PROGRESS',
            oldStatus: RecoveryCaseStatus.open,
            newStatus: RecoveryCaseStatus.inProgress,
            oldVersion: 1,
            newVersion: 2,
            reason: 'Relawan menjadwalkan penjemputan lanjutan.',
            actorLabel: 'Koordinator RT 01',
            createdAtUtc: now.subtract(const Duration(hours: 2)),
          ),
        ],
      }
      ..[AppMode.drill] = <String, List<RecoveryCaseHistoryEntry>>{};

    _evaluationsByMode
      ..clear()
      ..[AppMode.operational] = <OperationEvaluationView>[]
      ..[AppMode.drill] = <OperationEvaluationView>[];
  }

  AdminResult _handleCloseOperationAdmin(AdminCommand command) {
    final op = _activeOperation;
    if (op == null) {
      throw AppFailure.validation(
        code: 'NO_ACTIVE_OPERATION',
        userMessage: 'Tidak ada operasi aktif untuk ditutup.',
      );
    }
    if (command.expectedVersion != null &&
        op.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Versi operasi telah berubah; muat ulang sebelum menutup.',
      );
    }
    final nextVer = op.version + 1;
    _activeOperation = OperationView(
      id: op.id,
      communityId: op.communityId,
      mode: op.mode,
      volcanoId: op.volcanoId,
      authorityRef: op.authorityRef,
      authoritySource: op.authoritySource,
      status: 'CLOSED',
      targetPersonCount: op.targetPersonCount,
      verifiedCount: op.verifiedCount,
      conflictCount: op.conflictCount,
      version: nextVer,
      issuedAtUtc: op.issuedAtUtc,
    );

    // Carry over unresolved help requests automatically on closure without
    // modifying help request status or duplicating existing cases.
    final now = DateTime.now().toUtc();
    final modeCases = _recoveryCasesByMode.putIfAbsent(
      op.mode,
      () => <RecoveryCaseView>[],
    );
    final modeHist = _recoveryHistoryByMode.putIfAbsent(
      op.mode,
      () => <String, List<RecoveryCaseHistoryEntry>>{},
    );
    for (final req in _helpRequests) {
      if (const {'RESOLVED', 'CANCELLED'}.contains(req.status)) continue;
      if (modeCases.any((c) => c.originalHelpId == req.id)) continue;
      final caseId = _uuid.v4();
      final areaId = _areaIdForSubject(req.subjectKind, req.subjectId);
      final subjectLabel = req.subjectKind == 'household'
          ? _householdDisplayLabel(req.subjectId, areaId: areaId)
          : req.subjectLabel;
      modeCases.insert(
        0,
        RecoveryCaseView(
          caseId: caseId,
          mode: op.mode,
          dataMode: _session.dataMode,
          sourceOperationId: op.id,
          originalHelpId: req.id,
          subjectKind: req.subjectKind,
          subjectRef: req.subjectId,
          subjectLabel: subjectLabel,
          areaId: areaId,
          category: req.category,
          status: RecoveryCaseStatus.open,
          assigneeLabel: 'Belum ditugaskan',
          version: 1,
          createdAtUtc: now,
          updatedAtUtc: now,
        ),
      );
      modeHist[caseId] = <RecoveryCaseHistoryEntry>[
        RecoveryCaseHistoryEntry(
          id: _uuid.v4(),
          caseId: caseId,
          action: 'CARRYOVER',
          oldStatus: null,
          newStatus: RecoveryCaseStatus.open,
          oldVersion: null,
          newVersion: 1,
          reason:
              'Dibawa otomatis saat operasi ditutup agar kebutuhan warga tetap terpantau.',
          actorLabel: 'Sistem Pemulihan',
          createdAtUtc: now,
        ),
      ];
    }

    return AdminResult(
      resourceId: op.id,
      version: nextVer,
      requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
    );
  }

  String _householdDisplayLabel(String householdId, {String? areaId}) {
    if (areaId == _rt1AreaId) return 'Keluarga RT 01';
    if (areaId == _rt2AreaId) return 'Keluarga RT 02';
    final hh = _households.where((h) => h.id == householdId).firstOrNull;
    if (hh?.areaId == _rt1AreaId) return 'Keluarga RT 01';
    if (hh?.areaId == _rt2AreaId) return 'Keluarga RT 02';
    return 'Keluarga terdampak';
  }

  bool _canAccessRecoveryMode(AppMode mode) {
    if (!_canReadPrivateScope) return false;
    if (mode == AppMode.drill &&
        _session.role != UserRole.koordinatorDesa &&
        _session.role != UserRole.koordinatorRt &&
        !_session.capabilities.contains('manage_recovery')) {
      return false;
    }
    return true;
  }

  String _opaqueSubjectRef(String kind, String id) {
    final clean = id.replaceAll('-', '');
    final short = clean.length >= 12 ? clean.substring(0, 12) : clean;
    return switch (kind) {
      'household' => 'hh:$short',
      'resident' => 'res:$short',
      _ => 'subj:$short',
    };
  }

  String _opaqueStaffRef(String membershipId) {
    final clean = membershipId.replaceAll('-', '');
    final short = clean.length >= 12 ? clean.substring(0, 12) : clean;
    return 'staff:$short';
  }

  bool _hasScopedVolunteerRecoveryGrant({
    required AppMode mode,
    String? areaId,
    required Set<String> capabilities,
  }) {
    if (_session.role != UserRole.relawan) return false;
    final hasCap = _session.capabilities.any(capabilities.contains);
    if (!hasCap) return false;
    if (_session.areaId != null &&
        areaId != null &&
        _session.areaId != areaId) {
      return false;
    }
    final memberId = _session.membershipId;
    if (memberId == null) return false;
    final now = DateTime.now().toUtc();
    final scopedGrants = _managedAccounts
        .where((a) => a.membershipId == memberId && !a.disabled)
        .expand((a) => a.activeGrants)
        .where((g) => g.expiresAtUtc == null || g.expiresAtUtc!.isAfter(now));
    if (scopedGrants.isEmpty) {
      return true;
    }
    return scopedGrants.any(
      (g) =>
          g.mode == mode &&
          capabilities.contains(g.capability) &&
          (g.areaId == null || areaId == null || g.areaId == areaId),
    );
  }

  List<RecoveryCaseView> _scopedRecoveryCases(AppMode mode) {
    if (!_canAccessRecoveryMode(mode)) return const <RecoveryCaseView>[];
    final all = _recoveryCasesByMode[mode] ?? const <RecoveryCaseView>[];
    Iterable<RecoveryCaseView> filtered;
    switch (_session.role) {
      case UserRole.warga:
        final ownResidentIds = _residents
            .where((r) => r.householdId == _wargaOwnHouseholdId)
            .map((r) => r.id)
            .toSet();
        filtered = all.where(
          (c) =>
              (c.subjectKind == 'household' &&
                  (c.subjectRef == _wargaOwnHouseholdId ||
                      c.subjectRef ==
                          _opaqueSubjectRef(
                            'household',
                            _wargaOwnHouseholdId,
                          ))) ||
              (c.subjectKind == 'resident' &&
                  ownResidentIds.any(
                    (id) =>
                        c.subjectRef == id ||
                        c.subjectRef == _opaqueSubjectRef('resident', id),
                  )),
        );
      case UserRole.relawan:
        filtered = all.where(
          (c) =>
              c.assigneeMembershipId == _session.membershipId ||
              _hasScopedVolunteerRecoveryGrant(
                mode: mode,
                areaId: c.areaId,
                capabilities: const {
                  'manage_recovery',
                  'manage_operation',
                  'review_conflict',
                },
              ),
        );
      case UserRole.koordinatorRt:
        filtered = all.where((c) => c.areaId == _session.areaId);
      case UserRole.koordinatorDesa:
      case UserRole.petugasPosko:
        filtered = all;
      case UserRole.guest:
        return const <RecoveryCaseView>[];
    }
    return filtered
        .map(
          (c) => RecoveryCaseView(
            caseId: c.caseId,
            mode: c.mode,
            dataMode: c.dataMode,
            sourceOperationId: c.sourceOperationId,
            originalHelpId: c.originalHelpId,
            subjectKind: c.subjectKind,
            subjectRef: c.subjectRef,
            subjectLabel: c.subjectLabel,
            areaId: c.areaId,
            category: c.category,
            status: c.status,
            assigneeMembershipId: c.assigneeMembershipId,
            assigneeRef: _session.role == UserRole.warga ? null : c.assigneeRef,
            assigneeLabel: _session.role == UserRole.warga
                ? (c.assigneeMembershipId != null ? 'Petugas ditugaskan' : null)
                : c.assigneeLabel,
            assignedToMe:
                c.assigneeMembershipId != null &&
                c.assigneeMembershipId == _session.membershipId,
            nextReviewAtUtc: c.nextReviewAtUtc,
            evidenceRef: c.evidenceRef,
            version: c.version,
            createdAtUtc: c.createdAtUtc,
            updatedAtUtc: c.updatedAtUtc,
            isLocalPending: c.isLocalPending,
          ),
        )
        .toList(growable: false);
  }

  @override
  Stream<LifecyclePhaseView?> watchLifecyclePhase(AppMode mode) async* {
    LifecyclePhaseView? current() {
      if (!_canReadPrivateScope) return null;
      return _phasesByMode[mode];
    }

    yield current();
    await for (final _ in _recoveryChangesCtrl.stream) {
      yield current();
    }
  }

  @override
  Stream<List<RecoveryCaseView>> watchRecoveryCases(AppMode mode) async* {
    yield _scopedRecoveryCases(mode);
    await for (final _ in _recoveryChangesCtrl.stream) {
      yield _scopedRecoveryCases(mode);
    }
  }

  @override
  Stream<List<RecoveryCaseHistoryEntry>> watchRecoveryCaseHistory(
    String caseId,
    AppMode mode,
  ) async* {
    List<RecoveryCaseHistoryEntry> current() {
      final visible = _scopedRecoveryCases(mode);
      if (!visible.any((c) => c.caseId == caseId)) {
        return const <RecoveryCaseHistoryEntry>[];
      }
      final hist =
          _recoveryHistoryByMode[mode]?[caseId] ??
          const <RecoveryCaseHistoryEntry>[];
      return List<RecoveryCaseHistoryEntry>.unmodifiable(hist.reversed);
    }

    yield current();
    await for (final _ in _recoveryChangesCtrl.stream) {
      yield current();
    }
  }

  OperationEvaluationView? _buildOperationEvaluation(
    AppMode mode, {
    required bool externalView,
    int? snapshotVersion,
    String? notes,
    DateTime? asOfUtc,
  }) {
    if (!_canAccessRecoveryMode(mode) || _session.role == UserRole.warga) {
      return null;
    }
    final op = _activeOperation;
    if (op == null) return null;

    final isRtScoped = _session.role == UserRole.koordinatorRt;
    final areaFilter = isRtScoped ? _session.areaId : null;
    final scopedTargets = _residents
        .where(
          (r) =>
              r.active &&
              (areaFilter == null || r.areaId == areaFilter) &&
              (_operationTargetResidentIds.contains(r.id) ||
                  r.areaId == _rt1AreaId ||
                  r.areaId == _rt2AreaId),
        )
        .toList(growable: false);

    var verifiedShelter = 0;
    var verifiedAssembly = 0;
    var verifiedDeparted = 0;
    var verifiedElsewhere = 0;
    var verifiedCheckedOut = 0;
    var verifiedReturned = 0;
    var reportedUnverified = 0;
    var unknownCount = 0;
    var conflictCount = 0;
    var unmetNeeds = 0;

    for (final r in scopedTargets) {
      if (r.needCodes.isNotEmpty) unmetNeeds++;
      if (r.hasConflict) {
        conflictCount++;
        continue;
      }
      switch (r.whereabouts) {
        case WhereaboutsStatus.verifiedShelter:
          verifiedShelter++;
        case WhereaboutsStatus.verifiedAssembly:
          verifiedAssembly++;
        case WhereaboutsStatus.verifiedDeparted:
          verifiedDeparted++;
        case WhereaboutsStatus.verifiedElsewhere:
          verifiedElsewhere++;
        case WhereaboutsStatus.verifiedCheckedOut:
          verifiedCheckedOut++;
        case WhereaboutsStatus.verifiedReturned:
          verifiedReturned++;
        case WhereaboutsStatus.reportedHome:
        case WhereaboutsStatus.reportedElsewhere:
        case WhereaboutsStatus.reportedInTransit:
          reportedUnverified++;
        case WhereaboutsStatus.unknown:
          unknownCount++;
      }
    }

    final openHelp = _helpRequests
        .where(
          (h) =>
              !const {'RESOLVED', 'CANCELLED'}.contains(h.status) &&
              (areaFilter == null ||
                  _areaIdForSubject(h.subjectKind, h.subjectId) == areaFilter),
        )
        .length;

    final cases = (_recoveryCasesByMode[mode] ?? const <RecoveryCaseView>[])
        .where((c) => areaFilter == null || c.areaId == areaFilter)
        .toList(growable: false);
    final casesOpen = cases
        .where(
          (c) =>
              c.status == RecoveryCaseStatus.open ||
              c.status == RecoveryCaseStatus.inProgress ||
              c.status == RecoveryCaseStatus.waitingVerification,
        )
        .length;
    final casesResolved = cases
        .where((c) => c.status == RecoveryCaseStatus.resolved)
        .length;
    final casesClosed = cases
        .where((c) => c.status == RecoveryCaseStatus.closed)
        .length;

    var anySuppressed = false;
    (int?, bool) suppressSmall(int raw) {
      if (externalView && raw > 0 && raw < 5) {
        return (null, true);
      }
      return (raw, false);
    }

    final areaBreakdown = <AreaEvaluationCellView>[];
    for (final area in _areas) {
      if (areaFilter != null && area.id != areaFilter) continue;
      final areaResidents = scopedTargets
          .where((r) => r.areaId == area.id)
          .toList(growable: false);
      final totalRaw = areaResidents.length;
      final shelterRaw = areaResidents
          .where(
            (r) =>
                !r.hasConflict &&
                r.whereabouts == WhereaboutsStatus.verifiedShelter,
          )
          .length;
      final otherRaw = areaResidents
          .where(
            (r) =>
                !r.hasConflict &&
                (r.whereabouts == WhereaboutsStatus.verifiedAssembly ||
                    r.whereabouts == WhereaboutsStatus.verifiedDeparted ||
                    r.whereabouts == WhereaboutsStatus.verifiedElsewhere ||
                    r.whereabouts == WhereaboutsStatus.verifiedCheckedOut ||
                    r.whereabouts == WhereaboutsStatus.verifiedReturned),
          )
          .length;
      final unkRaw = areaResidents
          .where(
            (r) => !r.hasConflict && r.whereabouts == WhereaboutsStatus.unknown,
          )
          .length;

      final (totalVal, s1) = suppressSmall(totalRaw);
      final (shelterVal, s2) = suppressSmall(shelterRaw);
      final (otherVal, s3) = suppressSmall(otherRaw);
      final (unkVal, s4) = suppressSmall(unkRaw);
      final cellSup = s1 || s2 || s3 || s4;
      if (cellSup) anySuppressed = true;
      areaBreakdown.add(
        AreaEvaluationCellView(
          areaLabel: area.name,
          totalTargets: totalVal,
          verifiedShelter: shelterVal,
          verifiedOther: otherVal,
          unknown: unkVal,
          suppressed: cellSup,
        ),
      );
    }

    final storedList = _evaluationsByMode[mode];
    final latestStored = storedList != null && storedList.isNotEmpty
        ? storedList.last
        : null;

    return OperationEvaluationView(
      operationId: op.id,
      mode: mode,
      dataMode: _session.dataMode,
      operationStatus: op.status,
      snapshotVersion: snapshotVersion ?? latestStored?.snapshotVersion,
      smallCellSuppressed: anySuppressed,
      externalView: externalView,
      notes: notes ?? latestStored?.notes,
      asOfUtc: asOfUtc ?? latestStored?.asOfUtc ?? DateTime.now().toUtc(),
      initialTargetsCount: scopedTargets.length,
      activeTargetsCount: scopedTargets.length,
      verifiedShelter: verifiedShelter,
      verifiedAssembly: verifiedAssembly,
      verifiedDeparted: verifiedDeparted,
      verifiedElsewhere: verifiedElsewhere,
      verifiedCheckedOut: verifiedCheckedOut,
      verifiedReturned: verifiedReturned,
      reportedUnverified: reportedUnverified,
      unknown: unknownCount,
      conflicts: conflictCount,
      unlistedVisitorsUnmatched: isRtScoped ? null : 1,
      unmetNeedsOpen: unmetNeeds,
      helpRequestsOpen: openHelp,
      recoveryCasesOpen: casesOpen,
      recoveryCasesResolved: casesResolved,
      recoveryCasesClosed: casesClosed,
      areaBreakdown: List<AreaEvaluationCellView>.unmodifiable(areaBreakdown),
      disclaimer:
          'Ringkasan dihitung dari data otoritatif; bukan klaim keselamatan.',
    );
  }

  @override
  Stream<OperationEvaluationView?> watchOperationEvaluation(
    AppMode mode, {
    bool externalView = false,
  }) async* {
    yield _buildOperationEvaluation(mode, externalView: externalView);
    await for (final _ in _recoveryChangesCtrl.stream) {
      yield _buildOperationEvaluation(mode, externalView: externalView);
    }
  }

  @override
  Future<AppResult<LifecyclePhaseView>> transitionLifecyclePhase(
    TransitionPhaseCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    if (_session.role != UserRole.koordinatorDesa || _session.areaId != null) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Hanya Koordinator Desa yang dapat mengganti fase bencana komunitas.',
      );
    }
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Perubahan fase bencana memerlukan koneksi internet.',
      );
    }
    final cleanRef = command.authorityRef.trim();
    final cleanSource = command.authoritySource.trim();
    final cleanReason = command.reason.trim();
    if (cleanRef.isEmpty || cleanRef.length > 128) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Nomor rujukan otoritas resmi wajib diisi (1-128 huruf).',
      );
    }
    if (cleanSource.isEmpty || cleanSource.length > 120) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Lembaga penerbit rujukan wajib diisi (1-120 huruf).',
      );
    }
    if (cleanReason.isEmpty || cleanReason.length > 240) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Alasan peralihan fase wajib diisi (1-240 huruf).',
      );
    }

    final payloadHash = sha256
        .convert(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'action': 'transition_phase',
              'mode': command.mode.wireName,
              'expected_version': command.expectedVersion,
              'phase': command.phase.wireName,
              'authority_ref': cleanRef,
              'authority_source': cleanSource,
              'reason': cleanReason,
            }),
          ),
        )
        .toString();
    final receiptKey =
        '${_session.accountId ?? ''}:${command.mode.wireName}:phase:${command.idempotencyKey}';
    final cached = _recoveryReceipts[receiptKey];
    if (cached != null) {
      if (cached.payloadHash == payloadHash) {
        return cached.data as LifecyclePhaseView;
      }
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'IDEMPOTENCY_KEY_REUSE',
        userMessage: 'Idempotency-Key transisi fase sudah terpakai.',
      );
    }

    final current = _phasesByMode[command.mode];
    final currentVersion = current?.version ?? 0;
    if (currentVersion > 0 && command.expectedVersion != currentVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage:
            'Versi fase bencana telah berubah; muat ulang sebelum mengirim ulang.',
      );
    }
    if (currentVersion == 0 &&
        command.expectedVersion != null &&
        command.expectedVersion != 0) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage: 'Fase belum diinisialisasi; gunakan versi 0 atau kosong.',
      );
    }

    final now = DateTime.now().toUtc();
    final updated = LifecyclePhaseView(
      communityId: _session.communityId ?? _communityId,
      mode: command.mode,
      dataMode: _session.dataMode,
      phase: command.phase,
      authorityRef: cleanRef,
      authoritySource: cleanSource,
      authorityIssuedAtUtc: command.authorityIssuedAtUtc.toUtc(),
      operationId: command.operationId ?? _activeOperation?.id,
      version: currentVersion + 1,
      updatedAtUtc: now,
      manualAuthorityOnly: true,
    );
    _phasesByMode[command.mode] = updated;
    _recoveryReceipts[receiptKey] = (payloadHash: payloadHash, data: updated);
    _lastServerContactUtc = now;
    _emitAll();
    return updated;
  });

  @override
  Future<AppResult<RecoveryCaseView>> createRecoveryCase(
    CreateRecoveryCaseCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    if (_session.role != UserRole.koordinatorDesa &&
        _session.role != UserRole.koordinatorRt &&
        !_session.capabilities.contains('manage_recovery')) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Hanya koordinator atau pemegang izin pemulihan yang dapat membuka kasus.',
      );
    }
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Pembukaan kasus pemulihan memerlukan koneksi internet.',
      );
    }
    final cleanCategory = command.category.trim();
    if (cleanCategory.isEmpty || cleanCategory.length > 64) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Kategori kasus pemulihan wajib diisi (1-64 huruf).',
      );
    }
    if (!const {'household', 'resident'}.contains(command.subjectKind)) {
      throw AppFailure.validation(
        code: 'INVALID_SUBJECT',
        userMessage: 'Subjek kasus harus warga atau keluarga.',
      );
    }
    final areaId = _areaIdForSubject(command.subjectKind, command.subjectId);
    if (_session.role == UserRole.koordinatorRt && areaId != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage:
            'Tidak berwenang membuka kasus pemulihan di luar wilayah RT.',
      );
    }

    final list = _recoveryCasesByMode.putIfAbsent(
      command.mode,
      () => <RecoveryCaseView>[],
    );
    if (command.originalHelpId != null) {
      final existing = list
          .where((c) => c.originalHelpId == command.originalHelpId)
          .firstOrNull;
      if (existing != null) return existing;
    }

    final now = DateTime.now().toUtc();
    final caseId = _uuid.v4();
    final label = command.subjectKind == 'household'
        ? _householdDisplayLabel(command.subjectId, areaId: areaId)
        : (_residents
                  .where((r) => r.id == command.subjectId)
                  .firstOrNull
                  ?.displayName ??
              'Warga terdampak');

    final created = RecoveryCaseView(
      caseId: caseId,
      mode: command.mode,
      dataMode: _session.dataMode,
      sourceOperationId: command.sourceOperationId,
      originalHelpId: command.originalHelpId,
      subjectKind: command.subjectKind,
      subjectRef: _opaqueSubjectRef(command.subjectKind, command.subjectId),
      subjectLabel: label,
      areaId: areaId,
      category: cleanCategory,
      status: RecoveryCaseStatus.open,
      assigneeLabel: 'Belum ditugaskan',
      nextReviewAtUtc: command.nextReviewAtUtc,
      version: 1,
      createdAtUtc: now,
      updatedAtUtc: now,
    );
    list.insert(0, created);
    final modeHist = _recoveryHistoryByMode.putIfAbsent(
      command.mode,
      () => <String, List<RecoveryCaseHistoryEntry>>{},
    );
    modeHist[caseId] = <RecoveryCaseHistoryEntry>[
      RecoveryCaseHistoryEntry(
        id: _uuid.v4(),
        caseId: caseId,
        action: command.originalHelpId != null ? 'CARRY_OVER' : 'CREATED',
        oldStatus: null,
        newStatus: RecoveryCaseStatus.open,
        oldVersion: null,
        newVersion: 1,
        reason: command.reason?.trim().isNotEmpty == true
            ? command.reason!.trim()
            : 'Kasus tindak lanjut dibuka untuk pemantauan pascaoperasi.',
        actorLabel: _session.role == UserRole.koordinatorDesa
            ? 'Koordinator Desa'
            : 'Koordinator RT',
        createdAtUtc: now,
      ),
    ];
    _lastServerContactUtc = now;
    _emitAll();
    return created;
  });

  @override
  Future<AppResult<RecoveryCaseView>> actOnRecoveryCase(
    RecoveryCaseActionCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally();
    if (_session.role == UserRole.warga) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage: 'Warga tidak berwenang mengubah status kasus pemulihan.',
      );
    }
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Tindak lanjut kasus pemulihan memerlukan koneksi internet.',
      );
    }
    final cleanReason = command.reason.trim();
    if (cleanReason.isEmpty || cleanReason.length > 240) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Alasan tindakan wajib diisi (1-240 huruf).',
      );
    }
    final cleanEvidence = command.evidenceRef?.trim();
    if (cleanEvidence != null &&
        cleanEvidence.isNotEmpty &&
        (!_uuidRegex.hasMatch(cleanEvidence) ||
            cleanEvidence != cleanEvidence.toLowerCase())) {
      throw AppFailure.validation(
        code: 'INVALID_EVIDENCE_REF',
        userMessage:
            'Rujukan bukti harus berupa kode UUID lowercase tanpa data pribadi.',
      );
    }
    if (command.action == RecoveryCaseAction.resolve &&
        (cleanEvidence == null || cleanEvidence.isEmpty)) {
      throw AppFailure.validation(
        code: 'EVIDENCE_REQUIRED',
        userMessage:
            'Rujukan bukti wajib dicantumkan untuk menyelesaikan kasus.',
      );
    }

    final payloadHash = sha256
        .convert(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'action': command.action.wireName,
              'case_id': command.caseId,
              'expected_version': command.expectedVersion,
              'assignee': command.assigneeMembershipId,
              'reason': cleanReason,
              'evidence_ref': cleanEvidence,
            }),
          ),
        )
        .toString();
    final receiptKey =
        '${_session.accountId ?? ''}:${command.mode.wireName}:case:${command.idempotencyKey}';
    final cached = _recoveryReceipts[receiptKey];
    if (cached != null) {
      if (cached.payloadHash == payloadHash) {
        return cached.data as RecoveryCaseView;
      }
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'IDEMPOTENCY_KEY_REUSE',
        userMessage: 'Idempotency-Key aksi kasus sudah terpakai.',
      );
    }

    final cases = _recoveryCasesByMode[command.mode];
    if (cases == null) throw AppFailure.notFound();
    final idx = cases.indexWhere((c) => c.caseId == command.caseId);
    if (idx == -1) throw AppFailure.notFound();
    final current = cases[idx];

    if (_session.role == UserRole.koordinatorRt &&
        current.areaId != _session.areaId) {
      throw AppFailure.forbidden(
        code: 'OUT_OF_SCOPE',
        userMessage: 'Kasus pemulihan berada di luar wilayah RT Anda.',
      );
    }
    final isAssignee = current.assigneeMembershipId == _session.membershipId;
    final isCoordinatorOrRecovery =
        _session.role == UserRole.koordinatorDesa ||
        _session.role == UserRole.koordinatorRt ||
        _session.capabilities.contains('manage_recovery');
    final allowed = switch (command.action) {
      RecoveryCaseAction.start || RecoveryCaseAction.submitVerification =>
        isCoordinatorOrRecovery || isAssignee,
      RecoveryCaseAction.assign ||
      RecoveryCaseAction.resolve ||
      RecoveryCaseAction.close ||
      RecoveryCaseAction.reopen =>
        isCoordinatorOrRecovery && _session.role != UserRole.relawan,
    };
    if (!allowed) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Tidak berwenang melakukan tindakan ini pada kasus pemulihan.',
      );
    }
    if (current.version != command.expectedVersion) {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'VERSION_CONFLICT',
        userMessage:
            'Versi kasus pemulihan berubah; muat ulang sebelum mengirim aksi.',
      );
    }

    late final RecoveryCaseStatus nextStatus;
    late final String historyAction;
    var nextAssigneeId = current.assigneeMembershipId;
    var nextAssigneeLabel = current.assigneeLabel;

    switch (command.action) {
      case RecoveryCaseAction.assign:
        if (current.status != RecoveryCaseStatus.open &&
            current.status != RecoveryCaseStatus.inProgress) {
          throw const AppFailure(
            kind: AppFailureKind.conflict,
            code: 'INVALID_CASE_STATE',
            userMessage:
                'Penugasan petugas hanya untuk kasus terbuka atau berjalan.',
          );
        }
        final targetId = command.assigneeMembershipId?.trim() ?? '';
        if (targetId.isEmpty) {
          throw AppFailure.validation(
            code: 'ASSIGNEE_REQUIRED',
            userMessage: 'Pilih petugas untuk ditugaskan terlebih dahulu.',
          );
        }
        final validMember =
            volunteerCandidates().any((v) => v.membershipId == targetId) ||
            _managedAccounts.any(
              (a) =>
                  a.membershipId == targetId &&
                  !a.disabled &&
                  a.role != UserRole.warga &&
                  a.role != UserRole.guest,
            );
        if (!validMember) {
          throw AppFailure.validation(
            code: 'INVALID_ASSIGNEE',
            userMessage:
                'Petugas yang ditugaskan bukan anggota aktif komunitas.',
          );
        }
        nextAssigneeId = targetId;
        nextAssigneeLabel =
            volunteerCandidates()
                .where((v) => v.membershipId == targetId)
                .firstOrNull
                ?.displayLabel ??
            'Petugas Lapangan';
        nextStatus = current.status;
        historyAction = 'ASSIGN';
      case RecoveryCaseAction.start:
        if (current.status != RecoveryCaseStatus.open) {
          throw const AppFailure(
            kind: AppFailureKind.conflict,
            code: 'INVALID_CASE_STATE',
            userMessage: 'Hanya kasus terbuka yang dapat dimulai.',
          );
        }
        nextStatus = RecoveryCaseStatus.inProgress;
        historyAction = 'PROGRESS';
      case RecoveryCaseAction.submitVerification:
        if (current.status != RecoveryCaseStatus.open &&
            current.status != RecoveryCaseStatus.inProgress) {
          throw const AppFailure(
            kind: AppFailureKind.conflict,
            code: 'INVALID_CASE_STATE',
            userMessage: 'Kasus ini belum siap diajukan untuk verifikasi.',
          );
        }
        nextStatus = RecoveryCaseStatus.waitingVerification;
        historyAction = 'SUBMIT_VERIFICATION';
      case RecoveryCaseAction.resolve:
        if (current.status == RecoveryCaseStatus.resolved ||
            current.status == RecoveryCaseStatus.closed) {
          throw const AppFailure(
            kind: AppFailureKind.conflict,
            code: 'INVALID_CASE_STATE',
            userMessage: 'Kasus sudah diselesaikan atau ditutup.',
          );
        }
        nextStatus = RecoveryCaseStatus.resolved;
        historyAction = 'RESOLVE';
      case RecoveryCaseAction.close:
        if (current.status == RecoveryCaseStatus.closed) {
          throw const AppFailure(
            kind: AppFailureKind.conflict,
            code: 'INVALID_CASE_STATE',
            userMessage: 'Kasus pemulihan sudah ditutup.',
          );
        }
        nextStatus = RecoveryCaseStatus.closed;
        historyAction = 'CLOSE';
      case RecoveryCaseAction.reopen:
        if (current.status != RecoveryCaseStatus.resolved &&
            current.status != RecoveryCaseStatus.closed) {
          throw const AppFailure(
            kind: AppFailureKind.conflict,
            code: 'INVALID_CASE_STATE',
            userMessage:
                'Hanya kasus selesai atau ditutup yang dapat dibuka ulang.',
          );
        }
        nextStatus = RecoveryCaseStatus.open;
        historyAction = 'REOPEN';
    }

    final now = DateTime.now().toUtc();
    final nextVer = current.version + 1;
    final updated = RecoveryCaseView(
      caseId: current.caseId,
      mode: current.mode,
      dataMode: current.dataMode,
      sourceOperationId: current.sourceOperationId,
      originalHelpId: current.originalHelpId,
      subjectKind: current.subjectKind,
      subjectRef: current.subjectRef,
      subjectLabel: current.subjectLabel,
      areaId: current.areaId,
      category: current.category,
      status: nextStatus,
      assigneeMembershipId: nextAssigneeId,
      assigneeRef: nextAssigneeId == null
          ? null
          : _opaqueStaffRef(nextAssigneeId),
      assigneeLabel: nextAssigneeLabel,
      assignedToMe:
          nextAssigneeId != null && nextAssigneeId == _session.membershipId,
      nextReviewAtUtc: command.nextReviewAtUtc ?? current.nextReviewAtUtc,
      evidenceRef: cleanEvidence?.isNotEmpty == true
          ? cleanEvidence
          : current.evidenceRef,
      version: nextVer,
      createdAtUtc: current.createdAtUtc,
      updatedAtUtc: now,
    );
    cases[idx] = updated;
    final hist = _recoveryHistoryByMode
        .putIfAbsent(
          command.mode,
          () => <String, List<RecoveryCaseHistoryEntry>>{},
        )
        .putIfAbsent(current.caseId, () => <RecoveryCaseHistoryEntry>[]);
    hist.add(
      RecoveryCaseHistoryEntry(
        id: _uuid.v4(),
        caseId: current.caseId,
        action: historyAction,
        oldStatus: current.status,
        newStatus: nextStatus,
        oldVersion: current.version,
        newVersion: nextVer,
        reason: cleanReason,
        evidenceRef: cleanEvidence?.isNotEmpty == true ? cleanEvidence : null,
        actorLabel: switch (_session.role) {
          UserRole.koordinatorDesa => 'Koordinator Desa',
          UserRole.koordinatorRt => 'Koordinator RT',
          UserRole.relawan => 'Relawan Lapangan',
          UserRole.petugasPosko => 'Petugas Posko',
          _ => 'Petugas',
        },
        createdAtUtc: now,
      ),
    );
    _recoveryReceipts[receiptKey] = (payloadHash: payloadHash, data: updated);
    _lastServerContactUtc = now;
    _emitAll();
    return updated;
  });

  @override
  bool get supportsGovernance => true;

  bool get _canReadGovernance =>
      _canReadPrivateScope &&
      (_session.role == UserRole.koordinatorDesa ||
          _session.role == UserRole.koordinatorRt ||
          _session.role == UserRole.petugasPosko ||
          _session.role == UserRole.relawan);

  @override
  Stream<List<ReviewCaseView>> watchReviews(AppMode mode) => _seeded(
    () =>
        _canReadGovernance &&
            (_session.role == UserRole.koordinatorDesa ||
                _session.role == UserRole.koordinatorRt)
        ? _reviews.where((r) => r.mode == mode).toList(growable: false)
        : const <ReviewCaseView>[],
    _governanceCtrl.stream.map(
      (_) =>
          _canReadGovernance &&
              (_session.role == UserRole.koordinatorDesa ||
                  _session.role == UserRole.koordinatorRt)
          ? _reviews.where((r) => r.mode == mode).toList(growable: false)
          : const <ReviewCaseView>[],
    ),
  );

  @override
  Future<AppResult<ReviewCaseView>> resolveReview(
    ResolveReviewCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.koordinatorDesa,
        UserRole.koordinatorRt,
      },
    );
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Resolusi review memerlukan koneksi ke server.',
      );
    }
    final reason = command.reason.trim();
    if (command.disposition.trim().isEmpty || reason.isEmpty) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Disposisi dan alasan resolusi review wajib diisi.',
      );
    }
    final idx = _reviews.indexWhere(
      (r) => r.id == command.reviewId && r.mode == command.mode,
    );
    if (idx == -1) throw AppFailure.notFound();
    final current = _reviews[idx];
    if (current.status == 'RESOLVED') {
      throw const AppFailure(
        kind: AppFailureKind.conflict,
        code: 'ALREADY_RESOLVED',
        userMessage: 'Kasus review sudah diselesaikan.',
      );
    }
    final now = DateTime.now().toUtc();
    final updated = ReviewCaseView(
      id: current.id,
      communityId: current.communityId,
      mode: current.mode,
      kind: current.kind,
      subjectKind: current.subjectKind,
      subjectId: current.subjectId,
      expectedVersion: current.expectedVersion,
      status: 'RESOLVED',
      assignedReviewerId: _session.accountId,
      disposition: command.disposition.trim(),
      dispositionReason: reason,
      correctionEventId: current.correctionEventId,
      version: current.version + 1,
      createdAtUtc: current.createdAtUtc,
      resolvedAtUtc: now,
      evidence: current.evidence,
    );
    _reviews[idx] = updated;
    _lastServerContactUtc = now;
    _emitAll();
    return updated;
  });

  @override
  Future<AppResult<OperationEvaluationView>> createEvaluationSnapshot({
    required AppMode mode,
    String? notes,
    bool externalView = false,
  }) => guardIo(() async {
    _assertCanMutateLocally();
    if (_session.role != UserRole.koordinatorDesa &&
        !_session.capabilities.contains('manage_operation') &&
        !_session.capabilities.contains('manage_recovery')) {
      throw AppFailure.forbidden(
        code: 'FORBIDDEN',
        userMessage:
            'Hanya koordinator desa atau pemegang izin evaluasi yang dapat menyimpan snapshot.',
      );
    }
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Penyimpanan snapshot evaluasi memerlukan koneksi internet.',
      );
    }
    final cleanNotes = notes?.trim();
    if (cleanNotes != null && cleanNotes.length > 500) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Catatan evaluasi maksimal 500 karakter.',
      );
    }
    final now = DateTime.now().toUtc();
    _evaluationSeq++;
    final snapshot = _buildOperationEvaluation(
      mode,
      externalView: externalView,
      snapshotVersion: _evaluationSeq,
      notes: cleanNotes?.isEmpty == true ? null : cleanNotes,
      asOfUtc: now,
    );
    if (snapshot == null) throw AppFailure.notFound();
    _evaluationsByMode
        .putIfAbsent(mode, () => <OperationEvaluationView>[])
        .add(snapshot);
    _lastServerContactUtc = now;
    _emitAll();
    return snapshot;
  });

  @override
  Stream<List<VisitorView>> watchVisitors(AppMode mode) => _seeded(
    () => _canReadGovernance
        ? List<VisitorView>.unmodifiable(_visitors)
        : const <VisitorView>[],
    _governanceCtrl.stream.map(
      (_) => _canReadGovernance
          ? List<VisitorView>.unmodifiable(_visitors)
          : const <VisitorView>[],
    ),
  );

  @override
  Future<AppResult<VisitorMatchResult>> matchVisitor(
    MatchVisitorCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.koordinatorDesa,
        UserRole.koordinatorRt,
        UserRole.petugasPosko,
      },
    );
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Pencocokan tamu memerlukan koneksi ke server.',
      );
    }
    final reason = command.reason.trim();
    if (reason.isEmpty ||
        (command.decision == VisitorMatchDecision.match &&
            command.residentId == null)) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Data pencocokan tamu belum lengkap.',
      );
    }
    final idx = _visitors.indexWhere((v) => v.id == command.visitorId);
    if (idx == -1) throw AppFailure.notFound();
    final v = _visitors[idx];
    final nextStatus = command.decision == VisitorMatchDecision.match
        ? 'MATCHED'
        : 'NO_MATCH';
    _visitors[idx] = VisitorView(
      id: v.id,
      communityId: v.communityId,
      operationId: v.operationId,
      journalId: v.journalId,
      siteId: v.siteId,
      minimalLabel: v.minimalLabel,
      observationCode: v.observationCode,
      observerId: v.observerId,
      eventId: v.eventId,
      observedAtUtc: v.observedAtUtc,
      status: nextStatus,
    );
    final now = DateTime.now().toUtc();
    _lastServerContactUtc = now;
    _emitAll();
    return VisitorMatchResult(
      id: _uuid.v4(),
      visitorId: v.id,
      status: nextStatus,
      decision: command.decision,
      residentId: command.residentId,
      reason: reason,
      decidedAtUtc: now,
    );
  });

  @override
  Stream<List<FollowupCaseView>> watchFollowups(AppMode mode) => _seeded(
    () => _canReadGovernance
        ? _followups.where((f) => f.mode == mode).toList(growable: false)
        : const <FollowupCaseView>[],
    _governanceCtrl.stream.map(
      (_) => _canReadGovernance
          ? _followups.where((f) => f.mode == mode).toList(growable: false)
          : const <FollowupCaseView>[],
    ),
  );

  @override
  Stream<List<ContingencyJournalView>> watchContingencyJournals(AppMode mode) =>
      _seeded(
        () =>
            _canReadGovernance &&
                (_session.role == UserRole.koordinatorDesa ||
                    _session.role == UserRole.koordinatorRt)
            ? _contingencyJournals
                  .where((j) => j.mode == mode)
                  .toList(growable: false)
            : const <ContingencyJournalView>[],
        _governanceCtrl.stream.map(
          (_) =>
              _canReadGovernance &&
                  (_session.role == UserRole.koordinatorDesa ||
                      _session.role == UserRole.koordinatorRt)
              ? _contingencyJournals
                    .where((j) => j.mode == mode)
                    .toList(growable: false)
              : const <ContingencyJournalView>[],
        ),
      );

  @override
  Future<AppResult<ContingencyJournalView>> mapContingencyJournal(
    MapContingencyCommand command,
  ) => guardIo(() async {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.koordinatorDesa,
        UserRole.koordinatorRt,
      },
    );
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Pemetaan jurnal kontingensi memerlukan koneksi ke server.',
      );
    }
    final reason = command.reason.trim();
    if (reason.isEmpty) {
      throw const AppFailure(
        kind: AppFailureKind.validation,
        code: 'INVALID_INPUT',
        userMessage: 'Alasan pemetaan jurnal wajib diisi.',
      );
    }
    final idx = _contingencyJournals.indexWhere(
      (j) => j.id == command.journalId && j.mode == command.mode,
    );
    if (idx == -1) throw AppFailure.notFound();
    final j = _contingencyJournals[idx];
    final now = DateTime.now().toUtc();
    final updated = ContingencyJournalView(
      id: j.id,
      communityId: j.communityId,
      mode: j.mode,
      authorityRef: j.authorityRef,
      authoritySource: j.authoritySource,
      authorityObservedAtUtc: j.authorityObservedAtUtc,
      actorId: j.actorId,
      status: 'MAPPED',
      createdAtUtc: j.createdAtUtc,
      mapping: JournalMappingView(
        id: _uuid.v4(),
        operationId: command.operationId,
        approvedBy: _session.accountId ?? _communityId,
        reason: reason,
        approvedAtUtc: now,
      ),
    );
    _contingencyJournals[idx] = updated;
    _lastServerContactUtc = now;
    _emitAll();
    return updated;
  });

  @override
  Future<AppResult<List<RecoveryCaseHistoryEntry>>> fetchRecoveryCaseHistory(
    String caseId,
  ) => guardIo(() async {
    if (!_canReadPrivateScope || _session.role == UserRole.warga) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    final mode = _session.appMode;
    final cases = _recoveryCasesByMode[mode] ?? const <RecoveryCaseView>[];
    final exists = cases.any((c) => c.caseId == caseId);
    if (!exists) {
      throw AppFailure.notFound();
    }
    final visible = _scopedRecoveryCases(mode).any((c) => c.caseId == caseId);
    if (!visible) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    return List<RecoveryCaseHistoryEntry>.unmodifiable(
      _recoveryHistoryByMode[mode]?[caseId] ??
          const <RecoveryCaseHistoryEntry>[],
    );
  });

  @override
  Future<AppResult<OperationEvaluationView>> fetchOperationEvaluation(
    String operationId, {
    bool external = false,
  }) => guardIo(() async {
    final hasEvalAuthority =
        _session.role == UserRole.koordinatorDesa ||
        _session.role == UserRole.koordinatorRt ||
        (_session.role == UserRole.relawan &&
            _session.capabilities.any(
              (c) => c == 'manage_recovery' || c == 'manage_operation',
            ));
    if (!_canReadPrivateScope || !hasEvalAuthority) {
      throw AppFailure.forbidden(code: 'FORBIDDEN');
    }
    final eval = _buildOperationEvaluation(
      _session.appMode,
      externalView: external,
    );
    if (eval == null) {
      throw AppFailure.notFound();
    }
    return eval;
  });

  @override
  Future<AppResult<OperationEvaluationView>> createOperationEvaluation(
    CreateOperationEvaluationCommand command,
  ) => createEvaluationSnapshot(
    mode: command.mode,
    notes: command.notes,
    externalView: command.externalSuppressed,
  );

  @override
  bool get supportsReporting => true;

  void _requireCoordinatorOperationalReporting(AppMode mode) {
    _assertCanMutateLocally(
      allowedRoles: const <UserRole>{
        UserRole.koordinatorDesa,
        UserRole.koordinatorRt,
      },
    );
    if (simulateOffline) {
      throw AppFailure.offline(
        message: 'Laporan agregat dan impor data memerlukan koneksi server.',
      );
    }
    if (mode != AppMode.operational) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage:
            'Laporan agregat dan impor CSV hanya tersedia pada mode operasi utama.',
      );
    }
  }

  static const String _fakeCompatibilityNotice =
      'Data agregat wilayah internal; format ekspor belum terverifikasi kompatibel dengan sistem pelaporan instansi eksternal.';

  int? _suppressSmall(
    int count,
    int threshold,
    String field,
    List<String> out,
  ) {
    if (count > 0 && count < threshold) {
      out.add(field);
      return null;
    }
    return count;
  }

  @override
  Future<AppResult<AggregateExportView>> fetchAggregateExport({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) => guardIo(() async {
    _requireCoordinatorOperationalReporting(mode);
    final threshold = minCellSize < 5 ? 5 : minCellSize;
    final visibleAreas = _scopedAreas();
    final rows = <AggregateAreaSummary>[];
    for (final area in visibleAreas) {
      final areaHouseholds = _households
          .where((h) => h.areaId == area.id)
          .toList(growable: false);
      final areaResidents = _residents
          .where((r) => r.areaId == area.id)
          .toList(growable: false);
      final elderly = areaResidents.where((r) {
        final upper = (r.ageBand ?? '').toUpperCase();
        return upper == 'ELDERLY' || upper.startsWith('60');
      }).length;
      final childOrInfant = areaResidents.where((r) {
        final upper = (r.ageBand ?? '').toUpperCase();
        return upper == 'INFANT' || upper == 'CHILD';
      }).length;
      final activeNeeds = areaResidents
          .where((r) => r.needCodes.isNotEmpty)
          .length;
      final verifiedNeeds = areaResidents
          .where(
            (r) =>
                r.needCodes.isNotEmpty &&
                r.priorityBand != PriorityBand.unassessed,
          )
          .length;
      final suppressed = <String>[];
      rows.add(
        AggregateAreaSummary(
          areaId: area.id,
          areaLabel: area.name,
          totalHouseholds: areaHouseholds.length,
          totalResidents: areaResidents.length,
          elderlyCount: _suppressSmall(
            elderly,
            threshold,
            'elderly_count',
            suppressed,
          ),
          childOrInfantCount: _suppressSmall(
            childOrInfant,
            threshold,
            'child_or_infant_count',
            suppressed,
          ),
          activeNeedsCount: _suppressSmall(
            activeNeeds,
            threshold,
            'active_needs_count',
            suppressed,
          ),
          verifiedNeedsCount: _suppressSmall(
            verifiedNeeds,
            threshold,
            'verified_needs_count',
            suppressed,
          ),
          suppressedFields: suppressed,
        ),
      );
    }
    return AggregateExportView(
      mode: mode.wireName,
      suppressionThreshold: threshold,
      compatibilityNotice: _fakeCompatibilityNotice,
      areas: rows,
    );
  });

  @override
  Future<AppResult<String>> exportAggregateCsv({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) async {
    final res = await fetchAggregateExport(
      mode: mode,
      minCellSize: minCellSize,
    );
    return switch (res) {
      AppSuccess<AggregateExportView>(data: final view) => AppSuccess<String>(
        view.toCsvString(),
      ),
      AppError<AggregateExportView>(failure: final failure) => AppError<String>(
        failure,
      ),
    };
  }

  List<List<String>> _parseCsvLines(String csvContent) {
    final records = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var justClosedQuote = false;
    final runes = csvContent.runes.toList(growable: false);

    void finishField() {
      currentRow.add(field.toString().trim());
      field.clear();
      justClosedQuote = false;
    }

    void finishRow() {
      finishField();
      if (!(currentRow.length == 1 && currentRow.first.isEmpty)) {
        records.add(currentRow);
      }
      currentRow = <String>[];
    }

    for (var i = 0; i < runes.length; i++) {
      final ch = String.fromCharCode(runes[i]);
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < runes.length &&
              String.fromCharCode(runes[i + 1]) == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
            justClosedQuote = true;
          }
        } else {
          field.write(ch);
        }
      } else if (justClosedQuote) {
        if (ch == ' ' || ch == '\t') {
          continue;
        } else if (ch == ',') {
          finishField();
        } else if (ch == '\r') {
          if (i + 1 < runes.length &&
              String.fromCharCode(runes[i + 1]) == '\n') {
            i++;
          }
          finishRow();
        } else if (ch == '\n') {
          finishRow();
        } else {
          throw AppFailure.validation(
            code: 'INVALID_INPUT',
            userMessage:
                'Karakter tidak valid setelah tanda kutip penutup CSV.',
          );
        }
      } else {
        if (ch == '"') {
          if (field.toString().trim().isEmpty) {
            field.clear();
            inQuotes = true;
          } else {
            throw AppFailure.validation(
              code: 'INVALID_INPUT',
              userMessage: 'Format tanda kutip CSV tidak valid.',
            );
          }
        } else if (ch == ',') {
          finishField();
        } else if (ch == '\r') {
          if (i + 1 < runes.length &&
              String.fromCharCode(runes[i + 1]) == '\n') {
            i++;
          }
          finishRow();
        } else if (ch == '\n') {
          finishRow();
        } else {
          field.write(ch);
        }
      }
    }

    if (inQuotes) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Tanda kutip CSV tidak ditutup.',
      );
    }
    if (field.isNotEmpty || currentRow.isNotEmpty) {
      finishRow();
    }
    if (records.length < 2) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'CSV wajib memiliki header dan minimal 1 baris data.',
      );
    }
    return records;
  }

  ({
    List<CsvPreviewRowView> rows,
    int validRows,
    int duplicateRows,
    int invalidRows,
  })
  _evaluateCsvImport(String csvContent) {
    final records = _parseCsvLines(csvContent);
    final header = records.first.map((h) => h.toLowerCase()).toList();
    const expected = [
      'area_label',
      'household_code',
      'display_name',
      'age_band',
    ];
    if (header.length != expected.length ||
        !expected.every((col) => header.contains(col))) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage:
            'Header CSV wajib tepat: area_label,household_code,display_name,age_band (tanpa kolom identitas pribadi sensitif atau medis).',
      );
    }
    final colIdx = {for (final key in expected) key: header.indexOf(key)};
    final areasByName = {
      for (final area in _scopedAreas()) area.name.toLowerCase(): area,
    };
    final existingKeys = _residents.map((r) {
      final hh = _households.where((h) => h.id == r.householdId).firstOrNull;
      return '${r.areaId}|${(hh?.localCode ?? '').toLowerCase()}|${r.displayName.toLowerCase()}';
    }).toSet();
    final seenInFile = <String>{};
    final rows = <CsvPreviewRowView>[];
    var valid = 0;
    var dup = 0;
    var invalid = 0;

    for (var i = 1; i < records.length; i++) {
      final row = records[i];
      final rowNumber = i + 1;
      if (row.length != expected.length) {
        invalid++;
        rows.add(
          CsvPreviewRowView(
            rowNumber: rowNumber,
            areaLabel: '',
            householdCode: '',
            displayName: '',
            ageBand: '',
            status: CsvPreviewRowStatus.invalid,
            reason: 'Jumlah kolom tidak sesuai header.',
          ),
        );
        continue;
      }
      final areaLabel = row[colIdx['area_label']!];
      final hhCode = row[colIdx['household_code']!];
      final name = row[colIdx['display_name']!];
      final ageBand = row[colIdx['age_band']!].toUpperCase();
      final area = areasByName[areaLabel.toLowerCase()];
      String? reason;
      if (area == null) {
        reason = 'Wilayah di luar cakupan atau tidak ditemukan.';
      } else if (hhCode.isEmpty || hhCode.length > 32) {
        reason = 'Kode keluarga wajib 1-32 karakter.';
      } else if (name.isEmpty || name.length > 120) {
        reason = 'Nama warga wajib 1-120 karakter.';
      } else if (!const {
        'INFANT',
        'CHILD',
        'ADULT',
        'ELDERLY',
      }.contains(ageBand)) {
        reason = 'Kelompok usia harus INFANT, CHILD, ADULT, atau ELDERLY.';
      }
      if (reason != null) {
        invalid++;
        rows.add(
          CsvPreviewRowView(
            rowNumber: rowNumber,
            areaLabel: areaLabel,
            householdCode: hhCode,
            displayName: name,
            ageBand: ageBand,
            status: CsvPreviewRowStatus.invalid,
            reason: reason,
          ),
        );
        continue;
      }
      final key = '${area!.id}|${hhCode.toLowerCase()}|${name.toLowerCase()}';
      if (!seenInFile.add(key)) {
        dup++;
        rows.add(
          CsvPreviewRowView(
            rowNumber: rowNumber,
            areaLabel: areaLabel,
            householdCode: hhCode,
            displayName: name,
            ageBand: ageBand,
            status: CsvPreviewRowStatus.duplicateInFile,
            reason: 'Duplikat baris dalam teks CSV.',
          ),
        );
      } else if (existingKeys.contains(key)) {
        dup++;
        rows.add(
          CsvPreviewRowView(
            rowNumber: rowNumber,
            areaLabel: areaLabel,
            householdCode: hhCode,
            displayName: name,
            ageBand: ageBand,
            status: CsvPreviewRowStatus.duplicateExisting,
            reason: 'Warga sudah terdaftar pada keluarga ini.',
          ),
        );
      } else {
        valid++;
        rows.add(
          CsvPreviewRowView(
            rowNumber: rowNumber,
            areaLabel: areaLabel,
            householdCode: hhCode,
            displayName: name,
            ageBand: ageBand,
            status: CsvPreviewRowStatus.valid,
          ),
        );
      }
    }
    return (
      rows: rows,
      validRows: valid,
      duplicateRows: dup,
      invalidRows: invalid,
    );
  }

  @override
  Future<AppResult<CsvImportPreviewView>> previewCsvImport({
    required String csvContent,
    AppMode mode = AppMode.operational,
  }) => guardIo(() async {
    _requireCoordinatorOperationalReporting(mode);
    final eval = _evaluateCsvImport(csvContent);
    return CsvImportPreviewView(
      totalRows: eval.rows.length,
      validRows: eval.validRows,
      duplicateRows: eval.duplicateRows,
      invalidRows: eval.invalidRows,
      canCommit: eval.invalidRows == 0 && eval.validRows > 0,
      rows: eval.rows,
    );
  });

  @override
  Future<AppResult<CsvImportCommitResult>> commitCsvImport({
    required String csvContent,
    required String idempotencyKey,
    AppMode mode = AppMode.operational,
  }) => guardIo(() async {
    _requireCoordinatorOperationalReporting(mode);
    final cached = _csvImportIdempotency[idempotencyKey];
    if (cached != null) return cached;
    final eval = _evaluateCsvImport(csvContent);
    if (eval.invalidRows > 0 || eval.validRows == 0) {
      throw AppFailure.validation(
        code: 'INVALID_INPUT',
        userMessage: 'Perbaiki baris tidak valid sebelum menyimpan data CSV.',
      );
    }
    var importedHouseholds = 0;
    var importedResidents = 0;
    final now = DateTime.now().toUtc();
    for (final row in eval.rows) {
      if (row.status != CsvPreviewRowStatus.valid) continue;
      final area = _scopedAreas()
          .where((a) => a.name.toLowerCase() == row.areaLabel.toLowerCase())
          .first;
      var hh = _households
          .where(
            (h) =>
                h.areaId == area.id &&
                h.localCode.toLowerCase() == row.householdCode.toLowerCase(),
          )
          .firstOrNull;
      if (hh == null) {
        hh = HouseholdView(
          id: _uuid.v4(),
          areaId: area.id,
          areaLabel: area.name,
          localCode: row.householdCode,
          memberCount: 1,
          acknowledgedCurrentCycle: false,
          hasPendingLocalAck: false,
          version: 1,
          rosterSource: 'Impor CSV tervalidasi',
          rosterVerifiedAtUtc: now,
        );
        _households.add(hh);
        importedHouseholds++;
      } else {
        final idx = _households.indexOf(hh);
        hh = HouseholdView(
          id: hh.id,
          areaId: hh.areaId,
          areaLabel: hh.areaLabel,
          localCode: hh.localCode,
          memberCount: hh.memberCount + 1,
          acknowledgedCurrentCycle: hh.acknowledgedCurrentCycle,
          hasPendingLocalAck: hh.hasPendingLocalAck,
          version: hh.version + 1,
          rosterSource: hh.rosterSource,
          rosterVerifiedAtUtc: hh.rosterVerifiedAtUtc,
        );
        _households[idx] = hh;
      }
      _residents.add(
        ResidentView(
          id: _uuid.v4(),
          householdId: hh.id,
          areaId: area.id,
          areaLabel: area.name,
          displayName: row.displayName,
          ageBand: row.ageBand,
          priorityBand: PriorityBand.unassessed,
          needCodes: const <String>[],
          whereabouts: WhereaboutsStatus.unknown,
          version: 1,
        ),
      );
      importedResidents++;
    }
    final result = CsvImportCommitResult(
      importedHouseholds: importedHouseholds,
      importedResidents: importedResidents,
      skippedDuplicates: eval.duplicateRows,
    );
    _csvImportIdempotency[idempotencyKey] = result;
    _emitAll();
    return result;
  });

  @override
  String? get krbWmsProxyBaseUrl => null;

  @override
  Future<AppResult<Uint8List>> fetchKrbLegendGraphic({
    String layer = 'pmbgi:KRB_GA_2023_KSP',
  }) async => AppError<Uint8List>(
    const AppFailure(
      kind: AppFailureKind.unavailable,
      code: 'ENDPOINT_UNAVAILABLE',
      userMessage: 'Legenda KRB PVMBG belum tersedia pada mode simulasi.',
    ),
  );

  @override
  void dispose() {
    _recoveryChangesCtrl.close();
    _handoverChangesCtrl.close();
    _governanceCtrl.close();
    _sessionCtrl.close();
    _volcanoesCtrl.close();
    _reportCtrl.close();
    _guidesCtrl.close();
    _sitesCtrl.close();
    _cycleCtrl.close();
    _opCtrl.close();
    _areasCtrl.close();
    _householdsCtrl.close();
    _residentsCtrl.close();
    _accountsCtrl.close();
    _tasksCtrl.close();
    _requestsCtrl.close();
    _dashboardCtrl.close();
    _syncCtrl.close();
    _inboxCtrl.close();
    _roadChangesCtrl.close();
  }
}
