import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/models/jaga_models.dart';
import '../../shared/widgets/jaga_widgets.dart';

class ReportDetailScreen extends StatelessWidget {
  const ReportDetailScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final report = controller.primaryReport;
    final canAck = controller.session?.role == JagaRole.warga;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final confirmed = controller.isInfoConfirmedLocally;
        return Scaffold(
          appBar: AppBar(title: const Text('Detail Laporan')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            report.cycleVersionLabel,
                            style: tt.labelLarge?.copyWith(color: c.primary),
                          ),
                        ),
                        Text(report.distanceLabel, style: tt.bodySmall),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(report.volcanoName, style: tt.headlineMedium),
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
                          Text('Status aktivitas resmi', style: tt.bodySmall),
                          const SizedBox(height: 4),
                          Text(report.activityLevelText, style: tt.titleMedium),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(report.summaryText, style: tt.bodyMedium),
                    const SizedBox(height: 16),
                    Text('Arahan kesiapsiagaan', style: tt.titleMedium),
                    const SizedBox(height: 10),
                    for (final rec in report.recommendations)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 7),
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: c.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(rec, style: tt.bodyMedium)),
                          ],
                        ),
                      ),
                    JagaSourceFooter(
                      sourceText: report.sourceLabel,
                      asOfText: report.asOfLabel,
                    ),
                  ],
                ),
              ),
              if (canAck) ...[
                const SizedBox(height: 16),
                JagaSectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Konfirmasi penerimaan informasi',
                        style: tt.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Penerimaan informasi bukan verifikasi keberadaan atau keselamatan. Catatan berlaku untuk Keluarga Budi Santoso pada ${report.cycleVersionLabel}.',
                        style: tt.bodyMedium,
                      ),
                      const SizedBox(height: 14),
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
                            label:
                                'Tersimpan di perangkat, belum diterima server',
                            color: c.warningText,
                          ),
                        )
                      else
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            key: const ValueKey('confirm-ack-button'),
                            onPressed: controller.isBusy
                                ? null
                                : () async {
                                    await controller
                                        .confirmInformationReceipt();
                                  },
                            child: const Text(
                              'Konfirmasi penerimaan informasi',
                            ),
                          ),
                        ),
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
