import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

class ReportDetailScreen extends StatefulWidget {
  const ReportDetailScreen({super.key, required this.controller, this.report});

  final AppController controller;
  final ReportVersionView? report;

  @override
  State<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends State<ReportDetailScreen> {
  String _selectedChannel = 'app';
  String _selectedMethod = 'self';
  late final ReportVersionView? _viewedReport;
  late final Future<List<ReportVersionView>> _history;
  late final Future<VolcanoNotices?> _notices;
  ReportAckContext? _viewedAck;
  late final SessionState _openedSession;
  late final AppMode _openedMode;
  String? _viewedCycleId;
  String? _viewedHouseholdId;
  bool _ackContextInvalidated = false;

  @override
  void initState() {
    super.initState();
    final controller = widget.controller;
    _viewedReport = widget.report ?? controller.latestReport;
    _history = _viewedReport == null || !_viewedReport.isCurrent
        ? Future.value(const [])
        : controller.readVolcanoHistory(_viewedReport.volcanoId);
    _notices =
        _viewedReport?.dataMode == DataMode.live && _viewedReport!.isCurrent
        ? controller.readVolcanoNotices(_viewedReport.volcanoId)
        : Future.value();
    _openedSession = controller.session;
    _openedMode = controller.activeAppMode;
    _captureAckContext();
    controller.addListener(_captureAckContext);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_captureAckContext);
    super.dispose();
  }

  // Capture each identity as soon as it is known. A partial snapshot can fill
  // in, but it must never adopt a different cycle, household, or session.
  void _captureAckContext() {
    final report = _viewedReport;
    if (report == null || _ackContextInvalidated) return;
    final controller = widget.controller;
    final session = controller.session;
    final cycle = controller.activeCycle;
    final households = controller.households;
    final householdId = households.length == 1 ? households.single.id : null;
    if (session.role != UserRole.warga ||
        !session.isAuthenticated ||
        session.accountId != _openedSession.accountId ||
        session.membershipId != _openedSession.membershipId ||
        session.communityId != _openedSession.communityId ||
        session.scopeEpoch != _openedSession.scopeEpoch ||
        session.dataMode != _openedSession.dataMode ||
        controller.activeAppMode != _openedMode ||
        controller.isPrivateScopeLocked ||
        controller.mustChangePassword ||
        households.length > 1 ||
        (_viewedHouseholdId != null && householdId != _viewedHouseholdId) ||
        (_viewedCycleId != null && cycle?.id != _viewedCycleId) ||
        (cycle != null &&
            (cycle.reportVersionId != report.id ||
                cycle.mode != _openedMode ||
                cycle.communityId != session.communityId ||
                cycle.status != 'OPEN'))) {
      _ackContextInvalidated = true;
      return;
    }
    _viewedCycleId ??= cycle?.id;
    _viewedHouseholdId ??= householdId;
    _viewedAck ??= controller.acknowledgementContextFor(report);
  }

