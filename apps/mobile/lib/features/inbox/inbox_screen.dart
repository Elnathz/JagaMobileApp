import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../maps/volcano_map_screen.dart';
import '../reports/report_detail_screen.dart';
import '../shared_screens/sync_and_profile_screens.dart';

enum _InboxFilter { all, unread }

enum _TargetType { report, task, helpRequest, operation, map, syncCenter }

class _ResolvedInboxTarget {
  const _ResolvedInboxTarget({
    required this.type,
    required this.buttonLabel,
    this.report,
    this.task,
    this.helpRequest,
    this.operation,
  });

  final _TargetType type;
  final String buttonLabel;
  final ReportVersionView? report;
  final TaskView? task;
  final HelpRequestView? helpRequest;
  final OperationView? operation;
}

/// Durable Inbox & Foreground Realtime Status (WBS 3.08 / UI31 / FR16, FR30).
///
/// Safety invariants:
/// - Displays upstream title/body verbatim without stripping server keywords.
/// - Marking an item as read is strictly local and never implies household
///   acknowledgement (`read != ack`).
/// - When `controller.supportsInbox == false` (stubbed HTTP repository),
///   refresh and mark-read actions are disabled cleanly without fake success.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  _InboxFilter _filter = _InboxFilter.all;
  String? _feedback;
  bool _feedbackIsError = false;
  bool _isRefreshingInbox = false;
  String? _markingItemId;

  Future<void> _refreshInbox() async {
    if (!widget.controller.supportsInbox) {
      setState(() {
        _feedbackIsError = true;
        _feedback =
            'Pembaruan kotak masuk server belum tersedia pada mode ini.';
      });
      return;
    }
    setState(() {
      _isRefreshingInbox = true;
      _feedback = null;
    });
    try {
      final run = await widget.controller.syncNow();
      if (!mounted) return;
      setState(() {
        if (run != null) {
          _feedbackIsError = false;
          _feedback = 'Daftar pemberitahuan sudah diperbarui.';
        } else {
          _feedbackIsError = true;
          _feedback =
              widget.controller.lastError ??
              'Pembaruan belum bisa diambil. Data tersimpan tetap ditampilkan.';
        }
      });
    } finally {
      if (mounted) {
        setState(() => _isRefreshingInbox = false);
      }
    }
  }

  Future<void> _markRead(InboxItemView item) async {
    if (!widget.controller.supportsInbox) {
      setState(() {
        _feedbackIsError = true;
        _feedback = 'Status baca kotak masuk belum tersedia pada mode ini.';
      });
      return;
    }
    setState(() => _markingItemId = item.id);
    try {
      final ok = await widget.controller.markInboxRead(item.id);
      if (!mounted) return;
      setState(() {
        if (ok) {
          _feedbackIsError = false;
          _feedback =
              'Ditandai sudah dibaca di HP ini (bukan konfirmasi warga).';
        } else {
          _feedbackIsError = true;
          _feedback =
              widget.controller.lastError ??
              'Status baca belum dapat diperbarui di perangkat.';
        }
      });
    } finally {
      if (mounted) {
        setState(() => _markingItemId = null);
      }
    }
  }

  List<InboxItemView> _deduplicate(List<InboxItemView> raw) {
    final seen = <String>{};
    final out = <InboxItemView>[];
    for (final item in raw) {
      if (seen.add(item.id)) {
        out.add(item);
      }
    }
    return out;
  }

  String _kindLabel(InboxItemView item) {
    final refKind = (item.refEntityKind ?? '').toLowerCase();
    if (refKind == 'help_request') return 'Permintaan bantuan';
    return switch (item.kind.toLowerCase()) {
      'report_version' => 'Pembaruan laporan',
      'info_cycle' || 'cycle' || 'cycle_change' => 'Siklus informasi',
      'operation' => 'Operasi evakuasi',
      'task' || 'assignment' => 'Tugas lapangan',
      'road_restriction' => 'Akses jalan',
      'review' => 'Perlu tinjau',
      _ => 'Pemberitahuan',
    };
  }

  bool _hasRefId(String? refEntityId) =>
      refEntityId != null && refEntityId.trim().isNotEmpty;

  ReportVersionView? _findReport(
    AppController controller,
    String? refEntityId,
  ) {
    if (!_hasRefId(refEntityId)) return null;
    final candidates = <ReportVersionView>[
      ...controller.currentReports,
      if (controller.latestReport != null) controller.latestReport!,
    ];
    for (final report in candidates) {
      if (report.id == refEntityId) {
        return report;
      }
    }
    return null;
  }

  ReportVersionView? _findCycleReport(
    AppController controller,
    String? cycleId,
  ) {
    if (!_hasRefId(cycleId)) return null;
    final cycle = controller.activeCycle;
    if (cycle == null || cycle.id != cycleId) return null;
    return _findReport(controller, cycle.reportVersionId);
  }

  TaskView? _findTask(AppController controller, String? refEntityId) {
    if (!_hasRefId(refEntityId)) return null;
    for (final task in controller.scopedTasks) {
      if (task.id == refEntityId) {
        return task;
      }
    }
    return null;
  }

  HelpRequestView? _findHelpRequest(
    AppController controller,
    String? refEntityId,
  ) {
    if (!_hasRefId(refEntityId)) return null;
    for (final req in controller.scopedHelpRequests) {
      if (req.id == refEntityId) {
        return req;
      }
    }
    return null;
  }

  OperationView? _findOperation(AppController controller, String? refEntityId) {
    if (!_hasRefId(refEntityId)) return null;
    final op = controller.activeOperation;
    if (op == null || op.id != refEntityId) return null;
    return op;
  }

  _ResolvedInboxTarget? _resolveTarget(
    AppController controller,
    InboxItemView item,
  ) {
    final refKind = (item.refEntityKind ?? '').toLowerCase();
    final kind = item.kind.toLowerCase();

    if (refKind == 'report_version' ||
        (refKind.isEmpty && kind == 'report_version')) {
      final report = _findReport(controller, item.refEntityId);
      if (report == null) return null;
      return _ResolvedInboxTarget(
        type: _TargetType.report,
        buttonLabel: 'Lihat laporan',
        report: report,
      );
    }

    if (refKind == 'cycle' ||
        refKind == 'info_cycle' ||
        refKind == 'cycle_change' ||
        (refKind.isEmpty &&
            (kind == 'info_cycle' ||
                kind == 'cycle' ||
                kind == 'cycle_change'))) {
      final report = _findCycleReport(controller, item.refEntityId);
      if (report == null) return null;
      return _ResolvedInboxTarget(
        type: _TargetType.report,
        buttonLabel: 'Lihat laporan',
        report: report,
      );
    }

    if (refKind == 'task' ||
        (refKind.isEmpty && (kind == 'task' || kind == 'assignment'))) {
      final task = _findTask(controller, item.refEntityId);
      if (task == null) return null;
      return _ResolvedInboxTarget(
        type: _TargetType.task,
        buttonLabel: 'Lihat tugas',
        task: task,
      );
    }

    if (refKind == 'help_request' ||
        (refKind.isEmpty && kind == 'help_request')) {
      final helpRequest = _findHelpRequest(controller, item.refEntityId);
      if (helpRequest == null) return null;
      return _ResolvedInboxTarget(
        type: _TargetType.helpRequest,
        buttonLabel: 'Lihat bantuan',
        helpRequest: helpRequest,
      );
    }

    if (refKind == 'operation' || (refKind.isEmpty && kind == 'operation')) {
      final op = _findOperation(controller, item.refEntityId);
      if (op == null) return null;
      return _ResolvedInboxTarget(
        type: _TargetType.operation,
        buttonLabel: 'Lihat operasi',
        operation: op,
      );
    }

    if (refKind == 'road_restriction' ||
        (refKind.isEmpty && kind == 'road_restriction')) {
      return const _ResolvedInboxTarget(
        type: _TargetType.map,
        buttonLabel: 'Buka peta',
      );
    }

    if (refKind == 'sync' || (refKind.isEmpty && kind == 'sync')) {
      return const _ResolvedInboxTarget(
        type: _TargetType.syncCenter,
        buttonLabel: 'Buka sinkronisasi',
      );
    }

    return null;
  }

  void _openTarget(_ResolvedInboxTarget target) {
    final controller = widget.controller;
    switch (target.type) {
      case _TargetType.report:
        Navigator.of(context).push(
          jagaPageRoute<void>(
            context,
            ReportDetailScreen(controller: controller, report: target.report!),
          ),
        );
      case _TargetType.task:
        _openTaskDetailSheet(target.task!);
      case _TargetType.helpRequest:
        _openHelpRequestDetailSheet(target.helpRequest!);
      case _TargetType.operation:
        _openOperationDetailSheet(target.operation!);
      case _TargetType.map:
        Navigator.of(context).push(
          jagaPageRoute<void>(
            context,
            Scaffold(
              appBar: AppBar(title: const Text('Peta & Akses Jalan')),
              body: VolcanoMapScreen(controller: controller),
            ),
          ),
        );
      case _TargetType.syncCenter:
        Navigator.of(context).push(
          jagaPageRoute<void>(
            context,
            SyncCenterScreen(controller: controller),
          ),
        );
    }
  }

  String _helpCategoryLabel(String code) => switch (code) {
    'mobility' => 'Bantuan mobilitas dan kendaraan',
    'transport' => 'Kendaraan evakuasi atau jemputan',
    'escort' => 'Pendampingan lansia, disabilitas, atau anak',
    'information_access' => 'Akses informasi titik kumpul',
    'other' => 'Kebutuhan pendampingan lainnya',
    _ => 'Kebutuhan pendampingan',
  };

  void _openHelpRequestDetailSheet(HelpRequestView request) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _helpCategoryLabel(request.category),
                  style: tt.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  '${subjectKindLabel(request.subjectKind)}: ${request.subjectLabel}',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  helpRequestStatusLabel(
                    request.status,
                    isLocalPending: request.isLocalPending,
                  ),
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 12),
                Text(
                  'Rincian ini hanya tampilan status. Tindak lanjut dilakukan dari halaman bantuan atau koordinator.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openTaskDetailSheet(TaskView task) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(taskKindLabel(task.kind), style: tt.titleLarge),
                const SizedBox(height: 6),
                Text(
                  '${subjectKindLabel(task.subjectKind)}: ${task.subjectLabel}',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  taskStatusLabel(
                    task.status,
                    hasPendingLocal: task.hasPendingLocalUpdate,
                  ),
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 12),
                Text(
                  'Rincian ini hanya tampilan status. Perubahan tugas dilakukan dari halaman Tugas.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openOperationDetailSheet(OperationView operation) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Rincian Operasi Evakuasi', style: tt.titleLarge),
                const SizedBox(height: 6),
                Text(
                  'Dasar resmi: ${operation.authorityRef} (${operation.authoritySource})',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Terverifikasi: ${operation.verifiedCount} dari ${operation.targetPersonCount} warga',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                if (operation.issuedAtUtc != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Dibuka ${formatUtcTimestamp(operation.issuedAtUtc!)}',
                    style: tt.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final sync = controller.syncView;
        final inboxSupported = controller.supportsInbox;
        final items = _deduplicate(controller.inboxItems);
        final unreadCount = items.where((item) => !item.isRead).length;
        final visibleItems = _filter == _InboxFilter.unread
            ? items.where((item) => !item.isRead).toList(growable: false)
            : items;
        final sseLive =
            inboxSupported &&
            sync.sseConnected &&
            !controller.isPrivateScopeLocked;
        final connectionError = sync.lastErrorMessage;

        return Scaffold(
          appBar: AppBar(title: const Text('Kotak Masuk')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 12),
              ],
              if (controller.isPrivateScopeLocked) ...[
                JagaPrivateScopeLockedBanner(
                  leaseStatus: controller.session.leaseStatus,
                  onReverify: () => controller.refreshBootstrap(),
                ),
                const SizedBox(height: 12),
              ],
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    JagaStatusDot(
                      label: !inboxSupported
                          ? 'Sinkronisasi kotak masuk server belum tersedia pada mode ini.'
                          : sseLive
                          ? 'Pembaruan langsung tersambung (hanya saat aplikasi terbuka)'
                          : 'Pembaruan langsung tidak tersambung. Ketuk Perbarui untuk mengecek catatan terbaru.',
                      color: !inboxSupported
                          ? c.neutralText
                          : sseLive
                          ? c.infoText
                          : c.warningText,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      sync.lastServerContactUtc == null
                          ? 'Kontak server terakhir belum tersedia'
                          : 'Kontak server terakhir ${formatUtcTimestamp(sync.lastServerContactUtc!)}',
                      style: tt.bodySmall,
                    ),
                    if (connectionError != null &&
                        connectionError.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        connectionError,
                        style: tt.bodySmall?.copyWith(color: c.dangerText),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      'Membaca pesan tidak otomatis mengirim konfirmasi penerimaan informasi.',
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('inbox-refresh-button'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed:
                            !inboxSupported ||
                                _isRefreshingInbox ||
                                controller.isPrivateScopeLocked
                            ? null
                            : _refreshInbox,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(
                          !inboxSupported
                              ? 'Pembaruan belum tersedia'
                              : _isRefreshingInbox
                              ? 'Memperbarui...'
                              : 'Perbarui',
                        ),
                      ),
                    ),
                    if (_feedback != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        key: const ValueKey('inbox-feedback-banner'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _feedbackIsError ? c.dangerTint : c.infoTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _feedback!,
                          style: tt.bodySmall?.copyWith(
                            color: _feedbackIsError ? c.dangerText : c.infoText,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    key: const ValueKey('inbox-filter-all'),
                    label: Text('Semua (${items.length})'),
                    selected: _filter == _InboxFilter.all,
                    onSelected: (_) =>
                        setState(() => _filter = _InboxFilter.all),
                  ),
                  ChoiceChip(
                    key: const ValueKey('inbox-filter-unread'),
                    label: Text('Belum dibaca ($unreadCount)'),
                    selected: _filter == _InboxFilter.unread,
                    onSelected: (_) =>
                        setState(() => _filter = _InboxFilter.unread),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              JagaAnimatedSwitcher(
                child: visibleItems.isEmpty
                    ? JagaSectionCard(
                        key: ValueKey('inbox-empty-${_filter.name}'),
                        padding: const EdgeInsets.all(16),
                        radius: 18,
                        child: Text(
                          !inboxSupported
                              ? 'Kotak masuk server belum terhubung pada build online ini.'
                              : _filter == _InboxFilter.unread
                              ? 'Semua pesan sudah dibaca.'
                              : 'Belum ada pemberitahuan masuk untuk akun ini.',
                          style: tt.bodyMedium,
                        ),
                      )
                    : Column(
                        key: ValueKey(
                          'inbox-list-${_filter.name}-${visibleItems.length}-$unreadCount',
                        ),
                        children: [
                          for (final item in visibleItems)
                            _buildItemCard(
                              context,
                              controller: controller,
                              item: item,
                              inboxSupported: inboxSupported,
                              c: c,
                              tt: tt,
                            ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildItemCard(
    BuildContext context, {
    required AppController controller,
    required InboxItemView item,
    required bool inboxSupported,
    required JagaColors c,
    required TextTheme tt,
  }) {
    final target = _resolveTarget(controller, item);
    final showMarkRead = !item.isRead && inboxSupported;
    final isMarkingThis = _markingItemId == item.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: JagaSectionCard(
        padding: const EdgeInsets.all(16),
        radius: 18,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                JagaStatusDot(
                  label: item.isRead ? 'Sudah dibaca' : 'Belum dibaca',
                  color: item.isRead ? c.neutralText : c.primary,
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.brandTint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _kindLabel(item),
                    style: tt.bodySmall?.copyWith(
                      color: c.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(formatUtcTimestamp(item.createdAtUtc), style: tt.bodySmall),
            const SizedBox(height: 8),
            Text(item.title, style: tt.titleMedium),
            const SizedBox(height: 4),
            Text(item.body, style: tt.bodyMedium),
            if (showMarkRead || target != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (showMarkRead)
                    OutlinedButton(
                      key: ValueKey('inbox-mark-read-${item.id}'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: isMarkingThis ? null : () => _markRead(item),
                      child: Text(
                        isMarkingThis ? 'Menyimpan...' : 'Tandai dibaca',
                      ),
                    ),
                  if (target != null)
                    TextButton(
                      key: ValueKey('inbox-open-target-${item.id}'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _openTarget(target),
                      child: Text(target.buttonLabel),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
