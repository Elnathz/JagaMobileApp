import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/core/repository/jaga_repository.dart';
import 'package:jaga_mobile/features/koordinator/coordinator_outreach_widgets.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingRepo implements JagaRepository {
  _RecordingRepo(this.inner);

  final FakeJagaRepository inner;
  final List<AdminCommand> recordedAdminCommands = <AdminCommand>[];

  @override
  bool get supportsOnlineAdmin => inner.supportsOnlineAdmin;

  @override
  bool get supportsTaskReassignment => inner.supportsTaskReassignment;

  @override
  bool get supportsRosterAccountAdmin => inner.supportsRosterAccountAdmin;

  @override
  bool get supportsRoadReports => inner.supportsRoadReports;

  @override
  bool get supportsInbox => inner.supportsInbox;

  @override
  bool get supportsHandovers => inner.supportsHandovers;

  @override
  List<VolunteerCandidateView> volunteerCandidates() =>
      inner.volunteerCandidates();

  @override
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command) {
    recordedAdminCommands.add(command);
    return inner.executeAdmin(command);
  }

  @override
  Future<AppResult<BootstrapSnapshot>> bootstrap({AppMode? mode}) =>
      inner.bootstrap(mode: mode);

  @override
  Future<AppResult<SessionState>> reverifySession() => inner.reverifySession();

  @override
  Future<AppResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) => inner.changePassword(
    currentPassword: currentPassword,
    newPassword: newPassword,
  );

  @override
  void setForeground(bool isForeground) => inner.setForeground(isForeground);

  @override
  bool get supportsReporting => inner.supportsReporting;

  @override
  Future<AppResult<AggregateExportView>> fetchAggregateExport({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) => inner.fetchAggregateExport(mode: mode, minCellSize: minCellSize);

  @override
  Future<AppResult<String>> exportAggregateCsv({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  }) => inner.exportAggregateCsv(mode: mode, minCellSize: minCellSize);

  @override
  Future<AppResult<CsvImportPreviewView>> previewCsvImport({
    required String csvContent,
    AppMode mode = AppMode.operational,
  }) => inner.previewCsvImport(csvContent: csvContent, mode: mode);

  @override
  Future<AppResult<CsvImportCommitResult>> commitCsvImport({
    required String csvContent,
    required String idempotencyKey,
    AppMode mode = AppMode.operational,
  }) => inner.commitCsvImport(
    csvContent: csvContent,
    idempotencyKey: idempotencyKey,
    mode: mode,
  );

  @override
  String? get krbWmsProxyBaseUrl => inner.krbWmsProxyBaseUrl;

  @override
  Future<AppResult<Uint8List>> fetchKrbLegendGraphic({
    String layer = 'pmbgi:KRB_GA_2023_KSP',
  }) => inner.fetchKrbLegendGraphic(layer: layer);

  @override
  void dispose() => inner.dispose();

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) => inner.enqueueAcknowledgement(command);

  @override
  Future<AppResult<EventLocalReceipt>> enqueueContingencyObservation(
    ContingencyObservationCommand command,
  ) => inner.enqueueContingencyObservation(command);

  @override
  Future<AppResult<EventLocalReceipt>> enqueueVisitorObservation(
    VisitorObservationCommand command,
  ) => inner.enqueueVisitorObservation(command);

  @override
  Future<AppResult<EventLocalReceipt>> enqueueHelpRequest(
    HelpRequestCommand command,
  ) => inner.enqueueHelpRequest(command);

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  ) => inner.enqueueTaskOutcome(command);

  @override
  Future<AppResult<EventLocalReceipt>> enqueueTaskStart(
    TaskStartCommand command,
  ) => inner.enqueueTaskStart(command);

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsReport(
    WhereaboutsReportCommand command,
  ) => inner.enqueueWhereaboutsReport(command);

  @override
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsVerification(
    WhereaboutsVerifyCommand command,
  ) => inner.enqueueWhereaboutsVerification(command);

  @override
  Future<AppResult<String>> exportQr(String eventId) => inner.exportQr(eventId);

  @override
  Future<AppResult<RelayReceipt>> importQr(QrPreview preview) =>
      inner.importQr(preview);

  @override
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope) =>
      inner.inspectQr(rawEnvelope);

  @override
  Future<AppResult<SessionState>> login({
    required String username,
    required String password,
    required String deviceLabel,
  }) => inner.login(
    username: username,
    password: password,
    deviceLabel: deviceLabel,
  );

  @override
  Future<AppResult<void>> logout({bool discardPendingConfirmed = false}) =>
      inner.logout(discardPendingConfirmed: discardPendingConfirmed);

  @override
  Future<AppResult<void>> markInboxRead(String itemId) =>
      inner.markInboxRead(itemId);

  @override
  Future<AppResult<SyncRunResult>> syncNow({AppMode? mode}) =>
      inner.syncNow(mode: mode);

  @override
  Stream<CycleView?> watchActiveCycle() => inner.watchActiveCycle();

  @override
  Stream<OperationView?> watchActiveOperation() => inner.watchActiveOperation();

  @override
  Stream<ReportVersionView?> watchCurrentReportFor(String volcanoId) =>
      inner.watchCurrentReportFor(volcanoId);

  @override
  Stream<List<ReportVersionView>> watchCurrentReports() =>
      inner.watchCurrentReports();

  @override
  Stream<DashboardView> watchDashboard() => inner.watchDashboard();

  @override
  Stream<List<GuideItemView>> watchPublicGuides() => inner.watchPublicGuides();

  @override
  Stream<List<HelpRequestView>> watchHelpRequests() =>
      inner.watchHelpRequests();

  @override
  Stream<List<HouseholdView>> watchHouseholds() => inner.watchHouseholds();

  @override
  Stream<List<InboxItemView>> watchInbox() => inner.watchInbox();

  @override
  Stream<ReportVersionView?> watchLatestReport() => inner.watchLatestReport();

  @override
  Stream<List<SiteView>> watchPublicSites() => inner.watchPublicSites();

  @override
  Stream<List<VolcanoView>> watchPublicVolcanoes() =>
      inner.watchPublicVolcanoes();

  @override
  Stream<List<ResidentView>> watchResidents() => inner.watchResidents();

  @override
  Stream<SessionState> watchSession() => inner.watchSession();

  @override
  Stream<SyncView> watchSync() => inner.watchSync();

  @override
  Stream<List<TaskView>> watchTasks(TaskFilter filter) =>
      inner.watchTasks(filter);

  @override
  Stream<List<AreaView>> watchAreas() => inner.watchAreas();

  @override
  Stream<List<ManagedAccountView>> watchManagedAccounts() =>
      inner.watchManagedAccounts();

  @override
  Stream<RoadGraphSnapshotView?> watchRoadGraph(AppMode mode) =>
      inner.watchRoadGraph(mode);

  @override
  Stream<List<RoadReportView>> watchRoadReports(AppMode mode) =>
      inner.watchRoadReports(mode);

  @override
  Stream<List<RoadReportView>> watchCommunityRoadReports(AppMode mode) =>
      inner.watchCommunityRoadReports(mode);

  @override
  Future<AppResult<RoadReportView>> submitRoadReport(
    CreateRoadReportCommand command,
  ) => inner.submitRoadReport(command);

  @override
  Future<AppResult<EndorseRoadReportResult>> endorseRoadReport({
    required String reportId,
    required AppMode mode,
  }) => inner.endorseRoadReport(reportId: reportId, mode: mode);

  @override
  Future<AppResult<VerifyRoadReportResult>> verifyRoadReport(
    VerifyRoadReportCommand command,
  ) => inner.verifyRoadReport(command);

  @override
  Future<AppResult<CorridorRouteView>> calculateCorridorRoute({
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
    AppMode? mode,
  }) => inner.calculateCorridorRoute(
    startNodeId: startNodeId,
    destinationSiteId: destinationSiteId,
    profile: profile,
    mode: mode,
  );

  @override
  Stream<List<HandoverRecordView>> watchHandovers(AppMode mode) =>
      inner.watchHandovers(mode);

  @override
  Stream<List<EventLocalReceipt>> watchOutboxReceipts(AppMode mode) =>
      inner.watchOutboxReceipts(mode);

  @override
  Future<AppResult<HandoverRecordView>> createHandover(
    CreateHandoverCommand command,
  ) => inner.createHandover(command);

  @override
  Future<AppResult<HandoverRecordView>> acknowledgeHandover(
    AckHandoverCommand command,
  ) => inner.acknowledgeHandover(command);

  @override
  bool get supportsRecoveryLifecycle => inner.supportsRecoveryLifecycle;

  @override
  Stream<LifecyclePhaseView?> watchLifecyclePhase(AppMode mode) =>
      inner.watchLifecyclePhase(mode);

  @override
  Stream<List<RecoveryCaseView>> watchRecoveryCases(AppMode mode) =>
      inner.watchRecoveryCases(mode);

  @override
  Stream<List<RecoveryCaseHistoryEntry>> watchRecoveryCaseHistory(
    String caseId,
    AppMode mode,
  ) => inner.watchRecoveryCaseHistory(caseId, mode);

  @override
  Stream<OperationEvaluationView?> watchOperationEvaluation(
    AppMode mode, {
    bool externalView = false,
  }) => inner.watchOperationEvaluation(mode, externalView: externalView);

  @override
  Future<AppResult<LifecyclePhaseView>> transitionLifecyclePhase(
    TransitionPhaseCommand command,
  ) => inner.transitionLifecyclePhase(command);

  @override
  Future<AppResult<RecoveryCaseView>> createRecoveryCase(
    CreateRecoveryCaseCommand command,
  ) => inner.createRecoveryCase(command);

  @override
  Future<AppResult<RecoveryCaseView>> actOnRecoveryCase(
    RecoveryCaseActionCommand command,
  ) => inner.actOnRecoveryCase(command);

  @override
  Future<AppResult<OperationEvaluationView>> createEvaluationSnapshot({
    required AppMode mode,
    String? notes,
    bool externalView = false,
  }) => inner.createEvaluationSnapshot(
    mode: mode,
    notes: notes,
    externalView: externalView,
  );

  @override
  Future<AppResult<List<HandoverRecipientView>>> fetchHandoverRecipients() =>
      inner.fetchHandoverRecipients();

  @override
  bool get supportsGovernance => inner.supportsGovernance;

  @override
  Stream<List<ReviewCaseView>> watchReviews(AppMode mode) =>
      inner.watchReviews(mode);

  @override
  Future<AppResult<ReviewCaseView>> resolveReview(
    ResolveReviewCommand command,
  ) => inner.resolveReview(command);

  @override
  Stream<List<VisitorView>> watchVisitors(AppMode mode) =>
      inner.watchVisitors(mode);

  @override
  Future<AppResult<VisitorMatchResult>> matchVisitor(
    MatchVisitorCommand command,
  ) => inner.matchVisitor(command);

  @override
  Stream<List<FollowupCaseView>> watchFollowups(AppMode mode) =>
      inner.watchFollowups(mode);

  @override
  Stream<List<ContingencyJournalView>> watchContingencyJournals(AppMode mode) =>
      inner.watchContingencyJournals(mode);

  @override
  Future<AppResult<ContingencyJournalView>> mapContingencyJournal(
    MapContingencyCommand command,
  ) => inner.mapContingencyJournal(command);

  @override
  bool get supportsRecovery => inner.supportsRecovery;

  @override
  Future<AppResult<List<RecoveryCaseHistoryEntry>>> fetchRecoveryCaseHistory(
    String caseId,
  ) => inner.fetchRecoveryCaseHistory(caseId);

  @override
  Future<AppResult<OperationEvaluationView>> fetchOperationEvaluation(
    String operationId, {
    bool external = false,
  }) => inner.fetchOperationEvaluation(operationId, external: external);

  @override
  Future<AppResult<OperationEvaluationView>> createOperationEvaluation(
    CreateOperationEvaluationCommand command,
  ) => inner.createOperationEvaluation(command);
}

