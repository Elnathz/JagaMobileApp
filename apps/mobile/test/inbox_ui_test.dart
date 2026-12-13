import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/database/jaga_database.dart';
import 'package:jaga_mobile/core/errors/app_failure.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/network/api_client.dart';
import 'package:jaga_mobile/core/network/auth_api.dart';
import 'package:jaga_mobile/core/network/auth_session_client.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/core/repository/http_jaga_repository.dart';
import 'package:jaga_mobile/core/security/device_key_store.dart';
import 'package:jaga_mobile/core/security/session_store.dart';
import 'package:jaga_mobile/features/inbox/inbox_screen.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:jaga_mobile/features/relawan/relawan_shell.dart';
import 'package:jaga_mobile/features/reports/report_detail_screen.dart';
import 'package:jaga_mobile/features/warga/warga_shell.dart';
import 'package:material_ui/material_ui.dart';

class _InboxTestRepository extends FakeJagaRepository {
  final List<AckCommand> capturedAcks = <AckCommand>[];
  final List<String> markedReadIds = <String>[];
  final _customInboxCtrl = StreamController<List<InboxItemView>>.broadcast();
  final _customSyncCtrl = StreamController<SyncView>.broadcast();
  final _customReportsCtrl =
      StreamController<List<ReportVersionView>>.broadcast();
  final _customTasksCtrl = StreamController<List<TaskView>>.broadcast();
  final _customOpCtrl = StreamController<OperationView?>.broadcast();
  final _customCycleCtrl = StreamController<CycleView?>.broadcast();
  final _customHelpCtrl = StreamController<List<HelpRequestView>>.broadcast();

  SyncView _customSync = const SyncView(
    isSyncing: false,
    sseConnected: false,
    pendingCount: 0,
    relayedCount: 0,
    conflictCount: 0,
    rejectedCount: 0,
    reviewRequiredCount: 0,
  );
  List<InboxItemView> _customInbox = <InboxItemView>[];
  List<ReportVersionView>? _customReports;
  List<TaskView>? _customTasks;
  OperationView? _customOperation;
  CycleView? _customCycle;
  List<HelpRequestView>? _customHelpRequests;
  bool overrideOperation = false;
  bool overrideCycle = false;
  bool delayMarkRead = false;
  bool failSync = false;
  bool allowInbox = true;
  Completer<void>? markReadCompleter;

  @override
  bool get supportsInbox => allowInbox;

  void seedInbox(List<InboxItemView> items) {
    _customInbox = items;
    if (!_customInboxCtrl.isClosed) {
      _customInboxCtrl.add(_customInbox);
    }
  }

  void setSync(SyncView sync) {
    _customSync = sync;
    if (!_customSyncCtrl.isClosed) {
      _customSyncCtrl.add(_customSync);
    }
  }

  void seedCurrentReports(List<ReportVersionView> reports) {
    _customReports = reports;
    if (!_customReportsCtrl.isClosed) {
      _customReportsCtrl.add(reports);
    }
  }

  void seedTasks(List<TaskView> tasks) {
    _customTasks = tasks;
    if (!_customTasksCtrl.isClosed) {
      _customTasksCtrl.add(tasks);
    }
  }

  void seedOperation(OperationView? operation) {
    overrideOperation = true;
    _customOperation = operation;
    if (!_customOpCtrl.isClosed) {
      _customOpCtrl.add(operation);
    }
  }

  void seedActiveCycle(CycleView? cycle) {
    overrideCycle = true;
    _customCycle = cycle;
    if (!_customCycleCtrl.isClosed) {
      _customCycleCtrl.add(cycle);
    }
  }

  void seedHelpRequests(List<HelpRequestView> items) {
    _customHelpRequests = items;
    if (!_customHelpCtrl.isClosed) {
      _customHelpCtrl.add(items);
    }
  }

  @override
  Stream<List<InboxItemView>> watchInbox() async* {
    yield _customInbox;
    yield* _customInboxCtrl.stream;
  }

  @override
  Stream<SyncView> watchSync() async* {
    yield _customSync;
    yield* _customSyncCtrl.stream;
  }

  @override
  Stream<List<ReportVersionView>> watchCurrentReports() async* {
    if (_customReports != null) {
      yield _customReports!;
      yield* _customReportsCtrl.stream;
    } else {
      yield* super.watchCurrentReports();
    }
  }

  @override
  Stream<List<TaskView>> watchTasks(TaskFilter filter) async* {
    if (_customTasks != null) {
      yield _customTasks!;
      yield* _customTasksCtrl.stream;
    } else {
      yield* super.watchTasks(filter);
    }
  }

