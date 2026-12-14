import 'session_models.dart';

/// Normative JAGA2 event types matching `contracts/events.schema.json`.
enum Jaga2EventType {
  ackReceived('ACK_RECEIVED'),
  helpRequested('HELP_REQUESTED'),
  taskStarted('TASK_STARTED'),
  taskOutcome('TASK_OUTCOME'),
  distributionRecorded('DISTRIBUTION_RECORDED'),
  whereaboutsReported('WHEREABOUTS_REPORTED'),
  whereaboutsVerified('WHEREABOUTS_VERIFIED'),
  stayCheckedOut('STAY_CHECKED_OUT'),
  visitorObserved('VISITOR_OBSERVED'),
  needObserved('NEED_OBSERVED'),
  contingencyObserved('CONTINGENCY_OBSERVED'),
  handoverObserved('HANDOVER_OBSERVED');

  const Jaga2EventType(this.wireName);
  final String wireName;
}

enum SubjectKind {
  household('household'),
  resident('resident'),
  request('request'),
  task('task'),
  cycle('cycle'),
  visitor('visitor'),
  handover('handover'),
  journal('journal');

  const SubjectKind(this.wireName);
  final String wireName;
}

enum OutboxStatus {
  pending,
  relayed,
  syncing,
  synced,
  conflict,
  rejected,
  reviewRequired,
}

/// Durable local save receipt returned immediately when an action is enqueued.
/// This explicitly does NOT mean accepted by the server.
class EventLocalReceipt {
  const EventLocalReceipt({
    required this.eventId,
    required this.type,
    required this.status,
    required this.savedAtUtc,
    this.bodySha256Hex,
    this.summaryLabel,
  });

  final String eventId;
  final Jaga2EventType type;
  final OutboxStatus status;
  final DateTime savedAtUtc;
  final String? bodySha256Hex;
  final String? summaryLabel;

  EventLocalReceipt withSummary(String? summary) => EventLocalReceipt(
    eventId: eventId,
    type: type,
    status: status,
    savedAtUtc: savedAtUtc,
    bodySha256Hex: bodySha256Hex,
    summaryLabel: summary ?? summaryLabel,
  );
}

class SyncRunResult {
  const SyncRunResult({
    required this.pushedAccepted,
    required this.pushedDuplicate,
    required this.pushedConflict,
    required this.pushedRejected,
    required this.pulledChanges,
    required this.ranAtUtc,
  });

  final int pushedAccepted;
  final int pushedDuplicate;
  final int pushedConflict;
  final int pushedRejected;
  final int pulledChanges;
  final DateTime ranAtUtc;
}

class SyncView {
  const SyncView({
    required this.isSyncing,
    required this.sseConnected,
    required this.pendingCount,
    required this.relayedCount,
    required this.conflictCount,
    required this.rejectedCount,
    required this.reviewRequiredCount,
    this.lastServerContactUtc,
    this.lastErrorMessage,
  });

  final bool isSyncing;
  final bool sseConnected;
  final int pendingCount;
  final int relayedCount;
  final int conflictCount;
  final int rejectedCount;
  final int reviewRequiredCount;
  final DateTime? lastServerContactUtc;
  final String? lastErrorMessage;
}

class InboxItemView {
  const InboxItemView({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAtUtc,
    required this.isRead,
    this.refEntityKind,
    this.refEntityId,
  });

  final String id;
  final String kind;
  final String title;
  final String body;
  final DateTime createdAtUtc;

  /// Local read flag only; never implies household acknowledgement.
  final bool isRead;
  final String? refEntityKind;
  final String? refEntityId;
}

class QrPreview {
  const QrPreview({
    required this.rawEnvelope,
    required this.eventId,
    required this.type,
    required this.subjectId,
    required this.actorId,
    required this.occurredAtUtc,
    required this.bodySha256Hex,
    required this.signatureVerifiedLocally,
    required this.isDuplicateLocally,
  });

  final String rawEnvelope;
  final String eventId;
  final Jaga2EventType type;
  final String subjectId;
  final String actorId;
  final DateTime occurredAtUtc;
  final String bodySha256Hex;
  final bool signatureVerifiedLocally;
  final bool isDuplicateLocally;
}

