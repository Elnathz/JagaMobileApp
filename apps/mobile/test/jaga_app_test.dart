import 'dart:async';

import 'package:flutter/services.dart' show StringCodec;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/jaga_app.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/app/theme/jaga_tokens.dart';
import 'package:jaga_mobile/core/errors/app_failure.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/maps/location_service.dart';
import 'package:jaga_mobile/core/maps/position_source.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/core/security/device_key_store.dart';
import 'package:jaga_mobile/core/security/road_report_draft_store.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:jaga_mobile/features/maps/volcano_map_screen.dart';
import 'package:jaga_mobile/features/reports/report_detail_screen.dart';
import 'package:jaga_mobile/shared/widgets/jaga_widgets.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp(
  FakeJagaRepository repo, {
  LocationService? locationService,
  PasswordChangeHandler? passwordChangeHandler,
  ShareTextHandler? shareTextHandler,
  bool onlineTiles = false,
}) {
  return ProviderScope(
    child: JagaApp(
      repository: repo,
      locationService: locationService,
      passwordChangeHandler: passwordChangeHandler,
      shareTextHandler: shareTextHandler,
      roadDraftStore: RoadReportDraftStore(InMemorySecretStore()),
      skipSplash: true,
      enableOnlineMapTiles: onlineTiles,
    ),
  );
}

class _StubPositionSource implements PositionSource {
  _StubPositionSource({required this.permission});

  final GeoPermission permission;

  @override
  Future<bool> isServiceEnabled() async =>
      permission != GeoPermission.serviceDisabled;

  @override
  Future<GeoPermission> checkPermission() async => permission;

  @override
  Future<GeoPermission> requestPermission() async => permission;

  @override
  Future<GeoFix> currentFix({required Duration timeout}) async => GeoFix(
    latitude: -7.58,
    longitude: 110.44,
    accuracyMeters: 25,
    capturedAtUtc: DateTime.now().toUtc(),
  );
}

class _WireCapturingRepository extends FakeJagaRepository {
  final List<AckCommand> capturedAcks = <AckCommand>[];
  final List<TaskOutcomeCommand> capturedOutcomes = <TaskOutcomeCommand>[];
  final List<AdminCommand> capturedAdminCommands = <AdminCommand>[];
  final List<WhereaboutsVerifyCommand> capturedWhereabouts =
      <WhereaboutsVerifyCommand>[];

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) {
    capturedAcks.add(command);
    return super.enqueueAcknowledgement(command);
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) {
    capturedOutcomes.add(command);
    return super.enqueueTaskOutcome(command);
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsVerification(
    WhereaboutsVerifyCommand command,
  ) {
    capturedWhereabouts.add(command);
    return super.enqueueWhereaboutsVerification(command);
  }

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) {
    capturedAdminCommands.add(command);
    return super.executeAdmin(command);
  }
}

// Test-only transport: an effect can be committed before the client sees a
// timeout. Its ledger stands in for the server, not production HTTP support.
class _LostAdminResponseRepository extends FakeJagaRepository {
  final commands = <AdminCommand>[];
  final committed = <String, AdminResult>{};

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) async {
    commands.add(command);
    final prior = committed[command.idempotencyKey];
    if (prior != null) return AppSuccess<AdminResult>(prior);
    if (committed.isNotEmpty) {
      return AppError<AdminResult>(
        AppFailure.conflict(
          code: 'CYCLE_CLOSED',
          userMessage: 'Siklus informasi sudah ditutup.',
        ),
      );
    }
    committed[command.idempotencyKey] = AdminResult(
      resourceId: command.payload['cycle_id'] as String,
      version: command.expectedVersion! + 1,
      requestId: 'applied-${committed.length + 1}',
    );
    return AppError<AdminResult>(AppFailure.timeout());
  }
}

class _ChangingCycleRepository extends _WireCapturingRepository {
  final cycles = StreamController<CycleView?>.broadcast();

  @override
  Stream<CycleView?> watchActiveCycle() => cycles.stream;
}

class _MapSitesRepository extends FakeJagaRepository {
  _MapSitesRepository(this.sites);

  final List<SiteView> sites;

  @override
  Stream<List<SiteView>> watchPublicSites() => Stream.value(sites);

  @override
  Stream<List<VolcanoView>> watchPublicVolcanoes() => Stream.value(const []);
}

class _LifecycleRecordingRepository extends FakeJagaRepository {
  final List<bool> foregroundCalls = <bool>[];

  @override
  void setForeground(bool isForeground) => foregroundCalls.add(isForeground);
}

Future<void> _emitLifecycle(WidgetTester tester, String state) {
  return tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/lifecycle',
    const StringCodec().encodeMessage(state),
    (_) {},
  );
}

SiteView _mapSite(String id, {bool verified = true, int? occupancy}) =>
    SiteView(
      id: id,
      name: 'Posko $id',
      kind: SiteKind.shelter,
      status: SiteStatus.unknown,
      sourceLabel: 'SIMULASI',
      dataMode: DataMode.fixture,
      latitude: -7.58,
      longitude: 110.44,
      coordsVerified: verified,
      observedOccupancy: occupancy,
    );