  static const _ackChannels = <(String, String, String)>[
    ('app', 'self', 'Aplikasi ini'),
    ('wa_reply', 'self', 'Balasan WhatsApp'),
    ('phone', 'self', 'Telepon langsung'),
    ('radio_reply', 'self', 'Radio / Lisan'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final currentReport = _viewedReport;

    if (currentReport == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detail Laporan')),
        body: Center(
          child: Text('Laporan belum tersedia.', style: tt.bodyLarge),
        ),
      );
    }

    final isLive = currentReport.dataMode == DataMode.live;
    final hasOfficialReport =
        isLive && currentReport.freshness != FreshnessState.unavailable;
    final level = currentReport.levelRaw;
    final levelText = isLive && level != null && level.trim().isNotEmpty
        ? level
        : 'Tidak tersedia pada data ini';
    final recommendation = displayRecommendationText(
      currentReport.recommendationRaw,
      dataMode: currentReport.dataMode,
    );
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final viewedAck = _viewedAck;
        final isResident =
            controller.session.role == UserRole.warga &&
            controller.isAuthenticated &&
            !controller.isPrivateScopeLocked &&
            !controller.mustChangePassword;
        final canAck =
            !_ackContextInvalidated &&
            viewedAck != null &&
            controller.acknowledgementContextFor(currentReport) == viewedAck;
        final ownHousehold = canAck ? controller.households.single : null;
        final confirmed =
            ownHousehold != null &&
            (ownHousehold.acknowledgedCurrentCycle ||
                ownHousehold.hasPendingLocalAck);
        final householdLabel = ownHousehold == null
            ? 'keluarga Anda'
            : displayHouseholdCode(ownHousehold.localCode);
        final acknowledgementContext = hasOfficialReport
            ? 'Berlaku untuk $householdLabel pada pembaruan ke-${currentReport.versionSeq}.'
            : 'Berlaku untuk $householdLabel.';
        return Scaffold(
          appBar: AppBar(
            title: const Text('Detail Laporan'),
            actions: [
              IconButton(
                key: const ValueKey('share-public-report-button'),
                tooltip: 'Bagikan informasi publik',
                onPressed: () async {
                  final ok = await widget.controller.sharePublicReport(
                    currentReport,
                  );
                  if (!context.mounted) return;
                  if (!ok && widget.controller.lastError != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(widget.controller.lastError!)),
                    );
                  }
                },
                icon: const Icon(Icons.share_outlined),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (currentReport.dataMode == DataMode.fixture) ...[
                  const JagaSimulationBanner(),
                  const SizedBox(height: 12),
                ],
                if (widget.controller.isDrillMode) ...[
                  const JagaDrillBanner(compact: true),
                  const SizedBox(height: 12),
                ],
                JagaSectionCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 148,
                        width: double.infinity,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Hero(
                              tag: 'volcano-hero-${currentReport.id}',
                              child: Image.asset(
                                'assets/illustrations/hero_merapi_editorial.jpg',
                                fit: BoxFit.cover,
                                alignment: const Alignment(0, -0.15),
                              ),
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 48,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      c.card.withValues(alpha: 0),
                                      c.card,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (hasOfficialReport)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.primary.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'Pembaruan ke-${currentReport.versionSeq}',
                                      style: tt.labelMedium?.copyWith(
                                        color: c.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.neutralTint,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: c.borderHairline),
                                  ),
                                  child: Text(
                                    freshnessLabel(
                                      hasOfficialReport
                                          ? currentReport.freshness
                                          : FreshnessState.unavailable,
                                    ),
                                    style: tt.labelSmall?.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              displayReportLabel(
                                    currentReport.volcanoName,
                                    dataMode: currentReport.dataMode,
                                  ) ??
                                  'Gunung api',
                              style: tt.headlineMedium,
                            ),
                            if (displayReportLabel(
                                  currentReport.title,
                                  dataMode: currentReport.dataMode,
                                )
                                case final title?) ...[
                              const SizedBox(height: 6),
                              _ReportSummaryBlock(rawTitle: title),
                            ],
                            const SizedBox(height: 14),
                            _ActivityStatusBanner(levelText: levelText),
                            if (recommendation != null) ...[
                              const SizedBox(height: 18),
                              Text('Arahan dan Imbauan', style: tt.titleMedium),
                              const SizedBox(height: 10),
                              _RecommendationList(text: recommendation),
                            ],
                            if (hasOfficialReport &&
                                (currentReport.visualObservation
                                            ?.trim()
                                            .isNotEmpty ==
                                        true ||
                                    currentReport
                                        .seismicObservations
                                        .isNotEmpty)) ...[
                              const SizedBox(height: 14),
                              ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: const Text('Hasil pengamatan PVMBG'),
                                children: [
                                  if (currentReport.visualObservation
                                      case final visual?)
                                    ListTile(
                                      title: const Text('Pengamatan visual'),
                                      subtitle: Text(visual),
                                    ),
                                  if (currentReport
                                      .seismicObservations
                                      .isNotEmpty)
                                    ListTile(
                                      title: const Text('Kegempaan'),
                                      subtitle: Text(
                                        currentReport.seismicObservations.join(
                                          '\n\n',
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            if (hasOfficialReport)
                              FutureBuilder<List<ReportVersionView>>(
                                future: _history,
                                builder: (context, snapshot) {
                                  final reports = snapshot.data ?? const [];
                                  if (reports.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  return ExpansionTile(
                                    tilePadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Riwayat laporan tersimpan',
                                    ),
                                    children: [
                                      for (final report in reports)
                                        ListTile(
                                          title: Text(
                                            report.issuedAtUtc == null
                                                ? 'Tanggal belum tersedia'
                                                : formatUtcDateOnly(
                                                    report.issuedAtUtc!,
                                                  ),
                                          ),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () =>
                                              Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      ReportDetailScreen(
                                                        controller: controller,
                                                        report: report,
                                                      ),
                                                ),
                                              ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            if (hasOfficialReport && currentReport.isCurrent)
                              FutureBuilder<VolcanoNotices?>(
                                future: _notices,
                                builder: (context, snapshot) {
                                  final notices = snapshot.data;
                                  if (notices == null ||
                                      notices.items.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  return ExpansionTile(
                                    tilePadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Informasi letusan dan rilis khusus',
                                    ),
                                    children: [
                                      if (notices.fetchedAtUtc
                                          case final fetched?)
                                        Text(
                                          '${notices.isStale ? 'Data terakhir yang tersimpan. ' : ''}Data diambil ${formatUtcTimestamp(fetched)}',
                                        ),
                                      for (final notice in notices.items)
                                        ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title: Text(
                                            notice.eruption
                                                ? 'Informasi letusan'
                                                : 'Rilis khusus PVMBG',
                                          ),
                                          subtitle: Text(
                                            [
                                              if (DateTime.tryParse(
                                                    notice.date ?? '',
                                                  )
                                                  case final date?)
                                                notice.eruption
                                                    ? formatUtcTimestamp(date)
                                                    : formatUtcDateOnly(date),
                                              notice.text,
                                            ].join('\n'),
                                          ),
                                          onTap: notice.url == null
                                              ? null
                                              : () => launchUrl(
                                                  notice.url!,
                                                  mode: LaunchMode
                                                      .externalApplication,
                                                ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  await widget.controller.sharePublicReport(
                                    currentReport,
                                  );
                                },
                                icon: const Icon(
                                  Icons.share_outlined,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Bagikan informasi gunung api',
                                ),
                              ),
                            ),
                            JagaSourceFooter(
                              sourceText: isLive
                                  ? currentReport.sourceLabel
                                  : null,
                              asOfText: !isLive
                                  ? 'Laporan resmi belum tersedia di JAGA.'
                                  : currentReport.fetchedAtUtc != null
                                  ? 'Data diambil ${formatUtcTimestamp(currentReport.fetchedAtUtc!)}'
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (isResident && !canAck) ...[
                  const SizedBox(height: 16),
                  JagaSectionCard(
                    child: Text(
                      !_ackContextInvalidated && viewedAck == null
                          ? 'Konfirmasi belum tersedia. Buka kembali laporan jika belum muncul.'
                          : 'Buka laporan terbaru sebelum mengonfirmasi.',
                      style: tt.bodyMedium,
                    ),
                  ),
                ],
                if (canAck) ...[
                  const SizedBox(height: 16),
                  JagaSectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!confirmed) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: c.dangerTint,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: c.dangerText.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.notification_important_outlined,
                                  size: 15,
                                  color: c.dangerText,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'PERLU KONFIRMASI SEGERA',
                                  style: tt.labelSmall?.copyWith(
                                    color: c.dangerText,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          'Konfirmasi penerimaan informasi',
                          style: tt.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Konfirmasi ini menandakan keluarga sudah menerima informasi, bukan tanda sudah aman atau sudah tiba di posko. $acknowledgementContext',
                          style: tt.bodyMedium,
                        ),
                        const SizedBox(height: 12),
                        if (confirmed)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: c.warningTint,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: c.warningText.withValues(alpha: 0.35),
                              ),
                            ),
                            child: JagaStatusDot(
                              label: ownHousehold.acknowledgedCurrentCycle
                                  ? 'Sudah dikonfirmasi untuk pembaruan ini'
                                  : 'Tersimpan di HP, menunggu terkirim',
                              color: c.warningText,
                            ),
                          )
                        else ...[
                          Text(
                            'Lewat mana informasi diterima?',
                            style: tt.labelLarge,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final item in _ackChannels)
                                ChoiceChip(
                                  key: ValueKey('ack-channel-${item.$1}'),
                                  label: Text(item.$3),
                                  selected: _selectedChannel == item.$1,
                                  onSelected: (_) => setState(() {
                                    _selectedChannel = item.$1;
                                    _selectedMethod = item.$2;
                                  }),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              key: const ValueKey('confirm-ack-button'),
                              onPressed: widget.controller.isBusy
                                  ? null
                                  : () async {
                                      if (!context.mounted ||
                                          _ackContextInvalidated) {
                                        return;
                                      }
                                      final ok = await widget.controller
                                          .confirmInformationReceipt(
                                            viewedContext: viewedAck,
                                            channel: _selectedChannel,
                                            confirmationMethod: _selectedMethod,
                                          );
                                      if (!context.mounted) return;
                                      if (!ok &&
                                          widget.controller.lastError != null) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              widget.controller.lastError!,
                                            ),
                                          ),
                                        );
                                      }
                                    },
                              child: const Text(
                                'Konfirmasi penerimaan informasi',
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ReportSummaryBlock extends StatelessWidget {
  const _ReportSummaryBlock({required this.rawTitle});

  final String rawTitle;

  static final RegExp _urlPattern = RegExp(r'https?://\S+');

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final match = _urlPattern.firstMatch(rawTitle);
    final url = match?.group(0);
    final cleanText = rawTitle
        .replaceAll(_urlPattern, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (cleanText.isNotEmpty)
          Text(
            cleanText,
            style: tt.bodyMedium?.copyWith(
              color: c.textSecondary,
              height: 1.45,
            ),
          ),
        if (url != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                final uri = Uri.tryParse(url);
                if (uri != null) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(48, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Lihat sumber asli di MAGMA'),
            ),
          ),
        ],
      ],
    );
  }
}

class _ActivityStatusBanner extends StatelessWidget {
  const _ActivityStatusBanner({required this.levelText});

  final String levelText;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final rank = volcanoLevelRank(levelText);
    final (bgColor, accentColor) = volcanoLevelPalette(c, levelText);
    final icon = rank >= 3
        ? Icons.warning_amber_rounded
        : Icons.info_outline_rounded;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: rank > 0
              ? accentColor.withValues(alpha: 0.35)
              : c.borderHairline,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accentColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Status aktivitas',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  levelText,
                  style: tt.titleMedium?.copyWith(
                    color: accentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecommendationList extends StatelessWidget {
  const _RecommendationList({required this.text});

  final String text;

  static List<String> _splitPoints(String raw) {
    final normalized = raw.trim();
    if (normalized.isEmpty) return const [];
    var matches = RegExp(r'\(\d+\)\s*').allMatches(normalized).toList();
    if (matches.length < 2) {
      matches = RegExp(
        r'(?:^|\s)\d{1,2}[.)]\s+(?=[A-Z\[])',
      ).allMatches(normalized).toList();
    }
    if (matches.length < 2) {
      return normalized
          .split(RegExp(r'\n[ \t]*\n'))
          .map((paragraph) => paragraph.trim())
          .where((paragraph) => paragraph.isNotEmpty)
          .toList(growable: false);
    }
    final introduction = normalized.substring(0, matches.first.start).trim();
    final items = <String>[if (introduction.isNotEmpty) introduction];
    for (var i = 0; i < matches.length; i++) {
      final start = matches[i].end;
      final end = i + 1 < matches.length
          ? matches[i + 1].start
          : normalized.length;
      final chunk = normalized.substring(start, end).trim();
      if (chunk.isNotEmpty) {
        items.add(chunk);
      }
    }
    return items.isEmpty ? [normalized] : items;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final points = _splitPoints(text);

    if (points.length <= 1) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.neutralTint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.borderHairline),
        ),
        child: Text(text, style: tt.bodyMedium?.copyWith(height: 1.5)),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < points.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.neutralTint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.borderHairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: tt.labelSmall?.copyWith(
                      color: c.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    points[i],
                    style: tt.bodyMedium?.copyWith(height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
