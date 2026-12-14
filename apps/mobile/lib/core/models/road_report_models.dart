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

class RoadDestinationView {
  const RoadDestinationView({
    required this.siteId,
    required this.nodeId,
    required this.label,
    required this.kind,
    required this.state,
    required this.eligible,
  });

  final String siteId;
  final String nodeId;
  final String label;
  final String kind;
  final String state;
  final bool eligible;
}

class RoadObservationView {
  const RoadObservationView({
    required this.reportId,
    required this.segmentId,
    required this.category,
    required this.state,
    required this.observedAtUtc,
    required this.corroborationCount,
    this.hasPhoto = false,
  });

  final String reportId;
  final String segmentId;
  final RoadReportCategory category;
  final RoadReportState state;
  final DateTime observedAtUtc;
  final int corroborationCount;
  final bool hasPhoto;

  factory RoadObservationView.fromJson(Map<String, dynamic> json) =>
      RoadObservationView(
        reportId: json['report_id'] as String,
        segmentId: json['segment_id'] as String,
        category: RoadReportCategory.values.byName(
          (json['category'] as String).toLowerCase(),
        ),
        state: RoadReportState.values.byName(
          (json['state'] as String).toLowerCase(),
        ),
        observedAtUtc: DateTime.parse(json['observed_at'] as String).toUtc(),
        corroborationCount: json['corroboration_count'] as int,
        hasPhoto: json['has_photo'] == true,
      );

  Map<String, Object> toJson() => {
    'report_id': reportId,
    'segment_id': segmentId,
    'category': category.wireName,
    'state': state.name.toUpperCase(),
    'observed_at': observedAtUtc.toIso8601String(),
    'corroboration_count': corroborationCount,
    'has_photo': hasPhoto,
  };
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
    this.destinations = const <RoadDestinationView>[],
    this.observations = const <RoadObservationView>[],
  });

  final int graphVersion;
  final int routingRevision;
  final DateTime asOfUtc;
  final String sourceRef;
  final AppMode mode;
  final DataMode dataMode;
  final List<RoadNodeView> nodes;
  final List<RoadSegmentView> segments;
  final List<RoadDestinationView> destinations;
  final List<RoadObservationView> observations;

  RoadGraphSnapshotView copyWith({
    int? routingRevision,
    DateTime? asOfUtc,
    List<RoadSegmentView>? segments,
    List<RoadDestinationView>? destinations,
  }) => RoadGraphSnapshotView(
    graphVersion: graphVersion,
    routingRevision: routingRevision ?? this.routingRevision,
    asOfUtc: asOfUtc ?? this.asOfUtc,
    sourceRef: sourceRef,
    mode: mode,
    dataMode: dataMode,
    nodes: nodes,
    segments: segments ?? this.segments,
    destinations: destinations ?? this.destinations,
    observations: observations,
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
    this.photoDataUrl,
    this.endorsementCount = 0,
    this.requiredEndorsements = 2,
    this.hasOwnEndorsement = false,
    this.isOwnReport = false,
    this.verifyReason,
    this.verifyDecision,
    this.isLocalDraft = false,
    this.pendingIdempotencyKey,
    this.draftPhotoBase64,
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
  final String? photoDataUrl;
  final int endorsementCount;
  final int requiredEndorsements;
  final bool hasOwnEndorsement;
  final AppMode mode;
  final bool isOwnReport;
  final String? verifyReason;
  final RoadVerifyDecision? verifyDecision;
  final bool isLocalDraft;
  final String? pendingIdempotencyKey;
  final String? draftPhotoBase64;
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
    this.photoBase64,
    this.photoDataUrl,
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
  final String? photoBase64;
  final String? photoDataUrl;
}

class EndorseRoadReportResult {
  const EndorseRoadReportResult({
    required this.report,
    required this.routingRevision,
    this.restrictionStatus,
    this.reason,
  });

  final RoadReportView report;
  final int routingRevision;
  final RoadRestrictionStatus? restrictionStatus;
  final String? reason;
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

enum CorridorRouteStatus {
  available('Rute koridor tersedia'),
  noRoute('Tidak ada rute tersedia'),
  outsideCoverage('Titik awal di luar cakupan koridor'),
  staleGraph('Data koridor perlu diperbarui'),
  destinationUnavailable('Posko tujuan tidak tersedia'),
  reviewRequired('Perlu tinjauan petugas');

  const CorridorRouteStatus(this.label);
  final String label;
}

class CorridorRouteView {
  CorridorRouteView({
    required this.status,
    required this.startNodeId,
    required this.destinationSiteId,
    required this.profile,
    required this.edgeIds,
    required this.geometry,
    required this.graphVersion,
    required this.routingRevision,
    required this.computedAtUtc,
    required this.serverTimeUtc,
    required this.sourceRef,
    required this.mode,
    required this.dataMode,
    this.reason,
    this.distanceMeters,
    this.validUntilUtc,
    bool Function(RoadGraphSnapshotView currentSnapshot)? canDisplayCheck,
  }) : _canDisplayCheck = canDisplayCheck;

  final CorridorRouteStatus status;
  final String startNodeId;
  final String destinationSiteId;
  final RoadTravelProfile profile;
  final String? reason;
  final List<String> edgeIds;
  final List<RoadPointView> geometry;
  final int? distanceMeters;
  final int graphVersion;
  final int routingRevision;
  final DateTime computedAtUtc;
  final DateTime serverTimeUtc;
  final DateTime? validUntilUtc;
  final String sourceRef;
  final AppMode mode;
  final DataMode dataMode;
  final bool Function(RoadGraphSnapshotView currentSnapshot)? _canDisplayCheck;

  bool get isSafetyGuarantee => false;

  bool isExpiredAt(DateTime nowUtc) =>
      validUntilUtc != null && !validUntilUtc!.toUtc().isAfter(nowUtc.toUtc());

  bool canDisplayPolylineFor(
    RoadGraphSnapshotView currentSnapshot, {
    DateTime? nowUtc,
  }) {
    if (status != CorridorRouteStatus.available ||
        edgeIds.isEmpty ||
        geometry.length < 2 ||
        graphVersion != currentSnapshot.graphVersion ||
        routingRevision != currentSnapshot.routingRevision ||
        mode != currentSnapshot.mode ||
        dataMode != currentSnapshot.dataMode ||
        isExpiredAt(nowUtc ?? DateTime.now().toUtc())) {
      return false;
    }
    final check = _canDisplayCheck;
    if (check != null) return check(currentSnapshot);
    return true;
  }
}