Future<void> _pumpOperationalMap(
  WidgetTester tester,
  List<SiteView> sites, {
  bool onlineTiles = false,
  bool compactLargeText = false,
  bool darkMode = false,
}) async {
  if (compactLargeText) {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }
  final repo = _MapSitesRepository(sites);
  final controller = AppController(
    repository: repo,
    enableOnlineMapTiles: onlineTiles,
  );
  addTearDown(repo.dispose);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: darkMode ? JagaTheme.dark() : JagaTheme.light(),
      builder: (context, child) => compactLargeText
          ? MediaQuery.withClampedTextScaling(
              minScaleFactor: 2,
              maxScaleFactor: 2,
              child: child!,
            )
          : child!,
      home: Scaffold(
        body: ListenableBuilder(
          listenable: controller,
          builder: (_, _) =>
              VolcanoMapScreen(controller: controller, isOperational: true),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _TwoHouseholdTasksRepository extends FakeJagaRepository {
  _TwoHouseholdTasksRepository()
    : super(
        initialSession: const SessionState(
          role: UserRole.relawan,
          dataMode: DataMode.fixture,
          appMode: AppMode.operational,
          accountId: 'volunteer',
          communityId: 'community',
          leaseStatus: LeaseStatus.active,
        ),
      );

  @override
  Stream<List<TaskView>> watchTasks(TaskFilter filter) => Stream.value(const [
    TaskView(
      id: 'task-a',
      kind: 'OUTREACH',
      subjectKind: 'household',
      subjectId: 'family-a',
      subjectLabel: 'RT02-HH08',
      status: 'ASSIGNED',
      version: 1,
    ),
    TaskView(
      id: 'task-b',
      kind: 'OUTREACH',
      subjectKind: 'household',
      subjectId: 'family-b',
      subjectLabel: 'RT02-HH09',
      status: 'ASSIGNED',
      version: 1,
    ),
  ]);

  @override
  Stream<List<ResidentView>> watchResidents() => Stream.value(const [
    ResidentView(
      id: 'resident-b',
      householdId: 'family-b',
      areaId: 'rt02',
      areaLabel: 'RT 02',
      displayName: 'Sari',
      priorityBand: PriorityBand.unassessed,
      whereabouts: WhereaboutsStatus.unknown,
      version: 1,
    ),
    ResidentView(
      id: 'resident-a',
      householdId: 'family-a',
      areaId: 'rt02',
      areaLabel: 'RT 02',
      displayName: 'Budi',
      priorityBand: PriorityBand.unassessed,
      whereabouts: WhereaboutsStatus.unknown,
      version: 1,
    ),
  ]);
}

void main() {
  group('Lifecycle: foreground-only wake stream', () {
    testWidgets('pause stops and resume restarts the foreground signal', (
      tester,
    ) async {
      final repo = _LifecycleRecordingRepository();
      addTearDown(repo.dispose);
      await tester.pumpWidget(_wrapApp(repo));
      await tester.pumpAndSettle();
      expect(
        repo.foregroundCalls.first,
        tester.binding.lifecycleState == AppLifecycleState.resumed,
      );

      await _emitLifecycle(tester, 'AppLifecycleState.paused');
      await tester.pump();
      expect(repo.foregroundCalls, isNotEmpty);
      expect(repo.foregroundCalls.last, isFalse);

      await _emitLifecycle(tester, 'AppLifecycleState.resumed');
      await tester.pump();
      expect(repo.foregroundCalls.last, isTrue);
    });
  });

  group('Retry admin tutup siklus', () {
    const cycle = CycleView(
      id: 'cycle-a',
      communityId: 'community',
      mode: AppMode.operational,
      reportVersionId: 'report-a',
      status: 'OPEN',
      snapshotHouseholdCount: 2,
      confirmedHouseholdCount: 1,
      version: 4,
    );
    late _LostAdminResponseRepository repo;
    late AppController controller;

    setUp(() {
      repo = _LostAdminResponseRepository();
      controller = AppController(repository: repo);
      addTearDown(repo.dispose);
      addTearDown(controller.dispose);
    });

    test(
      'respons hilang setelah diterapkan tidak menggandakan efek saat retry',
      () async {
        expect(
          await controller.closeCycle(cycle: cycle, reason: '  Selesai  '),
          isNull,
        );
        expect(repo.committed, hasLength(1));
        final retry = await controller.closeCycle(
          cycle: cycle,
          reason: 'Selesai',
        );
        expect(retry, same(repo.committed.values.single));
        expect(repo.commands, hasLength(2));
        expect(
          repo.commands.map((command) => command.idempotencyKey).toSet(),
          hasLength(1),
        );
        expect(repo.commands.first.payload['reason'], 'Selesai');
        expect(retry?.version, 5);
      },
    );

    test(
      'alasan berbeda tidak memutar ulang hasil perintah sebelumnya',
      () async {
        expect(
          await controller.closeCycle(cycle: cycle, reason: 'Alasan awal'),
          isNull,
        );
        expect(
          await controller.closeCycle(cycle: cycle, reason: 'Alasan lain'),
          isNull,
        );
        expect(repo.commands, hasLength(2));
        expect(
          repo.commands.last.idempotencyKey,
          isNot(repo.commands.first.idempotencyKey),
        );
        expect(repo.commands.last.payload['reason'], 'Alasan lain');
        expect(repo.committed, hasLength(1));
        expect(controller.lastError, 'Siklus informasi sudah ditutup.');
      },
    );
  });
  testWidgets('konfirmasi siap setelah siklus yang cocok selesai dimuat', (
    tester,
  ) async {
    final repo = _ChangingCycleRepository();
    addTearDown(repo.dispose);
    addTearDown(repo.cycles.close);
    await tester.pumpWidget(_wrapApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Masuk'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('login-account-field')),
      'warga',
    );
    await tester.enterText(
      find.byKey(const ValueKey('login-password-field')),
      'simulasi-jaga-2026',
    );
    await tester.tap(find.byKey(const ValueKey('login-submit-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lihat detail laporan'));
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('confirm-ack-button'));
    expect(button, findsNothing);
    const reportId = '10000000-0000-4000-8000-000000000031';
    const cycleId = '10000000-0000-4000-8000-000000000041';
    repo.cycles.add(
      const CycleView(
        id: cycleId,
        communityId: '10000000-0000-4000-8000-000000000001',
        mode: AppMode.operational,
        reportVersionId: reportId,
        status: 'OPEN',
        snapshotHouseholdCount: 12,
        confirmedHouseholdCount: 7,
        version: 1,
      ),
    );
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);
    await tester.scrollUntilVisible(button, 150);
    await tester.pumpAndSettle();
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(repo.capturedAcks, hasLength(1));
    expect(repo.capturedAcks.single.cycleId, cycleId);
    expect(repo.capturedAcks.single.reportVersionId, reportId);
    expect(find.text('Tersimpan di HP, menunggu terkirim'), findsOneWidget);
  });

  testWidgets('konfirmasi menolak tombol lama saat siklus laporan berganti', (
    tester,
  ) async {
    final repo = _ChangingCycleRepository();
    addTearDown(repo.dispose);
    addTearDown(repo.cycles.close);
    await tester.pumpWidget(_wrapApp(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Masuk'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('login-account-field')),
      'warga',
    );
    await tester.enterText(
      find.byKey(const ValueKey('login-password-field')),
      'simulasi-jaga-2026',
    );
    await tester.tap(find.byKey(const ValueKey('login-submit-button')));
    await tester.pumpAndSettle();
    const reportA = '10000000-0000-4000-8000-000000000031';
    repo.cycles.add(
      const CycleView(
        id: 'cycle-a',
        communityId: '10000000-0000-4000-8000-000000000001',
        mode: AppMode.operational,
        reportVersionId: reportA,
        status: 'OPEN',
        snapshotHouseholdCount: 12,
        confirmedHouseholdCount: 7,
        version: 1,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lihat detail laporan'));
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('confirm-ack-button'));
    await tester.scrollUntilVisible(button, 200);
    final submitOldReport = tester.widget<ElevatedButton>(button).onPressed!;

    repo.cycles.add(
      const CycleView(
        id: 'cycle-b',
        communityId: '10000000-0000-4000-8000-000000000001',
        mode: AppMode.operational,
        reportVersionId: 'report-b',
        status: 'OPEN',
        snapshotHouseholdCount: 12,
        confirmedHouseholdCount: 0,
        version: 1,
      ),
    );
    await tester.pumpAndSettle();
    submitOldReport();
    await tester.pumpAndSettle();

    expect(repo.capturedAcks, isEmpty);
    expect(button, findsNothing);
    expect(find.textContaining('Buka laporan terbaru'), findsWidgets);

    // Reopening a cycle for the same report does not revive this old screen.
    repo.cycles.add(
      const CycleView(
        id: 'cycle-c',
        communityId: '10000000-0000-4000-8000-000000000001',
        mode: AppMode.operational,
        reportVersionId: reportA,
        status: 'OPEN',
        snapshotHouseholdCount: 12,
        confirmedHouseholdCount: 0,
        version: 1,
      ),
    );
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    expect(repo.capturedAcks, isEmpty);

    // Even replaying the original cycle must not reactivate an old callback.
    repo.cycles.add(
      const CycleView(
        id: 'cycle-a',
        communityId: '10000000-0000-4000-8000-000000000001',
        mode: AppMode.operational,
        reportVersionId: reportA,
        status: 'OPEN',
        snapshotHouseholdCount: 12,
        confirmedHouseholdCount: 7,
        version: 1,
      ),
    );
    await tester.pumpAndSettle();
    submitOldReport();
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    expect(repo.capturedAcks, isEmpty);
  });
  group('Provenance detail laporan', () {
    Future<void> openReport(
      WidgetTester tester,
      DataMode mode,
      String text, {
      FreshnessState freshness = FreshnessState.stale,
      String volcanoName = 'Gunung Merapi',
      String? title,
    }) async {
      final repo = FakeJagaRepository();
      final controller = AppController(repository: repo);
      addTearDown(repo.dispose);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: JagaTheme.light(),
          home: ReportDetailScreen(
            key: ObjectKey(controller),
            controller: controller,
            report: ReportVersionView(
              id: 'test-report',
              volcanoId: 'volcano',
              volcanoName: volcanoName,
              versionSeq: 1,
              sourceLabel: mode == DataMode.live
                  ? 'MAGMA Indonesia, PVMBG'
                  : 'Panduan demo',
              freshness: freshness,
              dataMode: mode,
              title: title,
              levelRaw: 'Level II',
              recommendationRaw: text,
              fetchedAtUtc: DateTime.utc(2026, 12, 12, 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('penanda latihan hanya tampil pada data latihan', (
      tester,
    ) async {
      await openReport(tester, DataMode.fixture, 'Arahan internal');
      expect(find.textContaining('Mode latihan'), findsOneWidget);
      expect(find.textContaining('Bukan data resmi'), findsOneWidget);
      await openReport(tester, DataMode.live, 'Arahan resmi');
      expect(find.textContaining('Mode latihan'), findsNothing);
    });

    testWidgets('detail tidak menampilkan label penanda lama data latihan', (
      tester,
    ) async {
      await openReport(
        tester,
        DataMode.fixture,
        'Arahan internal',
        volcanoName: 'Gunung Contoh (SIMULASI)',
        title: 'Laporan Simulasi v1',
      );
      expect(find.text('Gunung api'), findsOneWidget);
      expect(find.textContaining('SIMULASI'), findsNothing);
      expect(find.text('Laporan Simulasi v1'), findsNothing);
    });

    testWidgets('waktu pengambilan bukan waktu pembaruan sumber', (
      tester,
    ) async {
      await openReport(
        tester,
        DataMode.live,
        'Ikuti arahan resmi dari petugas.',
      );
      expect(find.text('Data diambil 12/12 08:00 WIB'), findsOneWidget);
      expect(find.text('Diperbarui 12/12 08:00 WIB'), findsNothing);
      expect(find.text('Sumber: MAGMA Indonesia, PVMBG'), findsOneWidget);
      expect(find.text('Pembaruan ke-1'), findsOneWidget);
    });

    testWidgets('laporan tidak tersedia tidak punya nomor pembaruan', (
      tester,
    ) async {
      await openReport(
        tester,
        DataMode.live,
        '',
        freshness: FreshnessState.unavailable,
      );
      expect(find.text('Data tidak tersedia'), findsOneWidget);
      expect(find.textContaining('Pembaruan ke-'), findsNothing);
    });

    testWidgets(
      'data lokal tidak menampilkan arahan atau label sumber sebagai laporan resmi',
      (tester) async {
        for (final wording in [
          'Arahan demo',
          'Arahan fiktif',
          'Arahan contoh',
          'Arahan sintetis',
          'Arahan SIMULASI',
          'Arahan tanpa penanda',
        ]) {
          await openReport(tester, DataMode.fixture, wording);
          expect(find.text(wording), findsNothing);
          expect(find.textContaining('Panduan demo'), findsNothing);
          expect(
            find.text('Laporan resmi belum tersedia di JAGA.'),
            findsOneWidget,
          );
          expect(find.text('Level II'), findsNothing);
          expect(find.textContaining('Pembaruan ke-'), findsNothing);
          expect(find.textContaining('12/12 08:00 WIB'), findsNothing);
        }
      },
    );

    testWidgets('rekomendasi resmi tidak diubah berdasarkan kata di dalamnya', (
      tester,
    ) async {
      const official =
          'Ikuti petunjuk petugas dan lihat contoh jalur pada peta resmi.';
      await openReport(tester, DataMode.live, official);
      expect(find.text(official), findsOneWidget);
    });

    testWidgets('pengantar dan setiap arahan bernomor tetap terlihat', (
      tester,
    ) async {
      await openReport(
        tester,
        DataMode.live,
        'Perhatikan imbauan berikut. (1) Ikuti arahan petugas. (2) Jauhi area yang ditutup.',
      );
      expect(find.text('Perhatikan imbauan berikut.'), findsOneWidget);
      expect(find.text('Ikuti arahan petugas.'), findsOneWidget);
      expect(find.text('Jauhi area yang ditutup.'), findsOneWidget);
    });
  });

  test('label tidak dikenal tidak menampilkan kode internal', () {
    expect(taskOutcomeLabel('OUTCOME_NEW'), 'Hasil tugas belum diketahui');
    expect(subjectKindLabel('UNKNOWN_ENTITY'), 'Pihak terkait belum diketahui');
    expect(
      displayAuthoritySource('Otoritas demo'),
      'Belum diverifikasi otoritas',
    );
  });
  testWidgets('Label keluarga tidak menebak nama dari daftar satu RT', (
    tester,
  ) async {
    final repo = _TwoHouseholdTasksRepository();
    addTearDown(repo.dispose);
    await tester.pumpWidget(_wrapApp(repo));
    await tester.pumpAndSettle();

    expect(find.text('Keluarga No. 08, RT 02'), findsOneWidget);
    expect(find.text('Keluarga No. 09, RT 02'), findsOneWidget);
    expect(find.textContaining('Keluarga Sari'), findsNothing);
    expect(find.textContaining('Keluarga Budi'), findsNothing);
    expect(find.textContaining('RT02-HH'), findsNothing);
  });
  group('Teks berbagi laporan publik', () {
    late AppController controller;
    const sourceUrl = 'https://magma.esdm.go.id/';

    ReportVersionView report({
      DataMode mode = DataMode.live,
      String? url = sourceUrl,
      bool withSourceDates = true,
    }) => ReportVersionView(
      id: 'report',
      volcanoId: 'volcano',
      volcanoName: 'Gunung Merapi',
      versionSeq: 3,
      sourceLabel: 'MAGMA Indonesia, PVMBG',
      freshness: FreshnessState.stale,
      dataMode: mode,
      levelRaw: 'Level II',
      recommendationRaw: 'Arahan resmi',
      issuedAtUtc: withSourceDates ? DateTime.utc(2026, 12, 10, 1) : null,
      updatedAtUtc: withSourceDates ? DateTime.utc(2026, 12, 10, 2) : null,
      fetchedAtUtc: DateTime.utc(2026, 12, 10, 3),
      officialUrl: url,
    );

    setUp(() {
      final repo = FakeJagaRepository();
      controller = AppController(repository: repo);
      addTearDown(repo.dispose);
      addTearDown(controller.dispose);
    });

    test('memisahkan waktu sumber dan waktu data diambil', () {
      final text = controller.buildSanitizedPublicShareText(report());
      expect(text, contains('Terbit: 10/12 08:00 WIB'));
      expect(text, contains('Diperbarui oleh sumber: 10/12 09:00 WIB'));
      expect(text, contains('Data diambil: 10/12 10:00 WIB'));
      expect(text, contains('Tautan sumber: $sourceUrl'));
      expect(text, contains(freshnessLabel(FreshnessState.stale)));
    });

    test('tidak mengarang pembaruan atau tautan ketika sumber kosong', () {
      final text = controller.buildSanitizedPublicShareText(
        report(url: null, withSourceDates: false),
      );
      expect(text, isNot(contains('Terbit:')));
      expect(text, isNot(contains('Pembaruan:')));
      expect(text, isNot(contains('Diperbarui oleh sumber:')));
      expect(text, isNot(contains('Tautan sumber:')));
      expect(text, contains('Data diambil: 10/12 10:00 WIB'));
    });

    test('tidak meneruskan tautan di luar sumber resmi', () {
      for (final url in [
        'http://magma.esdm.go.id/',
        'https://magma.esdm.go.id.example.org/',
        'https://magma.esdm.go.id@other.example/',
        'https://magma.esdm.go.id/?token=private',
      ]) {
        expect(
          controller.buildSanitizedPublicShareText(report(url: url)),
          isNot(contains('Tautan sumber:')),
        );
      }
    });

    test('data fixture tidak diteruskan sebagai laporan resmi', () {
      final text = controller.buildSanitizedPublicShareText(
        report(mode: DataMode.fixture),
      );
      expect(text, contains('Laporan resmi belum tersedia'));
      for (final value in [
        sourceUrl,
        'Level II',
        'Arahan resmi',
        '10/12',
        'MAGMA Indonesia, PVMBG',
      ]) {
        expect(text, isNot(contains(value)));
      }
      expect(text, contains(jagaOfficialDisclaimer));
    });
  });

  test('Label jenis dan status dari kontrak tidak menampilkan kode mentah', () {
    expect(taskKindLabel('EVAC_SUPPORT'), 'Bantuan evakuasi');
    expect(taskStatusLabel('OUTCOME_RECORDED'), 'Hasil tercatat');
    expect(taskStatusLabel('REVIEWED'), 'Sudah ditinjau');
    expect(taskStatusLabel('CANCELLED'), 'Dibatalkan');
    expect(helpRequestStatusLabel('CANCELLED'), 'Dibatalkan');
    expect(taskStatusLabel('STATUS_BARU'), 'Status tugas belum diketahui');
    expect(taskKindLabel('JENIS_BARU'), 'Jenis tugas belum diketahui');
    expect(outboxStatusLabel(OutboxStatus.pending), 'Menunggu terkirim');
    expect(outboxStatusLabel(OutboxStatus.synced), 'Sudah terkirim');
    expect(outboxStatusLabel(OutboxStatus.rejected), 'Ditolak server');
    expect(outboxStatusLabel(OutboxStatus.conflict), 'Perlu ditinjau');
    expect(localEventTypeLabel(Jaga2EventType.taskStarted), 'Mulai tugas');
    expect(
      localEventTypeLabel(Jaga2EventType.ackReceived),
      'Konfirmasi penerimaan informasi',
    );
    expect(
      localEventTypeLabel(Jaga2EventType.whereaboutsVerified),
      'Verifikasi keberadaan warga',
    );
  });

  group('Peta: regresi review PR #7', () {
    testWidgets('okupansi belum diisi berbeda dari nol terverifikasi', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [
        _mapSite('A'),
        _mapSite('B', occupancy: 0),
      ]);
      await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Jumlah warga terverifikasi belum diisi'),
        findsOneWidget,
      );
      expect(find.textContaining('Terverifikasi 0 warga'), findsOneWidget);
    });

    testWidgets('tile tidak dimuat tanpa opt-in dari aplikasi', (tester) async {
      final repo = FakeJagaRepository();
      addTearDown(repo.dispose);
      expect(JagaApp(repository: repo).enableOnlineMapTiles, isFalse);
      final controller = AppController(repository: repo);
      addTearDown(controller.dispose);
      expect(controller.enableOnlineMapTiles, isFalse);
    });

    testWidgets('peta tanpa basemap tetap punya grid, pin dan kontrol zoom', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [_mapSite('A')]);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.byKey(const ValueKey('map-coordinate-grid')), findsOneWidget);
      expect(find.textContaining('Bukan untuk navigasi'), findsOneWidget);
      expect(find.byKey(const ValueKey('map-site-marker-A')), findsOneWidget);
      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      final zoom = map.mapController!.camera.zoom;
      await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
      await tester.pumpAndSettle();
      expect(map.mapController!.camera.zoom, greaterThan(zoom));
    });

    for (final darkMode in [false, true]) {
      testWidgets('daftar peta 320dp/200%, dark=$darkMode', (tester) async {
        await _pumpOperationalMap(
          tester,
          [_mapSite('A', verified: false)],
          compactLargeText: true,
          darkMode: darkMode,
        );
        expect(find.byType(FlutterMap), findsNothing);
        await tester.scrollUntilVisible(find.text('Posko A'), 80);
        expect(find.text('Posko A'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('peta dan detail bisa dijangkau di 320dp pada teks 200%', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [
        _mapSite('Balai Desa Tanjungreka'),
      ], compactLargeText: true);
      final map = find.byType(FlutterMap);
      await tester.scrollUntilVisible(
        map,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.getSize(map).height, greaterThanOrEqualTo(280));
      expect(tester.takeException(), isNull);
    });

    testWidgets('detail peta tidak memilih posko tanpa pin terverifikasi', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [
        _mapSite('A', verified: false),
        _mapSite('B'),
      ], onlineTiles: true);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Posko A'), findsNothing);
      expect(find.byKey(const ValueKey('map-site-marker-B')), findsOneWidget);
    });

    testWidgets('kegagalan tile tidak otomatis membuang layer peta', (
      tester,
    ) async {
      await _pumpOperationalMap(tester, [_mapSite('A')], onlineTiles: true);
      final layer = tester.widget<TileLayer>(find.byType(TileLayer));
      final tile = TileImage(
        vsync: tester,
        coordinates: const TileCoordinates(0, 0, 0),
        imageProvider: const AssetImage('unused-test-tile'),
        onLoadComplete: (_) {},
        onLoadError: (_, _, _) {},
        tileDisplay: const TileDisplay.instantaneous(),
        errorImage: null,
        cancelLoading: Completer<void>(),
      );
      layer.errorTileCallback!(tile, StateError('fixture tile error'), null);
      await tester.pumpAndSettle();
      expect(find.byType(TileLayer), findsOneWidget);
      expect(
        find.textContaining('Sebagian peta dasar gagal dimuat'),
        findsOneWidget,
      );
    });
  });
  group('JAGA v0.5 Core Flows, JagaRepository Wiring & Safety Rules', () {
    testWidgets(
      'Welcome shows real JAGA logo, PVMBG disclaimer, no SIMULASI clutter, and no real village/resident names',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        expect(find.text('JAGA'), findsOneWidget);
        expect(find.text('Siaga Bencana Geologi'), findsOneWidget);
        expect(find.textContaining('SIMULASI'), findsNothing);
        expect(
          find.text('JAGA bukan kanal peringatan resmi PVMBG.'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('jaga-logo-mark')), findsOneWidget);
        expect(find.textContaining('Umbulharjo'), findsNothing);
        expect(find.textContaining('Budi Santoso'), findsNothing);
        expect(find.textContaining('BPBD Sleman'), findsNothing);
      },
    );

    testWidgets(
      'Guest mode shows clean source attribution, 3 tabs, no private roster, and map list fallback',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();

        expect(find.textContaining('SIMULASI'), findsNothing);
        expect(find.text('Gunung Merapi'), findsOneWidget);
        expect(
          find.textContaining('JAGA bukan kanal peringatan resmi PVMBG.'),
          findsOneWidget,
        );
        expect(find.text('Beranda'), findsOneWidget);
        expect(find.text('Peta'), findsOneWidget);
        expect(find.text('Panduan'), findsOneWidget);
        expect(find.text('Keluarga'), findsNothing);
        expect(find.text('Budi'), findsNothing);
        expect(find.text('Sari'), findsNothing);
        expect(find.text('Tidak tersedia pada data ini'), findsOneWidget);
        expect(find.textContaining('Level III'), findsNothing);

        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(TileLayer), findsNothing);
        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();
        expect(find.byType(FlutterMap), findsNothing);
        expect(find.text('Posko Balai Desa Tanjungreka'), findsOneWidget);
      },
    );

    testWidgets(
      'Warga login binds to JagaRepository, enqueues ack, and runs manual syncNow from SyncCenterScreen',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'warga',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        expect(find.text('Desa Tanjungreka'), findsOneWidget);
        expect(find.text('Beranda'), findsWidgets);
        expect(find.text('Peta'), findsOneWidget);
        expect(find.text('Keluarga'), findsOneWidget);
        expect(find.text('Profil'), findsOneWidget);

        // Open Report Detail and confirm information receipt
        await tester.ensureVisible(find.text('Lihat detail laporan'));
        await tester.tap(find.text('Lihat detail laporan'));
        await tester.pumpAndSettle();
        final ackBtn = find.byKey(const ValueKey('confirm-ack-button'));
        await tester.scrollUntilVisible(ackBtn, 200);
        await tester.ensureVisible(ackBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'bukan tanda sudah aman atau sudah tiba di posko',
          ),
          findsOneWidget,
        );

        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Tersimpan di HP'), findsOneWidget);

        // Return to home and open SyncCenterScreen to trigger manual syncNow()
        Navigator.of(tester.element(find.text('Detail Laporan'))).pop();
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).first, const Offset(0, 400));
        await tester.pumpAndSettle();
        final openSyncBtn = find.byKey(
          const ValueKey('open-sync-center-button'),
        );
        expect(openSyncBtn, findsOneWidget);
        await tester.tap(openSyncBtn);
        await tester.pumpAndSettle();

        expect(find.text('1 catatan tersimpan di perangkat'), findsOneWidget);
        final syncBtn = find.byKey(const ValueKey('sync-now-button'));
        expect(syncBtn, findsOneWidget);
        await tester.tap(syncBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('sync-now-feedback')), findsOneWidget);
        expect(find.textContaining('1 diterima'), findsOneWidget);
        expect(find.text('0 catatan tersimpan di perangkat'), findsOneWidget);

        // Riwayat catatan lokal wajib bahasa awam, bukan enum mentah (AGENTS §9).
        expect(find.text('ACK_RECEIVED'), findsNothing);
        expect(find.text('TASK_STARTED'), findsNothing);
        expect(find.text('pending'), findsNothing);
        expect(find.text('Konfirmasi penerimaan informasi'), findsOneWidget);
        expect(find.textContaining('Nomor catatan'), findsOneWidget);

        // Kode rumah tangga internal tidak boleh tampil mentah (AGENTS §9).
        Navigator.of(tester.element(find.text('Pusat Sinkronisasi'))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Keluarga'));
        await tester.pumpAndSettle();
        expect(find.text('Status Keluarga'), findsOneWidget);
        expect(find.textContaining('RT02-HH08'), findsNothing);
        expect(find.textContaining('Keluarga No. 08, RT 02'), findsWidgets);
      },
    );

    testWidgets(
      'Rapid Check-In never shows false success on failure and preserves selection',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        // relawan does not hold verify_whereabouts capability in FakeJagaRepository
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'relawan',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Posko'));
        await tester.pumpAndSettle();

        final checkButton = find.byKey(const ValueKey('rapid-checkin-submit'));
        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNull);

        await tester.tap(find.text('Teguh'));
        await tester.pumpAndSettle();
        await tester.tap(checkButton);
        await tester.pumpAndSettle();

        // Must NOT show false success ("0 individu tercatat") and MUST keep selection
        expect(
          find.byKey(const ValueKey('rapid-checkin-receipt')),
          findsNothing,
        );
        expect(find.textContaining('0 individu tercatat'), findsNothing);
        expect(
          find.byKey(const ValueKey('rapid-checkin-error')),
          findsOneWidget,
        );
        expect(find.text('Verifikasi kedatangan 1 individu'), findsOneWidget);
      },
    );

    testWidgets(
      'Authorized posko Rapid Check-In starts unchecked and records per individual via JagaRepository',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'posko',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        // Petugas posko lands directly on Posko Rapid Check-In tab
        final checkButton = find.byKey(const ValueKey('rapid-checkin-submit'));
        expect(checkButton, findsOneWidget);
        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNull);

        await tester.tap(find.text('Budi'));
        await tester.pumpAndSettle();

        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNotNull);
        await tester.tap(checkButton);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('rapid-checkin-error')), findsNothing);
        expect(
          find.byKey(const ValueKey('rapid-checkin-receipt')),
          findsOneWidget,
        );
        expect(
          find.textContaining('1 individu tercatat di perangkat'),
          findsOneWidget,
        );
        // Selection cleared only after confirmed local save
        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNull);
      },
    );

    testWidgets(
      'Koordinator Desa sees operation counts, separate buckets, no SIMULASI clutter, and no Aman claim',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'koor_desa',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        expect(find.textContaining('SIMULASI'), findsNothing);
        expect(find.textContaining('OP-01'), findsNothing);
        expect(find.text('Ringkasan desa'), findsOneWidget);
        final help = find.text('Perlu ditangani');
        final info = find.text('Penerimaan informasi');
        await tester.scrollUntilVisible(help, 150);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(info, 150);
        expect(
          tester.getTopLeft(help).dy,
          lessThan(tester.getTopLeft(info).dy),
        );
        final coverage = find.textContaining('7 dari 12 keluarga');
        await tester.scrollUntilVisible(coverage, 120);
        expect(coverage, findsOneWidget);
        expect(find.text('RT 01, Desa Tanjungreka'), findsNothing);
        await tester.scrollUntilVisible(find.text('Lihat bantuan'), -120);
        await tester.tap(find.text('Lihat bantuan'));
        await tester.pumpAndSettle();
        expect(find.text('Permintaan bantuan'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        final operation = find.text('Rincian operasi');
        await tester.scrollUntilVisible(operation, 200);
        await tester.pumpAndSettle();
        await tester.tap(operation);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Operasi Evakuasi'), 180);
        expect(find.text('Operasi Evakuasi'), findsOneWidget);
        expect(
          find.text('Referensi otoritas belum diverifikasi'),
          findsOneWidget,
        );
        expect(find.textContaining('Pemerintah Desa'), findsNothing);
        expect(find.text('Belum diketahui'), findsAtLeastNWidgets(1));
        expect(
          find.text('Jumlah pengunjung luar daftar belum tersedia.'),
          findsOneWidget,
        );
        expect(find.text('Aman'), findsNothing);
      },
    );

    testWidgets(
      'Expired offline lease locks private scope UI while keeping public report readable',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'warga',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        // Simulate expired lease
        repo.setLeaseStatusForTesting(LeaseStatus.expired);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('private-scope-locked-banner')),
          findsOneWidget,
        );
        // Public volcano report remains readable
        expect(find.text('Gunung Merapi'), findsOneWidget);
        // Private assistance action hidden while locked
        expect(find.text('Ajukan Pendampingan'), findsNothing);
      },
    );

    testWidgets(
      'Welcome renders cleanly on 320dp at 200% text scale without overflow',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 740),
              textScaler: TextScaler.linear(2.0),
            ),
            child: _wrapApp(repo),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WBS 1.08: mustChangePassword blocks private role shell until valid password change completes',
      (tester) async {
        final repo = FakeJagaRepository(
          initialSession: SessionState(
            role: UserRole.warga,
            dataMode: DataMode.fixture,
            appMode: AppMode.operational,
            accountId: '10000000-0000-4000-8000-000000000015',
            communityId: '10000000-0000-4000-8000-000000000001',
            communityLabel: 'Desa Tanjungreka',
            mustChangePassword: true,
            leaseStatus: LeaseStatus.active,
          ),
        );
        addTearDown(repo.dispose);

        var called = false;
        await tester.pumpWidget(
          _wrapApp(
            repo,
            passwordChangeHandler:
                ({required currentPassword, required newPassword}) async {
                  called = true;
                  return const AppSuccess<void>(null);
                },
          ),
        );
        await tester.pumpAndSettle();

        // Hard gate: must show FirstPasswordChangeScreen, NOT WargaShell
        expect(find.text('Ganti Kata Sandi Awal'), findsOneWidget);
        expect(find.text('Keluarga'), findsNothing);

        // Short password rejected client-side without calling handler
        await tester.enterText(
          find.byKey(const ValueKey('fpc-current-password')),
          'temp-password-123',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-new-password')),
          'pendek',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-confirm-password')),
          'pendek',
        );
        final submitBtn = find.byKey(const ValueKey('fpc-submit-button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(called, isFalse);
        expect(find.byKey(const ValueKey('fpc-error-banner')), findsOneWidget);
        expect(find.textContaining('minimal 12 karakter'), findsOneWidget);

        // Valid 12+ char distinct password unlocks WargaShell
        await tester.enterText(
          find.byKey(const ValueKey('fpc-new-password')),
          'sandi-baru-aman-2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-confirm-password')),
          'sandi-baru-aman-2026',
        );
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(called, isTrue);
        expect(find.text('Ganti Kata Sandi Awal'), findsNothing);
        expect(find.text('Keluarga'), findsOneWidget);
      },
    );

    testWidgets(
      'WBS 1.08: FirstPasswordChangeScreen fails closed when offline via JagaRepository.changePassword and allows sign-out to Guest',
      (tester) async {
        final repo = FakeJagaRepository(
          simulateOffline: true,
          initialSession: SessionState(
            role: UserRole.relawan,
            dataMode: DataMode.fixture,
            appMode: AppMode.operational,
            accountId: '10000000-0000-4000-8000-000000000014',
            communityId: '10000000-0000-4000-8000-000000000001',
            communityLabel: 'Desa Tanjungreka',
            mustChangePassword: true,
            leaseStatus: LeaseStatus.active,
          ),
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('fpc-current-password')),
          'temp-password-123',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-new-password')),
          'sandi-baru-aman-2026',
        );
        await tester.enterText(
          find.byKey(const ValueKey('fpc-confirm-password')),
          'sandi-baru-aman-2026',
        );
        final submitBtn = find.byKey(const ValueKey('fpc-submit-button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        // Still blocked (fail-closed) with explicit error message
        expect(find.text('Ganti Kata Sandi Awal'), findsOneWidget);
        expect(find.byKey(const ValueKey('fpc-error-banner')), findsOneWidget);

        // User can always escape to Guest public mode
        final signOutBtn = find.byKey(const ValueKey('fpc-signout-button'));
        await tester.ensureVisible(signOutBtn);
        await tester.tap(signOutBtn);
        await tester.pumpAndSettle();

        expect(find.text('Akses Publik'), findsOneWidget);
        expect(find.text('Gunung Merapi'), findsOneWidget);
      },
    );

    testWidgets(
      'WBS 3.14: peta opt-in punya filter, legenda, dan daftar lokasi',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo, onlineTiles: true));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(TileLayer), findsOneWidget);
        expect(find.byKey(const ValueKey('map-zoom-in')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-zoom-out')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-recenter')), findsOneWidget);

        // Toggle layer filter chips cleanly without crash
        await tester.tap(find.byKey(const ValueKey('layer-volcano-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('layer-volcano-chip')));
        await tester.pumpAndSettle();

        // Open legend sheet
        await tester.tap(find.byKey(const ValueKey('map-legend-button')));
        await tester.pumpAndSettle();
        expect(find.text('Legenda Peta'), findsOneWidget);
        expect(find.text('Fasilitas Terverifikasi'), findsOneWidget);
        Navigator.of(tester.element(find.text('Legenda Peta'))).pop();
        await tester.pumpAndSettle();

        // Toggle to accessible List Fallback showing unknown capacity honestly
        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('Posko Balai Desa Tanjungreka'), findsOneWidget);
        expect(
          find.textContaining('Kapasitas belum diketahui'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'WBS 2.04 & 2.05: Warga multichannel ack, sanitized public share (zero PII), help request list, and 112 card',
      (tester) async {
        final repo = _WireCapturingRepository();
        addTearDown(repo.dispose);
        String? sharedText;

        await tester.pumpWidget(
          _wrapApp(repo, shareTextHandler: (text) async => sharedText = text),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'warga',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        // WBS 2.05: emergency 112 card & existing scoped help request visible
        await tester.scrollUntilVisible(
          find.text('Panggilan Darurat Nasional: 112'),
          200,
        );
        expect(find.text('Panggilan Darurat Nasional: 112'), findsOneWidget);
        expect(find.text('Permintaan Pendampingan'), findsOneWidget);

        // Open report detail for WBS 2.04 public share & multichannel ack
        await tester.drag(find.byType(ListView).first, const Offset(0, 1200));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Lihat detail laporan'));
        await tester.tap(find.text('Lihat detail laporan'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('share-public-report-button')),
        );
        await tester.pumpAndSettle();
        expect(sharedText, isNotNull);
        expect(sharedText, isNot(contains('SIMULASI')));
        expect(
          sharedText,
          contains('JAGA bukan kanal peringatan resmi PVMBG.'),
        );
        expect(sharedText, isNot(contains('RT02-HH08')));

        // Select WhatsApp explicit reply channel and confirm
        final waChip = find.byKey(const ValueKey('ack-channel-wa_reply'));
        await tester.scrollUntilVisible(
          waChip,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(waChip);
        await tester.pumpAndSettle();
        await tester.tap(waChip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(waChip).selected, isTrue);
        final ackBtn = find.byKey(const ValueKey('confirm-ack-button'));
        await tester.ensureVisible(ackBtn);
        await tester.pumpAndSettle();
        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Tersimpan di HP'), findsOneWidget);
        expect(repo.capturedAcks, hasLength(1));
        expect(
          repo.capturedAcks.single.reportVersionId,
          '10000000-0000-4000-8000-000000000031',
        );
        expect(
          repo.capturedAcks.single.cycleId,
          '10000000-0000-4000-8000-000000000041',
        );
        expect(
          repo.capturedAcks.single.householdId,
          '10000000-0000-4000-8000-000000000508',
        );
        expect(repo.capturedAcks.single.channel, 'wa_reply');
        expect(repo.capturedAcks.single.confirmationMethod, 'self');
      },
    );

    testWidgets(
      'WBS 2.08: Relawan can start assigned task, record outcome, and submit assisted ack via JagaRepository',
      (tester) async {
        final repo = _WireCapturingRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'relawan',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        const taskId = '10000000-0000-4000-8000-000000000091';
        final startBtn = find.byKey(const ValueKey('task-start-$taskId'));
        expect(startBtn, findsOneWidget);
        await tester.tap(startBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('volunteer-task-receipt')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('volunteer-task-error')),
          findsNothing,
        );

        // Wait for the accepted start and the new task version before recording an outcome.
        final outcomeBtn = find.byKey(const ValueKey('task-outcome-$taskId'));
        expect(outcomeBtn, findsNothing);
        await tester.tap(find.byTooltip('Pusat Sinkronisasi'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sinkronkan sekarang'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(outcomeBtn, findsOneWidget);
        await tester.tap(outcomeBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('task-outcome-submit')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Informasi tersampaikan'), findsOneWidget);
        expect(find.textContaining('OUTREACH'), findsNothing);
        expect(find.textContaining('RT02-HH08'), findsNothing);
        expect(repo.capturedOutcomes, hasLength(1));
        expect(repo.capturedOutcomes.single.outcomeCode, 'DELIVERED');
        expect(repo.capturedOutcomes.single.expectedVersion, 2);
        expect(outcomeBtn, findsNothing);
        await tester.tap(find.byTooltip('Pusat Sinkronisasi'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sinkronkan sekarang'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Hasil tercatat'), findsOneWidget);
        expect(outcomeBtn, findsNothing);

        // Assisted household acknowledgement for OUTREACH task
        final assistedBtn = find.byKey(
          const ValueKey('task-assisted-ack-$taskId'),
        );
        expect(assistedBtn, findsOneWidget);
        await tester.tap(assistedBtn);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('volunteer-task-receipt')),
            matching: find.textContaining('Konfirmasi terbantu'),
          ),
          findsOneWidget,
        );
        expect(repo.capturedAcks, hasLength(1));
        expect(repo.capturedAcks.single.channel, 'visit');
        expect(repo.capturedAcks.single.confirmationMethod, 'assisted');
      },
    );

    testWidgets(
      'WBS 2.16 UI->GPS wiring: denied permission shows manual fallback notice and granted fix shows transient distance',
      (tester) async {
        final repoDenied = FakeJagaRepository();
        addTearDown(repoDenied.dispose);
        final deniedLoc = LocationService(
          source: _StubPositionSource(permission: GeoPermission.denied),
        );

        await tester.pumpWidget(
          KeyedSubtree(
            key: const ValueKey('gps-denied-app'),
            child: _wrapApp(repoDenied, locationService: deniedLoc),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('map-locate-once-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('map-gps-fallback-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Izin lokasi ditolak'), findsOneWidget);

        // Granted one-shot fix computes transient straight-line distance
        final repoOk = FakeJagaRepository();
        addTearDown(repoOk.dispose);
        final okLoc = LocationService(
          source: _StubPositionSource(permission: GeoPermission.granted),
        );
        await tester.pumpWidget(
          KeyedSubtree(
            key: const ValueKey('gps-granted-app'),
            child: _wrapApp(repoOk, locationService: okLoc),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('map-locate-once-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('map-gps-fix-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Jarak garis lurus'), findsOneWidget);
        expect(find.textContaining('lokasi tidak disimpan'), findsOneWidget);
        await tester.tap(find.text('Beranda'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-gps-fix-banner')), findsNothing);
        expect(find.textContaining('Jarak garis lurus'), findsNothing);
      },
    );

    testWidgets(
      'Panduan tanpa sumber terverifikasi tidak mengklaim atribusi atau tanggal',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Panduan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Panduan Kesiapsiagaan Erupsi'));
        await tester.pumpAndSettle();

        expect(find.text('Panduan belum diverifikasi'), findsOneWidget);
        expect(
          find.textContaining('Panduan kesiapsiagaan komunitas'),
          findsNothing,
        );
        expect(find.textContaining('Diperbarui'), findsNothing);
        expect(find.text(jagaOfficialDisclaimer), findsOneWidget);
      },
    );

    testWidgets(
      'Warna status kartu gunung mengikuti setiap tingkat aktivitas',
      (tester) async {
        for (final theme in [JagaTheme.light(), JagaTheme.dark()]) {
          for (final level in [
            'Level I (Normal)',
            'Level II (Waspada)',
            'Level III (Siaga)',
            'Level IV (Awas)',
          ]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: JagaVolcanoCard(
                    report: ReportVersionView(
                      id: 'report',
                      volcanoId: 'volcano',
                      volcanoName: 'Merapi',
                      versionSeq: 1,
                      sourceLabel: 'PVMBG',
                      freshness: FreshnessState.stale,
                      dataMode: DataMode.live,
                      levelRaw: level,
                    ),
                    onOpenDetail: () {},
                  ),
                ),
              ),
            );
            final status = find.text(level);
            final colors = tester.element(status).jaga;
            expect(
              tester.widget<Text>(status).style?.color,
              volcanoLevelPalette(colors, level).$2,
            );
          }
        }
      },
    );

    testWidgets('Kartu gunung menyembunyikan nama penanda latihan lama', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: JagaTheme.light(),
          home: Scaffold(
            body: JagaVolcanoCard(
              report: const ReportVersionView(
                id: 'fixture-report',
                volcanoId: 'fixture-volcano',
                volcanoName: 'Gunung Contoh (SIMULASI)',
                versionSeq: 1,
                sourceLabel: 'Sumber latihan',
                freshness: FreshnessState.stale,
                dataMode: DataMode.fixture,
              ),
              onOpenDetail: () {},
            ),
          ),
        ),
      );
      expect(find.text('Gunung api'), findsOneWidget);
      expect(find.textContaining('SIMULASI'), findsNothing);
      expect(find.text(jagaOfficialDisclaimer), findsOneWidget);
    });

    for (final size in [const Size(320, 720), const Size(390, 844)]) {
      testWidgets('Dashboard RT ${size.width.toInt()}dp dengan teks 200%', (
        tester,
      ) async {
        final repo = FakeJagaRepository(
          initialSession: const SessionState(
            role: UserRole.koordinatorRt,
            dataMode: DataMode.fixture,
            appMode: AppMode.operational,
            accountId: 'koordinator-rt',
            communityId: '10000000-0000-4000-8000-000000000001',
            areaId: '10000000-0000-4000-8000-0000000000a1',
            leaseStatus: LeaseStatus.active,
          ),
        );
        final controller = AppController(repository: repo);
        addTearDown(repo.dispose);
        addTearDown(controller.dispose);

        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            theme: size.width == 320 ? JagaTheme.light() : JagaTheme.dark(),
            home: AnimatedBuilder(
              animation: controller,
              builder: (_, _) => KoordinatorShell(controller: controller),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ringkasan RT'), findsOneWidget);
        final areas = find.text('Rincian per RT');
        await tester.scrollUntilVisible(areas, 180);
        await tester.ensureVisible(areas);
        await tester.pumpAndSettle();
        await tester.tap(areas);
        await tester.pumpAndSettle();
        expect(find.text('RT 02, Desa Tanjungreka'), findsNothing);
        final rt = find.text('RT 01, Desa Tanjungreka');
        await tester.scrollUntilVisible(rt, 120);
        await tester.ensureVisible(rt);
        await tester.pumpAndSettle();
        await tester.tap(rt);
        await tester.pumpAndSettle();
        final names = find.text('Budi, Sari');
        await tester.scrollUntilVisible(names, 120);
        expect(names, findsOneWidget);
        expect(find.text('Ari, Wulan'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'WBS 2.11: Koordinator dashboard shows RT coverage, cycle management fails closed offline, and retries reuse idempotencyKey',
      (tester) async {
        final repo = _WireCapturingRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'koor_desa',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        final volcanoCard = find.byType(JagaVolcanoCard);
        expect(volcanoCard, findsOneWidget);

        final confirmed = find.text(
          '7 dari 12 keluarga terdaftar sudah mengonfirmasi',
        );
        await tester.scrollUntilVisible(confirmed, 150);
        expect(confirmed, findsOneWidget);
        expect(find.text('Belum konfirmasi'), findsOneWidget);

        final rtDetails = find.text('Rincian per RT');
        await tester.scrollUntilVisible(rtDetails, 150);
        await tester.pumpAndSettle();
        await tester.tap(rtDetails);
        await tester.pumpAndSettle();
        expect(find.textContaining('RT 01, Desa Tanjungreka'), findsOneWidget);
        expect(find.textContaining('RT 02, Desa Tanjungreka'), findsOneWidget);
        final rt1 = find.text('RT 01, Desa Tanjungreka');
        await tester.ensureVisible(rt1);
        await tester.tap(rt1);
        await tester.pumpAndSettle();
        expect(find.text('Budi, Sari'), findsOneWidget);
        expect(find.text('Keluarga RT 01'), findsNothing);
        await tester.tap(rt1);
        await tester.pumpAndSettle();

        final operationStatus = find.text('Sedang berjalan');
        await tester.scrollUntilVisible(operationStatus, 150);
        expect(operationStatus, findsOneWidget);
        final operationTargets = find.textContaining(
          '16 warga dalam daftar operasi',
        );
        await tester.scrollUntilVisible(operationTargets, 120);
        expect(operationTargets, findsOneWidget);

        const manageKey = ValueKey('coordinator-manage-cycle');
        final manage = find.byKey(manageKey);
        final closeBtn = find.byKey(const ValueKey('cycle-close-button'));
        expect(closeBtn, findsNothing);
        await tester.scrollUntilVisible(manage, -150);
        await tester.pumpAndSettle();
        await tester.tap(manage);
        await tester.pumpAndSettle();

        // Online supersede succeeds via executeAdmin
        final supersedeBtn = find.byKey(
          const ValueKey('cycle-supersede-button'),
        );
        await tester.ensureVisible(supersedeBtn);
        await tester.pumpAndSettle();
        await tester.tap(supersedeBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('coordinator-cycle-receipt')),
          findsOneWidget,
        );
        expect(find.textContaining('pembaruan ke-2'), findsOneWidget);

        // Offline close cycle must fail closed and retain its idempotencyKey
        repo.simulateOffline = true;
        Future<void> confirmClose() async {
          await tester.ensureVisible(closeBtn);
          await tester.pumpAndSettle();
          await tester.tap(closeBtn);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('cycle-close-confirm')));
          await tester.pumpAndSettle();
        }

        await confirmClose();

        expect(
          find.byKey(const ValueKey('coordinator-cycle-error')),
          findsOneWidget,
        );
        expect(find.textContaining('online'), findsWidgets);

        // Retry same logical close command once online -> MUST reuse exact key
        repo.simulateOffline = false;
        await confirmClose();
        expect(
          find.byKey(const ValueKey('coordinator-cycle-receipt')),
          findsOneWidget,
        );

        // A new close call after success must generate a fresh key.
        await confirmClose();

        final closeCommands = repo.capturedAdminCommands
            .where((c) => c.action == 'CLOSE_CYCLE')
            .toList();
        expect(closeCommands, hasLength(3));
        expect(
          closeCommands[1].idempotencyKey,
          closeCommands[0].idempotencyKey,
        );
        expect(
          closeCommands[2].idempotencyKey,
          isNot(closeCommands[1].idempotencyKey),
        );
      },
    );

    testWidgets(
      'WBS 2.14: Koordinator roster preserves UNASSESSED filter and enforces priority override reason',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'koor_desa',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Warga'));
        await tester.pumpAndSettle();

        // UNASSESSED stays distinct and filterable directly in horizontal pill row
        expect(find.byKey(const ValueKey('roster-filter-row')), findsOneWidget);
        final unassessedChip = find.byKey(
          const ValueKey('roster-filter-unassessed'),
        );
        await tester.ensureVisible(unassessedChip);
        await tester.pumpAndSettle();
        await tester.tap(unassessedChip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(unassessedChip).selected, isTrue);
        expect(find.text('Profil belum dinilai'), findsWidgets);

        // Compact RT dropdown filters by area cleanly without a modal drawer
        final areaDropdown = find.byKey(const ValueKey('roster-area-dropdown'));
        expect(areaDropdown, findsOneWidget);
        await tester.tap(areaDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('RT 01, Desa Tanjungreka').last);
        await tester.pumpAndSettle();
        await tester.tap(areaDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Semua RT').last);
        await tester.pumpAndSettle();

        final allChip = find.byKey(const ValueKey('roster-filter-all'));
        await tester.ensureVisible(allChip);
        await tester.pumpAndSettle();
        await tester.tap(allChip);
        await tester.pumpAndSettle();

        final rosterScroll = find.byType(Scrollable).first;
        final rosterSearch = find.byKey(const ValueKey('roster-search-field'));
        await tester.scrollUntilVisible(
          rosterSearch,
          -200,
          scrollable: rosterScroll,
        );
        await tester.ensureVisible(rosterSearch);
        await tester.pumpAndSettle();
        await tester.enterText(rosterSearch, 'Budi');
        await tester.pumpAndSettle();

        const budiId = '10000000-0000-4000-8000-000000000601';
        final manageBtn = find.byKey(const ValueKey('roster-manage-$budiId'));
        await tester.scrollUntilVisible(
          manageBtn,
          200,
          scrollable: rosterScroll,
        );
        await tester.ensureVisible(manageBtn);
        await tester.pumpAndSettle();
        await tester.tap(manageBtn);
        await tester.pumpAndSettle();

        // Override without reason must be blocked
        final overrideSwitch = find.byKey(
          const ValueKey('roster-override-switch'),
        );
        await tester.ensureVisible(overrideSwitch);
        await tester.pumpAndSettle();
        await tester.tap(overrideSwitch);
        await tester.pumpAndSettle();

        final submitBtn = find.byKey(const ValueKey('roster-manage-submit'));
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('roster-modal-error')),
          findsOneWidget,
        );

        // Supply explicit reason and save online
        final reasonField = find.byKey(
          const ValueKey('roster-override-reason-field'),
        );
        await tester.ensureVisible(reasonField);
        await tester.pumpAndSettle();
        await tester.enterText(
          reasonField,
          'Keluarga melaporkan butuh kendaraan jemput segera',
        );
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('coordinator-roster-receipt')),
          findsOneWidget,
        );
        expect(find.textContaining('Budi'), findsWidgets);
      },
    );

    testWidgets(
      'WBS 2.15: Operation authority gate rejects empty ref and rapid check-in/checkout records per person',
      (tester) async {
        final repo = _WireCapturingRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'koor_desa',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'simulasi-jaga-2026',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Operasi'));
        await tester.pumpAndSettle();

        // Fixture operation must never fabricate government authority claims
        expect(
          find.textContaining('Referensi otoritas belum diverifikasi'),
          findsOneWidget,
        );
        expect(find.textContaining('Pemerintah Desa'), findsNothing);
        expect(find.textContaining('OP-01'), findsNothing);

        // Opening operation without authority_ref must fail closed
        final openOpBtn = find.byKey(const ValueKey('operation-open-button'));
        await tester.ensureVisible(openOpBtn);
        await tester.pumpAndSettle();
        await tester.tap(openOpBtn);
        await tester.pumpAndSettle();

        final submitOpBtn = find.byKey(
          const ValueKey('operation-authority-submit'),
        );
        await tester.ensureVisible(submitOpBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitOpBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('operation-modal-error')),
          findsOneWidget,
        );

        // Provide authority ref and source, then submit
        await tester.enterText(
          find.byKey(const ValueKey('operation-authority-ref-field')),
          'BPBD-SK-2026-04',
        );
        await tester.enterText(
          find.byKey(const ValueKey('operation-authority-source-field')),
          'BPBD Sleman',
        );
        await tester.ensureVisible(submitOpBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitOpBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('coordinator-operation-receipt')),
          findsOneWidget,
        );

        // Open dedicated whereabouts verification page inside Operations
        final openWhereaboutsBtn = find.byKey(
          const ValueKey('operation-open-whereabouts-button'),
        );
        await tester.scrollUntilVisible(
          openWhereaboutsBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(openWhereaboutsBtn);
        await tester.pumpAndSettle();
        await tester.tap(openWhereaboutsBtn);
        await tester.pumpAndSettle();

        // Individual rapid check-in & checkout via JAGA2 outbox
        final opScroll = find.byType(Scrollable).first;
        final searchField = find.byKey(
          const ValueKey('operation-checkin-search'),
        );
        await tester.scrollUntilVisible(searchField, 200, scrollable: opScroll);
        await tester.ensureVisible(searchField);
        await tester.pumpAndSettle();
        await tester.enterText(searchField, 'Budi');
        await tester.pumpAndSettle();

        const budiId = '10000000-0000-4000-8000-000000000601';
        final shelterBtn = find.byKey(
          const ValueKey('op-verify-shelter-$budiId'),
        );
        final assemblyBtn = find.byKey(
          const ValueKey('op-verify-assembly-$budiId'),
        );
        await tester.scrollUntilVisible(shelterBtn, 200, scrollable: opScroll);
        await tester.ensureVisible(shelterBtn);
        await tester.pumpAndSettle();

        // Default selected site is shelter (Posko 301), so Titik kumpul is disabled
        expect(tester.widget<OutlinedButton>(assemblyBtn).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(shelterBtn).onPressed, isNotNull);

        await tester.tap(shelterBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('operation-checkin-receipt')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('operation-checkin-receipt')),
            matching: find.textContaining('tersimpan di HP'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('SIMULASI'), findsNothing);
        expect(repo.capturedWhereabouts.last.methodCode, 'officer_physical');
        expect(repo.capturedWhereabouts.last.verifiedKind, 'VERIFIED_SHELTER');

        final sync1 = await repo.syncNow();
        await tester.pumpAndSettle();
        expect(sync1.dataOrNull?.pushedRejected, 0);
        expect(sync1.dataOrNull?.pushedAccepted, 1);

        // Select assembly site (302) -> Titik kumpul enabled, Check-in Posko disabled
        const assemblySiteId = '10000000-0000-4000-8000-000000000302';
        final assemblyChip = find.byKey(
          const ValueKey('op-site-$assemblySiteId'),
        );
        await tester.scrollUntilVisible(
          assemblyChip,
          -200,
          scrollable: opScroll,
        );
        await tester.ensureVisible(assemblyChip);
        await tester.pumpAndSettle();
        await tester.tap(assemblyChip);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(assemblyBtn, 200, scrollable: opScroll);
        await tester.ensureVisible(assemblyBtn);
        await tester.pumpAndSettle();
        expect(tester.widget<OutlinedButton>(shelterBtn).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(assemblyBtn).onPressed, isNotNull);

        await tester.tap(assemblyBtn);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('operation-checkin-receipt')),
            matching: find.textContaining('Titik kumpul'),
          ),
          findsOneWidget,
        );
        expect(repo.capturedWhereabouts.last.methodCode, 'officer_physical');
        expect(repo.capturedWhereabouts.last.verifiedKind, 'VERIFIED_ASSEMBLY');
        expect(repo.capturedWhereabouts.last.siteId, assemblySiteId);

        final sync2 = await repo.syncNow();
        await tester.pumpAndSettle();
        expect(sync2.dataOrNull?.pushedRejected, 0);
        expect(sync2.dataOrNull?.pushedAccepted, 1);

        final checkoutBtn = find.byKey(
          const ValueKey('op-verify-departed-$budiId'),
        );
        await tester.ensureVisible(checkoutBtn);
        await tester.pumpAndSettle();
        await tester.tap(checkoutBtn);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('operation-checkin-receipt')),
            matching: find.textContaining('Checkout / Berangkat'),
          ),
          findsOneWidget,
        );
        expect(repo.capturedWhereabouts.last.methodCode, 'officer_physical');
        expect(repo.capturedWhereabouts.last.verifiedKind, 'VERIFIED_DEPARTED');

        final sync3 = await repo.syncNow();
        expect(sync3.dataOrNull?.pushedRejected, 0);
        expect(sync3.dataOrNull?.pushedAccepted, 1);

        // Controller boundary rejects mismatched SiteKind before enqueueing
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        await tester.pumpAndSettle();
        final budi = controller.scopedResidents.firstWhere(
          (r) => r.id == budiId,
        );
        final mismatchReceipt = await controller.verifyResidentWhereabouts(
          resident: budi,
          verifiedKind: 'VERIFIED_ASSEMBLY',
          siteId: '10000000-0000-4000-8000-000000000301',
        );
        expect(mismatchReceipt, isNull);
        expect(controller.lastError, isNotNull);
        expect(repo.capturedWhereabouts.length, 3);
      },
    );

    testWidgets(
      'Fixture provenance never claims government authority or verified field site',
      (tester) async {
        expect(
          displaySourceText('SIMULASI. Lokasi fiktif.'),
          'Lokasi belum diverifikasi untuk penggunaan lapangan',
        );
        expect(
          displaySourceText('SIMULASI. Lokasi fiktif.'),
          isNot(contains('posko komunitas')),
        );
        expect(
          displayAuthoritySource('fixture'),
          'Belum diverifikasi otoritas',
        );
        expect(
          displayAuthoritySource('fixture'),
          isNot(contains('Pemerintah Desa')),
        );
        expect(displayOperationTitle('SIMULASI-OP-01'), 'Operasi Evakuasi');
        expect(
          displayOperationAuthorityLine('SIMULASI-OP-01', 'fixture'),
          'Referensi otoritas belum diverifikasi',
        );
        expect(
          displayOperationAuthorityLine('BPBD-SK-2026-04', 'BPBD Sleman'),
          'Arahan BPBD-SK-2026-04 (BPBD Sleman)',
        );

        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        await tester.pumpWidget(_wrapApp(repo));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();

        await tester.dragFrom(const Offset(100, 120), const Offset(0, -300));
        await tester.pumpAndSettle();

        expect(
          find.text('Lokasi belum diverifikasi untuk penggunaan lapangan'),
          findsWidgets,
        );
        expect(
          find.textContaining('Data lokasi posko komunitas'),
          findsNothing,
        );
        expect(find.textContaining('Pemerintah Desa'), findsNothing);
      },
    );

    testWidgets(
      'Koordinator exposes Peta tab, volcano card at top, and humanized staff labels without demo suffix',
      (tester) async {
        expect(humanizeStaffUsername('relawan_demo'), 'Bagas Pratama');
        expect(humanizeStaffUsername('fikri_ramadhan'), 'Fikri Ramadhan');
        expect(humanizeStaffUsername('relawan_demo'), isNot(contains('demo')));
        expect(displayAgeBandLabel('ELDERLY'), 'Lansia');
        expect(displayAgeBandLabel('ADULT'), 'Dewasa');
        expect(displayAgeBandLabel('CHILD'), 'Anak');
        expect(displayAgeBandLabel('INFANT'), 'Bayi / balita');
        expect(displayAgeBandLabel(null), 'Usia belum dicatat');
        expect(
          displayNeedReasonLabel('need:medication_continuity:verified'),
          'Keberlanjutan obat rutin · Terverifikasi',
        );
        expect(
          displayNeedReasonLabel('need_unknown:mobility_support'),
          'Dukungan mobilitas · Perlu dicek',
        );
        expect(displayNeedReasonLabel('assessed_no_active_needs'), isNull);
        expect(displayNeedReasonLabel('profile_unassessed'), isNull);

        final repo = FakeJagaRepository(
          initialSession: const SessionState(
            role: UserRole.koordinatorDesa,
            dataMode: DataMode.fixture,
            appMode: AppMode.operational,
            accountId: 'koordinator-desa',
            communityId: '10000000-0000-4000-8000-000000000001',
            leaseStatus: LeaseStatus.active,
          ),
        );
        final controller = AppController(repository: repo);
        addTearDown(repo.dispose);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: JagaTheme.light(),
            home: AnimatedBuilder(
              animation: controller,
              builder: (_, _) => KoordinatorShell(controller: controller),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(JagaVolcanoCard), findsOneWidget);
        expect(find.text('Tanggal laporan PVMBG'), findsOneWidget);
        final detectBtn = find.byKey(
          const ValueKey('coordinator-detect-nearest-volcano'),
        );
        await tester.scrollUntilVisible(detectBtn, 120);
        expect(detectBtn, findsOneWidget);
        expect(find.text('Peta'), findsOneWidget);

        await tester.tap(find.text('Warga'));
        await tester.pumpAndSettle();
        expect(find.textContaining('need:'), findsNothing);
        expect(find.text('assessed_no_active_needs'), findsNothing);

        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();
        expect(find.text('Peta'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'AppController auto-reverifies restored clockUncertain session online and stays fail-closed offline',
      () async {
        final onlineRepo = FakeJagaRepository(
          initialSession: const SessionState(
            role: UserRole.koordinatorDesa,
            dataMode: DataMode.live,
            appMode: AppMode.operational,
            accountId: 'koordinator-desa',
            membershipId: 'mem-1',
            communityId: '10000000-0000-4000-8000-000000000001',
            scopeEpoch: 1,
            leaseId: 'lease-1',
            leaseStatus: LeaseStatus.clockUncertain,
          ),
        );
        final onlineCtrl = AppController(repository: onlineRepo);
        addTearDown(onlineRepo.dispose);
        addTearDown(onlineCtrl.dispose);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(onlineCtrl.session.leaseStatus, LeaseStatus.active);
        expect(onlineCtrl.isPrivateScopeLocked, isFalse);

        final offlineRepo = FakeJagaRepository(
          initialSession: const SessionState(
            role: UserRole.koordinatorDesa,
            dataMode: DataMode.live,
            appMode: AppMode.operational,
            accountId: 'koordinator-desa',
            membershipId: 'mem-1',
            communityId: '10000000-0000-4000-8000-000000000001',
            scopeEpoch: 1,
            leaseId: 'lease-1',
            leaseStatus: LeaseStatus.clockUncertain,
          ),
        )..simulateOffline = true;
        final offlineCtrl = AppController(repository: offlineRepo);
        addTearDown(offlineRepo.dispose);
        addTearDown(offlineCtrl.dispose);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(offlineCtrl.session.leaseStatus, LeaseStatus.clockUncertain);
        expect(offlineCtrl.isPrivateScopeLocked, isTrue);

        // Reconnect online and manually click "Verifikasi ulang sesi"
        offlineRepo.simulateOffline = false;
        expect(await offlineCtrl.refreshBootstrap(), isTrue);
        expect(offlineCtrl.session.leaseStatus, LeaseStatus.active);
        expect(offlineCtrl.isPrivateScopeLocked, isFalse);
      },
    );
  });
}
