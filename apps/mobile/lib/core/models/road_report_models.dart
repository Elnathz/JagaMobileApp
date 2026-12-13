import 'session_models.dart';

enum RoadTravelProfile {
  walk('WALK', 'Jalan kaki'),
  wheelchair('WHEELCHAIR', 'Kursi roda'),
  motorcycle('MOTORCYCLE', 'Sepeda motor'),
  car('CAR', 'Mobil'),
  evacVehicle('EVAC_VEHICLE', 'Kendaraan evakuasi');

  const RoadTravelProfile(this.wireName, this.label);
  final String wireName;
  final String label;
}

enum RoadDirection {
  oneWay('ONE_WAY', 'Satu arah'),
  twoWay('TWO_WAY', 'Dua arah');

  const RoadDirection(this.wireName, this.label);
  final String wireName;
  final String label;
}

enum RoadReportCategory {
  closed('CLOSED', 'Jalan terputus atau tertutup'),
  partial('PARTIAL', 'Terhambat sebagian'),
  hazard('HAZARD', 'Bahaya di jalur'),
  other('OTHER', 'Kondisi jalan lain');

  const RoadReportCategory(this.wireName, this.label);
  final String wireName;
  final String label;
}

enum RoadReportState {
  pending('PENDING'),
  verified('VERIFIED'),
  rejected('REJECTED');

  const RoadReportState(this.wireName);
  final String wireName;
}

enum RoadRestrictionStatus {
  closed('CLOSED'),
  limited('LIMITED'),
  unknown('UNKNOWN'),
  openReviewed('OPEN_REVIEWED');

  const RoadRestrictionStatus(this.wireName);
  final String wireName;
}

enum RoadVerifyDecision {
  closed('CLOSED', 'Tutup akses sementara'),
  limited('LIMITED', 'Batasi kendaraan/arah'),
  unknown('UNKNOWN', 'Tandai perlu pemeriksaan ulang'),
  openReviewed('OPEN_REVIEWED', 'Dapat dilalui setelah ditinjau'),
  rejected('REJECTED', 'Tolak laporan');

  const RoadVerifyDecision(this.wireName, this.label);
  final String wireName;
  final String label;
}

class RoadPointView {
  const RoadPointView({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

class RoadNodeView {
  const RoadNodeView({
    required this.nodeId,
    required this.label,
    required this.kind,
    required this.latitude,
    required this.longitude,
    this.siteId,
    this.manualStartAllowed = true,
  });

  final String nodeId;
  final String label;
  final String kind;
  final double latitude;
  final double longitude;
  final String? siteId;
  final bool manualStartAllowed;
}

class RoadSegmentView {
  const RoadSegmentView({
    required this.segmentId,
    required this.fromNodeId,
    required this.toNodeId,
    required this.label,
    required this.geometry,
    required this.lengthM,
    required this.direction,
    required this.travelProfiles,
    required this.sourceRef,
    this.status,
    this.reviewDueUtc,
    this.restrictionReason,
  });

  final String segmentId;
  final String fromNodeId;
  final String toNodeId;
  final String label;
  final List<RoadPointView> geometry;
  final int lengthM;
  final RoadDirection direction;
  final List<RoadTravelProfile> travelProfiles;
  final RoadRestrictionStatus? status;
  final DateTime? reviewDueUtc;
  final String sourceRef;
  final String? restrictionReason;

  RoadSegmentView copyWith({
    RoadRestrictionStatus? Function()? status,
    DateTime? Function()? reviewDueUtc,
    String? Function()? restrictionReason,
    String? sourceRef,
  }) => RoadSegmentView(
    segmentId: segmentId,
    fromNodeId: fromNodeId,
    toNodeId: toNodeId,
    label: label,
    geometry: geometry,
    lengthM: lengthM,
    direction: direction,
    travelProfiles: travelProfiles,
    sourceRef: sourceRef ?? this.sourceRef,
    status: status != null ? status() : this.status,
    reviewDueUtc: reviewDueUtc != null ? reviewDueUtc() : this.reviewDueUtc,
    restrictionReason: restrictionReason != null
        ? restrictionReason()
        : this.restrictionReason,
  );
}

class RoadGraphSnapshotView {
  const RoadGraphSnapshotView({
    required this.graphVersion,
    required this.routingRevision,
    required this.asOfUtc,
    required this.sourceRef,
    required this.mode,
    required this.dataMode,
    required this.nodes,
    required this.segments,
  });

  final int graphVersion;
  final int routingRevision;
  final DateTime asOfUtc;
  final String sourceRef;
  final AppMode mode;
  final DataMode dataMode;
  final List<RoadNodeView> nodes;
  final List<RoadSegmentView> segments;

  RoadGraphSnapshotView copyWith({
    int? routingRevision,
    DateTime? asOfUtc,
    List<RoadSegmentView>? segments,
  }) => RoadGraphSnapshotView(
    graphVersion: graphVersion,
    routingRevision: routingRevision ?? this.routingRevision,
    asOfUtc: asOfUtc ?? this.asOfUtc,
    sourceRef: sourceRef,
    mode: mode,
    dataMode: dataMode,
    nodes: nodes,
    segments: segments ?? this.segments,
  );
}

class RoadReportView {
  const RoadReportView({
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
    this.direction,
    this.profile,
    this.note,
    this.isOwnReport = false,
    this.verifyReason,
    this.verifyDecision,
    this.isLocalDraft = false,
    this.pendingIdempotencyKey,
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
  final RoadReportState state;
  final int version;
  final String? note;
  final AppMode mode;
  final bool isOwnReport;
  final String? verifyReason;
  final RoadVerifyDecision? verifyDecision;
  final bool isLocalDraft;
  final String? pendingIdempotencyKey;
}

class CreateRoadReportCommand {
  const CreateRoadReportCommand({
    required this.idempotencyKey,
    required this.mode,
    required this.graphVersion,
    required this.segmentId,
    required this.category,
    required this.observedAtUtc,
    this.direction,
    this.profile,
    this.note,
  });

  final String idempotencyKey;
  final AppMode mode;
  final int graphVersion;
  final String segmentId;
  final RoadReportCategory category;
  final RoadDirection? direction;
  final RoadTravelProfile? profile;
  final DateTime observedAtUtc;
  final String? note;
}

class VerifyRoadReportCommand {
  const VerifyRoadReportCommand({
    required this.reportId,
    required this.idempotencyKey,
    required this.mode,
    required this.decision,
    required this.expectedVersion,
    required this.expectedRoutingRevision,
    required this.reason,
    this.reviewDueUtc,
    this.sourceRef,
  });

  final String reportId;
  final String idempotencyKey;
  final AppMode mode;
  final RoadVerifyDecision decision;
  final int expectedVersion;
  final int expectedRoutingRevision;
  final String reason;
  final DateTime? reviewDueUtc;
  final String? sourceRef;
}

class VerifyRoadReportResult {
  const VerifyRoadReportResult({
    required this.reportId,
    required this.reportState,
    required this.reportVersion,
    required this.routingRevision,
    this.restrictionStatus,
    this.reviewDueUtc,
    this.reason,
    this.sourceRef,
  });

  final String reportId;
  final RoadReportState reportState;
  final int reportVersion;
  final int routingRevision;
  final RoadRestrictionStatus? restrictionStatus;
  final DateTime? reviewDueUtc;
  final String? reason;
  final String? sourceRef;
}