class RelayReceipt {
  const RelayReceipt({
    required this.eventId,
    required this.status,
    required this.importedAtUtc,
    required this.wasDuplicate,
  });

  final String eventId;
  final OutboxStatus status;
  final DateTime importedAtUtc;
  final bool wasDuplicate;
}

// --- Typed Commands (JAGA2 Field Events & Online Admin) ---

class AckCommand {
  const AckCommand({
    required this.cycleId,
    required this.reportVersionId,
    required this.householdId,
    required this.channel,
    required this.confirmationMethod,
    this.taskId,
    this.mode = AppMode.operational,
  });

  final String cycleId;
  final String reportVersionId;
  final String householdId;
  final String channel;
  final String confirmationMethod;
  final String? taskId;
  final AppMode mode;
}

class HelpRequestCommand {
  const HelpRequestCommand({
    required this.subjectKind,
    required this.subjectId,
    required this.category,
    this.cycleId,
    this.operationId,
    this.taskId,
    this.mode = AppMode.operational,
  });

  final SubjectKind subjectKind;
  final String subjectId;
  final String category;
  final String? cycleId;
  final String? operationId;
  final String? taskId;
  final AppMode mode;
}

class TaskStartCommand {
  const TaskStartCommand({
    required this.taskId,
    required this.expectedVersion,
    this.mode = AppMode.operational,
  });

  final String taskId;
  final int expectedVersion;
  final AppMode mode;
}

class TaskOutcomeCommand {
  const TaskOutcomeCommand({
    required this.taskId,
    required this.expectedVersion,
    required this.outcomeCode,
    this.mode = AppMode.operational,
  });

  final String taskId;
  final int expectedVersion;
  final String outcomeCode;
  final AppMode mode;
}

class WhereaboutsReportCommand {
  const WhereaboutsReportCommand({
    required this.operationId,
    required this.residentId,
    required this.statusCode,
    required this.reportMethod,
    this.siteId,
    this.mode = AppMode.operational,
  });

  final String operationId;
  final String residentId;
  final String statusCode;
  final String reportMethod;
  final String? siteId;
  final AppMode mode;
}

class WhereaboutsVerifyCommand {
  const WhereaboutsVerifyCommand({
    required this.operationId,
    required this.residentId,
    required this.expectedVersion,
    required this.verifiedKind,
    required this.methodCode,
    this.evidenceRef,
    this.siteId,
    this.mode = AppMode.operational,
  });

  final String operationId;
  final String residentId;
  final int expectedVersion;
  final String verifiedKind;
  final String methodCode;
  final String? evidenceRef;
  final String? siteId;
  final AppMode mode;
}

class ContingencyObservationCommand {
  const ContingencyObservationCommand({
    required this.journalId,
    required this.authorityRef,
    required this.subjectKind,
    required this.subjectId,
    required this.observedStatusCode,
    this.siteId,
    this.mode = AppMode.operational,
  });

  final String journalId;
  final String authorityRef;
  final SubjectKind subjectKind;
  final String subjectId;
  final String observedStatusCode;
  final String? siteId;
  final AppMode mode;
}

class VisitorObservationCommand {
  const VisitorObservationCommand({
    required this.visitorId,
    required this.siteId,
    required this.observationCode,
    this.operationId,
    this.journalId,
    this.mode = AppMode.operational,
  });

  final String visitorId;
  final String siteId;
  final String observationCode;
  final String? operationId;
  final String? journalId;
  final AppMode mode;
}

class AdminCommand {
  const AdminCommand({
    required this.action,
    required this.idempotencyKey,
    required this.payload,
    this.expectedVersion,
  });

  final String action;
  final String idempotencyKey;
  final Map<String, dynamic> payload;
  final int? expectedVersion;
}

class AdminResult {
  const AdminResult({
    required this.resourceId,
    required this.version,
    required this.requestId,
  });

  final String resourceId;
  final int version;
  final String requestId;
}
