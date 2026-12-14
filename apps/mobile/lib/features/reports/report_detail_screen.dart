import 'package:material_ui/material_ui.dart';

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
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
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
                                  colors: [c.card.withValues(alpha: 0), c.card],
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
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              if (hasOfficialReport)
                                Flexible(
                                  child: Text(
                                    'Pembaruan ke-${currentReport.versionSeq}',
                                    style: tt.labelLarge?.copyWith(
                                      color: c.primary,
                                    ),
                                  ),
                                ),
                              Text(
                                freshnessLabel(
                                  hasOfficialReport
                                      ? currentReport.freshness
                                      : FreshnessState.unavailable,
                                ),
                                style: tt.bodySmall,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            currentReport.volcanoName,
                            style: tt.headlineMedium,
                          ),
                          if (currentReport.title != null) ...[
                            const SizedBox(height: 4),
                            Text(currentReport.title!, style: tt.bodyMedium),
                          ],
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: c.neutralTint,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: c.borderHairline),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Status aktivitas', style: tt.bodySmall),
                                const SizedBox(height: 4),
                                Text(levelText, style: tt.titleMedium),
                              ],
                            ),
                          ),
                          if (recommendation != null) ...[
                            const SizedBox(height: 16),
                            Text('Arahan dan Imbauan', style: tt.titleMedium),
                            const SizedBox(height: 8),
                            Text(recommendation, style: tt.bodyMedium),
                          ],
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                await widget.controller.sharePublicReport(
                                  currentReport,
                                );
                              },
                              icon: const Icon(Icons.share_outlined, size: 18),
                              label: const Text('Bagikan informasi gunung api'),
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
        );
      },
    );
  }
}
