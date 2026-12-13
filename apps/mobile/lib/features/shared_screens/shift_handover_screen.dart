import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// WBS 3.15 / UI46: Shift and lost-device handover screen.
///
/// Surfaces outgoing pending sync items and unresolved work without sharing any
/// secrets or passwords, enforces mode isolation (operational vs drill), and
/// gates incoming acknowledgement by authorized coordinator/posko roles.
class ShiftHandoverScreen extends StatefulWidget {
  const ShiftHandoverScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ShiftHandoverScreen> createState() => _ShiftHandoverScreenState();
}

class _ShiftHandoverScreenState extends State<ShiftHandoverScreen> {
  HandoverKind _kind = HandoverKind.shiftChange;
  String _incomingRole = 'Petugas Posko / Koordinator';
  final TextEditingController _siteCtrl = TextEditingController(
    text: 'Posko Balai Desa',
  );
  final TextEditingController _noteCtrl = TextEditingController();
  String? _feedback;
  bool _feedbackIsError = false;

  static const _incomingRoleOptions = <String>[
    'Petugas Posko / Koordinator',
    'Relawan Pengganti',
    'Koordinator RT',
    'Koordinator Desa',
  ];

  @override
  void dispose() {
    _siteCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitHandover() async {
    final created = await widget.controller.createHandover(
      kind: _kind,
      incomingRoleLabel: _incomingRole,
      siteOrAreaLabel: _siteCtrl.text,
      note: _noteCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      if (created != null) {
        _feedbackIsError = false;
        _noteCtrl.clear();
        _feedback = _kind == HandoverKind.lostDevice
            ? 'Laporan perangkat hilang tercatat. Sinkronkan atau estafetkan QR sebelum mencabut akses perangkat.'
            : 'Catatan serah terima tersimpan, menunggu konfirmasi penerima jaga.';
      } else {
        _feedbackIsError = true;
        _feedback =
            widget.controller.lastError ?? 'Serah terima gagal diproses.';
      }
    });
  }

