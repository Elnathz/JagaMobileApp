import 'package:material_ui/material_ui.dart';

import '../../app/theme/jaga_tokens.dart';
import '../../core/maps/geo_math.dart';
import '../../core/maps/position_source.dart';
import '../../core/models/models.dart';
import 'jaga_motion.dart';

const String jagaOfficialDisclaimer =
    'JAGA bukan kanal peringatan resmi PVMBG.';

class JagaLogoMark extends StatelessWidget {
  const JagaLogoMark({super.key, this.size = 76, this.borderRadius = 22});

  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Semantics(
      label: 'Logo JAGA',
      child: Container(
        key: const ValueKey('jaga-logo-mark'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: c.primary.withValues(alpha: 0.22),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Image.asset(
            'assets/branding/jaga_logo_mark.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }
}

/// Visible fixture provenance in plain Indonesian (AGENTS.md §9).
/// This does not indicate the operational drill namespace.
class JagaSimulationBanner extends StatelessWidget {
  const JagaSimulationBanner({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: compact ? 4 : 6),
    child: Text(
      'Mode latihan. Bukan data resmi.',
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: context.jaga.textSecondary,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// Permanent isolated drill banner across all authenticated surfaces when
/// drill mode is active (`WBS 3.15 / UI47 / FR24`).
class JagaDrillBanner extends StatelessWidget {
  const JagaDrillBanner({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Semantics(
      liveRegion: true,
      label:
          'Mode latihan. Terpisah dari operasi nyata dan tidak mengirim peringatan darurat.',
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 8 : 10,
        ),
        decoration: BoxDecoration(
          color: c.warningTint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.warningText.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(Icons.science_outlined, size: 18, color: c.warningText),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Mode latihan · Terpisah dari operasi nyata dan tanpa siaran darurat.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: c.warningText,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cleans internal fixture/placeholder labels into honest plain Indonesian
/// without fabricating official authority or verified field claims. Official
/// live PVMBG/MAGMA source attributions are preserved verbatim.
String displaySourceText(String raw) {
  final lower = raw.trim().toLowerCase();
  if (lower.contains('lokasi fiktif') ||
      lower.contains('posko fiktif') ||
      (lower.contains('simulasi') && lower.contains('lokasi'))) {
    return 'Lokasi belum diverifikasi untuk penggunaan lapangan';
  }
  if (lower.contains('panduan contoh')) {
    return 'Panduan belum diverifikasi';
  }
  if (_isFixtureText(raw)) {
    return 'Data belum diverifikasi';
  }
  return raw;
}

/// Show live recommendations verbatim and never present fixture advice.
String? displayRecommendationText(String? raw, {required DataMode dataMode}) {
  if (dataMode != DataMode.live || raw == null || raw.trim().isEmpty) {
    return null;
  }
  return raw;
}

final RegExp _householdCodePattern = RegExp(r'^RT(\d+)-HH(\d+)$');

/// Formats internal household codes (e.g. `RT02-HH08`) into plain Indonesian
/// labels for residents and volunteers. No member name is inferred from a code.
String displayHouseholdCode(String raw) {
  final trimmed = raw.trim();
  final match = _householdCodePattern.firstMatch(trimmed);
  if (match != null) {
    final rt = match.group(1)!;
    final hh = match.group(2)!;
    return 'Keluarga No. $hh, RT $rt';
  }
  return trimmed;
}

/// Plain-language label for a locally saved event status. Raw enum names must
/// never reach the screen (AGENTS.md §9).
String outboxStatusLabel(OutboxStatus status) => switch (status) {
  OutboxStatus.pending => 'Menunggu terkirim',
  OutboxStatus.relayed => 'Diteruskan, menunggu tanda terima',
  OutboxStatus.syncing => 'Sedang dikirim',
  OutboxStatus.synced => 'Sudah terkirim',
  OutboxStatus.conflict => 'Perlu ditinjau',
  OutboxStatus.rejected => 'Ditolak server',
  OutboxStatus.reviewRequired => 'Perlu ditinjau',
};

/// Plain-language label for a locally saved event type. Raw wire names such as
/// `TASK_STARTED` must never reach the screen (AGENTS.md §9).
String localEventTypeLabel(Jaga2EventType type) => switch (type) {
  Jaga2EventType.ackReceived => 'Konfirmasi penerimaan informasi',
  Jaga2EventType.helpRequested => 'Permintaan pendampingan',
  Jaga2EventType.taskStarted => 'Mulai tugas',
  Jaga2EventType.taskOutcome => 'Hasil tugas',
  Jaga2EventType.distributionRecorded => 'Catatan distribusi bantuan',
  Jaga2EventType.whereaboutsReported => 'Laporan keberadaan warga',
  Jaga2EventType.whereaboutsVerified => 'Verifikasi keberadaan warga',
  Jaga2EventType.stayCheckedOut => 'Catatan keluar posko',
  Jaga2EventType.visitorObserved => 'Catatan pengunjung',
  Jaga2EventType.needObserved => 'Catatan kebutuhan warga',
  Jaga2EventType.contingencyObserved => 'Catatan kondisi darurat',
  Jaga2EventType.handoverObserved => 'Catatan serah terima',
};

String taskKindLabel(String kind) => switch (kind.toUpperCase()) {
  'OUTREACH' => 'Kunjungan warga',
  'ASSISTANCE' => 'Pendampingan warga',
  'EVAC_SUPPORT' => 'Bantuan evakuasi',
  'CHECK_IN' => 'Pencatatan posko',
  _ => 'Jenis tugas belum diketahui',
};

String taskStatusLabel(String status, {bool hasPendingLocal = false}) {
  final base = switch (status.toUpperCase()) {
    'ASSIGNED' => hasPendingLocal ? 'Sedang dikerjakan' : 'Ditugaskan',
    'IN_PROGRESS' => 'Sedang dikerjakan',
    'OUTCOME_RECORDED' => 'Hasil tercatat',
    'REVIEWED' => 'Sudah ditinjau',
    'DONE' || 'COMPLETED' => 'Selesai',
    'CANCELLED' || 'CANCELED' => 'Dibatalkan',
    _ => 'Status tugas belum diketahui',
  };
  return hasPendingLocal ? '$base · Menunggu terkirim' : base;
}

String taskOutcomeLabel(String code) => switch (code.toUpperCase()) {
  'DELIVERED' => 'Informasi tersampaikan',
  'ASSISTED' => 'Pendampingan terlaksana',
  'FOLLOW_UP_REQUIRED' => 'Perlu tindak lanjut',
  'UNREACHABLE' => 'Belum dapat ditemui',
  _ => 'Hasil tugas belum diketahui',
};

String helpRequestStatusLabel(String status, {bool isLocalPending = false}) {
  if (isLocalPending) return 'Tersimpan di HP · Menunggu terkirim';
  return switch (status.toUpperCase()) {
    'OPEN' => 'Sudah diterima · Menunggu ditangani',
    'ASSIGNED' || 'IN_PROGRESS' => 'Sedang ditangani relawan',
    'RESOLVED' => 'Selesai ditangani',
    'CANCELLED' => 'Dibatalkan',
    'CLOSED' => 'Ditutup',
    _ => 'Status bantuan belum diketahui',
  };
}

String subjectKindLabel(String kind) => switch (kind.toLowerCase()) {
  'household' => 'Keluarga',
  'resident' => 'Warga',
  'request' => 'Permintaan',
  'task' => 'Tugas',
  _ => 'Pihak terkait belum diketahui',
};

final RegExp _fixtureOpPattern = RegExp(
  r'^(?:SIMULASI-)?OP-\d+$',
  caseSensitive: false,
);

final RegExp _demoWordPattern = RegExp(r'\bdemo\b');

final RegExp _fixtureParenPattern = RegExp(
  r'\s*\((?:simulasi|fiktif|contoh|sintetis|demo)\)',
  caseSensitive: false,
);

/// Cleans internal fixture/placeholder site or node labels for display without
/// inventing field verification.
String displaySiteName(String raw) {
  final cleaned = raw.replaceAll(_fixtureParenPattern, '').trim();
  return cleaned.isEmpty ? raw.trim() : cleaned;
}

/// Formats account usernames/actor strings into readable Indonesian human
/// labels without `_demo`, `demo`, `synthetic_`, or raw UUID suffixes.
String displayHumanAccountName(String raw, {UserRole? roleHint}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return roleHint == null ? 'Petugas' : _roleHumanLabel(roleHint);
  }
  final lower = trimmed.toLowerCase();
  if (lower == 'koordinator_demo' ||
      lower == 'koordinator' ||
      lower == 'koor_desa') {
    return 'Hendra · Koordinator Desa';
  }
  if (lower == 'rt01_first_login_demo' ||
      lower == 'koor_rt' ||
      lower == 'koor_rt01') {
    return 'Agus · Koordinator RT 01';
  }
  if (lower == 'relawan_demo' || lower == 'relawan') {
    return 'Sari · Relawan Lapangan';
  }
  if (lower == 'posko' || lower == 'posko_demo') {
    return 'Raka · Petugas Posko';
  }
  if (lower == 'warga_demo' || lower == 'warga') {
    return 'Teguh · Warga';
  }

  final cleaned = trimmed
      .replaceAll(RegExp(r'_demo\b', caseSensitive: false), '')
      .replaceAll(RegExp(r'\bdemo\b', caseSensitive: false), '')
      .replaceAll(RegExp(r'synthetic[_-]?', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\([0-9a-fA-F]{8}\)'), '')
      .replaceAll('_', ' ')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  if (cleaned.isEmpty) {
    return roleHint == null ? 'Petugas Terdaftar' : _roleHumanLabel(roleHint);
  }
  return cleaned;
}

String _roleHumanLabel(UserRole role) => switch (role) {
  UserRole.koordinatorDesa => 'Koordinator Desa',
  UserRole.koordinatorRt => 'Koordinator RT',
  UserRole.petugasPosko => 'Petugas Posko',
  UserRole.relawan => 'Relawan Lapangan',
  UserRole.warga => 'Warga',
  UserRole.guest => 'Akses Publik',
};

bool _isFixtureText(String raw) {
  final lower = raw.trim().toLowerCase();
  return lower == 'fixture' ||
      lower.contains('synthetic') ||
      lower.contains('sintetis') ||
      lower.contains('simulasi') ||
      lower.contains('fiktif') ||
      lower.contains('contoh') ||
      _demoWordPattern.hasMatch(lower) ||
      _fixtureOpPattern.hasMatch(raw.trim());
}

String displayAuthorityRef(String raw) {
  final trimmed = raw.trim();
  if (_isFixtureText(trimmed)) return '';
  return trimmed;
}

String displayAuthoritySource(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || _isFixtureText(trimmed)) {
    return 'Belum diverifikasi otoritas';
  }
  return trimmed;
}

String displayOperationTitle(String authorityRef) {
  final cleanRef = displayAuthorityRef(authorityRef);
  if (cleanRef.isEmpty) return 'Operasi Evakuasi';
  return 'Operasi Evakuasi $cleanRef';
}

String displayOperationAuthorityLine(
  String authorityRef,
  String authoritySource,
) {
  final cleanRef = displayAuthorityRef(authorityRef);
  final sourceUnverified =
      authoritySource.trim().isEmpty || _isFixtureText(authoritySource);
  if (cleanRef.isEmpty || sourceUnverified) {
    return 'Referensi otoritas belum diverifikasi';
  }
  return 'Arahan $cleanRef (${authoritySource.trim()})';
}

/// Shown on private shells when offline lease expired/revoked or clock is uncertain.
class JagaPrivateScopeLockedBanner extends StatelessWidget {
  const JagaPrivateScopeLockedBanner({
    super.key,
    required this.leaseStatus,
    this.onReverify,
  });

  final LeaseStatus leaseStatus;
  final VoidCallback? onReverify;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final reason = switch (leaseStatus) {
      LeaseStatus.expired => 'Masa berlaku akses offline berakhir.',
      LeaseStatus.revoked => 'Akses perangkat telah dicabut oleh koordinator.',
      LeaseStatus.clockUncertain =>
        'Jam perangkat tidak tepercaya sehingga akses privat dikunci.',
      _ => 'Akses data privat sedang terkunci.',
    };
    return Container(
      key: const ValueKey('private-scope-locked-banner'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.dangerTint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.dangerText.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JagaStatusDot(label: 'Akses privat terkunci', color: c.dangerText),
          const SizedBox(height: 6),
          Text(
            '$reason Data publik tetap dapat dibuka, namun aksi lapangan dan daftar warga dikunci hingga verifikasi ulang saat online.',
            style: tt.bodySmall?.copyWith(color: c.textPrimary),
          ),
          if (onReverify != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: onReverify,
              style: OutlinedButton.styleFrom(
                foregroundColor: c.dangerText,
                side: BorderSide(color: c.dangerText.withValues(alpha: 0.5)),
              ),
              child: const Text('Verifikasi ulang sesi'),
            ),
          ],
        ],
      ),
    );
  }
}

class TopoContourBackdrop extends StatelessWidget {
  const TopoContourBackdrop({
    super.key,
    required this.child,
    this.borderRadius,
  });

  final Widget child;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: Stack(
        children: [
          Positioned.fill(child: Container(color: const Color(0xFF1E40AF))),
          Positioned.fill(child: CustomPaint(painter: _TopoLinesPainter())),
          child,
        ],
      ),
    );
  }
}

class _TopoLinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;

    for (var i = 0; i < 6; i++) {
      final yOffset = size.height * (0.12 + i * 0.16);
      final path = Path()
        ..moveTo(-20, yOffset + 24)
        ..cubicTo(
          size.width * 0.28,
          yOffset - 22,
          size.width * 0.65,
          yOffset + 34,
          size.width + 20,
          yOffset - 16,
        );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class JagaStatusDot extends StatelessWidget {
  const JagaStatusDot({
    super.key,
    required this.label,
    required this.color,
    this.textStyle,
  });

  final String label;
  final Color color;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            style:
                textStyle ??
                Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ],
    );
  }
}

class JagaSectionCard extends StatelessWidget {
  const JagaSectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 22,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: c.borderHairline),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class JagaSourceFooter extends StatelessWidget {
  const JagaSourceFooter({super.key, required this.sourceText, this.asOfText});

  final String? sourceText;
  final String? asOfText;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: c.borderHairline, height: 24),
        if (sourceText case final source?)
          Text(
            'Sumber: ${displaySourceText(source)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (asOfText != null) ...[
          const SizedBox(height: 4),
          Text(asOfText!, style: Theme.of(context).textTheme.bodySmall),
        ],
        const SizedBox(height: 6),
        Text(
          jagaOfficialDisclaimer,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

class JagaVolcanoCard extends StatelessWidget {
  const JagaVolcanoCard({
    super.key,
    required this.report,
    this.distanceKm,
    required this.onOpenDetail,
  });

  final ReportVersionView report;
  final double? distanceKm;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFixture = report.dataMode == DataMode.fixture;
    final levelText = (report.levelRaw == null || report.levelRaw!.isEmpty)
        ? 'Tidak tersedia pada data ini'
        : report.levelRaw!;
    final issuedText = report.issuedAtUtc == null
        ? 'Tidak tersedia'
        : formatUtcTimestamp(report.issuedAtUtc!);
    final fetchedText = isFixture
        ? 'Status resmi tidak tersedia di mode ini'
        : report.fetchedAtUtc == null
        ? freshnessLabel(report.freshness)
        : '${freshnessLabel(report.freshness)}. Data diambil ${formatUtcTimestamp(report.fetchedAtUtc!)}';
    final badgeText = distanceKm != null
        ? 'Jarak ${distanceKm!.toStringAsFixed(1)} km garis lurus'
        : isFixture
        ? null
        : freshnessLabel(report.freshness);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.borderHairline),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xFF0F172A,
            ).withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 136,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Hero(
                  tag: 'volcano-hero-${report.id}',
                  child: Image.asset(
                    'assets/illustrations/hero_merapi_editorial.jpg',
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -0.15),
                  ),
                ),
                if (isDark)
                  Container(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.42),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 52,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          c.card.withValues(alpha: 0.0),
                          c.card.withValues(alpha: 0.92),
                          c.card,
                        ],
                      ),
                    ),
                  ),
                ),
                if (badgeText != null)
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isFixture
                            ? c.warningTint.withValues(alpha: 0.95)
                            : c.card.withValues(alpha: 0.90),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isFixture
                              ? c.warningText.withValues(alpha: 0.45)
                              : c.borderHairline.withValues(alpha: 0.8),
                        ),
                      ),
                      child: Text(
                        badgeText,
                        style: tt.bodySmall?.copyWith(
                          color: isFixture ? c.warningText : c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFixture ? 'Aktivitas gunung api' : 'Informasi MAGMA',
                  style: tt.labelMedium?.copyWith(color: c.textMuted),
                ),
                const SizedBox(height: 6),
                Text(
                  report.volcanoName,
                  style: tt.headlineMedium?.copyWith(letterSpacing: -0.5),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.borderHairline),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final narrow = constraints.maxWidth < 250;
                      if (narrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _MetricCell(
                              label: 'Status aktivitas',
                              value: levelText,
                            ),
                            Divider(color: c.borderHairline, height: 18),
                            _MetricCell(
                              label: 'Waktu terbit',
                              value: issuedText,
                            ),
                          ],
                        );
                      }
                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: _MetricCell(
                                label: 'Status aktivitas',
                                value: levelText,
                              ),
                            ),
                            VerticalDivider(
                              color: c.borderHairline,
                              width: 24,
                              thickness: 1,
                            ),
                            Expanded(
                              flex: 2,
                              child: _MetricCell(
                                label: 'Waktu terbit',
                                value: issuedText,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: onOpenDetail,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            'Lihat detail laporan',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(Icons.arrow_forward, size: 18),
                      ],
                    ),
                  ),
                ),
                JagaSourceFooter(
                  sourceText: displaySourceText(report.sourceLabel),
                  asOfText: fetchedText,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class JagaNearestVolcanoSection extends StatefulWidget {
  const JagaNearestVolcanoSection({
    super.key,
    required this.report,
    required this.volcanoes,
    required this.sites,
    required this.onRequestLocation,
    required this.onOpenDetail,
    required this.onOpenMap,
    this.compact = false,
  });

  final ReportVersionView? report;
  final List<VolcanoView> volcanoes;
  final List<SiteView> sites;
  final Future<GeoFixResult> Function() onRequestLocation;
  final VoidCallback onOpenDetail;
  final VoidCallback onOpenMap;
  final bool compact;

  @override
  State<JagaNearestVolcanoSection> createState() =>
      _JagaNearestVolcanoSectionState();
}

class _JagaNearestVolcanoSectionState extends State<JagaNearestVolcanoSection> {
  GeoFixResult? _lastFix;
  bool _locating = false;

  Future<void> _measureDistance() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final res = await widget.onRequestLocation();
      if (!mounted) return;
      setState(() => _lastFix = res);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  ({VolcanoView? volcano, double? meters, String sourceNote}) _resolveNearest() {
    final verifiedVolcanoes = widget.volcanoes
        .where(
          (v) =>
              v.coordsVerified && v.latitude != null && v.longitude != null,
        )
        .toList(growable: false);

    final fix = _lastFix?.fix;
    if (fix != null && verifiedVolcanoes.isNotEmpty) {
      VolcanoView? best;
      double? bestMeters;
      for (final v in verifiedVolcanoes) {
        final m = haversineMeters(
          fromLatitude: fix.latitude,
          fromLongitude: fix.longitude,
          toLatitude: v.latitude!,
          toLongitude: v.longitude!,
        );
        if (bestMeters == null || m < bestMeters) {
          bestMeters = m;
          best = v;
        }
      }
      return (
        volcano: best,
        meters: bestMeters,
        sourceNote: 'Dari lokasi Anda saat ini (garis lurus)',
      );
    }

    final refSite = widget.sites
        .where(
          (s) =>
              s.coordsVerified && s.latitude != null && s.longitude != null,
        )
        .firstOrNull;
    if (refSite != null && verifiedVolcanoes.isNotEmpty) {
      VolcanoView? best;
      double? bestMeters;
      for (final v in verifiedVolcanoes) {
        final m = haversineMeters(
          fromLatitude: refSite.latitude!,
          fromLongitude: refSite.longitude!,
          toLatitude: v.latitude!,
          toLongitude: v.longitude!,
        );
        if (bestMeters == null || m < bestMeters) {
          bestMeters = m;
          best = v;
        }
      }
      return (
        volcano: best,
        meters: bestMeters,
        sourceNote: 'Dari ${displaySiteName(refSite.name)} (garis lurus)',
      );
    }

    final fallback = verifiedVolcanoes.firstOrNull ?? widget.volcanoes.firstOrNull;
    final km = fallback?.distanceKm;
    return (
      volcano: fallback,
      meters: km == null ? null : km * 1000.0,
      sourceNote: 'Koordinat lokasi belum diukur',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final nearest = _resolveNearest();
    final distanceKm = nearest.meters == null ? null : nearest.meters! / 1000.0;
    final report = widget.report;

    if (widget.compact) {
      final rawLevel = report?.levelRaw?.trim();
      final levelText =
          (rawLevel != null && rawLevel.isNotEmpty) ? rawLevel : null;
      return JagaSectionCard(
        key: const ValueKey('nearest-volcano-summary-card'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        radius: 16,
        child: Row(
          children: [
            Icon(Icons.terrain_outlined, color: c.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${nearest.volcano?.name ?? report?.volcanoName ?? "Gunung Terpantau"}${levelText != null ? " · $levelText" : ""}',
                    style: tt.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    nearest.meters != null
                        ? 'Terdekat ${formatDistanceMeters(nearest.meters)} · ${nearest.sourceNote}'
                        : nearest.sourceNote,
                    style: tt.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey('nearest-volcano-locate-btn'),
              tooltip: 'Ukur jarak saya',
              onPressed: _locating ? null : _measureDistance,
              icon: const Icon(Icons.my_location, size: 18),
            ),
            TextButton(
              key: const ValueKey('nearest-volcano-open-map-btn'),
              onPressed: widget.onOpenDetail,
              child: const Text('Detail'),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (report != null) ...[
          JagaVolcanoCard(
            report: report,
            distanceKm: distanceKm,
            onOpenDetail: widget.onOpenDetail,
          ),
          const SizedBox(height: 10),
        ],
        JagaSectionCard(
          key: const ValueKey('nearest-volcano-summary-card'),
          padding: const EdgeInsets.all(14),
          radius: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: c.brandTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.terrain_outlined, color: c.primary, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nearest.volcano != null
                              ? 'Gunung terdekat: ${nearest.volcano!.name}'
                              : 'Pantauan Gunung & Peta Wilayah',
                          style: tt.titleSmall,
                        ),
                        Text(
                          nearest.meters != null
                              ? '${formatDistanceMeters(nearest.meters)} · ${nearest.sourceNote}'
                              : nearest.sourceNote,
                          style: tt.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_lastFix != null && !_lastFix!.hasFix) ...[
                const SizedBox(height: 6),
                Text(
                  'Izin lokasi belum aktif. Gunakan Peta untuk melihat titik gunung & posko secara manual.',
                  style: tt.bodySmall?.copyWith(color: c.warningText),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('nearest-volcano-locate-btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 42),
                    ),
                    onPressed: _locating ? null : _measureDistance,
                    icon: const Icon(Icons.my_location, size: 17),
                    label: Text(
                      _locating ? 'Mengukur jarak...' : 'Ukur jarak saya',
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('nearest-volcano-open-map-btn'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 42),
                    ),
                    onPressed: widget.onOpenMap,
                    icon: const Icon(Icons.map_outlined, size: 17),
                    label: const Text('Buka Peta & Rute'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: tt.bodySmall?.copyWith(color: c.textMuted)),
        const SizedBox(height: 4),
        Text(
          value,
          style: tt.labelLarge?.copyWith(color: c.textPrimary, height: 1.35),
        ),
      ],
    );
  }
}

class JagaNavItem {
  const JagaNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

class JagaFloatingNavBar extends StatelessWidget {
  const JagaFloatingNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<JagaNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(11.5) / 11.5;
    final isNarrow = width < 360;
    final useTwoRows = items.length > 2 && width < 400 && textScale >= 1.5;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        border: Border(top: BorderSide(color: c.borderHairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 6 : 12,
            vertical: useTwoRows ? 4 : 6,
          ),
          child: useTwoRows
              ? LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = (items.length / 2).ceil();
                    const spacing = 4.0;
                    final tileWidth =
                        (constraints.maxWidth - (spacing * (cols - 1))) / cols;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: 4,
                      children: [
                        for (var i = 0; i < items.length; i++)
                          SizedBox(
                            width: tileWidth,
                            child: _NavButton(
                              item: items[i],
                              selected: i == currentIndex,
                              isNarrow: isNarrow,
                              compact: true,
                              onTap: () => onTap(i),
                            ),
                          ),
                      ],
                    );
                  },
                )
              : Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: _NavButton(
                          item: items[i],
                          selected: i == currentIndex,
                          isNarrow: isNarrow,
                          compact: false,
                          onTap: () => onTap(i),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.isNarrow,
    required this.compact,
    required this.onTap,
  });

  final JagaNavItem item;
  final bool selected;
  final bool isNarrow;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: Center(
        heightFactor: 1.0,
        child: JagaTapScale(
          onTap: onTap,
          pressedScale: 0.94,
          child: AnimatedContainer(
            duration: JagaMotionScope.duration(context, 160),
            curve: Curves.easeOutCubic,
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 48),
            padding: EdgeInsets.symmetric(
              horizontal: isNarrow ? 4 : 8,
              vertical: compact ? 4 : 6,
            ),
            decoration: BoxDecoration(
              color: selected ? c.brandTint : Colors.transparent,
              borderRadius: BorderRadius.circular(compact ? 14 : 18),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected ? item.activeIcon : item.icon,
                  size: compact ? 19 : 21,
                  color: selected ? c.primary : c.textMuted,
                ),
                const SizedBox(height: 2),
                Text(
                  item.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? c.primary : c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Color priorityColor(BuildContext context, PriorityBand band) {
  final c = context.jaga;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return switch (band) {
    PriorityBand.urgentReview => c.dangerText,
    PriorityBand.assistancePriority =>
      isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
    PriorityBand.unassessed => c.warningText,
    PriorityBand.followUp => c.infoText,
    PriorityBand.routine => c.successText,
  };
}

Color priorityTint(BuildContext context, PriorityBand band) {
  final c = context.jaga;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return switch (band) {
    PriorityBand.urgentReview => c.dangerTint,
    PriorityBand.assistancePriority =>
      isDark ? const Color(0xFF431407) : const Color(0xFFFFF7ED),
    PriorityBand.unassessed => c.warningTint,
    PriorityBand.followUp => c.infoTint,
    PriorityBand.routine => c.successTint,
  };
}

String priorityLabel(PriorityBand band) {
  return switch (band) {
    PriorityBand.urgentReview => 'Tinjau segera',
    PriorityBand.assistancePriority => 'Butuh pendampingan',
    PriorityBand.unassessed => 'Profil belum dinilai',
    PriorityBand.followUp => 'Tindak lanjut',
    PriorityBand.routine => 'Mandiri tercatat',
  };
}

String whereaboutsLabel(WhereaboutsStatus status) {
  return switch (status) {
    WhereaboutsStatus.unknown => 'Belum diketahui',
    WhereaboutsStatus.reportedHome => 'Lapor mandiri di rumah',
    WhereaboutsStatus.reportedElsewhere => 'Lapor mandiri di lokasi lain',
    WhereaboutsStatus.reportedInTransit => 'Lapor mandiri dalam perjalanan',
    WhereaboutsStatus.verifiedDeparted => 'Terverifikasi berangkat',
    WhereaboutsStatus.verifiedAssembly => 'Terverifikasi di titik kumpul',
    WhereaboutsStatus.verifiedShelter => 'Terverifikasi di posko',
    WhereaboutsStatus.verifiedElsewhere => 'Terverifikasi di lokasi lain',
    WhereaboutsStatus.verifiedCheckedOut => 'Terverifikasi keluar posko',
    WhereaboutsStatus.verifiedReturned => 'Terverifikasi kembali',
  };
}

String siteKindLabel(SiteKind kind) {
  return switch (kind) {
    SiteKind.shelter => 'Posko pengungsian',
    SiteKind.assembly => 'Titik kumpul',
    SiteKind.health => 'Fasilitas kesehatan',
    SiteKind.coordination => 'Pos koordinasi',
  };
}

String siteStatusLabel(SiteStatus status) {
  return switch (status) {
    SiteStatus.open => 'Terbuka',
    SiteStatus.limited => 'Terbatas',
    SiteStatus.closed => 'Tutup',
    SiteStatus.unknown => 'Status belum diketahui',
  };
}

String freshnessLabel(FreshnessState freshness) {
  return switch (freshness) {
    FreshnessState.live => 'Data langsung dari sumber',
    FreshnessState.cached => 'Data cache, belum diverifikasi ulang',
    FreshnessState.fresh => 'Terkini',
    FreshnessState.stale => 'Data cache kedaluwarsa',
    FreshnessState.partial => 'Data sebagian',
    FreshnessState.unavailable => 'Data tidak tersedia',
  };
}

String formatUtcTimestamp(DateTime utc) {
  final local = utc.toUtc().add(const Duration(hours: 7));
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month $hour:$minute WIB';
}

/// Global header action button for the durable Inbox (WBS 3.08 / UI31).
class JagaInboxHeaderButton extends StatelessWidget {
  const JagaInboxHeaderButton({
    super.key,
    required this.unreadCount,
    required this.onPressed,
  });

  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final semanticLabel = unreadCount > 0
        ? 'Kotak masuk, $unreadCount belum dibaca'
        : 'Kotak masuk';
    return Tooltip(
      message: 'Kotak masuk',
      excludeFromSemantics: true,
      child: IconButton.outlined(
        key: const ValueKey('open-inbox-button'),
        onPressed: onPressed,
        icon: Semantics(
          label: semanticLabel,
          excludeSemantics: true,
          child: Badge(
            isLabelVisible: unreadCount > 0,
            label: Text('$unreadCount'),
            child: const Icon(Icons.notifications_outlined),
          ),
        ),
      ),
    );
  }
}
