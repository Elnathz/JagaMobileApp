import 'dart:typed_data';

import '../errors/app_failure.dart';
import '../errors/app_result.dart';
import '../models/models.dart';

abstract interface class RoadObservationRepository {
  Future<AppResult<void>> corroborateRoadObservation(String reportId);
  Future<AppResult<Uint8List>> fetchRoadObservationPhoto(String reportId);
  Future<AppResult<void>> discardRoadObservationDraft(String draftId);
}

abstract interface class VolcanoInformationRepository {
  Future<AppResult<VolcanoNotices>> readVolcanoNotices(String volcanoId);
  Future<List<ReportVersionView>> readVolcanoHistory(String volcanoId);
  Future<AppResult<({String? area, String? volcano, String? advice})>>
  checkVolcanicPoint(double latitude, double longitude);
}

abstract interface class FamilyRosterRepository {
  Future<AppResult<void>> reviewFamilyRequest(String requestId, bool accept);
  Future<AppResult<List<FamilyNameChangeRequest>>> listFamilyRequests({
    String? householdId,
  });
  Future<AppResult<FamilyNameChangeRequest>> createFamilyRequest(
    FamilyNameChangeRequest request,
  );
}

/// Normative contract between Mobile Presentation (`features/`) and
/// Mobile Systems Core (`core/`).
///
/// Presentation widgets MUST NOT query Drift SQLite or call HTTP directly;
/// all reads and mutations pass through [JagaRepository].
abstract interface class JagaRepository {
  // --- Session & Bootstrap ---
  Stream<SessionState> watchSession();
  Future<AppResult<SessionState>> login({
    required String username,
    required String password,
    required String deviceLabel,
  });
  Future<AppResult<void>> logout({bool discardPendingConfirmed = false});
  Future<AppResult<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  });
  Future<AppResult<BootstrapSnapshot>> bootstrap({AppMode? mode});

  /// Re-verifies an authenticated device lease online after cold start or clock
  /// uncertainty without forcing a full credential re-login.
  Future<AppResult<SessionState>> reverifySession();

  // --- Guest / Public Catalog (available without login) ---
  Stream<List<VolcanoView>> watchPublicVolcanoes();
  Stream<ReportVersionView?> watchLatestReport();

  /// One current head per volcano. A single global "latest" cannot represent
  /// two volcanoes, so screens that show a catalogue bind to this and match by
  /// `report.volcanoId`.
  Stream<List<ReportVersionView>> watchCurrentReports();
  Stream<ReportVersionView?> watchCurrentReportFor(String volcanoId);
  Stream<List<GuideItemView>> watchPublicGuides();
  Stream<List<SiteView>> watchPublicSites();

  // --- Scoped Community & Evacuation Projections ---
  Stream<CycleView?> watchActiveCycle();
  Stream<OperationView?> watchActiveOperation();
  Stream<List<AreaView>> watchAreas();
  Stream<List<HouseholdView>> watchHouseholds();
  Stream<List<ResidentView>> watchResidents();
  Stream<List<ManagedAccountView>> watchManagedAccounts();
  Stream<List<TaskView>> watchTasks(TaskFilter filter);
  Stream<List<HelpRequestView>> watchHelpRequests();
  Stream<DashboardView> watchDashboard();

  // --- Sync, SSE & Durable Inbox ---
  bool get supportsInbox;
  bool get supportsRoadReports => true;
  Stream<SyncView> watchSync();
  Stream<List<InboxItemView>> watchInbox();
  Future<AppResult<SyncRunResult>> syncNow({AppMode? mode});
  Future<AppResult<void>> markInboxRead(String itemId);

  /// Foreground/background signal for the authenticated wake stream. The stream
  /// only runs in the foreground; background push is not implemented, so a
  /// backgrounded app must stop expecting realtime updates.
  void setForeground(bool isForeground);

  // --- Unified Offline/Online Field Actions (JAGA2 signed events) ---
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  );
  Future<AppResult<EventLocalReceipt>> enqueueHelpRequest(
    HelpRequestCommand command,
  );
  Future<AppResult<EventLocalReceipt>> enqueueTaskStart(
    TaskStartCommand command,
  );
  Future<AppResult<EventLocalReceipt>> enqueueTaskOutcome(
    TaskOutcomeCommand command,
  );
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsReport(
    WhereaboutsReportCommand command,
  );
  Future<AppResult<EventLocalReceipt>> enqueueWhereaboutsVerification(
    WhereaboutsVerifyCommand command,
  );
  Future<AppResult<EventLocalReceipt>> enqueueContingencyObservation(
    ContingencyObservationCommand command,
  );
  Future<AppResult<EventLocalReceipt>> enqueueVisitorObservation(
    VisitorObservationCommand command,
  );

  // --- Online-Only Admin Mutations ---
  bool get supportsOnlineAdmin;
  bool get supportsTaskReassignment;
  List<VolunteerCandidateView> volunteerCandidates();
  bool get supportsRosterAccountAdmin;
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command);

  // --- Corridor Road Reports & Verification (v0.6 / WBS 3.19) ---
  Stream<RoadGraphSnapshotView?> watchRoadGraph(AppMode mode);
  Stream<List<RoadReportView>> watchRoadReports(AppMode mode);
  Stream<List<RoadReportView>> watchCommunityRoadReports(AppMode mode) =>
      watchRoadReports(mode);
  Future<AppResult<RoadReportView>> submitRoadReport(
    CreateRoadReportCommand command,
  );
  Future<AppResult<EndorseRoadReportResult>> endorseRoadReport({
    required String reportId,
    required AppMode mode,
  }) async => AppError<EndorseRoadReportResult>(
    AppFailure(
      kind: AppFailureKind.unavailable,
      code: 'ENDPOINT_UNAVAILABLE',
      userMessage: 'Persetujuan laporan jalan belum tersedia pada mode ini.',
    ),
  );
  Future<AppResult<VerifyRoadReportResult>> verifyRoadReport(
    VerifyRoadReportCommand command,
  );
  Future<AppResult<CorridorRouteView>> calculateCorridorRoute({
    required String startNodeId,
    required String destinationSiteId,
    required RoadTravelProfile profile,
    AppMode? mode,
  });

  // --- Signed Single-Event QR Relay (JAGA2) ---
  Stream<List<EventLocalReceipt>> watchOutboxReceipts(AppMode mode);
  Future<AppResult<String>> exportQr(String eventId);
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope);
  Future<AppResult<RelayReceipt>> importQr(QrPreview preview);

  // --- Shift & Device Handover (WBS 3.15 / UI46 / FR29) ---
  bool get supportsHandovers => false;
  Stream<List<HandoverRecordView>> watchHandovers(AppMode mode);
  Future<AppResult<List<HandoverRecipientView>>> fetchHandoverRecipients() async =>
      const AppSuccess<List<HandoverRecipientView>>(<HandoverRecipientView>[]);
  Future<AppResult<HandoverRecordView>> createHandover(
    CreateHandoverCommand command,
  );
  Future<AppResult<HandoverRecordView>> acknowledgeHandover(
    AckHandoverCommand command,
  );

  // --- Lifecycle, Recovery & Operation Evaluation (v0.6 / WBS 3.20 & 3.21 / FR39–41) ---
  bool get supportsRecoveryLifecycle => false;
  bool get supportsRecovery => supportsRecoveryLifecycle;
  Stream<LifecyclePhaseView?> watchLifecyclePhase(AppMode mode);
  Stream<List<RecoveryCaseView>> watchRecoveryCases(AppMode mode);
  Stream<List<RecoveryCaseHistoryEntry>> watchRecoveryCaseHistory(
    String caseId,
    AppMode mode,
  );
  Future<AppResult<List<RecoveryCaseHistoryEntry>>> fetchRecoveryCaseHistory(
    String caseId,
  );
  Stream<OperationEvaluationView?> watchOperationEvaluation(
    AppMode mode, {
    bool externalView = false,
  });
  Future<AppResult<OperationEvaluationView>> fetchOperationEvaluation(
    String operationId, {
    bool external = false,
  });
  Future<AppResult<LifecyclePhaseView>> transitionLifecyclePhase(
    TransitionPhaseCommand command,
  );
  Future<AppResult<RecoveryCaseView>> createRecoveryCase(
    CreateRecoveryCaseCommand command,
  );
  Future<AppResult<RecoveryCaseView>> actOnRecoveryCase(
    RecoveryCaseActionCommand command,
  );
  Future<AppResult<OperationEvaluationView>> createEvaluationSnapshot({
    required AppMode mode,
    String? notes,
    bool externalView = false,
  });
  Future<AppResult<OperationEvaluationView>> createOperationEvaluation(
    CreateOperationEvaluationCommand command,
  );

  // --- Coordinator Governance, Visitors, Follow-ups & Contingency (WBS 3.13) ---
  bool get supportsGovernance => false;
  Stream<List<ReviewCaseView>> watchReviews(AppMode mode);
  Future<AppResult<ReviewCaseView>> resolveReview(ResolveReviewCommand command);
  Stream<List<VisitorView>> watchVisitors(AppMode mode);
  Future<AppResult<VisitorMatchResult>> matchVisitor(
    MatchVisitorCommand command,
  );
  Stream<List<FollowupCaseView>> watchFollowups(AppMode mode);
  Stream<List<ContingencyJournalView>> watchContingencyJournals(AppMode mode);
  Future<AppResult<ContingencyJournalView>> mapContingencyJournal(
    MapContingencyCommand command,
  );

  // --- Coordinator Aggregate Reporting & CSV Import (WBS 4.06 / 4.10) ---
  bool get supportsReporting => false;
  Future<AppResult<AggregateExportView>> fetchAggregateExport({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  });
  Future<AppResult<String>> exportAggregateCsv({
    AppMode mode = AppMode.operational,
    int minCellSize = 5,
  });
  Future<AppResult<CsvImportPreviewView>> previewCsvImport({
    required String csvContent,
    AppMode mode = AppMode.operational,
  });
  Future<AppResult<CsvImportCommitResult>> commitCsvImport({
    required String csvContent,
    required String idempotencyKey,
    AppMode mode = AppMode.operational,
  });

  // --- Map & Geohazard KRB Proxy ---
  String? get krbWmsProxyBaseUrl;
  Future<AppResult<Uint8List>> fetchKrbLegendGraphic({
    String layer = 'pmbgi:KRB_GA_2023_KSP',
  });

  void dispose();
}
