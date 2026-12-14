import 'session_models.dart';

/// Freshness classification for official MAGMA data (PRD FR02).
///
/// Values mirror the backend `Freshness` enum (`snake_case`): `live`, `partial`,
/// `cached`, `stale`, `unavailable`. [fresh] is reserved for locally-verified
/// fixture data and is never produced by the HTTP path.
enum FreshnessState { live, cached, fresh, stale, partial, unavailable }

typedef VolcanoNotices = ({
  List<({bool eruption, String text, String? date, Uri? url})> items,
  DateTime? fetchedAtUtc,
  bool isStale,
});

class VolcanoView {
  const VolcanoView({
    required this.id,
    required this.sourceKey,
    required this.name,
    required this.dataMode,
    required this.coordsVerified,
    this.latitude,
    this.longitude,
    this.latestLevelRaw,
    this.activitySinceUtc,
    this.activityCheckedAtUtc,
    this.activityValidUntilUtc,
    this.distanceKm,
  });

  final String id;
  final String sourceKey;
  final String name;
  final DataMode dataMode;
  final bool coordsVerified;
  final double? latitude;
  final double? longitude;
  final String? latestLevelRaw;
  final DateTime? activitySinceUtc;
  final DateTime? activityCheckedAtUtc;
  final DateTime? activityValidUntilUtc;

  /// Optional straight-line geographic distance (never a safety radius).
  final double? distanceKm;
}

/// Official or fixture volcano report version with mandatory provenance.
class ReportVersionView {
  const ReportVersionView({
    required this.id,
    required this.volcanoId,
    required this.volcanoName,
    required this.versionSeq,
    required this.sourceLabel,
    required this.freshness,
    required this.dataMode,
    this.isCurrent = true,
    this.title,
    this.levelRaw,
    this.recommendationRaw,
    this.visualObservation,
    this.seismicObservations = const [],
    this.issuedAtUtc,
    this.updatedAtUtc,
    this.fetchedAtUtc,
    this.officialUrl,
  });

  final String id;
  final String volcanoId;
  final String volcanoName;
  final int versionSeq;
  final String sourceLabel;
  final FreshnessState freshness;
  final DataMode dataMode;

  /// Server-authoritative: `false` for a delayed/`out_of_order_chronology`
  /// report. A historical version must never be rendered as the current one.
  final bool isCurrent;
  final String? title;
  final String? levelRaw;
  final String? recommendationRaw;
  final String? visualObservation;
  final List<String> seismicObservations;
  final DateTime? issuedAtUtc;
  final DateTime? updatedAtUtc;
  final DateTime? fetchedAtUtc;
  final String? officialUrl;
}

class GuideItemView {
  const GuideItemView({
    required this.id,
    required this.title,
    required this.summary,
    required this.body,
    required this.sourceLabel,
    required this.verifiedAtUtc,
    required this.dataMode,
    this.publicContactPhone,
  });

  final String id;
  final String title;
  final String summary;
  final String body;
  final String sourceLabel;
  final DateTime verifiedAtUtc;
  final DataMode dataMode;
  final String? publicContactPhone;
}

enum SiteKind { shelter, assembly, health, coordination }

enum SiteStatus { unknown, open, limited, closed }

class SiteView {
  const SiteView({
    required this.id,
    required this.name,
    required this.kind,
    required this.status,
    required this.sourceLabel,
    required this.dataMode,
    this.latitude,
    this.longitude,
    this.coordsVerified = false,
    this.capacity,
    this.observedOccupancy,
    this.reviewedAtUtc,
    this.publicContactPhone,
  });

  final String id;
  final String name;
  final SiteKind kind;
  final SiteStatus status;
  final String sourceLabel;
  final DataMode dataMode;
  final double? latitude;
  final double? longitude;
  final bool coordsVerified;

  /// Explicitly nullable: unknown capacity must never default to 0.
  final int? capacity;
  final int? observedOccupancy;
  final DateTime? reviewedAtUtc;
  final String? publicContactPhone;
}
