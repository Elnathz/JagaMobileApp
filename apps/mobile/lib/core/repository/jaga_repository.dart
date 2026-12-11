import '../errors/app_result.dart';
import '../models/models.dart';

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
  Future<AppResult<BootstrapSnapshot>> bootstrap();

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
  Stream<List<HouseholdView>> watchHouseholds();
  Stream<List<ResidentView>> watchResidents();
  Stream<List<TaskView>> watchTasks(TaskFilter filter);
  Stream<List<HelpRequestView>> watchHelpRequests();
  Stream<DashboardView> watchDashboard();

  // --- Sync, SSE & Durable Inbox ---
  Stream<SyncView> watchSync();
  Stream<List<InboxItemView>> watchInbox();
  Future<AppResult<SyncRunResult>> syncNow();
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

  // --- Online-Only Admin Mutations ---
  Future<AppResult<AdminResult>> executeAdmin(AdminCommand command);

  // --- Signed Single-Event QR Relay (JAGA2) ---
  Future<AppResult<String>> exportQr(String eventId);
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope);
  Future<AppResult<RelayReceipt>> importQr(QrPreview preview);

  void dispose();
}