  Future<void> _ackHandover(HandoverRecordView item) async {
    final updated = await widget.controller.acknowledgeHandover(item);
    if (!mounted) return;
    setState(() {
      if (updated != null) {
        _feedbackIsError = false;
        _feedback =
            'Serah terima dari ${updated.outgoingActorLabel} telah dikonfirmasi.';
      } else {
        _feedbackIsError = true;
        _feedback =
            widget.controller.lastError ??
            'Konfirmasi serah terima gagal diproses.';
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
        final handovers = controller.scopedHandovers;
        final unresolvedCount = controller.unresolvedHandoverWorkCount;

        return Scaffold(
          appBar: AppBar(title: const Text('Serah Terima Jaga & Perangkat')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 10),
              ],
              if (controller.isDrillMode) ...[
                const JagaDrillBanner(key: ValueKey('handover-drill-banner')),
                const SizedBox(height: 10),
              ],
              if (controller.isPrivateScopeLocked) ...[
                JagaPrivateScopeLockedBanner(
                  leaseStatus: controller.session.leaseStatus,
                  onReverify: () => controller.refreshBootstrap(),
                ),
                const SizedBox(height: 10),
              ],
              if (!controller.supportsHandovers) ...[
                Container(
                  key: const ValueKey('handover-unsupported-banner'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.warningTint,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: c.warningText.withValues(alpha: 0.4),
                    ),
                  ),
                  child: JagaStatusDot(
                    label:
                        'Layanan serah terima server belum tersedia pada mode live ini.',
                    color: c.warningText,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ringkasan Sebelum Berganti Jaga',
                      style: tt.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    JagaStatusDot(
                      key: const ValueKey('handover-pending-count'),
                      label:
                          'Catatan lokal menunggu terkirim: ${controller.pendingCount}',
                      color: controller.pendingCount > 0
                          ? c.warningText
                          : c.successText,
                    ),
                    const SizedBox(height: 6),
                    JagaStatusDot(
                      key: const ValueKey('handover-unresolved-count'),
                      label:
                          'Permintaan dan tugas belum selesai: $unresolvedCount',
                      color: unresolvedCount > 0
                          ? c.warningText
                          : c.successText,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Sinkronkan atau estafetkan lewat QR sebelum mencabut akses perangkat. Pemulihan catatan yang belum tersinkron dari perangkat hilang tidak dijamin.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Jangan pernah membagikan kata sandi akun atau kunci perangkat kepada petugas pengganti.',
                      style: tt.bodySmall?.copyWith(color: c.dangerText),
                    ),
                  ],
                ),
              ),
              if (controller.supportsHandovers &&
                  controller.canManageHandover) ...[
                const SizedBox(height: 16),
                JagaSectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Buat Catatan Serah Terima', style: tt.titleMedium),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final item in HandoverKind.values)
                            ChoiceChip(
                              key: ValueKey('handover-kind-${item.name}'),
                              label: Text(item.label),
                              selected: _kind == item,
                              onSelected: (_) => setState(() => _kind = item),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('handover-incoming-role'),
                        initialValue: _incomingRole,
                        decoration: const InputDecoration(
                          labelText: 'Peran penerima jaga',
                        ),
                        items: [
                          for (final role in _incomingRoleOptions)
                            DropdownMenuItem(value: role, child: Text(role)),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _incomingRole = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('handover-site-field'),
                        controller: _siteCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Lokasi posko atau wilayah',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('handover-note-field'),
                        controller: _noteCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: _kind == HandoverKind.lostDevice
                              ? 'Catatan perangkat hilang & langkah cabut akses'
                              : 'Catatan serah terima tugas dan warga',
                          hintText:
                              'Misalnya: 2 permintaan belum selesai, lanjutkan cek posko timur.',
                        ),
                      ),
                      if (_feedback != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          key: const ValueKey('handover-feedback-banner'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _feedbackIsError
                                ? c.dangerTint
                                : c.successTint,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  (_feedbackIsError
                                          ? c.dangerText
                                          : c.successText)
                                      .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            _feedback!,
                            style: tt.bodySmall?.copyWith(
                              color: _feedbackIsError
                                  ? c.dangerText
                                  : c.successText,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          key: const ValueKey('handover-submit-button'),
                          onPressed: controller.isBusy ? null : _submitHandover,
                          icon: Icon(
                            _kind == HandoverKind.lostDevice
                                ? Icons.phonelink_erase_outlined
                                : Icons.swap_horiz,
                            size: 18,
                          ),
                          label: Text(
                            controller.isBusy
                                ? 'Menyimpan...'
                                : _kind == HandoverKind.lostDevice
                                ? 'Catat perangkat hilang & cabut akses'
                                : 'Kirim catatan serah terima',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                controller.isDrillMode
                    ? 'Daftar Serah Terima (Mode Latihan)'
                    : 'Daftar Serah Terima Shift',
                style: tt.titleMedium,
              ),
              const SizedBox(height: 10),
              if (handovers.isEmpty)
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    controller.isDrillMode
                        ? 'Belum ada catatan serah terima pada mode latihan ini.'
                        : 'Belum ada catatan serah terima pada cakupan ini.',
                    style: tt.bodyMedium,
                  ),
                )
              else
                for (final item in handovers) ...[
                  JagaSectionCard(
                    key: ValueKey('handover-card-${item.id}'),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: JagaStatusDot(
                                label: item.status.label,
                                color:
                                    item.status == HandoverStatus.acknowledged
                                    ? c.successText
                                    : c.warningText,
                              ),
                            ),
                            Text(
                              formatUtcTimestamp(item.createdAtUtc),
                              style: tt.bodySmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${item.kind.label} · ${item.siteOrAreaLabel}',
                          style: tt.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Dari ${item.outgoingActorLabel} ke ${item.incomingRoleLabel}',
                          style: tt.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Pending perangkat ${item.outgoingPendingCount} · Belum selesai ${item.unresolvedCaseCount}',
                          style: tt.bodySmall,
                        ),
                        if (item.requiresDeviceRevoke) ...[
                          const SizedBox(height: 6),
                          JagaStatusDot(
                            label:
                                'Perlu pencabutan akses perangkat dan verifikasi ulang sesi',
                            color: c.dangerText,
                          ),
                        ],
                        if (item.note != null && item.note!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(item.note!, style: tt.bodyMedium),
                        ],
                        if (item.acknowledgedAtUtc != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Diterima oleh ${item.acknowledgedByLabel ?? "Petugas"} pada ${formatUtcTimestamp(item.acknowledgedAtUtc!)}',
                            style: tt.bodySmall?.copyWith(color: c.successText),
                          ),
                        ],
                        if (controller.supportsHandovers &&
                            controller.canAcknowledgeHandover &&
                            item.status == HandoverStatus.waitingAck) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                              key: ValueKey('handover-ack-${item.id}'),
                              onPressed: controller.isBusy
                                  ? null
                                  : () => _ackHandover(item),
                              child: const Text('Terima serah terima'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        );
      },
    );
  }
}
