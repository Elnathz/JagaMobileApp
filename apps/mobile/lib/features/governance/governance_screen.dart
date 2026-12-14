import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

enum GovernanceSection { reconciliation, followup, contingency }

/// WBS 3.13 / UI43, UI44, UI45: Review reconciliation, visitor matching,
/// follow-up queue, and offline provisional contingency records.
class GovernanceScreen extends StatefulWidget {
  const GovernanceScreen({
    super.key,
    required this.controller,
    this.initialSection = GovernanceSection.reconciliation,
  });

  final AppController controller;
  final GovernanceSection initialSection;

  @override
  State<GovernanceScreen> createState() => _GovernanceScreenState();
}

class _GovernanceScreenState extends State<GovernanceScreen> {
  late GovernanceSection _section;
  String _followupFilter = 'ALL';
  String? _receiptMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
  }

  String _reviewKindLabel(String kind) => switch (kind.toLowerCase()) {
    'whereabouts_conflict' => 'Konflik catatan keberadaan warga',
    'outbox_conflict' => 'Konflik pembaruan data offline',
    'aid_conflict' => 'Konflik pencatatan pendampingan',
    _ => 'Tinjauan catatan lapangan',
  };

  String _reviewStatusLabel(String status) => switch (status.toUpperCase()) {
    'OPEN' => 'Menunggu tinjauan',
    'RESOLVED' => 'Sudah diselesaikan',
    _ => 'Status tinjauan',
  };

  String _dispositionLabel(String? disposition) =>
      switch ((disposition ?? '').toUpperCase()) {
        'CONFIRM' || 'CONFIRM_CORRECTION' => 'Pembaruan terbaru ditetapkan',
        'KEEP_EXISTING' => 'Catatan sebelumnya dipertahankan',
        'MARK_FOLLOW_UP' => 'Ditandai untuk tindak lanjut',
        '' => 'Belum ada keputusan',
        _ => 'Keputusan tercatat',
      };

  String _visitorStatusLabel(String status) => switch (status.toUpperCase()) {
    'PENDING_MATCH' => 'Belum dicocokkan ke daftar warga',
    'MATCHED' => 'Cocok dengan warga terdaftar',
    'NO_MATCH' => 'Dicatat sebagai tamu posko',
    _ => 'Status pengunjung posko',
  };

  String _visitorObservationLabel(String code) => switch (code.toUpperCase()) {
    'VISITOR_UNIDENTIFIED' => 'Tamu hadir tanpa identitas terdaftar',
    'VISITOR_PRESENT' => 'Tamu tercatat di posko',
    _ => 'Catatan tamu posko',
  };

  String _followupReasonLabel(String kind) => switch (kind.toLowerCase()) {
    'unreachable' => 'Warga belum dapat ditemui di lokasi',
    'followup_required' => 'Memerlukan tindak lanjut petugas',
    'missing_update' => 'Belum ada pembaruan kondisi terbaru',
    _ => 'Tindak lanjut lapangan diperlukan',
  };

  String _followupStatusLabel(String status) => switch (status.toUpperCase()) {
    'OPEN' => 'Perlu ditindaklanjuti',
    'RESOLVED' => 'Sudah ditindaklanjuti',
    _ => 'Status tindak lanjut',
  };

  String _contingencyStatusLabel(String status) =>
      switch (status.toUpperCase()) {
        'PROVISIONAL' => 'Catatan sementara (belum masuk operasi resmi)',
        'MAPPED' => 'Sudah dipetakan ke operasi aktif',
        'DISCARDED' => 'Diarsipkan tanpa pemetaan operasi',
        _ => 'Status catatan darurat',
      };

  String _resolveSubjectLabel(String subjectKind, String subjectId) {
    final lower = subjectKind.toLowerCase();
    if (lower == 'resident') {
      final resident = widget.controller.scopedResidents
          .where((r) => r.id == subjectId)
          .firstOrNull;
      if (resident != null) {
        return '${resident.displayName} (${resident.areaLabel})';
      }
      return 'Warga terdaftar';
    }
    if (lower == 'household') {
      final household = widget.controller.households
          .where((h) => h.id == subjectId)
          .firstOrNull;
      if (household != null) {
        return '${displayHouseholdCode(household.localCode)} (${household.areaLabel})';
      }
      return 'Keluarga terdaftar';
    }
    return subjectKindLabel(subjectKind);
  }

  String _resolveSiteLabel(String? siteId) {
    if (siteId == null || siteId.trim().isEmpty) {
      return 'Lokasi lapangan belum ditentukan';
    }
    final site = widget.controller.publicSites
        .where((s) => s.id == siteId)
        .firstOrNull;
    return site?.name ?? 'Posko terdaftar';
  }

  Future<void> _openResolveReviewSheet(ReviewCaseView review) async {
    final c = context.jaga;
    final resolved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ReviewResolutionSheet(
        controller: widget.controller,
        review: review,
        subjectLine:
            '${_reviewKindLabel(review.kind)} · ${_resolveSubjectLabel(review.subjectKind, review.subjectId)}',
      ),
    );
    if (!mounted || resolved != true) return;
    setState(() {
      _errorMessage = null;
      _receiptMessage =
          'Keputusan tinjauan tersimpan dan riwayat tetap terjaga.';
    });
  }

  Future<void> _openVisitorMatchSheet(
    VisitorView visitor,
    VisitorMatchDecision initialDecision,
  ) async {
    final c = context.jaga;
    final matchedDecision = await showModalBottomSheet<VisitorMatchDecision>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _VisitorMatchSheet(
        controller: widget.controller,
        visitor: visitor,
        initialDecision: initialDecision,
      ),
    );
    if (!mounted || matchedDecision == null) return;
    setState(() {
      _errorMessage = null;
      _receiptMessage = matchedDecision == VisitorMatchDecision.match
          ? 'Tamu berhasil dicocokkan ke warga terdaftar.'
          : 'Tamu tetap tercatat terpisah tanpa masuk daftar warga.';
    });
  }

  Future<void> _openContingencyObservationSheet() async {
    final c = context.jaga;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) =>
          _ContingencyObservationSheet(controller: widget.controller),
    );
    if (!mounted || saved != true) return;
    setState(() {
      _errorMessage = null;
      _receiptMessage =
          'Catatan darurat sementara tersimpan di perangkat, menunggu terkirim.';
    });
  }

  Future<void> _openMapContingencySheet(ContingencyJournalView journal) async {
    final c = context.jaga;
    final op = widget.controller.activeOperation;
    if (op == null) {
      setState(() {
        _errorMessage =
            'Belum ada operasi evakuasi aktif. Buka operasi terlebih dahulu sebelum memetakan jurnal sementara.';
      });
      return;
    }
    final mapped = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ContingencyMapSheet(
        controller: widget.controller,
        journal: journal,
        operation: op,
      ),
    );
    if (!mounted || mapped != true) return;
    setState(() {
      _errorMessage = null;
      _receiptMessage = 'Jurnal sementara berhasil dipetakan ke operasi aktif.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = context.jaga;
        final controller = widget.controller;
        final reviews = controller.scopedReviews;
        final visitors = controller.scopedVisitors;
        final followups = controller.scopedFollowups;
        final journals = controller.scopedContingencyJournals;
        final localContingencyReceipts = controller.recentReceipts
            .where((r) => r.type == Jaga2EventType.contingencyObserved)
            .toList(growable: false);

        return Scaffold(
          appBar: AppBar(title: const Text('Tata Kelola & Darurat')),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        key: const ValueKey('governance-tab-reconciliation'),
                        label: const Text('Rekonsiliasi & Tamu'),
                        selected: _section == GovernanceSection.reconciliation,
                        onSelected: (_) => setState(() {
                          _section = GovernanceSection.reconciliation;
                        }),
                      ),
                      ChoiceChip(
                        key: const ValueKey('governance-tab-followup'),
                        label: const Text('Tindak Lanjut'),
                        selected: _section == GovernanceSection.followup,
                        onSelected: (_) => setState(() {
                          _section = GovernanceSection.followup;
                        }),
                      ),
                      ChoiceChip(
                        key: const ValueKey('governance-tab-contingency'),
                        label: const Text('Darurat Sementara'),
                        selected: _section == GovernanceSection.contingency,
                        onSelected: (_) => setState(() {
                          _section = GovernanceSection.contingency;
                        }),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                    children: [
                      if (controller.isFixtureMode) ...[
                        const JagaSimulationBanner(compact: true),
                        const SizedBox(height: 10),
                      ],
                      if (controller.isDrillMode) ...[
                        const JagaDrillBanner(compact: true),
                        const SizedBox(height: 10),
                      ],
                      if (controller.isPrivateScopeLocked) ...[
                        JagaPrivateScopeLockedBanner(
                          leaseStatus: controller.session.leaseStatus,
                          onReverify: () => controller.refreshBootstrap(),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (_errorMessage != null) ...[
                        Container(
                          key: const ValueKey('governance-error-banner'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.dangerTint,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: c.dangerText.withValues(alpha: 0.4),
                            ),
                          ),
                          child: JagaStatusDot(
                            label: _errorMessage!,
                            color: c.dangerText,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_receiptMessage != null) ...[
                        Container(
                          key: const ValueKey('governance-receipt-banner'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.successTint,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: c.successText.withValues(alpha: 0.4),
                            ),
                          ),
                          child: JagaStatusDot(
                            label: _receiptMessage!,
                            color: c.successText,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_section == GovernanceSection.reconciliation)
                        ..._buildReconciliationSection(
                          context,
                          controller,
                          reviews,
                          visitors,
                        )
                      else if (_section == GovernanceSection.followup)
                        ..._buildFollowupSection(context, followups)
                      else
                        ..._buildContingencySection(
                          context,
                          controller,
                          journals,
                          localContingencyReceipts,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildReconciliationSection(
    BuildContext context,
    AppController controller,
    List<ReviewCaseView> reviews,
    List<VisitorView> visitors,
  ) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return [
      if (controller.canManageGovernance) ...[
        Text('Antrean Tinjauan Konflik', style: tt.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Perbedaan catatan petugas atau data offline diputuskan manual tanpa menghapus riwayat verifikasi.',
          style: tt.bodySmall,
        ),
        const SizedBox(height: 10),
        if (reviews.isEmpty)
          JagaSectionCard(
            key: const ValueKey('reviews-empty-card'),
            child: Text(
              controller.isDrillMode
                  ? 'Belum ada konflik catatan pada sesi latihan.'
                  : 'Tidak ada kasus tinjauan konflik yang menunggu saat ini.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final review in reviews) ...[
            JagaSectionCard(
              key: ValueKey('review-case-card-${review.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  JagaStatusDot(
                    label: _reviewStatusLabel(review.status),
                    color: review.status.toUpperCase() == 'OPEN'
                        ? c.warningText
                        : c.successText,
                  ),
                  const SizedBox(height: 6),
                  Text(_reviewKindLabel(review.kind), style: tt.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Subjek: ${_resolveSubjectLabel(review.subjectKind, review.subjectId)}',
                    style: tt.bodyMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tercatat ${formatUtcTimestamp(review.createdAtUtc)} · Pembaruan ke-${review.version}',
                    style: tt.bodySmall,
                  ),
                  if (review.status.toUpperCase() == 'RESOLVED') ...[
                    const SizedBox(height: 6),
                    Text(
                      '${_dispositionLabel(review.disposition)}'
                      '${(review.dispositionReason ?? '').isNotEmpty ? ': ${review.dispositionReason}' : ''}',
                      style: tt.bodySmall?.copyWith(color: c.successText),
                    ),
                  ] else ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: ValueKey('review-resolve-button-${review.id}'),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: () => _openResolveReviewSheet(review),
                        icon: const Icon(Icons.gavel_outlined, size: 18),
                        label: const Text('Tinjau & Putuskan'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        const SizedBox(height: 8),
      ],
      Text('Tamu & Pengunjung Posko', style: tt.titleMedium),
      const SizedBox(height: 4),
      Text(
        'Tamu tidak dihitung sebagai warga terdaftar sebelum dicocokkan petugas. Tidak ada penggabungan otomatis.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 10),
      if (visitors.isEmpty)
        JagaSectionCard(
          key: const ValueKey('visitors-empty-card'),
          child: Text(
            'Belum ada catatan pengunjung posko yang perlu dicocokkan.',
            style: tt.bodyMedium,
          ),
        )
      else
        for (final visitor in visitors) ...[
          JagaSectionCard(
            key: ValueKey('visitor-card-${visitor.id}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JagaStatusDot(
                  label: _visitorStatusLabel(visitor.status),
                  color: visitor.status.toUpperCase() == 'PENDING_MATCH'
                      ? c.warningText
                      : visitor.status.toUpperCase() == 'MATCHED'
                      ? c.successText
                      : c.infoText,
                ),
                const SizedBox(height: 6),
                Text(visitor.minimalLabel, style: tt.titleMedium),
                const SizedBox(height: 4),
                Text(
                  '${_visitorObservationLabel(visitor.observationCode)} · ${_resolveSiteLabel(visitor.siteId)}',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Tercatat ${formatUtcTimestamp(visitor.observedAtUtc)}',
                  style: tt.bodySmall,
                ),
                if (visitor.status.toUpperCase() == 'PENDING_MATCH' &&
                    controller.canMatchVisitors) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: ValueKey('visitor-match-button-${visitor.id}'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => _openVisitorMatchSheet(
                          visitor,
                          VisitorMatchDecision.match,
                        ),
                        icon: const Icon(Icons.link, size: 18),
                        label: const Text('Cocokkan ke warga'),
                      ),
                      OutlinedButton.icon(
                        key: ValueKey('visitor-nomatch-button-${visitor.id}'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => _openVisitorMatchSheet(
                          visitor,
                          VisitorMatchDecision.noMatch,
                        ),
                        icon: const Icon(Icons.person_outline, size: 18),
                        label: const Text('Bukan warga'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      const SizedBox(height: 6),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.infoTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.infoText.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            JagaStatusDot(
              label: 'Fungsi Rekonsiliasi & Tamu Posko',
              color: c.infoText,
            ),
            const SizedBox(height: 6),
            Text(
              'Gunakan halaman ini untuk menyamakan catatan petugas yang berbeda dan mencocokkan tamu yang datang tanpa identitas ke daftar warga desa agar tidak terjadi data ganda.',
              style: tt.bodySmall?.copyWith(color: c.textPrimary),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildFollowupSection(
    BuildContext context,
    List<FollowupCaseView> followups,
  ) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final filtered = followups
        .where((f) {
          if (_followupFilter == 'ALL') return true;
          return f.status.toUpperCase() == _followupFilter;
        })
        .toList(growable: false);

    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.infoTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.infoText.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            JagaStatusDot(
              label: 'Fungsi Antrean Tindak Lanjut',
              color: c.infoText,
            ),
            const SizedBox(height: 6),
            Text(
              'Menampilkan daftar warga atau keluarga yang belum sempat ditemui saat kunjungan lapangan atau memerlukan bantuan lanjutan oleh relawan dan koordinator.',
              style: tt.bodySmall?.copyWith(color: c.textPrimary),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Text('Antrean Tindak Lanjut Warga', style: tt.titleMedium),
      const SizedBox(height: 4),
      Text(
        'Daftar warga atau keluarga yang memerlukan kunjungan lanjutan setelah laporan lapangan.',
        style: tt.bodySmall,
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: Text('Semua (${followups.length})'),
            selected: _followupFilter == 'ALL',
            onSelected: (_) => setState(() => _followupFilter = 'ALL'),
          ),
          ChoiceChip(
            label: const Text('Perlu ditindaklanjuti'),
            selected: _followupFilter == 'OPEN',
            onSelected: (_) => setState(() => _followupFilter = 'OPEN'),
          ),
          ChoiceChip(
            label: const Text('Sudah ditindaklanjuti'),
            selected: _followupFilter == 'RESOLVED',
            onSelected: (_) => setState(() => _followupFilter = 'RESOLVED'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (filtered.isEmpty)
        JagaSectionCard(
          key: const ValueKey('followups-empty-card'),
          child: Text(
            'Tidak ada antrean tindak lanjut pada penyaringan ini.',
            style: tt.bodyMedium,
          ),
        )
      else
        for (final item in filtered) ...[
          JagaSectionCard(
            key: ValueKey('followup-card-${item.id}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JagaStatusDot(
                  label: _followupStatusLabel(item.status),
                  color: item.status.toUpperCase() == 'OPEN'
                      ? c.warningText
                      : c.successText,
                ),
                const SizedBox(height: 6),
                Text(
                  _resolveSubjectLabel(item.subjectKind, item.subjectId),
                  style: tt.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  _followupReasonLabel(item.reasonKind),
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Tercatat ${formatUtcTimestamp(item.createdAtUtc)} · Pembaruan ke-${item.version}',
                  style: tt.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
    ];
  }

  List<Widget> _buildContingencySection(
    BuildContext context,
    AppController controller,
    List<ContingencyJournalView> journals,
    List<EventLocalReceipt> localReceipts,
  ) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.warningTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.warningText.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            JagaStatusDot(
              label: 'Catatan Darurat Sementara',
              color: c.warningText,
            ),
            const SizedBox(height: 6),
            Text(
              'Dipakai saat situasi darurat atau jaringan pusat terputus untuk mencatat kebutuhan evakuasi, logistik, atau wilayah terisolasi. Catatan tersimpan di HP lalu dipetakan oleh koordinator ke operasi resmi setelah online.',
              style: tt.bodySmall?.copyWith(color: c.textPrimary),
            ),
          ],
        ),
      ),
      if (!controller.canRecordContingencyObservation) ...[
        const SizedBox(height: 12),
        JagaSectionCard(
          key: const ValueKey('contingency-permission-info-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hak Akses Pencatatan', style: tt.titleSmall),
              const SizedBox(height: 4),
              Text(
                'Pencatatan darurat sementara hanya dapat dibuat oleh Koordinator Wilayah atau Relawan/Petugas yang sudah diberi wewenang pencatatan oleh Koordinator.',
                style: tt.bodySmall,
              ),
            ],
          ),
        ),
      ],
      if (controller.canRecordContingencyObservation) ...[
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            key: const ValueKey('contingency-new-observation-button'),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _openContingencyObservationSheet,
            icon: const Icon(Icons.note_add_outlined, size: 18),
            label: const Text('Catat kondisi darurat sementara'),
          ),
        ),
      ],
      if (localReceipts.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text('Catatan Darurat di Perangkat Ini', style: tt.titleMedium),
        const SizedBox(height: 8),
        for (final receipt in localReceipts) ...[
          JagaSectionCard(
            key: ValueKey('local-contingency-card-${receipt.eventId}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JagaStatusDot(
                  label: outboxStatusLabel(receipt.status),
                  color: receipt.status == OutboxStatus.synced
                      ? c.successText
                      : c.warningText,
                ),
                const SizedBox(height: 4),
                Text(localEventTypeLabel(receipt.type), style: tt.bodyMedium),
                const SizedBox(height: 2),
                Text(
                  formatUtcTimestamp(receipt.savedAtUtc),
                  style: tt.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
      if (controller.canManageGovernance) ...[
        const SizedBox(height: 14),
        Text('Jurnal Sementara dari Lapangan', style: tt.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Jurnal sementara perlu dipetakan koordinator agar masuk ke operasi evakuasi aktif.',
          style: tt.bodySmall,
        ),
        const SizedBox(height: 10),
        if (journals.isEmpty)
          JagaSectionCard(
            key: const ValueKey('contingency-empty-card'),
            child: Text(
              controller.isDrillMode
                  ? 'Belum ada jurnal darurat sementara pada sesi latihan.'
                  : 'Tidak ada jurnal darurat sementara yang menunggu pemetaan.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final journal in journals) ...[
            JagaSectionCard(
              key: ValueKey('contingency-journal-card-${journal.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  JagaStatusDot(
                    label: _contingencyStatusLabel(journal.status),
                    color: journal.status.toUpperCase() == 'PROVISIONAL'
                        ? c.warningText
                        : c.successText,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    displayAuthorityRef(journal.authorityRef).isEmpty
                        ? 'Rujukan otoritas belum diverifikasi'
                        : displayAuthorityRef(journal.authorityRef),
                    style: tt.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sumber: ${displayAuthoritySource(journal.authoritySource)}',
                    style: tt.bodyMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Dicatat ${formatUtcTimestamp(journal.authorityObservedAtUtc)}',
                    style: tt.bodySmall,
                  ),
                  if (journal.mapping != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Dipetakan (${formatUtcTimestamp(journal.mapping!.approvedAtUtc)}): ${journal.mapping!.reason}',
                      style: tt.bodySmall?.copyWith(color: c.successText),
                    ),
                  ] else if (journal.status.toUpperCase() == 'PROVISIONAL') ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: ValueKey('contingency-map-button-${journal.id}'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        onPressed: () => _openMapContingencySheet(journal),
                        icon: const Icon(Icons.alt_route, size: 18),
                        label: const Text('Petakan ke operasi aktif'),
                      ),
                    ),
                    if (controller.activeOperation == null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Belum ada operasi aktif untuk pemetaan saat ini.',
                        style: tt.bodySmall,
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
      ],
    ];
  }
}

class _ReviewResolutionSheet extends StatefulWidget {
  const _ReviewResolutionSheet({
    required this.controller,
    required this.review,
    required this.subjectLine,
  });

  final AppController controller;
  final ReviewCaseView review;
  final String subjectLine;

  @override
  State<_ReviewResolutionSheet> createState() => _ReviewResolutionSheetState();
}

class _ReviewResolutionSheetState extends State<_ReviewResolutionSheet> {
  static const _options = <(String, String)>[
    ('CONFIRM_CORRECTION', 'Tetapkan pembaruan terbaru'),
    ('KEEP_EXISTING', 'Pertahankan catatan sebelumnya'),
    ('MARK_FOLLOW_UP', 'Tandai untuk tindak lanjut'),
  ];

  late String _disposition = _options.first.$1;
  late String? _selectedEvidenceId =
      widget.review.evidence.where((e) => e.selected).firstOrNull?.evidenceId ??
      widget.review.evidence.firstOrNull?.evidenceId;
  final _reasonCtrl = TextEditingController();
  String? _modalError;
  bool _submitting = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Padding(
      key: const ValueKey('review-resolution-sheet'),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Putuskan Tinjauan Kasus', style: tt.titleLarge),
                ),
                IconButton(
                  key: const ValueKey('review-sheet-close-button'),
                  tooltip: 'Tutup',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Keputusan koordinator menyimpan jejak audit tanpa menghapus riwayat verifikasi sebelumnya.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 12),
            Text(widget.subjectLine, style: tt.titleSmall),
            if (widget.review.evidence.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Bukti pembanding yang tersedia', style: tt.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ev in widget.review.evidence)
                    ChoiceChip(
                      label: Text(
                        '${subjectKindLabel(ev.evidenceKind)}'
                        '${ev.selected ? ' (dipilih sebelumnya)' : ''}',
                      ),
                      selected: _selectedEvidenceId == ev.evidenceId,
                      onSelected: (_) =>
                          setState(() => _selectedEvidenceId = ev.evidenceId),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text('Pilihan keputusan', style: tt.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in _options)
                  ChoiceChip(
                    key: ValueKey('review-disposition-${item.$1}'),
                    label: Text(item.$2),
                    selected: _disposition == item.$1,
                    onSelected: (_) => setState(() => _disposition = item.$1),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('review-reason-input'),
              controller: _reasonCtrl,
              maxLines: 3,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Alasan keputusan koordinator',
                hintText:
                    'Misalnya: Dikonfirmasi langsung bersama petugas posko dan RT',
              ),
            ),
            if (_modalError != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.dangerTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _modalError!,
                  style: tt.bodySmall?.copyWith(color: c.dangerText),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('review-submit-button'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _submitting
                    ? null
                    : () async {
                        setState(() {
                          _submitting = true;
                          _modalError = null;
                        });
                        final res = await widget.controller.resolveReviewCase(
                          review: widget.review,
                          disposition: _disposition,
                          reason: _reasonCtrl.text,
                          selectedEvidenceId: _selectedEvidenceId,
                        );
                        if (!context.mounted) return;
                        if (res != null) {
                          Navigator.of(context).pop(true);
                        } else {
                          setState(() {
                            _submitting = false;
                            _modalError =
                                widget.controller.lastError ??
                                'Gagal menyimpan keputusan tinjauan.';
                          });
                        }
                      },
                child: Text(
                  _submitting ? 'Menyimpan...' : 'Simpan keputusan tinjauan',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VisitorMatchSheet extends StatefulWidget {
  const _VisitorMatchSheet({
    required this.controller,
    required this.visitor,
    required this.initialDecision,
  });

  final AppController controller;
  final VisitorView visitor;
  final VisitorMatchDecision initialDecision;

  @override
  State<_VisitorMatchSheet> createState() => _VisitorMatchSheetState();
}

class _VisitorMatchSheetState extends State<_VisitorMatchSheet> {
  late VisitorMatchDecision _decision = widget.initialDecision;
  late String? _selectedResidentId =
      widget.controller.scopedResidents.firstOrNull?.id;
  final _reasonCtrl = TextEditingController();
  String? _modalError;
  bool _submitting = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final residents = widget.controller.scopedResidents;
    return Padding(
      key: const ValueKey('visitor-match-sheet'),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Pencocokan Pengunjung Posko',
                    style: tt.titleLarge,
                  ),
                ),
                IconButton(
                  key: const ValueKey('visitor-sheet-close-button'),
                  tooltip: 'Tutup',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Tidak ada penggabungan otomatis. Hanya gabungkan jika identitas terverifikasi oleh petugas.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey('visitor-decision-match'),
                  label: const Text('Cocokkan ke warga terdaftar'),
                  selected: _decision == VisitorMatchDecision.match,
                  onSelected: (_) =>
                      setState(() => _decision = VisitorMatchDecision.match),
                ),
                ChoiceChip(
                  key: const ValueKey('visitor-decision-nomatch'),
                  label: const Text('Tetapkan bukan warga desa'),
                  selected: _decision == VisitorMatchDecision.noMatch,
                  onSelected: (_) =>
                      setState(() => _decision = VisitorMatchDecision.noMatch),
                ),
              ],
            ),
            if (_decision == VisitorMatchDecision.match) ...[
              const SizedBox(height: 12),
              if (residents.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.warningTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Daftar warga terdaftar belum tersedia pada sesi ini.',
                    style: tt.bodySmall?.copyWith(color: c.warningText),
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  key: const ValueKey('visitor-resident-dropdown'),
                  initialValue: _selectedResidentId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Pilih warga terdaftar yang cocok',
                  ),
                  items: [
                    for (final r in residents)
                      DropdownMenuItem<String>(
                        value: r.id,
                        child: Text('${r.displayName} · ${r.areaLabel}'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _selectedResidentId = v),
                ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('visitor-reason-input'),
              controller: _reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Alasan verifikasi petugas',
                hintText:
                    'Misalnya: Keluarga mengenali langsung atau tamu dari luar desa',
              ),
            ),
            if (_modalError != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.dangerTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _modalError!,
                  style: tt.bodySmall?.copyWith(color: c.dangerText),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('visitor-submit-button'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed:
                    _submitting ||
                        (_decision == VisitorMatchDecision.match &&
                            residents.isEmpty)
                    ? null
                    : () async {
                        setState(() {
                          _submitting = true;
                          _modalError = null;
                        });
                        final res = await widget.controller.matchVisitor(
                          visitor: widget.visitor,
                          decision: _decision,
                          residentId: _decision == VisitorMatchDecision.match
                              ? _selectedResidentId
                              : null,
                          reason: _reasonCtrl.text,
                        );
                        if (!context.mounted) return;
                        if (res != null) {
                          Navigator.of(context).pop(_decision);
                        } else {
                          setState(() {
                            _submitting = false;
                            _modalError =
                                widget.controller.lastError ??
                                'Gagal memproses pencocokan pengunjung.';
                          });
                        }
                      },
                child: Text(
                  _submitting ? 'Menyimpan...' : 'Simpan keputusan pengunjung',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContingencyObservationSheet extends StatefulWidget {
  const _ContingencyObservationSheet({required this.controller});

  final AppController controller;

  @override
  State<_ContingencyObservationSheet> createState() =>
      _ContingencyObservationSheetState();
}

class _ContingencyObservationSheetState
    extends State<_ContingencyObservationSheet> {
  static const _conditionOptions = <(String, String)>[
    ('NEEDS_EVACUATION', 'Butuh bantuan evakuasi'),
    ('NEEDS_SUPPLIES', 'Butuh bantuan logistik'),
    ('ISOLATED_ACCESS', 'Akses wilayah terisolasi'),
  ];

  final _refCtrl = TextEditingController();
  late String _selectedCondition = _conditionOptions.first.$1;
  late SubjectKind _subjectKind = widget.controller.scopedResidents.isNotEmpty
      ? SubjectKind.resident
      : SubjectKind.household;
  late String _selectedSubjectId =
      widget.controller.scopedResidents.firstOrNull?.id ??
      widget.controller.households.firstOrNull?.id ??
      '';
  late String? _selectedSiteId = widget.controller.publicSites
      .where((s) => s.kind == SiteKind.shelter)
      .firstOrNull
      ?.id;
  String? _modalError;
  bool _submitting = false;

  @override
  void dispose() {
    _refCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final residents = widget.controller.scopedResidents;
    final households = widget.controller.households;
    final shelters = widget.controller.publicSites
        .where((s) => s.kind == SiteKind.shelter)
        .toList(growable: false);
    final subjectItems = _subjectKind == SubjectKind.resident
        ? [
            for (final r in residents)
              DropdownMenuItem<String>(
                value: r.id,
                child: Text('${r.displayName} · ${r.areaLabel}'),
              ),
          ]
        : [
            for (final h in households)
              DropdownMenuItem<String>(
                value: h.id,
                child: Text(
                  '${displayHouseholdCode(h.localCode)} · ${h.areaLabel}',
                ),
              ),
          ];

    return Padding(
      key: const ValueKey('contingency-observation-sheet'),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Catat Darurat Sementara', style: tt.titleLarge),
                ),
                IconButton(
                  key: const ValueKey('contingency-sheet-close-button'),
                  tooltip: 'Tutup',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Disimpan ke perangkat saat offline dan bersifat sementara. Catatan ini tidak membuka operasi resmi secara otomatis.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('contingency-authority-input'),
              controller: _refCtrl,
              maxLength: 64,
              decoration: const InputDecoration(
                labelText: 'Rujukan surat atau arahan otoritas',
                hintText: 'Misalnya: Arahan Kades / Surat Posko RT 02',
              ),
            ),
            const SizedBox(height: 10),
            Text('Jenis subjek tercatat', style: tt.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (residents.isNotEmpty)
                  ChoiceChip(
                    label: const Text('Warga'),
                    selected: _subjectKind == SubjectKind.resident,
                    onSelected: (_) => setState(() {
                      _subjectKind = SubjectKind.resident;
                      _selectedSubjectId = residents.first.id;
                    }),
                  ),
                if (households.isNotEmpty)
                  ChoiceChip(
                    label: const Text('Keluarga'),
                    selected: _subjectKind == SubjectKind.household,
                    onSelected: (_) => setState(() {
                      _subjectKind = SubjectKind.household;
                      _selectedSubjectId = households.first.id;
                    }),
                  ),
              ],
            ),
            if (subjectItems.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const ValueKey('contingency-subject-dropdown'),
                initialValue: _selectedSubjectId.isEmpty
                    ? null
                    : _selectedSubjectId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Pilih subjek lapangan',
                ),
                items: subjectItems,
                onChanged: (v) {
                  if (v != null) setState(() => _selectedSubjectId = v);
                },
              ),
            ],
            if (shelters.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _selectedSiteId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Lokasi posko terkait (opsional)',
                ),
                items: [
                  for (final s in shelters)
                    DropdownMenuItem<String>(value: s.id, child: Text(s.name)),
                ],
                onChanged: (v) => setState(() => _selectedSiteId = v),
              ),
            ],
            const SizedBox(height: 10),
            Text('Kondisi sementara teramati', style: tt.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in _conditionOptions)
                  ChoiceChip(
                    key: ValueKey('contingency-cond-${item.$1}'),
                    label: Text(item.$2),
                    selected: _selectedCondition == item.$1,
                    onSelected: (_) =>
                        setState(() => _selectedCondition = item.$1),
                  ),
              ],
            ),
            if (_modalError != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.dangerTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _modalError!,
                  style: tt.bodySmall?.copyWith(color: c.dangerText),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('contingency-submit-button'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _submitting || _selectedSubjectId.isEmpty
                    ? null
                    : () async {
                        setState(() {
                          _submitting = true;
                          _modalError = null;
                        });
                        final receipt = await widget.controller
                            .recordContingencyObservation(
                              authorityRef: _refCtrl.text,
                              subjectKind: _subjectKind,
                              subjectId: _selectedSubjectId,
                              observedStatusCode: _selectedCondition,
                              siteId: _selectedSiteId,
                            );
                        if (!context.mounted) return;
                        if (receipt != null) {
                          Navigator.of(context).pop(true);
                        } else {
                          setState(() {
                            _submitting = false;
                            _modalError =
                                widget.controller.lastError ??
                                'Gagal menyimpan catatan darurat sementara.';
                          });
                        }
                      },
                child: Text(
                  _submitting
                      ? 'Menyimpan...'
                      : 'Simpan catatan darurat sementara',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContingencyMapSheet extends StatefulWidget {
  const _ContingencyMapSheet({
    required this.controller,
    required this.journal,
    required this.operation,
  });

  final AppController controller;
  final ContingencyJournalView journal;
  final OperationView operation;

  @override
  State<_ContingencyMapSheet> createState() => _ContingencyMapSheetState();
}

class _ContingencyMapSheetState extends State<_ContingencyMapSheet> {
  final _reasonCtrl = TextEditingController();
  String? _modalError;
  bool _submitting = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Padding(
      key: const ValueKey('contingency-map-sheet'),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Petakan Jurnal ke Operasi',
                    style: tt.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Pemetaan menghubungkan catatan sementara ke ${displayOperationTitle(widget.operation.authorityRef)} dengan alasan tertulis koordinator.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('contingency-map-reason-input'),
              controller: _reasonCtrl,
              maxLines: 3,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Alasan pemetaan koordinator',
                hintText:
                    'Misalnya: Diverifikasi sesuai surat kecamatan dan masuk operasi berjalan',
              ),
            ),
            if (_modalError != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.dangerTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _modalError!,
                  style: tt.bodySmall?.copyWith(color: c.dangerText),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('contingency-map-submit-button'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _submitting
                    ? null
                    : () async {
                        setState(() {
                          _submitting = true;
                          _modalError = null;
                        });
                        final updated = await widget.controller
                            .mapContingencyJournal(
                              journal: widget.journal,
                              operationId: widget.operation.id,
                              reason: _reasonCtrl.text,
                            );
                        if (!context.mounted) return;
                        if (updated != null) {
                          Navigator.of(context).pop(true);
                        } else {
                          setState(() {
                            _submitting = false;
                            _modalError =
                                widget.controller.lastError ??
                                'Gagal memetakan jurnal kontingensi.';
                          });
                        }
                      },
                child: Text(
                  _submitting ? 'Memetakan...' : 'Tetapkan pemetaan ke operasi',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
