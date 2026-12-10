import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/data/merapi_fixture_repository.dart';
import '../../shared/widgets/jaga_widgets.dart';

class SyncCenterScreen extends StatelessWidget {
  const SyncCenterScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final queue = controller.syncQueue;
        return Scaffold(
          appBar: AppBar(title: const Text('Pusat Sinkronisasi')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    JagaStatusDot(
                      label:
                          '${controller.pendingCount} catatan tersimpan di perangkat',
                      color: controller.pendingCount > 0
                          ? c.warningText
                          : c.successText,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Catatan lokal tidak akan dihapus diam-diam dan tetap menunggu tanda terima resmi dari server.',
                      style: tt.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('Antrean catatan', style: tt.titleMedium),
              const SizedBox(height: 10),
              for (final item in queue)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: JagaSectionCard(
                    padding: const EdgeInsets.all(16),
                    radius: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            JagaStatusDot(
                              label: item.statusLabel,
                              color: item.isPending
                                  ? c.warningText
                                  : c.successText,
                            ),
                            Text(item.timestampLabel, style: tt.bodySmall),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(item.title, style: tt.titleMedium),
                        const SizedBox(height: 4),
                        Text(item.detail, style: tt.bodyMedium),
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
  const ProfileScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final session = controller.session;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
        children: [
          Text('Profil dan Akun', style: tt.headlineMedium),
          const SizedBox(height: 14),
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session?.displayName ?? 'Akses Publik',
                  style: tt.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(session?.scopeLabel ?? '', style: tt.bodyMedium),
                const SizedBox(height: 8),
                Text(
                  'ID Akun ${session?.accountId ?? "-"}. Hak akses ditentukan server dan tidak dapat diubah mandiri.',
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
                    ButtonSegment(value: ThemeMode.dark, label: Text('Gelap')),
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
                  subtitle: const Text('Hemat gerak untuk layar aksesibilitas'),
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
              onPressed: () {
                if (controller.pendingCount > 0) {
                  showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Masih ada catatan lokal'),
                      content: Text(
                        'Terdapat ${controller.pendingCount} catatan belum tersinkron ke server. Catatan tetap dijaga di perangkat. Lanjutkan keluar akun?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Batal'),
                        ),
                        ElevatedButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            controller.signOut();
                          },
                          child: const Text('Keluar'),
                        ),
                      ],
                    ),
                  );
                } else {
                  controller.signOut();
                }
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: c.dangerText,
                side: BorderSide(color: c.dangerText.withValues(alpha: 0.4)),
              ),
              child: const Text('Keluar dari akun'),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              InMemoryJagaFixtureRepository.officialDisclaimer,
              style: tt.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
