/// WBS 4.06 (`UI49`): Scoped aggregate reporting with small-cell suppression
/// and CSV roster import preview/commit view models matching `reporting.rs`.
class AggregateAreaSummary {
  const AggregateAreaSummary({
    required this.areaId,
    required this.areaLabel,
    required this.totalHouseholds,
    required this.totalResidents,
    this.elderlyCount,
    this.childOrInfantCount,
    this.activeNeedsCount,
    this.verifiedNeedsCount,
    this.suppressedFields = const <String>[],
  });

  final String areaId;
  final String areaLabel;
  final int totalHouseholds;
  final int totalResidents;

  /// Null when suppressed by backend (`0 < count < suppressionThreshold`).
  final int? elderlyCount;
  final int? childOrInfantCount;
  final int? activeNeedsCount;
  final int? verifiedNeedsCount;
  final List<String> suppressedFields;

  bool get hasSuppressedCells =>
      suppressedFields.isNotEmpty ||
      elderlyCount == null ||
      childOrInfantCount == null ||
      activeNeedsCount == null ||
      verifiedNeedsCount == null;
}

class AggregateExportView {
  const AggregateExportView({
    required this.mode,
    required this.suppressionThreshold,
    required this.compatibilityNotice,
    required this.areas,
  });

  final String mode;
  final int suppressionThreshold;
  final String compatibilityNotice;
  final List<AggregateAreaSummary> areas;

  String toCsvString() {
    final buf = StringBuffer(
      'area_label,total_households,total_residents,elderly_count,child_or_infant_count,active_needs_count,verified_needs_count,compatibility_notice\n',
    );
    for (final row in areas) {
      buf.writeln(
        [
          _sanitizeCsvCellText(row.areaLabel),
          row.totalHouseholds.toString(),
          row.totalResidents.toString(),
          _formatSuppressedCell(row.elderlyCount),
          _formatSuppressedCell(row.childOrInfantCount),
          _formatSuppressedCell(row.activeNeedsCount),
          _formatSuppressedCell(row.verifiedNeedsCount),
          _sanitizeCsvCellText(compatibilityNotice),
        ].join(','),
      );
    }
    return buf.toString();
  }

  String _formatSuppressedCell(int? value) =>
      value == null ? '<$suppressionThreshold' : value.toString();

  static String _sanitizeCsvCellText(String value) {
    final trimmed = value.trimLeft();
    final needsPrefix =
        trimmed.startsWith('=') ||
        trimmed.startsWith('+') ||
        trimmed.startsWith('-') ||
        trimmed.startsWith('@') ||
        value.startsWith('\t') ||
        value.startsWith('\r') ||
        value.startsWith('\n');
    final safe = needsPrefix ? "'$value" : value;
    final escaped = safe.replaceAll('"', '""');
    return '"$escaped"';
  }
}

enum CsvPreviewRowStatus {
  valid('valid'),
  duplicateInFile('duplicate_in_file'),
  duplicateExisting('duplicate_existing'),
  invalid('invalid');

  const CsvPreviewRowStatus(this.wireName);
  final String wireName;

  static CsvPreviewRowStatus? fromWire(String wire) {
    for (final status in values) {
      if (status.wireName == wire) return status;
    }
    return null;
  }
}

class CsvPreviewRowView {
  const CsvPreviewRowView({
    required this.rowNumber,
    required this.areaLabel,
    required this.householdCode,
    required this.displayName,
    required this.ageBand,
    required this.status,
    this.reason,
  });

  final int rowNumber;
  final String areaLabel;
  final String householdCode;
  final String displayName;
  final String ageBand;
  final CsvPreviewRowStatus status;
  final String? reason;
}

class CsvImportPreviewView {
  const CsvImportPreviewView({
    required this.totalRows,
    required this.validRows,
    required this.duplicateRows,
    required this.invalidRows,
    required this.canCommit,
    required this.rows,
  });

  final int totalRows;
  final int validRows;
  final int duplicateRows;
  final int invalidRows;
  final bool canCommit;
  final List<CsvPreviewRowView> rows;
}

class CsvImportCommitResult {
  const CsvImportCommitResult({
    required this.importedHouseholds,
    required this.importedResidents,
    required this.skippedDuplicates,
  });

  final int importedHouseholds;
  final int importedResidents;
  final int skippedDuplicates;
}
