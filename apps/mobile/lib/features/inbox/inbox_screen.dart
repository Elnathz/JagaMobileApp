import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../reports/report_detail_screen.dart';
import '../shared_screens/sync_and_profile_screens.dart';

enum _InboxFilter { all, unread }

/// Durable Inbox & Foreground Realtime Status (WBS 3.08 / UI31 / FR16, FR30).
///
/// Safety invariants:
/// - Marking an item as read is strictly local and never implies household
///   acknowledgement (`read != ack`).
/// - Never claims realtime delivery while disconnected, offline, or in the
///   background.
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

  Future<void> _refreshInbox() async {
    final run = await widget.controller.syncNow();
    if (!mounted) return;
    setState(() {
      if (run != null) {
        _feedbackIsError = false;
        _feedback = 'Daftar pemberitahuan sudah diperbarui dari server.';
      } else {
        _feedbackIsError = true;
        _feedback =
            widget.controller.lastError ??
            'Pembaruan belum bisa diambil. Data tersimpan tetap ditampilkan.';
      }
    });
  }

  Future<void> _markRead(InboxItemView item) async {
    final ok = await widget.controller.markInboxRead(item.id);
    if (!mounted) return;
    setState(() {
      if (ok) {
        _feedbackIsError = false;
        _feedback = 'Ditandai sudah dibaca di HP ini (bukan konfirmasi warga).';
      } else {
        _feedbackIsError = true;
        _feedback =
            widget.controller.lastError ??
            'Status baca belum dapat diperbarui di perangkat.';
      }
    });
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

  String _kindLabel(String kind) {
    return switch (kind.toLowerCase()) {
      'report_version' => 'Pembaruan laporan',
      'info_cycle' || 'cycle' => 'Siklus informasi',
      'operation' => 'Operasi evakuasi',
      'task' => 'Tugas lapangan',
      'review' => 'Perlu tinjau',
      _ => 'Pemberitahuan',
    };
  }

  String _cleanText(String raw) {
    var cleaned = raw.replaceAll('—', ', ');
    cleaned = cleaned.replaceAll(
      RegExp(r'\b(simulasi|fiktif|sintetis|contoh)\b', caseSensitive: false),
      '',
    );
    return cleaned.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  String _displayTitle(InboxItemView item) {
    final lower = item.title.toLowerCase();
    if (item.kind.toLowerCase() == 'report_version' &&
        (lower.contains('simulasi') || lower.contains('versi laporan'))) {
      return 'Pembaruan laporan gunung api';
    }
    final cleaned = _cleanText(item.title);
    return cleaned.isEmpty ? _kindLabel(item.kind) : cleaned;
  }

  String _displayBody(InboxItemView item) {
    if (item.body.toLowerCase().contains('data simulasi tersedia')) {
      return 'Pembaruan informasi tersedia. Membaca pesan bukan konfirmasi penerimaan informasi.';
    }
    final cleaned = _cleanText(item.body);
    return cleaned.isEmpty ? 'Ketuk untuk melihat rincian terbaru.' : cleaned;
  }

  void _openTarget(InboxItemView item) {
    final controller = widget.controller;
    final kind = item.kind.toLowerCase();
    if ((kind == 'report_version' || kind == 'info_cycle' || kind == 'cycle') &&
        controller.latestReport != null) {
      Navigator.of(context).push(
        jagaPageRoute<void>(
          context,
          ReportDetailScreen(
            controller: controller,
            report: controller.latestReport!,
          ),
        ),
      );
      return;
    }
    if (kind == 'review' || kind == 'sync') {
      Navigator.of(context).push(
        jagaPageRoute<void>(context, SyncCenterScreen(controller: controller)),
      );
      return;
    }
    Navigator.of(context).maybePop();
  }

  bool _hasTarget(InboxItemView item) {
    final kind = item.kind.toLowerCase();
    if (kind == 'report_version' || kind == 'info_cycle' || kind == 'cycle') {
      return widget.controller.latestReport != null;
    }
    return kind == 'review' || kind == 'sync';
  }

  String _targetButtonLabel(InboxItemView item) {
    final kind = item.kind.toLowerCase();
    if (kind == 'report_version' || kind == 'info_cycle' || kind == 'cycle') {
      return 'Lihat laporan';
    }
    return 'Buka sinkronisasi';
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
        final items = _deduplicate(controller.inboxItems);
        final unreadCount = items.where((item) => !item.isRead).length;
        final visibleItems = _filter == _InboxFilter.unread
            ? items.where((item) => !item.isRead).toList(growable: false)
            : items;
        final sseLive = sync.sseConnected && !controller.isPrivateScopeLocked;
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
                      label: sseLive
                          ? 'Pembaruan langsung tersambung (hanya saat aplikasi terbuka)'
                          : 'Pembaruan langsung tidak tersambung. Ketuk Perbarui untuk mengecek catatan terbaru.',
                      color: sseLive ? c.infoText : c.warningText,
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
                            controller.isBusy || controller.isPrivateScopeLocked
                            ? null
                            : _refreshInbox,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(
                          controller.isBusy ? 'Memperbarui...' : 'Perbarui',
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
                          _filter == _InboxFilter.unread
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
                            Padding(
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
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        JagaStatusDot(
                                          label: item.isRead
                                              ? 'Sudah dibaca'
                                              : 'Belum dibaca',
                                          color: item.isRead
                                              ? c.neutralText
                                              : c.primary,
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.brandTint,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Text(
                                            _kindLabel(item.kind),
                                            style: tt.bodySmall?.copyWith(
                                              color: c.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      formatUtcTimestamp(item.createdAtUtc),
                                      style: tt.bodySmall,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      _displayTitle(item),
                                      style: tt.titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _displayBody(item),
                                      style: tt.bodyMedium,
                                    ),
                                    if (!item.isRead || _hasTarget(item)) ...[
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          if (!item.isRead)
                                            OutlinedButton(
                                              key: ValueKey(
                                                'inbox-mark-read-${item.id}',
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                minimumSize: const Size(48, 48),
                                              ),
                                              onPressed: controller.isBusy
                                                  ? null
                                                  : () => _markRead(item),
                                              child: const Text(
                                                'Tandai dibaca',
                                              ),
                                            ),
                                          if (_hasTarget(item))
                                            TextButton(
                                              key: ValueKey(
                                                'inbox-open-target-${item.id}',
                                              ),
                                              style: TextButton.styleFrom(
                                                minimumSize: const Size(48, 48),
                                              ),
                                              onPressed: () =>
                                                  _openTarget(item),
                                              child: Text(
                                                _targetButtonLabel(item),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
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
}