Widget _wrap({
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
    home: child,
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group(
    'WBS 3.02 / UI21-23, UI25, UI28: Coordinator Households, Assignment & Outreach',
    () {
      testWidgets(
        'UI21 & UI22: Keluarga view filters unconfirmed households, shows detail without whole-family arrival, and enforces online outreach',
        (tester) async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              child: KoordinatorShell(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          // Switch to Tab Warga (index 1)
          await tester.tap(find.text('Warga'));
          await tester.pumpAndSettle();

          // Toggle to Keluarga view
          await tester.tap(find.text('Keluarga'));
          await tester.pumpAndSettle();

          // Filter unconfirmed households
          await tester.tap(find.byKey(const ValueKey('hh-filter-unconfirmed')));
          await tester.pumpAndSettle();

          // Household 08 (RT02-HH08) is unconfirmed in fixture (index 7 >= 7)
          const hh8Id = '10000000-0000-4000-8000-000000000508';
          final detailBtn = find.byKey(const ValueKey('hh-detail-$hh8Id'));
          await tester.scrollUntilVisible(
            detailBtn,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(detailBtn);
          await tester.pumpAndSettle();

          expect(find.text('Keluarga Teguh'), findsWidgets);
          expect(find.textContaining('Rumah No. 08'), findsWidgets);
          expect(find.text('Teguh'), findsWidgets);
          expect(find.text('Fitri'), findsWidgets);
          expect(
            find.text('Keberadaan anggota dicatat satu per satu.'),
            findsOneWidget,
          );

          // Trigger proactive outreach while offline -> rejected honestly
          repo.simulateOffline = true;
          await tester.tap(
            find.byKey(const ValueKey('hh-detail-outreach-$hh8Id')),
          );
          await tester.pumpAndSettle();

          final initialTaskCount = controller.scopedTasks.length;
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('assign-modal-error')),
            findsOneWidget,
          );
          expect(controller.scopedTasks.length, initialTaskCount);

          // Recover online -> creates OUTREACH task without help request
          repo.simulateOffline = false;
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();
          expect(controller.scopedTasks.length, initialTaskCount + 1);
          expect(controller.scopedTasks.first.kind, 'OUTREACH');
          expect(controller.scopedTasks.first.requestId, isNull);
          expect(controller.scopedTasks.first.subjectId, hh8Id);
        },
      );

      testWidgets(
        'UI23 & UI25: Help request assignment emits exact CreateTaskRequest UUID payload, proactive outreach lets coordinator pick household, reassignment uses REASSIGN_TASK, and reject/review checks hold',
        (tester) async {
          final fakeRepo = FakeJagaRepository();
          final repo = _RecordingRepo(fakeRepo);
          addTearDown(fakeRepo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              child: KoordinatorShell(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          final helpBtn = find.byKey(const ValueKey('coordinator-help'));
          await tester.scrollUntilVisible(
            helpBtn,
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(helpBtn);
          await tester.pumpAndSettle();
          await tester.tap(helpBtn);
          await tester.pumpAndSettle();
          expect(find.text('Permintaan bantuan'), findsOneWidget);

          // Kunjungan baru opens explicit household picker (does NOT auto-pick first)
          const hh9Id = '10000000-0000-4000-8000-000000000509';
          final outreachBtn = find.byKey(
            const ValueKey('tasks-proactive-outreach-button'),
          );
          await tester.scrollUntilVisible(
            outreachBtn,
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(outreachBtn);
          await tester.pumpAndSettle();
          await tester.tap(outreachBtn);
          await tester.pumpAndSettle();
          expect(find.text('Pilih Keluarga Tujuan Kunjungan'), findsOneWidget);
          final pickHh9 = find.byKey(const ValueKey('pick-outreach-hh-$hh9Id'));
          await tester.ensureVisible(pickHh9);
          await tester.tap(pickHh9);
          await tester.pumpAndSettle();
          expect(find.textContaining('No. 09'), findsWidgets);
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();
          expect(controller.scopedTasks.first.subjectId, hh9Id);
          final outreachCmd = repo.recordedAdminCommands.last;
          expect(outreachCmd.action, 'ASSIGN_TASK');
          expect(outreachCmd.payload['household_id'], hh9Id);
          expect(outreachCmd.payload.containsKey('subject_id'), isFalse);
          expect(outreachCmd.payload.containsKey('subject_label'), isFalse);
          expect(outreachCmd.payload.containsKey('task_id'), isFalse);
          expect(
            RegExp(
              r'^[0-9a-f-]{36}$',
            ).hasMatch(outreachCmd.payload['assignee_membership_id'] as String),
            isTrue,
          );

          // Assign OPEN help request 701 (Sari, resident subject) -> ASSIGNED
          const req701 = '10000000-0000-4000-8000-000000000701';
          final assign701Btn = find.byKey(
            const ValueKey('help-assign-$req701'),
          );
          await tester.scrollUntilVisible(
            assign701Btn,
            -180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(assign701Btn);
          await tester.pumpAndSettle();
          await tester.tap(assign701Btn);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();

          final assistCmd = repo.recordedAdminCommands.last;
          expect(assistCmd.action, 'ASSIGN_TASK');
          expect(assistCmd.payload['subject_kind'], 'resident');
          expect(assistCmd.payload['resident_id'], isNotEmpty);
          expect(assistCmd.payload.containsKey('household_id'), isFalse);
          expect(assistCmd.payload.containsKey('subject_id'), isFalse);

          final updatedReq = controller.scopedHelpRequests.firstWhere(
            (r) => r.id == req701,
          );
          expect(updatedReq.status, 'ASSIGNED');
          final assignedTask = controller.scopedTasks.firstWhere(
            (t) => t.requestId == req701,
          );

          // Reassign the created task uses dedicated REASSIGN_TASK -> increments version
          final reassignBtn = find.byKey(
            ValueKey('task-reassign-${assignedTask.id}'),
          );
          await tester.scrollUntilVisible(
            reassignBtn,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(reassignBtn);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();
          expect(repo.recordedAdminCommands.last.action, 'REASSIGN_TASK');
          final reassigned = controller.scopedTasks.firstWhere(
            (t) => t.id == assignedTask.id,
          );
          expect(reassigned.version, 2);

          // Reject literal non-UUID assignee directly in FakeJagaRepository
          final badAssignee = await fakeRepo.executeAdmin(
            const AdminCommand(
              action: 'ASSIGN_TASK',
              idempotencyKey: 'bad-assignee-test',
              payload: <String, dynamic>{
                'kind': 'OUTREACH',
                'subject_kind': 'household',
                'household_id': hh9Id,
                'assignee_membership_id': 'relawan-rt01',
              },
            ),
          );
          expect(badAssignee, isA<AppError<AdminResult>>());

          // Resolve request 701 explicitly: empty reason blocked, valid reason resolves
          final resolveBtn = find.byKey(const ValueKey('help-resolve-$req701'));
          await tester.scrollUntilVisible(
            resolveBtn,
            -200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(resolveBtn);
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const ValueKey('resolve-submit-button')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('resolve-modal-error')),
            findsOneWidget,
          );

          await tester.enterText(
            find.byKey(const ValueKey('resolve-reason-field')),
            'Bantuan kursi roda dan kendaraan sudah diterima keluarga.',
          );
          await tester.tap(find.byKey(const ValueKey('resolve-submit-button')));
          await tester.pumpAndSettle();
          expect(
            controller.scopedHelpRequests
                .firstWhere((r) => r.id == req701)
                .status,
            'RESOLVED',
          );
        },
      );

      testWidgets(
        'UI25: Relawan recorded task outcome appears for coordinator review without auto-resolving request unless selected',
        (tester) async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          // Relawan starts & records outcome on task 91
          await repo.login(
            username: 'relawan',
            password: 'demo-password',
            deviceLabel: 'Relawan-HP',
          );
          const task91 = '10000000-0000-4000-8000-000000000091';
          await repo.enqueueTaskStart(
            const TaskStartCommand(
              taskId: task91,
              expectedVersion: 1,
              mode: AppMode.operational,
            ),
          );
          await repo.syncNow();
          await repo.enqueueTaskOutcome(
            const TaskOutcomeCommand(
              taskId: task91,
              expectedVersion: 2,
              outcomeCode: 'DELIVERED',
              mode: AppMode.operational,
            ),
          );
          await repo.syncNow();

          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              child: CoordinatorHelpAndTasksScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          final reviewBtn = find.byKey(const ValueKey('task-review-$task91'));
          await tester.scrollUntilVisible(
            reviewBtn,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(reviewBtn);
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('review-reason-field')),
            'Laporan kunjungan diverifikasi koordinator.',
          );
          await tester.tap(find.byKey(const ValueKey('review-submit-button')));
          await tester.pumpAndSettle();

          expect(
            controller.scopedTasks.firstWhere((t) => t.id == task91).status,
            'REVIEWED',
          );
        },
      );

      for (final isDark in [false, true]) {
        testWidgets(
          'Responsive QA at 320dp with 200% text scaling (dark=$isDark) for Keluarga & Bantuan Tugas has zero overflow',
          (tester) async {
            tester.view.physicalSize = const Size(320, 640);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final repo = FakeJagaRepository();
            addTearDown(repo.dispose);
            final controller = AppController(repository: repo);
            addTearDown(controller.dispose);
            await controller.signIn(
              username: 'koor_desa',
              password: 'demo-password',
            );

            await tester.pumpWidget(
              _wrap(
                controller: controller,
                theme: isDark ? JagaTheme.dark() : JagaTheme.light(),
                textScale: 2.0,
                child: CoordinatorHelpAndTasksScreen(controller: controller),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }

      test(
        'FakeJagaRepository enforces RT scope on resolve/assign/review and rejects request-subject mismatch',
        () async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          await repo.login(
            username: 'koor_rt',
            password: 'demo-password',
            deviceLabel: 'RT-01-HP',
          );

          // req702 belongs to household hh8 in RT02; RT01 coordinator cannot resolve or assign it.
          const req702 = '10000000-0000-4000-8000-000000000702';
          const req701 = '10000000-0000-4000-8000-000000000701';
          const budiId = '10000000-0000-4000-8000-000000000601';
          const rt1VolunteerUuid = '10000000-0000-4000-8000-000000000016';

          final crossRtResolve = await repo.executeAdmin(
            const AdminCommand(
              action: 'RESOLVE_REQUEST',
              idempotencyKey: 'cross-rt-resolve-1',
              payload: <String, dynamic>{
                'request_id': req702,
                'status': 'RESOLVED',
                'reason': 'Coba tutup lintas RT',
              },
            ),
          );
          expect(crossRtResolve, isA<AppError<AdminResult>>());
          expect(
            (crossRtResolve as AppError<AdminResult>).failure.code,
            'OUT_OF_SCOPE',
          );

          // Assigning RT01 req701 (subject Sari) with wrong resident_id (Budi) fails SUBJECT_MISMATCH
          final mismatchAssign = await repo.executeAdmin(
            const AdminCommand(
              action: 'ASSIGN_TASK',
              idempotencyKey: 'mismatch-assign-1',
              payload: <String, dynamic>{
                'kind': 'ASSISTANCE',
                'request_id': req701,
                'subject_kind': 'resident',
                'resident_id': budiId,
                'assignee_membership_id': rt1VolunteerUuid,
              },
            ),
          );
          expect(mismatchAssign, isA<AppError<AdminResult>>());
          expect(
            (mismatchAssign as AppError<AdminResult>).failure.code,
            'SUBJECT_MISMATCH',
          );
        },
      );

      testWidgets(
        'Outreach picker and household outreach actions exclude households with pending local acknowledgement',
        (tester) async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);

          // Resident in RT02-HH08 submits offline ack -> hasPendingLocalAck = true
          await repo.login(
            username: 'warga',
            password: 'demo-password',
            deviceLabel: 'Warga-HP',
          );
          const hh8Id = '10000000-0000-4000-8000-000000000508';
          await repo.enqueueAcknowledgement(
            const AckCommand(
              cycleId: '10000000-0000-4000-8000-000000000041',
              reportVersionId: '10000000-0000-4000-8000-000000000031',
              householdId: hh8Id,
              channel: 'app',
              confirmationMethod: 'app_button',
              mode: AppMode.operational,
            ),
          );

          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              child: KoordinatorShell(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          // Keluarga list must NOT show Tugaskan kunjungan for pending-ack hh8
          await tester.tap(find.text('Warga'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Keluarga'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('hh-outreach-$hh8Id')),
            findsNothing,
          );

          // Open Beranda -> Lihat bantuan -> Kunjungan baru picker must exclude hh8
          await tester.tap(find.text('Beranda'));
          await tester.pumpAndSettle();
          final helpBtn = find.byKey(const ValueKey('coordinator-help'));
          await tester.scrollUntilVisible(
            helpBtn,
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(helpBtn);
          await tester.pumpAndSettle();
          await tester.tap(helpBtn);
          await tester.pumpAndSettle();
          final outreachBtn = find.byKey(
            const ValueKey('tasks-proactive-outreach-button'),
          );
          await tester.scrollUntilVisible(
            outreachBtn,
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(outreachBtn);
          await tester.pumpAndSettle();
          await tester.tap(outreachBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('pick-outreach-hh-$hh8Id')),
            findsNothing,
          );
          expect(
            find.byKey(
              const ValueKey(
                'pick-outreach-hh-10000000-0000-4000-8000-000000000509',
              ),
            ),
            findsOneWidget,
          );
        },
      );
    },
  );
}