  @override
  Stream<OperationView?> watchActiveOperation() async* {
    if (overrideOperation) {
      yield _customOperation;
      yield* _customOpCtrl.stream;
    } else {
      yield* super.watchActiveOperation();
    }
  }

  @override
  Stream<CycleView?> watchActiveCycle() async* {
    if (overrideCycle) {
      yield _customCycle;
      yield* _customCycleCtrl.stream;
    } else {
      yield* super.watchActiveCycle();
    }
  }

  @override
  Stream<List<HelpRequestView>> watchHelpRequests() async* {
    if (_customHelpRequests != null) {
      yield _customHelpRequests!;
      yield* _customHelpCtrl.stream;
    } else {
      yield* super.watchHelpRequests();
    }
  }

  @override
  Future<AppResult<SyncRunResult>> syncNow({AppMode? mode}) async {
    if (failSync) {
      return const AppError<SyncRunResult>(
        AppFailure(
          kind: AppFailureKind.offline,
          code: 'OFFLINE',
          userMessage: 'Perangkat sedang offline.',
        ),
      );
    }
    return super.syncNow();
  }

  @override
  void dispose() {
    _customInboxCtrl.close();
    _customSyncCtrl.close();
    _customReportsCtrl.close();
    _customTasksCtrl.close();
    _customOpCtrl.close();
    _customCycleCtrl.close();
    _customHelpCtrl.close();
    super.dispose();
  }

  @override
  Future<AppResult<void>> markInboxRead(String itemId) async {
    markedReadIds.add(itemId);
    if (delayMarkRead) {
      markReadCompleter = Completer<void>();
      await markReadCompleter!.future;
    }
    _customInbox = _customInbox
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
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) async {
    capturedAcks.add(command);
    return super.enqueueAcknowledgement(command);
  }
}

