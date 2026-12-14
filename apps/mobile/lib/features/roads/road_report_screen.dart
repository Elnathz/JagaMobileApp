import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

enum _RoadQueueFilter { all, pending, verified, rejected }

String roadReportStateLabel(
  RoadReportState state, {
  bool isLocalDraft = false,
  int? endorsementCount,
  int requiredEndorsements = 2,
}) {
  if (isLocalDraft) return 'Draf tersimpan di HP';
  return switch (state) {
    RoadReportState.pending =>
      endorsementCount != null
          ? 'Belum Terverifikasi ($endorsementCount/$requiredEndorsements persetujuan)'
          : 'Belum Terverifikasi',
    RoadReportState.verified => 'Sudah diverifikasi',
    RoadReportState.rejected => 'Ditolak',
  };
}

Uint8List? _decodeRoadPhotoBytes(String? dataUrl) {
  if (dataUrl == null || dataUrl.isEmpty) return null;
  final comma = dataUrl.indexOf(',');
  if (comma == -1) return null;
  try {
    return base64Decode(dataUrl.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

String roadRestrictionLabel(RoadRestrictionStatus? status) => switch (status) {
  RoadRestrictionStatus.closed => 'Ditutup petugas',
  RoadRestrictionStatus.limited => 'Akses terbatas',
  RoadRestrictionStatus.unknown => 'Perlu peninjauan ulang',
  RoadRestrictionStatus.openReviewed => 'Dapat dilalui (ditinjau)',
  null => 'Belum ada pembatasan',
};

/// Accessible status indicator (icon + text + token hue, never color alone)
/// per DESIGN.md §11 (`RoadStatusChip`).
class RoadStatusChip extends StatelessWidget {
  const RoadStatusChip({super.key, this.status});

  final RoadRestrictionStatus? status;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final (IconData icon, Color fg, Color bg, Color border) = switch (status) {
      RoadRestrictionStatus.closed => (
        Icons.block,
        c.dangerText,
        c.dangerTint,
        c.dangerText.withValues(alpha: 0.45),
      ),
      RoadRestrictionStatus.limited => (
        Icons.warning_amber_rounded,
        c.warningText,
        c.warningTint,
        c.warningText.withValues(alpha: 0.45),
      ),
      RoadRestrictionStatus.unknown => (
        Icons.help_outline,
        c.warningText,
        c.neutralTint,
        c.borderControl,
      ),
      RoadRestrictionStatus.openReviewed => (
        Icons.verified_outlined,
        c.primary,
        c.brandTint,
        c.primary.withValues(alpha: 0.45),
      ),
      null => (
        Icons.route_outlined,
        c.neutralText,
        c.neutralTint,
        c.borderHairline,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              roadRestrictionLabel(status),
              softWrap: true,
              style: tt.labelMedium?.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// Review and observation card matching `DESIGN.md` §11 (`RoadReviewCard`).
class RoadReviewCard extends StatelessWidget {
  const RoadReviewCard({
    super.key,
    required this.report,
    this.segmentStatus,
    this.segmentReviewDueUtc,
    this.canReview = false,
    this.canEndorse = false,
    this.isBusy = false,
    this.photoPath,
    this.onReview,
    this.onShare,
    this.onEndorse,
    this.onRetryDraft,
    this.onDiscardDraft,
  });

  final RoadReportView report;
  final RoadRestrictionStatus? segmentStatus;
  final DateTime? segmentReviewDueUtc;
  final bool canReview;
  final bool canEndorse;
  final bool isBusy;
  final String? photoPath;
  final VoidCallback? onReview;
  final VoidCallback? onShare;
  final VoidCallback? onEndorse;
  final VoidCallback? onRetryDraft;
  final VoidCallback? onDiscardDraft;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final photoBytes = _decodeRoadPhotoBytes(report.photoDataUrl);
    final statusColor = report.isLocalDraft
        ? c.warningText
        : switch (report.state) {
            RoadReportState.pending => c.warningText,
            RoadReportState.verified => c.primary,
            RoadReportState.rejected => c.dangerText,
          };

    final metaParts = <String>[
      if (report.direction != null) report.direction!.label,
      if (report.profile != null) report.profile!.label,
    ];

    return JagaSectionCard(
      padding: const EdgeInsets.all(16),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              JagaStatusDot(
                label: roadReportStateLabel(
                  report.state,
                  isLocalDraft: report.isLocalDraft,
                  endorsementCount: report.state == RoadReportState.pending
                      ? report.endorsementCount
                      : null,
                  requiredEndorsements: report.requiredEndorsements,
                ),
                color: statusColor,
              ),
              if (segmentStatus != null) RoadStatusChip(status: segmentStatus),
            ],
          ),
          const SizedBox(height: 8),
          Text(report.segmentLabel, style: tt.titleMedium),
          const SizedBox(height: 4),
          Text(report.category.label, style: tt.bodyMedium),
          if (metaParts.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(metaParts.join(' · '), style: tt.bodySmall),
          ],
          const SizedBox(height: 6),
          Text(
            'Waktu pengamatan ${formatUtcTimestamp(report.observedAtUtc)}',
            style: tt.bodySmall,
          ),
          if (!report.isLocalDraft)
            Text(
              'Diterima server ${formatUtcTimestamp(report.receivedAtUtc)}',
              style: tt.bodySmall,
            ),
          if (report.note != null && report.note!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.surfaceSecondary,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.borderHairline),
              ),
              child: Text(report.note!, style: tt.bodyMedium),
            ),
          ],
          if (photoBytes != null) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => showDialog<void>(
                context: context,
                builder: (dialogCtx) => Dialog(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(12),
                        ),
                        child: Image.memory(photoBytes, fit: BoxFit.contain),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                        child: const Text('Tutup foto'),
                      ),
                    ],
                  ),
                ),
              ),
              borderRadius: BorderRadius.circular(12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  photoBytes,
                  key: ValueKey('road-report-photo-${report.reportId}'),
                  height: 150,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ] else if (!kIsWeb &&
              photoPath != null &&
              File(photoPath!).existsSync()) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.file(
                File(photoPath!),
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
          ],
          if (onShare != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: ValueKey('road-share-${report.reportId}'),
              onPressed: onShare,
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
              icon: const Icon(Icons.share_outlined, size: 18),
              label: const Text('Bagikan info ke warga'),
            ),
          ],
          if (report.verifyReason != null &&
              report.verifyReason!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Catatan verifikasi: ${report.verifyReason!}',
              style: tt.bodySmall?.copyWith(color: c.textPrimary),
            ),
          ],
          if (segmentReviewDueUtc != null) ...[
            const SizedBox(height: 4),
            Text(
              'Tinjau ulang paling lambat ${formatUtcTimestamp(segmentReviewDueUtc!)}',
              style: tt.bodySmall?.copyWith(color: c.warningText),
            ),
          ],
          if (report.isOwnReport &&
              !report.isLocalDraft &&
              report.state == RoadReportState.pending) ...[
            const SizedBox(height: 8),
            Text(
              'Laporan Anda menunggu tinjauan koordinator atau ${report.requiredEndorsements} persetujuan warga/relawan (${report.endorsementCount}/${report.requiredEndorsements}).',
              style: tt.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ] else if (report.hasOwnEndorsement &&
              report.state == RoadReportState.pending) ...[
            const SizedBox(height: 8),
            Text(
              'Anda sudah ikut menyetujui kondisi jalan ini (${report.endorsementCount}/${report.requiredEndorsements}).',
              style: tt.bodySmall?.copyWith(color: c.primary),
            ),
          ],
          if (report.isLocalDraft) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: ValueKey('road-draft-retry-${report.reportId}'),
                  onPressed: isBusy ? null : onRetryDraft,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Kirim ulang'),
                ),
                OutlinedButton(
                  key: ValueKey('road-draft-discard-${report.reportId}'),
                  onPressed: isBusy ? null : onDiscardDraft,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('Hapus draf'),
                ),
              ],
            ),
          ] else if ((canReview || canEndorse) &&
              !report.isOwnReport &&
              report.state == RoadReportState.pending) ...[
            const SizedBox(height: 12),
            if (canEndorse && !report.hasOwnEndorsement && onEndorse != null) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: ValueKey('road-endorse-${report.reportId}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: isBusy ? null : onEndorse,
                  icon: const Icon(Icons.thumb_up_alt_outlined, size: 18),
                  label: Text(
                    'Setujui kondisi (${report.endorsementCount}/${report.requiredEndorsements})',
                  ),
                ),
              ),
              if (canReview) const SizedBox(height: 8),
            ],
            if (canReview)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: ValueKey('road-verify-open-${report.reportId}'),
                  onPressed: isBusy ? null : onReview,
                  child: const Text('Tinjau dan putuskan status jalan'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// WBS 3.19 / UI53 & UI54: Road corridor status, condition reporting, and
/// authorized verification queue with CAS and mode/scope isolation.
class RoadConditionsScreen extends StatefulWidget {
  const RoadConditionsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<RoadConditionsScreen> createState() => _RoadConditionsScreenState();
}

class _RoadConditionsScreenState extends State<RoadConditionsScreen> {
  _RoadQueueFilter _filter = _RoadQueueFilter.all;
  String? _feedback;
  bool _feedbackIsError = false;

  Future<void> _openReportForm({RoadSegmentView? initialSegment}) async {
    final res = await showRoadReportFormSheet(
      context,
      controller: widget.controller,
      initialSegment: initialSegment,
    );
    if (!mounted || res == null) return;
    setState(() {
      _feedbackIsError = !res.submittedOnline;
      _feedback = res.message;
    });
  }

  Future<void> _openVerifySheet(
    RoadReportView report,
    RoadGraphSnapshotView graph,
  ) async {
    final res = await showVerifyRoadReportSheet(
      context,
      controller: widget.controller,
      report: report,
      graph: graph,
    );
    if (!mounted || res == null) return;
    setState(() {
      _feedbackIsError = false;
      _feedback = res;
    });
  }

  Future<void> _endorseReport(RoadReportView report) async {
    final res = await widget.controller.endorseRoadReport(report);
    if (!mounted) return;
    setState(() {
      if (res != null) {
        _feedbackIsError = false;
        _feedback = res.report.state == RoadReportState.verified
            ? 'Laporan mencapai ${res.report.endorsementCount}/${res.report.requiredEndorsements} persetujuan dan otomatis terverifikasi.'
            : 'Persetujuan tercatat (${res.report.endorsementCount}/${res.report.requiredEndorsements}). Menunggu 1 persetujuan lagi.';
      } else {
        _feedbackIsError = true;
        _feedback =
            widget.controller.lastError ??
            'Persetujuan kondisi jalan belum berhasil dikirim.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final graph = controller.roadGraph;
        final queueReports = controller.roadReports;
        final seenIds = <String>{for (final r in queueReports) r.reportId};
        final reports = <RoadReportView>[
          ...queueReports,
          for (final r in controller.communityRoadReports)
            if (seenIds.add(r.reportId)) r,
        ];
        final drafts = controller.scopedRoadReportDrafts;
        final canReport =
            controller.isAuthenticated &&
            !controller.isPrivateScopeLocked &&
            controller.supportsRoadReports &&
            graph != null;
        final isCoordinatorWithoutDesaScope =
            controller.session.role == UserRole.koordinatorRt &&
            !controller.canVerifyRoadReports;

        final filteredReports = reports
            .where(
              (r) => switch (_filter) {
                _RoadQueueFilter.all => true,
                _RoadQueueFilter.pending => r.state == RoadReportState.pending,
                _RoadQueueFilter.verified =>
                  r.state == RoadReportState.verified,
                _RoadQueueFilter.rejected =>
                  r.state == RoadReportState.rejected,
              },
            )
            .toList(growable: false);

        return Scaffold(
          appBar: AppBar(title: const Text('Akses & Laporan Jalan')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                if (controller.isFixtureMode) ...[
                  const JagaSimulationBanner(compact: true),
                  const SizedBox(height: 8),
                ],
                if (controller.isDrillMode)
                  Container(
                    key: const ValueKey('road-drill-banner'),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: c.warningTint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: c.warningText.withValues(alpha: 0.4),
                      ),
                    ),
                    child: JagaStatusDot(
                      label:
                          'Mode Latihan aktif, data jalan terpisah dari operasi nyata.',
                      color: c.warningText,
                    ),
                  ),
                if (controller.isPrivateScopeLocked) ...[
                  JagaPrivateScopeLockedBanner(
                    leaseStatus: controller.session.leaseStatus,
                    onReverify: () => controller.refreshBootstrap(),
                  ),
                  const SizedBox(height: 12),
                ],
                if (!controller.supportsRoadReports)
                  Container(
                    key: const ValueKey('road-unsupported-banner'),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.neutralTint,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: c.borderHairline),
                    ),
                    child: Text(
                      'Laporan jalan belum bisa dikirim atau diperiksa saat ini.',
                      style: tt.bodyMedium,
                    ),
                  ),
                if (_feedback != null)
                  Container(
                    key: const ValueKey('road-screen-feedback'),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _feedbackIsError ? c.warningTint : c.infoTint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: (_feedbackIsError ? c.warningText : c.infoText)
                            .withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _feedback!,
                      style: tt.bodyMedium?.copyWith(
                        color: _feedbackIsError ? c.warningText : c.infoText,
                      ),
                    ),
                  ),
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Koridor Evakuasi Terdaftar', style: tt.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        'Pantau peta & ruas jalan menuju posko. Warga dapat melaporkan hambatan dan membagikan info kondisi jalan ke sesama warga.',
                        style: tt.bodySmall,
                      ),
                      if (graph != null && graph.segments.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _RoadGraphMiniMap(
                          graph: graph,
                          enableOnlineTiles: controller.enableOnlineMapTiles,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            JagaStatusDot(
                              label: 'Lancar / ditinjau',
                              color: c.primary,
                            ),
                            JagaStatusDot(
                              label: 'Terbatas / perlu tinjauan',
                              color: c.warningText,
                            ),
                            JagaStatusDot(
                              label: 'Ditutup petugas',
                              color: c.dangerText,
                            ),
                          ],
                        ),
                      ],
                      if (graph != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Pembaruan kondisi ke-${graph.routingRevision} · ${formatUtcTimestamp(graph.asOfUtc)}',
                          style: tt.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                      ],
                      if (canReport) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            key: const ValueKey('road-create-report-button'),
                            onPressed: controller.isBusy
                                ? null
                                : () => _openReportForm(),
                            icon: const Icon(Icons.add_road_outlined),
                            label: const Text('Laporkan kondisi jalan'),
                          ),
                        ),
                      ] else if (!controller.isAuthenticated) ...[
                        const SizedBox(height: 12),
                        Text(
                          'Masuk dengan akun warga atau petugas untuk mengirim laporan kondisi jalan.',
                          style: tt.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                      ],
                      if (graph != null) ...[
                        const SizedBox(height: 12),
                        for (final seg in graph.segments) ...[
                          Container(
                            key: ValueKey('road-segment-${seg.segmentId}'),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: c.borderHairline),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(seg.label, style: tt.titleSmall),
                                const SizedBox(height: 4),
                                Text(
                                  'Panjang ${seg.lengthM} m · ${seg.direction.label}',
                                  style: tt.bodySmall,
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    RoadStatusChip(status: seg.status),
                                    if (canReport)
                                      OutlinedButton(
                                        key: ValueKey(
                                          'road-report-seg-${seg.segmentId}',
                                        ),
                                        onPressed: controller.isBusy
                                            ? null
                                            : () => _openReportForm(
                                                initialSegment: seg,
                                              ),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(48, 48),
                                        ),
                                        child: const Text('Laporkan'),
                                      ),
                                  ],
                                ),
                                if (seg.restrictionReason != null &&
                                    seg.restrictionReason!.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Alasan petugas: ${seg.restrictionReason!}',
                                    style: tt.bodySmall,
                                  ),
                                ],
                                if (seg.reviewDueUtc != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Tinjau ulang paling lambat ${formatUtcTimestamp(seg.reviewDueUtc!)}',
                                    style: tt.bodySmall?.copyWith(
                                      color: c.warningText,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ] else ...[
                        const SizedBox(height: 10),
                        Text(
                          'Data koridor jalan belum tersedia pada sesi ini.',
                          style: tt.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ),
                if (drafts.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Draf Belum Terkirim', style: tt.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Akses dilaporkan di HP ini dan menunggu koneksi untuk dikirim ulang.',
                    style: tt.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  for (final draft in drafts) ...[
                    RoadReviewCard(
                      report: draft,
                      isBusy: controller.isBusy,
                      onRetryDraft: () async {
                        final saved = await controller.retryRoadReportDraft(
                          draft,
                        );
                        if (!mounted) return;
                        setState(() {
                          if (saved != null) {
                            _feedbackIsError = false;
                            _feedback =
                                'Draf laporan berhasil dikirim dan menunggu verifikasi petugas.';
                          } else {
                            _feedbackIsError = true;
                            _feedback =
                                controller.lastError ??
                                'Pengiriman ulang belum berhasil.';
                          }
                        });
                      },
                      onDiscardDraft: () async {
                        final ok = await controller.discardRoadReportDraft(
                          draft,
                        );
                        if (!mounted) return;
                        setState(() {
                          _feedbackIsError = !ok;
                          _feedback = ok
                              ? 'Draf laporan lokal dihapus.'
                              : (controller.lastError ??
                                    'Gagal menghapus draf lokal.');
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                if (graph != null && graph.observations.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Laporan di sekitar sini', style: tt.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    'Data diambil ${formatUtcTimestamp(graph.asOfUtc)}',
                    style: tt.bodySmall,
                  ),
                  for (final observation in graph.observations) ...[
                    const SizedBox(height: 8),
                    JagaSectionCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            graph.segments
                                    .where(
                                      (s) =>
                                          s.segmentId == observation.segmentId,
                                    )
                                    .firstOrNull
                                    ?.label ??
                                'Ruas jalan setempat',
                            style: tt.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Dilaporkan: ${observation.category.label} · ${formatUtcTimestamp(observation.observedAtUtc)}',
                          ),
                          const SizedBox(height: 6),
                          JagaStatusDot(
                            label:
                                observation.state == RoadReportState.pending &&
                                    observation.corroborationCount >= 3
                                ? 'Dikonfirmasi ${observation.corroborationCount} warga · menunggu tinjauan petugas'
                                : roadReportStateLabel(observation.state),
                            color: observation.state == RoadReportState.verified
                                ? c.infoText
                                : c.warningText,
                          ),
                          if (observation.hasPhoto &&
                              controller.isAuthenticated &&
                              !controller.isPrivateScopeLocked)
                            TextButton.icon(
                              onPressed: () async {
                                final photo = await controller
                                    .fetchRoadObservationPhoto(
                                      observation.reportId,
                                    );
                                if (!context.mounted) return;
                                if (photo == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Foto belum bisa dibuka. Coba lagi saat terhubung.',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                await showDialog<void>(
                                  context: context,
                                  builder: (dialogContext) => AlertDialog(
                                    title: const Text('Foto kondisi jalan'),
                                    content: Image.memory(
                                      photo,
                                      semanticLabel:
                                          'Foto yang dikirim pelapor jalan',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext),
                                        child: const Text('Tutup'),
                                      ),
                                    ],
                                  ),
                                );
                              },
                              icon: const Icon(Icons.photo_outlined),
                              label: const Text('Lihat foto'),
                            ),
                          if (controller.canCorroborateRoadObservation &&
                              observation.state == RoadReportState.pending &&
                              !reports.any(
                                (report) =>
                                    report.reportId == observation.reportId &&
                                    report.isOwnReport,
                              ))
                            TextButton(
                              key: ValueKey(
                                'road-corroborate-${observation.reportId}',
                              ),
                              onPressed: () async {
                                final accepted = await controller
                                    .corroborateRoadObservation(
                                      observation.reportId,
                                    );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      accepted
                                          ? 'Pengamatan kamu sudah tercatat.'
                                          : 'Pengamatan belum bisa dicatat. Coba lagi jika laporan masih menunggu tinjauan.',
                                    ),
                                  ),
                                );
                              },
                              child: const Text('Saya juga melihat'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
                if (controller.isAuthenticated &&
                    !controller.isPrivateScopeLocked) ...[
                  const SizedBox(height: 20),
                  Text('Antrean Laporan & Persetujuan Jalan', style: tt.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Laporan warga & relawan tetap dapat dilihat sebelum terverifikasi. Minimal 2 persetujuan dari pengguna lain (atau verifikasi koordinator) otomatis memperbarui status ruas jalan.',
                    style: tt.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  if (isCoordinatorWithoutDesaScope)
                    Container(
                      key: const ValueKey('road-scope-readonly-banner'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.neutralTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.borderHairline),
                      ),
                      child: Text(
                        'Koordinator RT dapat melihat laporan dan ikut menyetujui kondisi lapangan, sedangkan putusan resmi penutupan ruas desa hanya oleh Koordinator Desa atau petugas berwenang.',
                        style: tt.bodySmall,
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final f in [
                        (_RoadQueueFilter.all, 'Semua (${reports.length})'),
                        (
                          _RoadQueueFilter.pending,
                          'Belum Terverifikasi (${reports.where((r) => r.state == RoadReportState.pending).length})',
                        ),
                        (
                          _RoadQueueFilter.verified,
                          'Terverifikasi (${reports.where((r) => r.state == RoadReportState.verified).length})',
                        ),
                        (
                          _RoadQueueFilter.rejected,
                          'Ditolak (${reports.where((r) => r.state == RoadReportState.rejected).length})',
                        ),
                      ])
                        ChoiceChip(
                          key: ValueKey('road-filter-${f.$1.name}'),
                          label: Text(f.$2),
                          selected: _filter == f.$1,
                          onSelected: (_) => setState(() => _filter = f.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (filteredReports.isEmpty)
                    JagaSectionCard(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Belum ada laporan akses jalan pada filter ini.',
                        style: tt.bodyMedium,
                      ),
                    )
                  else
                    for (final rep in filteredReports) ...[
                      RoadReviewCard(
                        report: rep,
                        segmentStatus: graph?.segments
                            .where((s) => s.segmentId == rep.segmentId)
                            .firstOrNull
                            ?.status,
                        segmentReviewDueUtc: graph?.segments
                            .where((s) => s.segmentId == rep.segmentId)
                            .firstOrNull
                            ?.reviewDueUtc,
                        canReview:
                            controller.canVerifyRoadReports &&
                            controller.supportsRoadReports &&
                            graph != null,
                        canEndorse:
                            controller.canEndorseRoadReports &&
                            controller.supportsRoadReports &&
                            graph != null,
                        isBusy: controller.isBusy,
                        onShare: () {
                          final statusText = roadReportStateLabel(
                            rep.state,
                            isLocalDraft: rep.isLocalDraft,
                          );
                          final notePart =
                              (rep.note != null && rep.note!.trim().isNotEmpty)
                              ? '\nCatatan: ${rep.note!.trim()}'
                              : '';
                          Share.share(
                            '[Info Jalan JAGA]\n'
                            'Ruas: ${rep.segmentLabel}\n'
                            'Kondisi: ${rep.category.label} ($statusText)$notePart\n'
                            'Sumber: laporan warga di JAGA (ikuti arahan petugas di lapangan).',
                          );
                        },
                        onReview: graph == null
                            ? null
                            : () => _openVerifySheet(rep, graph),
                        onEndorse: graph == null
                            ? null
                            : () => _endorseReport(rep),
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Modal form sheet for reporting a road access condition (`UI53`).
Future<({bool submittedOnline, String message})?> showRoadReportFormSheet(
  BuildContext context, {
  required AppController controller,
  RoadSegmentView? initialSegment,
}) {
  final graph = controller.roadGraph;
  if (graph == null || graph.segments.isEmpty) {
    return Future.value((
      submittedOnline: false,
      message: 'Daftar ruas koridor jalan belum tersedia.',
    ));
  }
  return showModalBottomSheet<({bool submittedOnline, String message})>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => _RoadReportFormSheet(
      controller: controller,
      segments: graph.segments,
      initialSegment: initialSegment,
    ),
  );
}

class _RoadReportFormSheet extends StatefulWidget {
  const _RoadReportFormSheet({
    required this.controller,
    required this.segments,
    this.initialSegment,
  });

  final AppController controller;
  final List<RoadSegmentView> segments;
  final RoadSegmentView? initialSegment;

  @override
  State<_RoadReportFormSheet> createState() => _RoadReportFormSheetState();
}

class _RoadReportFormSheetState extends State<_RoadReportFormSheet> {
  late RoadSegmentView _selectedSegment;
  RoadReportCategory _category = RoadReportCategory.closed;
  RoadDirection? _direction;
  RoadTravelProfile? _profile;
  int _minutesAgo = 0;
  final TextEditingController _noteCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  String? _attachedPhotoPath;
  bool _readingPhoto = false;
  Uint8List? _photoBytes;
  String? _photoDataUrl;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _selectedSegment = widget.initialSegment ?? widget.segments.first;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickRoadPhoto() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 70,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.lengthInBytes > 650 * 1024) {
        setState(() {
          _formError =
              'Ukuran foto melebihi 650 KB. Pilih foto yang lebih ringan atau resolusi lebih kecil.';
        });
        return;
      }
      final lower = picked.name.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
          ? 'image/webp'
          : 'image/jpeg';
      setState(() {
        _formError = null;
        _photoBytes = bytes;
        _photoDataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _formError = 'Foto belum dapat dibuka dari perangkat ini.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final controller = widget.controller;
    return SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Laporkan Akses Jalan', style: tt.titleLarge),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.warningTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.warningText.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  'Laporkan hanya dari lokasi aman. Laporan ini menunggu verifikasi dan tidak langsung menutup rute resmi.',
                  style: tt.bodySmall?.copyWith(color: c.warningText),
                ),
              ),
              const SizedBox(height: 14),
              Text('Pilih ruas koridor', style: tt.labelLarge),
              const SizedBox(height: 8),
              for (final seg in widget.segments) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: _selectedSegment.segmentId == seg.segmentId
                        ? c.brandTint
                        : c.card,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      key: ValueKey('road-form-seg-${seg.segmentId}'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _selectedSegment = seg),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _selectedSegment.segmentId == seg.segmentId
                                ? c.primary
                                : c.borderControl,
                            width: _selectedSegment.segmentId == seg.segmentId
                                ? 1.5
                                : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _selectedSegment.segmentId == seg.segmentId
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              size: 20,
                              color: _selectedSegment.segmentId == seg.segmentId
                                  ? c.primary
                                  : c.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '${seg.label} (${seg.lengthM} m)',
                                style: tt.bodyMedium?.copyWith(
                                  color:
                                      _selectedSegment.segmentId ==
                                          seg.segmentId
                                      ? c.primary
                                      : c.textPrimary,
                                  fontWeight:
                                      _selectedSegment.segmentId ==
                                          seg.segmentId
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text('Kondisi yang diamati', style: tt.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in RoadReportCategory.values)
                    ChoiceChip(
                      key: ValueKey('road-form-cat-${item.wireName}'),
                      label: Text(item.label, softWrap: true, maxLines: 2),
                      selected: _category == item,
                      onSelected: (_) => setState(() => _category = item),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Waktu pengamatan', style: tt.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final offset in const [0, 15, 30, 60])
                    ChoiceChip(
                      label: Text(
                        offset == 0 ? 'Baru saja' : '$offset menit lalu',
                      ),
                      selected: _minutesAgo == offset,
                      onSelected: (_) => setState(() => _minutesAgo = offset),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Arah dan kendaraan (opsional)', style: tt.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Semua arah'),
                    selected: _direction == null,
                    onSelected: (_) => setState(() => _direction = null),
                  ),
                  for (final d in RoadDirection.values)
                    ChoiceChip(
                      key: ValueKey('road-form-dir-${d.wireName}'),
                      label: Text(d.label),
                      selected: _direction == d,
                      onSelected: (_) => setState(() => _direction = d),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Semua kendaraan'),
                    selected: _profile == null,
                    onSelected: (_) => setState(() => _profile = null),
                  ),
                  for (final p in RoadTravelProfile.values)
                    ChoiceChip(
                      key: ValueKey('road-form-prof-${p.wireName}'),
                      label: Text(p.label),
                      selected: _profile == p,
                      onSelected: (_) => setState(() => _profile = p),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('road-form-note'),
                controller: _noteCtrl,
                maxLength: 240,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Catatan lokasi (opsional)',
                  hintText:
                      'Misalnya: longsor menutup separuh badan jalan dekat tikungan',
                ),
              ),
              const SizedBox(height: 10),
              Text('Foto kondisi jalan (opsional)', style: tt.labelLarge),
              const SizedBox(height: 6),
              if (_photoBytes != null) ...[
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _photoBytes!,
                        key: const ValueKey('road-form-photo-preview'),
                        height: 150,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: FilledButton.tonalIcon(
                        onPressed: () => setState(() {
                          _attachedPhotoPath = null;
                          _photoBytes = null;
                          _photoDataUrl = null;
                        }),
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('Hapus foto'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ] else ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('road-form-photo-pick'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: controller.isBusy ? null : _pickRoadPhoto,
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: const Text('Unggah foto lapangan'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('road-form-photo-camera'),
                      onPressed: controller.isBusy
                          ? null
                          : () async {
                              try {
                                final file = await _picker.pickImage(
                                  source: ImageSource.camera,
                                  imageQuality: 65,
                                  maxWidth: 1280,
                                );
                                if (file != null) {
                                  final bytes = await file.readAsBytes();
                                  if (mounted) {
                                    setState(() {
                                      _attachedPhotoPath = file.path;
                                      _photoBytes = bytes;
                                      _photoDataUrl =
                                          'data:image/jpeg;base64,${base64Encode(bytes)}';
                                      _formError = null;
                                    });
                                  }
                                }
                              } catch (_) {
                                if (mounted) {
                                  setState(() {
                                    _formError =
                                        'Kamera tidak tersedia pada perangkat ini. Coba pilih dari galeri.';
                                  });
                                }
                              }
                            },
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('Ambil Foto'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('road-form-photo-gallery'),
                      onPressed: controller.isBusy ? null : _pickRoadPhoto,
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Pilih Galeri'),
                    ),
                  ],
                ),
              ],
              if (_formError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _formError!,
                  style: tt.bodySmall?.copyWith(color: c.dangerText),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const ValueKey('road-form-submit'),
                  onPressed: controller.isBusy || _readingPhoto
                      ? null
                      : () async {
                          final observed = DateTime.now().toUtc().subtract(
                            Duration(minutes: _minutesAgo),
                          );
                          String? photoBase64;
                          final photoPath = _attachedPhotoPath;
                          if (photoPath != null) {
                            setState(() => _readingPhoto = true);
                            try {
                              final photo = File(photoPath);
                              if (await photo.length() > 150 * 1024) {
                                if (mounted) {
                                  setState(
                                    () => _formError =
                                        'Foto terlalu besar. Pilih foto yang lebih kecil.',
                                  );
                                }
                                return;
                              }
                              photoBase64 = base64Encode(
                                await photo.readAsBytes(),
                              );
                            } on FileSystemException {
                              if (mounted) {
                                setState(
                                  () => _formError =
                                      'Foto tidak bisa dibuka. Pilih kembali fotonya.',
                                );
                              }
                              return;
                            } finally {
                              if (mounted) {
                                setState(() => _readingPhoto = false);
                              }
                            }
                          }
                          if (!context.mounted) return;
                          final created = await controller.submitRoadReport(
                            segment: _selectedSegment,
                            category: _category,
                            observedAtUtc: observed,
                            direction: _direction,
                            profile: _profile,
                            note: _noteCtrl.text,
                            photoBase64: photoBase64,
                            photoDataUrl: _photoDataUrl,
                          );
                          if (!context.mounted) return;
                          if (created != null) {
                            Navigator.of(context).pop((
                              submittedOnline: true,
                              message:
                                  'Laporan terkirim (Belum Terverifikasi 0/${created.requiredEndorsements}). Dapat disetujui 2 pengguna lain atau koordinator.',
                            ));
                            return;
                          }
                          final code = controller.lastFailureCode;
                          if (code == 'OFFLINE' || code == 'REQUEST_TIMEOUT') {
                            Navigator.of(context).pop((
                              submittedOnline: false,
                              message:
                                  'Draf tersimpan di HP. Laporan bisa dikirim saat tersambung kembali.',
                            ));
                            return;
                          }
                          setState(() {
                            _formError =
                                controller.lastError ??
                                'Laporan belum dapat dikirim.';
                          });
                        },
                  child: Text(
                    controller.isBusy ? 'Mengirim...' : 'Kirim laporan jalan',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal verification sheet for authorized coordinators/reviewers (`UI54`).
Future<String?> showVerifyRoadReportSheet(
  BuildContext context, {
  required AppController controller,
  required RoadReportView report,
  required RoadGraphSnapshotView graph,
}) {
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => _VerifyRoadReportSheet(
      controller: controller,
      report: report,
      capturedRoutingRevision: graph.routingRevision,
    ),
  );
}

class _VerifyRoadReportSheet extends StatefulWidget {
  const _VerifyRoadReportSheet({
    required this.controller,
    required this.report,
    required this.capturedRoutingRevision,
  });

  final AppController controller;
  final RoadReportView report;
  final int capturedRoutingRevision;

  @override
  State<_VerifyRoadReportSheet> createState() => _VerifyRoadReportSheetState();
}

class _VerifyRoadReportSheetState extends State<_VerifyRoadReportSheet> {
  RoadVerifyDecision _decision = RoadVerifyDecision.closed;
  int _reviewDueHours = 6;
  final TextEditingController _reasonCtrl = TextEditingController();
  final TextEditingController _sourceCtrl = TextEditingController(
    text: 'Pantauan petugas lapangan',
  );
  String? _formError;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _sourceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final controller = widget.controller;
    final report = widget.report;
    return SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Verifikasi Akses Jalan', style: tt.titleLarge),
              const SizedBox(height: 6),
              Text(report.segmentLabel, style: tt.titleSmall),
              Text(
                '${report.category.label} · Pembaruan kondisi ke-${widget.capturedRoutingRevision}',
                style: tt.bodySmall,
              ),
              if (report.note != null && report.note!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Catatan pelapor: ${report.note!}', style: tt.bodyMedium),
              ],
              const SizedBox(height: 14),
              Text('Keputusan petugas', style: tt.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in RoadVerifyDecision.values)
                    ChoiceChip(
                      key: ValueKey('road-verify-dec-${d.wireName}'),
                      label: Text(d.label, softWrap: true, maxLines: 2),
                      selected: _decision == d,
                      onSelected: (_) => setState(() {
                        _decision = d;
                        _formError = null;
                      }),
                    ),
                ],
              ),
              if (_decision == RoadVerifyDecision.openReviewed) ...[
                const SizedBox(height: 12),
                Text('Batas waktu tinjau ulang wajib', style: tt.labelLarge),
                const SizedBox(height: 4),
                Text(
                  'Jika melewati batas ini tanpa pemeriksaan baru, status ruas otomatis kembali perlu ditinjau.',
                  style: tt.bodySmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final hours in const [2, 6, 12, 24])
                      ChoiceChip(
                        key: ValueKey('road-verify-due-$hours'),
                        label: Text('+$hours jam'),
                        selected: _reviewDueHours == hours,
                        onSelected: (_) =>
                            setState(() => _reviewDueHours = hours),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('road-verify-reason'),
                controller: _reasonCtrl,
                maxLength: 240,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Alasan verifikasi (wajib)',
                  hintText:
                      'Misalnya: tim lapangan mengonfirmasi longsor menutup badan jalan',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('road-verify-source'),
                controller: _sourceCtrl,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Sumber konfirmasi (opsional)',
                ),
              ),
              if (_formError != null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const ValueKey('road-verify-error'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.dangerTint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: c.dangerText.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _formError!,
                    style: tt.bodySmall?.copyWith(color: c.dangerText),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const ValueKey('road-verify-submit'),
                  onPressed: controller.isBusy
                      ? null
                      : () async {
                          if (_reasonCtrl.text.trim().isEmpty) {
                            setState(() {
                              _formError =
                                  'Alasan verifikasi wajib diisi sebelum menyimpan keputusan.';
                            });
                            return;
                          }
                          final reviewDue =
                              _decision == RoadVerifyDecision.openReviewed
                              ? DateTime.now().toUtc().add(
                                  Duration(hours: _reviewDueHours),
                                )
                              : null;
                          final verified = await controller.verifyRoadReport(
                            report: report,
                            decision: _decision,
                            reason: _reasonCtrl.text,
                            reviewDueUtc: reviewDue,
                            sourceRef: _sourceCtrl.text,
                            expectedRoutingRevision:
                                widget.capturedRoutingRevision,
                          );
                          if (!context.mounted) return;
                          if (verified != null) {
                            final msg =
                                verified.reportState == RoadReportState.rejected
                                ? 'Laporan ditolak tanpa mengubah status ruas resmi.'
                                : 'Status ruas diperbarui ke ${roadRestrictionLabel(verified.restrictionStatus)} (pembaruan ke-${verified.routingRevision}).';
                            Navigator.of(context).pop(msg);
                            return;
                          }
                          setState(() {
                            _formError =
                                controller.lastError ??
                                'Verifikasi gagal diproses.';
                          });
                        },
                  child: Text(
                    controller.isBusy
                        ? 'Menyimpan...'
                        : 'Simpan keputusan akses jalan',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoadGraphMiniMap extends StatelessWidget {
  const _RoadGraphMiniMap({
    required this.graph,
    required this.enableOnlineTiles,
  });

  final RoadGraphSnapshotView graph;
  final bool enableOnlineTiles;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final pts = <LatLng>[
      for (final seg in graph.segments)
        for (final pt in seg.geometry) LatLng(pt.latitude, pt.longitude),
      for (final node in graph.nodes) LatLng(node.latitude, node.longitude),
    ];
    if (pts.isEmpty) return const SizedBox.shrink();

    final polylines = <Polyline>[
      for (final seg in graph.segments)
        if (seg.geometry.length >= 2)
          Polyline(
            points: [
              for (final pt in seg.geometry) LatLng(pt.latitude, pt.longitude),
            ],
            strokeWidth: seg.status == RoadRestrictionStatus.closed ? 5.0 : 4.0,
            color: switch (seg.status) {
              RoadRestrictionStatus.closed => c.dangerText,
              RoadRestrictionStatus.limited ||
              RoadRestrictionStatus.unknown => c.warningText,
              RoadRestrictionStatus.openReviewed || null => c.primary,
            },
            pattern:
                (seg.status == RoadRestrictionStatus.limited ||
                    seg.status == RoadRestrictionStatus.unknown)
                ? StrokePattern.dashed(segments: const <double>[8, 6])
                : const StrokePattern.solid(),
          ),
    ];

    final markers = <Marker>[
      for (final dest in graph.destinations)
        if (graph.nodes.any((n) => n.nodeId == dest.nodeId))
          Marker(
            point: () {
              final n = graph.nodes.firstWhere((n) => n.nodeId == dest.nodeId);
              return LatLng(n.latitude, n.longitude);
            }(),
            width: 34,
            height: 34,
            child: Tooltip(
              message: dest.label,
              child: Container(
                decoration: BoxDecoration(
                  color: c.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: const Icon(
                  Icons.home_outlined,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ),
          ),
    ];

    return SizedBox(
      height: 160,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter: pts.first,
                initialZoom: 13.5,
                initialCameraFit: pts.length > 1
                    ? CameraFit.bounds(
                        bounds: LatLngBounds.fromPoints(pts),
                        padding: const EdgeInsets.all(24),
                        maxZoom: 15.0,
                      )
                    : null,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.none,
                ),
              ),
              children: [
                if (enableOnlineTiles)
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'id.jaga.jaga_mobile',
                    maxNativeZoom: 17,
                  ),
                if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
                if (markers.isNotEmpty) MarkerLayer(markers: markers),
              ],
            ),
            if (enableOnlineTiles)
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.card.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '© OpenStreetMap contributors',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(fontSize: 10.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
