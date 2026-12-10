import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/models/jaga_models.dart';
import '../../shared/widgets/jaga_widgets.dart';

class GuidesScreen extends StatelessWidget {
  const GuidesScreen({super.key, required this.controller});

  final AppController controller;

  void _openGuideDetail(BuildContext context, GuideItem guide) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.5,
          maxChildSize: 0.92,
          expand: false,
          builder: (context, scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
              children: [
                Text(guide.title, style: tt.headlineMedium),
                const SizedBox(height: 6),
                Text(
                  '${guide.sourceLabel}, ${guide.reviewedDate}',
                  style: tt.bodySmall,
                ),
                Divider(color: c.borderHairline, height: 24),
                for (var i = 0; i < guide.steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: c.brandTint,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: tt.labelLarge?.copyWith(color: c.primary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(guide.steps[i], style: tt.bodyLarge),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final guides = controller.offlineGuides;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
        children: [
          Text('Panduan Kesiapsiagaan', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Tersimpan di perangkat untuk dibaca kapan saja tanpa koneksi internet.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 16),
          for (final guide in guides)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InkWell(
                onTap: () => _openGuideDetail(context, guide),
                borderRadius: BorderRadius.circular(20),
                child: JagaSectionCard(
                  padding: const EdgeInsets.all(18),
                  radius: 20,
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.brandTint,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(Icons.menu_book_outlined, color: c.primary),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(guide.title, style: tt.titleMedium),
                            const SizedBox(height: 4),
                            Text(guide.subtitle, style: tt.bodySmall),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: c.textMuted),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
