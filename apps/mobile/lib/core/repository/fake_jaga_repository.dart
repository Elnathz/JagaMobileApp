import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';
import 'jaga_repository.dart';

/// Deterministic, strictly-labeled SIMULASI fixture repository for WBS 1.05.
///
/// Matches real [JagaRepository] semantics:
/// - Guest is read-only (mutations fail closed with [AppFailureKind.forbidden]).
/// - Enqueued actions return a durable local [EventLocalReceipt] (`pending`)
///   and NEVER inflate authoritative server counts until [syncNow] succeeds.
/// - All data is synthetic (12 households / 24 residents / 16 operation targets).
class FakeJagaRepository implements JagaRepository {
  FakeJagaRepository({
    SessionState? initialSession,
    this.simulateOffline = false,
  }) : _session =
            initialSession ?? SessionState.guest(dataMode: DataMode.fixture) {
    _seedSyntheticFixture();
  }

  static const _uuid = Uuid();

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

  final List<EventLocalReceipt> _outbox = <EventLocalReceipt>[];
  final Map<String, String> _qrEnvelopes = <String, String>{};
  DateTime? _lastServerContactUtc;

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
        capacity: null, // Explicitly unknown, never defaulted to 0
        observedOccupancy: 0,
        reviewedAtUtc: now,
      ),
    ];

    _activeCycle = CycleView(
      id: '10000000-0000-4000-8000-000000000041',
      communityId: '10000000-0000-4000-8000-000000000001',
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
      communityId: '10000000-0000-4000-8000-000000000001',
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
        areaId: isRt1
            ? '10000000-0000-4000-8000-0000000000a1'
            : '10000000-0000-4000-8000-0000000000a2',
        areaLabel: isRt1 ? 'RT 01 Simulasi' : 'RT 02 Simulasi',
        localCode: isRt1 ? 'RT01-HH$number' : 'RT02-HH$number',
        memberCount: 2,
        acknowledgedCurrentCycle: i < 7,
        hasPendingLocalAck: false,
        version: 1,
      );
    });

    // 24 synthetic residents (2 per household), covering all priority bands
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
        subjectId: '10000000-0000-4000-8000-000000000508',
        subjectLabel: 'RT02-HH08',
        status: 'ASSIGNED',
        version: 1,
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

  DashboardView _buildDashboard() {
    final pendingCount = _outbox
        .where(
          (e) =>
              e.status == OutboxStatus.pending ||
              e.status == OutboxStatus.relayed,
        )
        .length;
    return DashboardView(
      dataMode: DataMode.fixture,
      appMode: _session.appMode,
      snapshotHouseholds: _activeCycle?.snapshotHouseholdCount ?? 0,
      confirmedHouseholds: _activeCycle?.confirmedHouseholdCount ?? 0,
      openHelpRequests: _helpRequests
          .where((r) => !r.isLocalPending && r.status != 'RESOLVED')
          .length,
      activeTasks: _tasks.where((t) => t.status != 'COMPLETED').length,
      operationTargetPersons: _activeOperation?.targetPersonCount ?? 0,
      verifiedArrivals: _activeOperation?.verifiedCount ?? 0,
      unresolvedConflicts: _activeOperation?.conflictCount ?? 0,
      localPendingEvents: pendingCount,
      asOfUtc: _lastServerContactUtc,
    );
  }

  SyncView _buildSyncView({bool isSyncing = false, String? lastError}) =>
      SyncView(
        isSyncing: isSyncing,
        sseConnected: !simulateOffline && _session.isAuthenticated,
        pendingCount:
            _outbox.where((e) => e.status == OutboxStatus.pending).length,
        relayedCount:
            _outbox.where((e) => e.status == OutboxStatus.relayed).length,
        conflictCount:
            _outbox.where((e) => e.status == OutboxStatus.conflict).length,
        rejectedCount:
            _outbox.where((e) => e.status == OutboxStatus.rejected).length,
        reviewRequiredCount: _outbox
            .where((e) => e.status == OutboxStatus.reviewRequired)
            .length,
        lastServerContactUtc: _lastServerContactUtc,
        lastErrorMessage: lastError,
      );

  void _emitAll() {
    if (_sessionCtrl.isClosed) return;
    _sessionCtrl.add(_session);
    _volcanoesCtrl.add(List<VolcanoView>.unmodifiable(_volcanoes));
    _reportCtrl.add(_latestReport);
    _guidesCtrl.add(List<GuideItemView>.unmodifiable(_guides));
    _sitesCtrl.add(List<SiteView>.unmodifiable(_sites));
    _cycleCtrl.add(_session.isAuthenticated ? _activeCycle : null);
    _opCtrl.add(_session.isAuthenticated ? _activeOperation : null);
    _householdsCtrl.add(
      _session.isAuthenticated
          ? List<HouseholdView>.unmodifiable(_households)
          : const <HouseholdView>[],
    );
    _residentsCtrl.add(
      _session.isAuthenticated
          ? List<ResidentView>.unmodifiable(_residents)
          : const <ResidentView>[],
    );
    _tasksCtrl.add(
      _session.isAuthenticated
          ? List<TaskView>.unmodifiable(_tasks)
          : const <TaskView>[],
    );
    _requestsCtrl.add(
      _session.isAuthenticated
          ? List<HelpRequestView>.unmodifiable(_helpRequests)
          : const <HelpRequestView>[],
    );
    _dashboardCtrl.add(_buildDashboard());
    _syncCtrl.add(_buildSyncView());
    _inboxCtrl.add(List<InboxItemView>.unmodifiable(_inbox));
  }

  void _assertCanMutateLocally() {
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
        () => _session.isAuthenticated ? _activeCycle : null,
        _cycleCtrl.stream,
      );

  @override
  Stream<OperationView?> watchActiveOperation() => _seeded(
        () => _session.isAuthenticated ? _activeOperation : null,
        _opCtrl.stream,
      );

  @override
  Stream<List<HouseholdView>> watchHouseholds() => _seeded(
        () => _session.isAuthenticated
            ? List<HouseholdView>.unmodifiable(_households)
            : const <HouseholdView>[],
        _householdsCtrl.stream,
      );

  @override
  Stream<List<ResidentView>> watchResidents() => _seeded(
        () => _session.isAuthenticated
            ? List<ResidentView>.unmodifiable(_residents)
            : const <ResidentView>[],
        _residentsCtrl.stream,
      );

  @override
  Stream<List<TaskView>> watchTasks(TaskFilter filter) => _seeded(
        () => _session.isAuthenticated
            ? List<TaskView>.unmodifiable(
                _tasks.where(
                  (t) => filter.status == null || t.status == filter.status,
                ),
              )
            : const <TaskView>[],
        _tasksCtrl.stream.map(
          (list) => list
              .where((t) => filter.status == null || t.status == filter.status)
              .toList(growable: false),
        ),
      );

  @override
  Stream<List<HelpRequestView>> watchHelpRequests() => _seeded(
        () => _session.isAuthenticated
            ? List<HelpRequestView>.unmodifiable(_helpRequests)
            : const <HelpRequestView>[],
        _requestsCtrl.stream,
      );

  @override
  Stream<DashboardView> watchDashboard() =>
      _seeded(_buildDashboard, _dashboardCtrl.stream);

  @override
  Stream<SyncView> watchSync() => _seeded(_buildSyncView, _syncCtrl.stream);

  @override
  Stream<List<InboxItemView>> watchInbox() =>
      _seeded(() => List.unmodifiable(_inbox), _inboxCtrl.stream);

  @override
  Future<AppResult<SessionState>> login({
    required String username,
    required String password,
    required String deviceLabel,
  }) =>
      guardIo(() async {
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

        final role = switch (normalized) {
          'koor_desa' => UserRole.koordinatorDesa,
          'koor_rt' => UserRole.koordinatorRt,
          'posko' => UserRole.petugasPosko,
          'relawan' => UserRole.relawan,
          'warga' => UserRole.warga,
          _ => throw AppFailure.unauthorized(),
        };

        final now = DateTime.now().toUtc();
        _session = SessionState(
          role: role,
          dataMode: DataMode.fixture,
          appMode: AppMode.operational,
          accountId: '10000000-0000-4000-8000-000000000011',
          membershipId: '10000000-0000-4000-8000-000000000012',
          communityId: '10000000-0000-4000-8000-000000000001',
          communityLabel: 'Desa Simulasi Merapi',
          areaId: '10000000-0000-4000-8000-0000000000a1',
          deviceId: '10000000-0000-4000-8000-000000000061',
          keyId: '10000000-0000-4000-8000-000000000071',
          leaseId: '10000000-0000-4000-8000-000000000081',
          scopeEpoch: 1,
          leaseStatus: LeaseStatus.active,
          leaseExpiresAtUtc: now.add(const Duration(hours: 72)),
        );
        _lastServerContactUtc = now;
        _emitAll();
        return _session;
      });

  @override
  Future<AppResult<void>> logout({bool discardPendingConfirmed = false}) =>
      guardIo(() async {
        final hasPending = _outbox.any(
          (e) =>
              e.status == OutboxStatus.pending ||
              e.status == OutboxStatus.relayed,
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
    Jaga2EventType type,
    Map<String, dynamic> bodyPreview,
  ) {
    final eventId = _uuid.v4();
    final now = DateTime.now().toUtc();
    final canonical = jsonEncode(<String, dynamic>{
      'event_id': eventId,
      'type': type.wireName,
      'schema_version': 2,
      ...bodyPreview,
    });
    final digest = sha256.convert(utf8.encode(canonical)).toString();
    final receipt = EventLocalReceipt(
      eventId: eventId,
      type: type,
      status: OutboxStatus.pending,
      savedAtUtc: now,
      bodySha256Hex: digest,
    );
    _outbox.add(receipt);
    final bodyB64 =
        base64Url.encode(utf8.encode(canonical)).replaceAll('=', '');
    // Synthetic placeholder signature bytes for fixture-only preview (never treated as real Ed25519).
    final fakeSigB64 =
        base64Url.encode(List<int>.filled(64, 0)).replaceAll('=', '');
    _qrEnvelopes[eventId] = 'JAGA2:$bodyB64.$fakeSigB64';
    _emitAll();
    return receipt;
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) =>
      guardIo(() async {
        _assertCanMutateLocally();
        final receipt = _recordFakeEvent(Jaga2EventType.ackReceived, {
          'cycle_id': command.cycleId,
          'report_version_id': command.reportVersionId,
          'subject_id': command.householdId,
          'channel': command.channel,
          'confirmation_method': command.confirmationMethod,
        });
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
  ) =>
      guardIo(() async {
        _assertCanMutateLocally();
        final receipt = _recordFakeEvent(Jaga2EventType.helpRequested, {
          'subject_kind': command.subjectKind.wireName,
          'subject_id': command.subjectId,
          'category': command.category,
        });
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
  ) =>
      guardIo(() async {
        _assertCanMutateLocally();
        return _recordFakeEvent(Jaga2EventType.taskStarted, {
          'subject_id': command.taskId,
          'expected_version': command.expectedVersion,
        });
      });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) =>
      guardIo(() async {
        _assertCanMutateLocally();
        return _recordFakeEvent(Jaga2EventType.taskOutcome, {
          'subject_id': command.taskId,
          'expected_version': command.expectedVersion,
          'outcome_code': command.outcomeCode,
        });
      });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsReport(
    WhereaboutsReportCommand command,
  ) =>
      guardIo(() async {
        _assertCanMutateLocally();
        return _recordFakeEvent(Jaga2EventType.whereaboutsReported, {
          'operation_id': command.operationId,
          'subject_id': command.residentId,
          'status_code': command.statusCode,
        });
      });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsVerification(
    WhereaboutsVerifyCommand command,
  ) =>
      guardIo(() async {
        _assertCanMutateLocally();
        return _recordFakeEvent(Jaga2EventType.whereaboutsVerified, {
          'operation_id': command.operationId,
          'subject_id': command.residentId,
          'expected_version': command.expectedVersion,
          'verified_kind': command.verifiedKind,
        });
      });

  @override
  Future<AppResult<EventLocalReceipt>> enqueueContingencyObservation(
    ContingencyObservationCommand command,
  ) =>
      guardIo(() async {
        _assertCanMutateLocally();
        return _recordFakeEvent(Jaga2EventType.contingencyObserved, {
          'journal_id': command.journalId,
          'authority_ref': command.authorityRef,
          'subject_id': command.subjectId,
        });
      });

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) =>
      guardIo(() async {
        _assertCanMutateLocally();
        if (simulateOffline) {
          throw AppFailure.offline(
            message:
                'Tindakan administratif hanya dapat dilakukan saat online.',
          );
        }
        return AdminResult(
          resourceId: _uuid.v4(),
          version: (command.expectedVersion ?? 0) + 1,
          requestId: 'req-fixture-${_uuid.v4().substring(0, 8)}',
        );
      });

  @override
  Future<AppResult<SyncRunResult>> syncNow() => guardIo(() async {
        if (simulateOffline) throw AppFailure.offline();
        final now = DateTime.now().toUtc();
        var accepted = 0;
        for (var i = 0; i < _outbox.length; i++) {
          final item = _outbox[i];
          if (item.status == OutboxStatus.pending ||
              item.status == OutboxStatus.relayed) {
            _outbox[i] = EventLocalReceipt(
              eventId: item.eventId,
              type: item.type,
              status: OutboxStatus.synced,
              savedAtUtc: item.savedAtUtc,
              bodySha256Hex: item.bodySha256Hex,
            );
            accepted++;
          }
        }
        _lastServerContactUtc = now;
        _emitAll();
        return SyncRunResult(
          pushedAccepted: accepted,
          pushedDuplicate: 0,
          pushedConflict: 0,
          pushedRejected: 0,
          pulledChanges: 0,
          ranAtUtc: now,
        );
      });

  @override
  Future<AppResult<void>> markInboxRead(String itemId) => guardIo(() async {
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
        _assertCanMutateLocally();
        final qr = _qrEnvelopes[eventId];
        if (qr == null) throw AppFailure.notFound();
        return qr;
      });

  @override
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope) =>
      guardIo(() async {
        if (!rawEnvelope.startsWith('JAGA2:') || rawEnvelope.length > 1600) {
          throw AppFailure.malformedPayload();
        }
        final parts = rawEnvelope.substring('JAGA2:'.length).split('.');
        if (parts.length != 2 || parts[0].isEmpty || parts[1].length != 86) {
          throw AppFailure.malformedPayload();
        }
        final bodyBytes = base64Url.decode(base64Url.normalize(parts[0]));
        final jsonMap = jsonDecode(utf8.decode(bodyBytes));
        if (jsonMap is! Map<String, dynamic>) {
          throw AppFailure.malformedPayload();
        }
        final eventId = jsonMap['event_id'] as String? ?? _uuid.v4();
        final digest = sha256.convert(bodyBytes).toString();
        final isDup = _outbox.any((e) => e.eventId == eventId);
        return QrPreview(
          rawEnvelope: rawEnvelope,
          eventId: eventId,
          type: Jaga2EventType.ackReceived,
          subjectId: jsonMap['subject_id'] as String? ?? 'unknown',
          actorId: _session.accountId ?? 'unknown',
          occurredAtUtc: DateTime.now().toUtc(),
          bodySha256Hex: digest,
          signatureVerifiedLocally:
              false, // Real Ed25519 verification in WBS 1.09/3.05
          isDuplicateLocally: isDup,
        );
      });

  @override
  Future<AppResult<RelayReceipt>> importQr(QrPreview preview) =>
      guardIo(() async {
        _assertCanMutateLocally();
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
          EventLocalReceipt(
            eventId: preview.eventId,
            type: preview.type,
            status: OutboxStatus.relayed,
            savedAtUtc: now,
            bodySha256Hex: preview.bodySha256Hex,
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