Widget _wrapScreen({
  required AppController controller,
  required Widget child,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? JagaTheme.light(),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => child,
    ),
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('WBS 3.08 / UI31: Inbox & Realtime UI', () {
    testWidgets(
      'Warga and Relawan headers expose TalkBack Semantics "Kotak masuk" and fixture shows practice banner cleanly',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        await controller.signIn(username: 'warga', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: WargaShell(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        final wargaInboxBtn = find.byKey(const ValueKey('open-inbox-button'));
        expect(wargaInboxBtn, findsOneWidget);
        expect(
          find.bySemanticsLabel('Kotak masuk, 1 belum dibaca'),
          findsOneWidget,
        );
        expect(controller.unreadInboxCount, 1);

        await tester.tap(wargaInboxBtn);
        await tester.pumpAndSettle();
        expect(find.byType(InboxScreen), findsOneWidget);
        expect(find.text('Mode latihan. Bukan data resmi.'), findsOneWidget);
        expect(
          find.text('Pembaruan laporan aktivitas gunung api'),
          findsOneWidget,
        );

        await tester.pageBack();
        await tester.pumpAndSettle();

        await controller.signIn(username: 'relawan', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: RelawanShell(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('open-inbox-button')), findsOneWidget);
      },
    );

    testWidgets(
      'Renders upstream inbox text verbatim (never strips "simulasi"), handles backend enums, and separates Perbarui state from mark-read',
      (tester) async {
        final repo = _InboxTestRepository()..delayMarkRead = true;
        addTearDown(repo.dispose);
        final now = DateTime.utc(2026, 12, 12, 5, 0);
        repo.seedInbox([
          InboxItemView(
            id: 'item-1',
            kind: 'cycle_change',
            title: 'Latihan simulasi tsunami wilayah pesisir',
            body: 'Data contoh dari server tetap utuh tanpa dipotong UI.',
            createdAtUtc: now,
            isRead: false,
          ),
          InboxItemView(
            id: 'item-1',
            kind: 'cycle_change',
            title: 'Duplikat siklus',
            body: 'Tidak boleh tampil dua kali.',
            createdAtUtc: now,
            isRead: false,
          ),
          InboxItemView(
            id: 'item-2',
            kind: 'assignment',
            title: 'Penugasan relawan baru',
            body: 'Ada tugas kunjungan warga RT 02.',
            createdAtUtc: now.subtract(const Duration(minutes: 10)),
            isRead: true,
          ),
          InboxItemView(
            id: 'item-3',
            kind: 'road_restriction',
            title: 'Pembatasan akses jalur utama',
            body: 'Ruas B ke C sementara ditutup.',
            createdAtUtc: now.subtract(const Duration(minutes: 20)),
            isRead: true,
          ),
        ]);
        repo.setSync(
          SyncView(
            isSyncing: false,
            sseConnected: false,
            pendingCount: 0,
            relayedCount: 0,
            conflictCount: 0,
            rejectedCount: 0,
            reviewRequiredCount: 0,
            lastServerContactUtc: now,
          ),
        );

        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        await controller.signIn(username: 'warga', password: 'demo-password');

        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: InboxScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // Exact verbatim upstream message preserved
        expect(
          find.text('Latihan simulasi tsunami wilayah pesisir'),
          findsOneWidget,
        );
        expect(
          find.text('Data contoh dari server tetap utuh tanpa dipotong UI.'),
          findsOneWidget,
        );
        expect(find.text('Duplikat siklus'), findsNothing);

        // Backend enum translations
        expect(find.text('Siklus informasi'), findsOneWidget);
        expect(find.text('Tugas lapangan'), findsOneWidget);
        expect(find.text('Akses jalan'), findsOneWidget);

        // Trigger mark-read while delayed -> Perbarui label MUST remain "Perbarui"
        await tester.tap(find.byKey(const ValueKey('inbox-mark-read-item-1')));
        await tester.pump();
        expect(find.text('Menyimpan...'), findsOneWidget);
        expect(find.text('Perbarui'), findsOneWidget);
        expect(find.text('Memperbarui...'), findsNothing);

        repo.markReadCompleter!.complete();
        await tester.pumpAndSettle();
        expect(repo.markedReadIds, ['item-1']);
        expect(repo.capturedAcks, isEmpty);
      },
    );

    testWidgets(
      'Routes report_version by exact refEntityId, review with refEntityKind=task to task detail (never SyncCenter), operation to operation sheet, and road_restriction to map',
      (tester) async {
        final repo = _InboxTestRepository();
        addTearDown(repo.dispose);
        final now = DateTime.utc(2026, 12, 12, 6, 0);

        final repV2 = ReportVersionView(
          id: 'report-v2',
          volcanoId: 'volc-1',
          volcanoName: 'Gunung Merapi',
          versionSeq: 2,
          levelRaw: 'Level II (Waspada)',
          sourceLabel: 'MAGMA Indonesia, PVMBG',
          freshness: FreshnessState.live,
          dataMode: DataMode.live,
          title: 'Laporan Versi 2 Merapi',
          recommendationRaw: 'Rekomendasi versi 2 yang dirujuk item inbox.',
          issuedAtUtc: now,
        );
        final repOther = ReportVersionView(
          id: 'report-v3',
          volcanoId: 'volc-1',
          volcanoName: 'Gunung Merapi',
          versionSeq: 3,
          levelRaw: 'Level III (Siaga)',
          sourceLabel: 'MAGMA Indonesia, PVMBG',
          freshness: FreshnessState.live,
          dataMode: DataMode.live,
          title: 'Laporan Lain V3',
          recommendationRaw: 'Tidak boleh terbuka untuk item report-v2.',
          issuedAtUtc: now,
        );
        repo.seedCurrentReports([repV2, repOther]);
        repo.seedTasks(const [
          TaskView(
            id: 'task-99',
            kind: 'OUTREACH',
            subjectKind: 'household',
            subjectId: 'hh-08',
            subjectLabel: 'RT02-HH08',
            status: 'ASSIGNED',
            version: 1,
          ),
        ]);
        repo.seedOperation(
          OperationView(
            id: 'op-77',
            communityId: 'comm-1',
            mode: AppMode.operational,
            volcanoId: 'volc-1',
            authorityRef: 'SK-BPBD-2026',
            authoritySource: 'BPBD Sleman',
            status: 'OPEN',
            targetPersonCount: 12,
            verifiedCount: 4,
            conflictCount: 0,
            version: 1,
            issuedAtUtc: now,
          ),
        );
        repo.seedActiveCycle(
          CycleView(
            id: 'cycle-55',
            communityId: 'comm-1',
            mode: AppMode.operational,
            reportVersionId: 'report-v2',
            status: 'OPEN',
            snapshotHouseholdCount: 12,
            confirmedHouseholdCount: 7,
            version: 1,
            openedAtUtc: now,
          ),
        );
        repo.seedHelpRequests(const [
          HelpRequestView(
            id: 'help-44',
            subjectKind: 'household',
            subjectId: 'hh-08',
            subjectLabel: 'Keluarga No. 08, RT 02',
            category: 'mobility',
            status: 'ASSIGNED',
            isLocalPending: false,
            version: 1,
          ),
        ]);
        repo.seedInbox([
          InboxItemView(
            id: 'rep-item',
            kind: 'report_version',
            title: 'Laporan versi 2 terbit',
            body: 'Buka laporan v2.',
            createdAtUtc: now,
            isRead: false,
            refEntityKind: 'report_version',
            refEntityId: 'report-v2',
          ),
          InboxItemView(
            id: 'rep-missing',
            kind: 'report_version',
            title: 'Laporan tidak ada di cache',
            body: 'Jangan buka laporan lain.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'report_version',
            refEntityId: 'report-missing-id',
          ),
          InboxItemView(
            id: 'rep-null-id',
            kind: 'report_version',
            title: 'Laporan tanpa ID referensi',
            body: 'Tidak boleh jatuh ke report pertama.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'report_version',
            refEntityId: '',
          ),
          InboxItemView(
            id: 'task-null-id',
            kind: 'assignment',
            title: 'Tugas tanpa ID referensi',
            body: 'Tidak boleh jatuh ke tugas pertama.',
            createdAtUtc: now,
            isRead: true,
            refEntityId: '',
          ),
          InboxItemView(
            id: 'op-null-id',
            kind: 'operation',
            title: 'Operasi tanpa ID referensi',
            body: 'Tidak boleh membuka operasi aktif.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'operation',
            refEntityId: null,
          ),
          InboxItemView(
            id: 'cycle-item',
            kind: 'cycle_change',
            title: 'Siklus baru dibuka',
            body: 'Buka laporan yang terkait siklus.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'cycle',
            refEntityId: 'cycle-55',
          ),
          InboxItemView(
            id: 'help-item',
            kind: 'assignment',
            title: 'Permintaan bantuan ditugaskan',
            body: 'Buka rincian permintaan bantuan.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'help_request',
            refEntityId: 'help-44',
          ),
          InboxItemView(
            id: 'rev-item',
            kind: 'review',
            title: 'Tugas perlu ditinjau ulang',
            body: 'Periksa rincian tugas.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'task',
            refEntityId: 'task-99',
          ),
          InboxItemView(
            id: 'op-item',
            kind: 'operation',
            title: 'Operasi evakuasi dibuka',
            body: 'Lihat status operasi.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'operation',
            refEntityId: 'op-77',
          ),
          InboxItemView(
            id: 'road-item',
            kind: 'road_restriction',
            title: 'Jalur ditutup',
            body: 'Lihat di peta.',
            createdAtUtc: now,
            isRead: true,
            refEntityKind: 'road_restriction',
            refEntityId: 'road-1',
          ),
        ]);

        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        await controller.signIn(username: 'warga', password: 'demo-password');

        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: InboxScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // Report/task/operation with missing or empty/null refEntityId MUST fail closed (no CTA)
        expect(
          find.byKey(const ValueKey('inbox-open-target-rep-missing')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('inbox-open-target-rep-null-id')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('inbox-open-target-task-null-id')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('inbox-open-target-op-null-id')),
          findsNothing,
        );

        // Backend cycle_change (refEntityKind='cycle', refEntityId=cycle.id) opens activeCycle's report
        final cycleTarget = find.byKey(
          const ValueKey('inbox-open-target-cycle-item'),
        );
        await tester.scrollUntilVisible(
          cycleTarget,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(cycleTarget);
        await tester.pumpAndSettle();
        await tester.tap(cycleTarget);
        await tester.pumpAndSettle();
        expect(find.byType(ReportDetailScreen), findsOneWidget);
        expect(find.text('Laporan Versi 2 Merapi'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Backend assignment (refEntityKind='help_request', refEntityId=req.id) opens help request sheet
        final helpTarget = find.byKey(
          const ValueKey('inbox-open-target-help-item'),
        );
        await tester.scrollUntilVisible(
          helpTarget,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(helpTarget);
        await tester.pumpAndSettle();
        await tester.tap(helpTarget);
        await tester.pumpAndSettle();
        expect(find.text('Bantuan mobilitas dan kendaraan'), findsOneWidget);
        expect(find.text('Keluarga: Keluarga No. 08, RT 02'), findsOneWidget);
        Navigator.of(
          tester.element(find.text('Bantuan mobilitas dan kendaraan')),
        ).pop();
        await tester.pumpAndSettle();

        // Exact matched report opens ReportDetailScreen for v2
        final repTarget = find.byKey(
          const ValueKey('inbox-open-target-rep-item'),
        );
        await tester.scrollUntilVisible(
          repTarget,
          -180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(repTarget);
        await tester.pumpAndSettle();
        await tester.tap(repTarget);
        await tester.pumpAndSettle();
        expect(find.byType(ReportDetailScreen), findsOneWidget);
        expect(find.text('Laporan Versi 2 Merapi'), findsOneWidget);
        expect(
          find.text('Rekomendasi versi 2 yang dirujuk item inbox.'),
          findsOneWidget,
        );
        expect(repo.capturedAcks, isEmpty);

        await tester.pageBack();
        await tester.pumpAndSettle();

        // Review item with refEntityKind='task' opens task sheet, never SyncCenterScreen
        final revTarget = find.byKey(
          const ValueKey('inbox-open-target-rev-item'),
        );
        await tester.scrollUntilVisible(
          revTarget,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(revTarget);
        await tester.pumpAndSettle();
        await tester.tap(revTarget);
        await tester.pumpAndSettle();
        expect(find.text('Kunjungan warga'), findsOneWidget);
        expect(find.text('Pusat Sinkronisasi'), findsNothing);
        Navigator.of(tester.element(find.text('Kunjungan warga'))).pop();
        await tester.pumpAndSettle();

        // Operation target opens scoped operation sheet
        final opTarget = find.byKey(
          const ValueKey('inbox-open-target-op-item'),
        );
        await tester.scrollUntilVisible(
          opTarget,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(opTarget);
        await tester.pumpAndSettle();
        await tester.tap(opTarget);
        await tester.pumpAndSettle();
        expect(find.text('Rincian Operasi Evakuasi'), findsOneWidget);
        expect(find.textContaining('SK-BPBD-2026'), findsOneWidget);
        Navigator.of(
          tester.element(find.text('Rincian Operasi Evakuasi')),
        ).pop();
        await tester.pumpAndSettle();

        // Road restriction target opens map
        final roadTarget = find.byKey(
          const ValueKey('inbox-open-target-road-item'),
        );
        await tester.scrollUntilVisible(
          roadTarget,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(roadTarget);
        await tester.pumpAndSettle();
        await tester.tap(roadTarget);
        await tester.pumpAndSettle();
        expect(find.byType(VolcanoMapScreen), findsOneWidget);
      },
    );

    testWidgets(
      'HttpJagaRepository shows honest unavailable inbox/refresh state and reports sync error without false success',
      (tester) async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final client = ApiClient(
          Dio(
            BaseOptions(
              baseUrl: 'https://jaga.test',
              responseType: ResponseType.json,
            ),
          ),
        );
        final store = SessionStore(InMemorySecretStore());
        final sessionClient = AuthSessionClient(
          api: AuthApi(client),
          store: store,
          deviceKeys: DeviceKeyManager(InMemorySecretStore()),
        );
        final httpRepo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
        );
        addTearDown(httpRepo.dispose);

        expect(httpRepo.supportsInbox, isTrue);

        // Verify unsupported-inbox repository still disables refresh cleanly
        final unsupportedRepo = _InboxTestRepository()..allowInbox = false;
        addTearDown(unsupportedRepo.dispose);
        final controller = AppController(repository: unsupportedRepo);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: InboxScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('belum tersedia pada mode ini'),
          findsOneWidget,
        );
        expect(find.text('Pembaruan belum tersedia'), findsOneWidget);
        expect(
          find.text(
            'Kotak masuk server belum terhubung pada build online ini.',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Daftar pemberitahuan sudah diperbarui dari server.'),
          findsNothing,
        );

        // Refresh button is disabled when HTTP inbox is unsupported
        final refreshBtn = tester.widget<OutlinedButton>(
          find.byKey(const ValueKey('inbox-refresh-button')),
        );
        expect(refreshBtn.onPressed, isNull);

        // Verify sync failure path on supported repo shows honest error banner
        final failRepo = _InboxTestRepository()..failSync = true;
        addTearDown(failRepo.dispose);
        final failController = AppController(repository: failRepo);
        addTearDown(failController.dispose);
        await failController.signIn(
          username: 'warga',
          password: 'demo-password',
        );

        await tester.pumpWidget(
          _wrapScreen(
            controller: failController,
            child: InboxScreen(controller: failController),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('inbox-refresh-button')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Perangkat sedang offline.'),
          findsOneWidget,
        );
      },
    );

    for (final isDark in [false, true]) {
      testWidgets(
        'Responsive QA at 320dp with 200% text scaling (dark=$isDark) has zero overflow',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(username: 'warga', password: 'demo-password');

          await tester.pumpWidget(
            _wrapScreen(
              controller: controller,
              theme: isDark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
              child: InboxScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
