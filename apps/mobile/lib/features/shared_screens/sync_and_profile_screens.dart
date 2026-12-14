import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../qr/qr_relay_screen.dart';
import '../inbox/inbox_screen.dart';
import 'shift_handover_screen.dart';

class SyncCenterScreen extends StatefulWidget {
  const SyncCenterScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<SyncCenterScreen> createState() => _SyncCenterScreenState();
}

class _SyncCenterScreenState extends State<SyncCenterScreen> {
  String? _syncFeedback;
  bool _syncFeedbackIsError = false;

  Future<void> _triggerSync() async {
    final run = await widget.controller.syncNow();
    if (!mounted) return;
    setState(() {
      if (run != null) {
        _syncFeedbackIsError = false;
        _syncFeedback =
            'Sinkronisasi selesai: ${run.pushedAccepted} diterima, ${run.pushedDuplicate} duplikat, ${run.pushedConflict} konflik, ${run.pushedRejected} ditolak.';
      } else {
        _syncFeedbackIsError = true;
        _syncFeedback =
            widget.controller.lastError ?? 'Sinkronisasi belum dapat diproses.';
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
        final sync = widget.controller.syncView;
        final receipts = widget.controller.recentReceipts;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Pusat Sinkronisasi'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: JagaInboxHeaderButton(
                  unreadCount: widget.controller.unreadInboxCount,
                  onPressed: () {
                    Navigator.of(context).push(
                      jagaPageRoute<void>(
                        context,
                        InboxScreen(controller: widget.controller),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (widget.controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 12),
              ],
              if (widget.controller.isDrillMode) ...[
                const JagaDrillBanner(compact: true),
                const SizedBox(height: 12),
              ],
              if (widget.controller.isPrivateScopeLocked) ...[
                JagaPrivateScopeLockedBanner(
                  leaseStatus: widget.controller.session.leaseStatus,
                  onReverify: () => widget.controller.refreshBootstrap(),
                ),
                const SizedBox(height: 12),
              ],
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    JagaStatusDot(
                      label:
                          '${widget.controller.pendingCount} catatan tersimpan di perangkat',
                      color: widget.controller.pendingCount > 0
                          ? c.warningText
                          : c.successText,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Catatan lokal tidak akan dihapus diam-diam dan tetap menunggu tanda terima resmi dari server.',
                      style: tt.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Menunggu ${sync.pendingCount}',
                          style: tt.bodySmall,
                        ),
                        Text(
                          'Estafet ${sync.relayedCount}',
                          style: tt.bodySmall,
                        ),
                        Text(
                          'Konflik ${sync.conflictCount}',
                          style: tt.bodySmall,
                        ),
                        Text(
                          'Ditolak ${sync.rejectedCount}',
                          style: tt.bodySmall,
                        ),
                        Text(
                          'Perlu tinjau ${sync.reviewRequiredCount}',
                          style: tt.bodySmall,
                        ),
                      ],
                    ),
                    if (sync.lastServerContactUtc != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Kontak server terakhir ${formatUtcTimestamp(sync.lastServerContactUtc!)}',
                        style: tt.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const ValueKey('sync-now-button'),
                        onPressed:
                            widget.controller.isBusy ||
                                widget.controller.isPrivateScopeLocked
                            ? null
                            : _triggerSync,
                        icon: const Icon(Icons.sync, size: 18),
                        label: Text(
                          widget.controller.isBusy
                              ? 'Menyinkronkan...'
                              : 'Sinkronkan sekarang',
                        ),
                      ),
                    ),
                    if (_syncFeedback != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        key: const ValueKey('sync-now-feedback'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: _syncFeedbackIsError
                              ? c.dangerTint
                              : c.successTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _syncFeedback!,
                          style: tt.bodySmall?.copyWith(
                            color: _syncFeedbackIsError
                                ? c.dangerText
                                : c.successText,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.controller.canExportQr ||
                  widget.controller.canImportQr) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('sync-open-qr-relay-button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => QrRelayScreen(
                            controller: widget.controller,
                            initialTab:
                                widget.controller.canImportQr &&
                                    widget
                                        .controller
                                        .exportableOutboxReceipts
                                        .isEmpty
                                ? QrRelayTab.scan
                                : QrRelayTab.export,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label: const Text('Buka estafet QR offline'),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text('Riwayat catatan lokal sesi ini', style: tt.titleMedium),
              const SizedBox(height: 10),
              if (receipts.isEmpty)
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  radius: 18,
                  child: Text(
                    'Belum ada catatan baru yang dibuat pada sesi ini.',
                    style: tt.bodyMedium,
                  ),
                )
              else
                for (final receipt in receipts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: JagaSectionCard(
                      padding: const EdgeInsets.all(16),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              JagaStatusDot(
                                label: outboxStatusLabel(receipt.status),
                                color: switch (receipt.status) {
                                  OutboxStatus.synced => c.successText,
                                  OutboxStatus.conflict ||
                                  OutboxStatus.rejected ||
                                  OutboxStatus.reviewRequired => c.dangerText,
                                  _ => c.warningText,
                                },
                              ),
                              Text(
                                formatUtcTimestamp(receipt.savedAtUtc),
                                style: tt.bodySmall,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            localEventTypeLabel(receipt.type),
                            style: tt.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Nomor catatan ${receipt.eventId.substring(0, 8)}',
                            style: tt.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.controller, this.onBack});

  final AppController controller;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final session = controller.session;
        final displayAccountTitle =
            session.role == UserRole.warga &&
                controller.scopedResidents.isNotEmpty
            ? 'Warga · ${controller.scopedResidents.first.displayName}'
            : controller.roleDisplayName;
        final isStaff =
            controller.session.role == UserRole.relawan ||
            controller.session.role == UserRole.petugasPosko ||
            controller.session.role == UserRole.koordinatorRt ||
            controller.session.role == UserRole.koordinatorDesa;

        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              if (controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 12),
              ],
              if (controller.isDrillMode) ...[
                const JagaDrillBanner(compact: true),
                const SizedBox(height: 12),
              ],
              if (controller.isPrivateScopeLocked) ...[
                JagaPrivateScopeLockedBanner(
                  leaseStatus: session.leaseStatus,
                  onReverify: () => controller.refreshBootstrap(),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  if (onBack != null || Navigator.of(context).canPop()) ...[
                    IconButton.outlined(
                      key: const ValueKey('profile-back-button'),
                      tooltip: 'Kembali ke Beranda',
                      onPressed: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          onBack?.call();
                        }
                      },
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text('Profil dan Akun', style: tt.headlineMedium),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        JagaInitialAvatar(
                          name: controller.roleDisplayName,
                          size: 46,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(displayAccountTitle, style: tt.titleLarge),
                              const SizedBox(height: 2),
                              Text(
                                controller.scopeSummary,
                                style: tt.bodyMedium?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: controller.isPrivateScopeLocked
                            ? c.warningTint
                            : c.brandTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            controller.isPrivateScopeLocked
                                ? Icons.lock_outline_rounded
                                : Icons.verified_user_outlined,
                            size: 14,
                            color: controller.isPrivateScopeLocked
                                ? c.warningText
                                : c.primary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              controller.isPrivateScopeLocked
                                  ? 'Perlu verifikasi ulang'
                                  : 'Akun aktif terverifikasi',
                              style: tt.labelSmall?.copyWith(
                                color: controller.isPrivateScopeLocked
                                    ? c.warningText
                                    : c.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Peran dan wilayah tugas Anda diatur oleh koordinator desa agar data tetap aman.',
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              if (isStaff) ...[
                const SizedBox(height: 16),
                JagaSectionCard(
                  key: const ValueKey('profile-handover-card'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Serah Terima Jaga & Perangkat',
                        style: tt.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Catatan menunggu terkirim: ${controller.pendingCount} · Pekerjaan terbuka: ${controller.unresolvedHandoverWorkCount}',
                        style: tt.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const ValueKey('profile-open-handover-button'),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    ShiftHandoverScreen(controller: controller),
                              ),
                            );
                          },
                          icon: const Icon(Icons.swap_horiz, size: 18),
                          label: const Text('Buka serah terima jaga'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              JagaSectionCard(
                key: const ValueKey('profile-notifications-card'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Preferensi Notifikasi', style: tt.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      'Layar kunci tidak pernah menampilkan kondisi medis atau data pribadi warga.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<LocalNotificationPermission>(
                      key: const ValueKey('notification-permission-selector'),
                      segments: [
                        for (final p in LocalNotificationPermission.values)
                          ButtonSegment(value: p, label: Text(p.label)),
                      ],
                      selected: {controller.notificationPermission},
                      onSelectionChanged: (set) =>
                          controller.setNotificationPermission(set.first),
                    ),
                    if (controller.notificationPermission ==
                        LocalNotificationPermission.denied) ...[
                      const SizedBox(height: 10),
                      Container(
                        key: const ValueKey('notification-denied-banner'),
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
                          'Izin notifikasi ditolak. Seluruh fitur aplikasi tetap berjalan normal, dan pembaruan dapat ditarik manual di Pusat Sinkronisasi.',
                          style: tt.bodySmall?.copyWith(color: c.warningText),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    SwitchListTile.adaptive(
                      key: const ValueKey('notification-foreground-switch'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Pengingat saat aplikasi terbuka'),
                      value: controller.foregroundReminderEnabled,
                      onChanged: controller.setForegroundReminderEnabled,
                    ),
                    SwitchListTile.adaptive(
                      key: const ValueKey('notification-sound-switch'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Umpan balik suara lokal'),
                      value: controller.soundFeedbackEnabled,
                      onChanged: controller.setSoundFeedbackEnabled,
                    ),
                    SwitchListTile.adaptive(
                      key: const ValueKey('notification-vibration-switch'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Umpan balik getar lokal'),
                      value: controller.vibrationFeedbackEnabled,
                      onChanged: controller.setVibrationFeedbackEnabled,
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey(
                          'notification-test-feedback-button',
                        ),
                        onPressed: controller.triggerLocalNotificationFeedback,
                        icon: const Icon(
                          Icons.notifications_active_outlined,
                          size: 18,
                        ),
                        label: const Text('Uji umpan balik lokal'),
                      ),
                    ),
                    if (controller.localNotificationPreview != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        key: const ValueKey('notification-test-preview'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: c.brandTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          controller.localNotificationPreview!,
                          style: tt.bodySmall?.copyWith(color: c.primary),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      'Notifikasi latar belakang bergantung pada izin perangkat dan jaringan. Aplikasi tidak mengklaim pengiriman seketika.',
                      style: tt.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tampilan', style: tt.titleMedium),
                    const SizedBox(height: 12),
                    SegmentedButton<ThemeMode>(
                      key: const ValueKey('theme-mode-selector'),
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Terang'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Gelap'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('Sistem'),
                        ),
                      ],
                      selected: {controller.themeMode},
                      onSelectionChanged: (set) =>
                          controller.setThemeMode(set.first),
                    ),
                    const SizedBox(height: 14),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Kurangi animasi'),
                      subtitle: const Text(
                        'Hemat gerak untuk layar aksesibilitas',
                      ),
                      value: controller.reducedMotion,
                      onChanged: controller.setReducedMotion,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: controller.isBusy
                      ? null
                      : () async {
                          if (controller.pendingCount > 0) {
                            showDialog<void>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: const Text('Masih ada catatan lokal'),
                                content: Text(
                                  'Terdapat ${controller.pendingCount} catatan belum tersinkron ke server. Catatan tetap dijaga di perangkat. Lanjutkan keluar akun?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(dialogContext).pop(),
                                    child: const Text('Batal'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () async {
                                      Navigator.of(dialogContext).pop();
                                      await controller.signOut(
                                        discardPendingConfirmed: true,
                                      );
                                    },
                                    child: const Text('Keluar'),
                                  ),
                                ],
                              ),
                            );
                          } else {
                            await controller.signOut();
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.dangerText,
                    side: BorderSide(
                      color: c.dangerText.withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Text('Keluar dari akun'),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  jagaOfficialDisclaimer,
                  style: tt.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
