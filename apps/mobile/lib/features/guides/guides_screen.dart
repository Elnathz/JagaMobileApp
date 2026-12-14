import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

enum _GuideCategoryFilter { all, prep, ash, evacuation }

class GuidesScreen extends StatefulWidget {
  const GuidesScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<GuidesScreen> createState() => _GuidesScreenState();
}

class _GuidesScreenState extends State<GuidesScreen> {
  _GuideCategoryFilter _filter = _GuideCategoryFilter.all;
  final Set<String> _checkedBagItems = <String>{};

  static const _quickBagChecklist = <(String, String)>[
    ('water', 'Air minum 3L per orang + makanan tahan lama'),
    ('mask', 'Masker N95/KN95 & kacamata pelindung abu'),
    ('meds', 'Obat rutin 7 hari & kotak P3K keluarga'),
    ('docs', 'KTP, KK, dokumen penting dalam plastik kedap air'),
    ('power', 'Senter, powerbank penuh, peluit & uang tunai'),
  ];

  bool _matchesFilter(GuideItemView guide) {
    if (_filter == _GuideCategoryFilter.all) return true;
    final text = '${guide.title} ${guide.summary} ${guide.body}'.toLowerCase();
    return switch (_filter) {
      _GuideCategoryFilter.all => true,
      _GuideCategoryFilter.prep =>
        text.contains('tas siaga') ||
            text.contains('persiapan') ||
            text.contains('sebelum') ||
            text.contains('kesiapsiagaan'),
      _GuideCategoryFilter.ash =>
        text.contains('abu') ||
            text.contains('kesehatan') ||
            text.contains('masker'),
      _GuideCategoryFilter.evacuation =>
        text.contains('evakuasi') ||
            text.contains('lansia') ||
            text.contains('posko') ||
            text.contains('jalur'),
    };
  }

  IconData _guideIcon(GuideItemView guide) {
    final text = guide.title.toLowerCase();
    if (text.contains('tas')) return Icons.backpack_outlined;
    if (text.contains('abu')) return Icons.masks_outlined;
    if (text.contains('evakuasi') || text.contains('lansia')) {
      return Icons.elderly_outlined;
    }
    if (text.contains('posko') || text.contains('kesehatan')) {
      return Icons.medical_services_outlined;
    }
    return Icons.menu_book_outlined;
  }

  String _guideCategoryLabel(GuideItemView guide) {
    final text = guide.title.toLowerCase();
    if (text.contains('tas') || text.contains('persiapan')) {
      return 'Sebelum Kejadian';
    }
    if (text.contains('abu')) return 'Saat Hujan Abu';
    if (text.contains('evakuasi') || text.contains('posko')) {
      return 'Evakuasi & Posko';
    }
    return 'Panduan Umum';
  }

  void _openGuideDetail(BuildContext context, GuideItemView guide) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final isFixture = guide.dataMode == DataMode.fixture;
    final lines = guide.body
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          expand: false,
          builder: (context, scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: c.borderControl,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.brandTint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _guideCategoryLabel(guide),
                    style: tt.labelMedium?.copyWith(color: c.primary),
                  ),
                ),
                const SizedBox(height: 10),
                Text(guide.title, style: tt.headlineMedium),
                const SizedBox(height: 6),
                Text(
                  isFixture
                      ? 'Panduan belum diverifikasi'
                      : '${displaySourceText(guide.sourceLabel)} · Diperbarui ${formatUtcTimestamp(guide.verifiedAtUtc)}',
                  style: tt.bodySmall,
                ),
                const SizedBox(height: 6),
                if (isFixture)
                  Text(jagaOfficialDisclaimer, style: tt.bodySmall)
                else
                  JagaSourceFooter(
                    sourceText: displaySourceText(guide.sourceLabel),
                  ),
                Divider(color: c.borderHairline, height: 24),
                for (final line in lines)
                  if (line.startsWith('•') || line.startsWith('-'))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            margin: const EdgeInsets.only(top: 8, right: 12),
                            decoration: BoxDecoration(
                              color: c.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              line.substring(1).trim(),
                              style: tt.bodyLarge?.copyWith(height: 1.48),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        line,
                        style: tt.titleSmall?.copyWith(
                          color: c.textPrimary,
                          height: 1.45,
                        ),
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
    final guides = widget.controller.publicGuides;
    final filteredGuides = guides.where(_matchesFilter).toList(growable: false);
    final checkedCount = _checkedBagItems.length;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          if (widget.controller.isFixtureMode) ...[
            const JagaSimulationBanner(compact: true),
            const SizedBox(height: 12),
          ],
          Text('Panduan Kesiapsiagaan', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Langkah praktis sebelum erupsi, saat hujan abu, hingga evakuasi keluarga. Tersimpan di HP agar tetap bisa dibaca tanpa sinyal.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in const [
                  (_GuideCategoryFilter.all, 'Semua'),
                  (_GuideCategoryFilter.prep, 'Sebelum Erupsi'),
                  (_GuideCategoryFilter.ash, 'Hujan Abu & Kesehatan'),
                  (_GuideCategoryFilter.evacuation, 'Evakuasi & Posko'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(item.$2),
                      selected: _filter == item.$1,
                      onSelected: (_) => setState(() => _filter = item.$1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (filteredGuides.isEmpty)
            JagaSectionCard(
              padding: const EdgeInsets.all(16),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Belum ada panduan pada kategori ini.',
                    style: tt.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () =>
                        setState(() => _filter = _GuideCategoryFilter.all),
                    child: const Text('Tampilkan semua panduan'),
                  ),
                ],
              ),
            )
          else
            for (final guide in filteredGuides)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InkWell(
                  onTap: () => _openGuideDetail(context, guide),
                  borderRadius: BorderRadius.circular(20),
                  child: JagaSectionCard(
                    padding: const EdgeInsets.all(16),
                    radius: 20,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: c.brandTint,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(_guideIcon(guide), color: c.primary),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _guideCategoryLabel(guide),
                                style: tt.labelSmall?.copyWith(
                                  color: c.primary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(guide.title, style: tt.titleMedium),
                              const SizedBox(height: 4),
                              Text(
                                guide.summary,
                                style: tt.bodySmall?.copyWith(height: 1.4),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.chevron_right, color: c.textMuted),
                      ],
                    ),
                  ),
                ),
              ),
          const SizedBox(height: 6),
          JagaSectionCard(
            padding: const EdgeInsets.all(16),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.checklist_rounded, color: c.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cek Cepat Tas Siaga Keluarga',
                        style: tt.titleMedium,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.brandTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$checkedCount/${_quickBagChecklist.length}',
                        style: tt.labelMedium?.copyWith(color: c.primary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Centang barang yang sudah siap di rumah agar tidak tertinggal saat harus berangkat cepat.',
                  style: tt.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final item in _quickBagChecklist)
                  InkWell(
                    onTap: () => setState(() {
                      if (_checkedBagItems.contains(item.$1)) {
                        _checkedBagItems.remove(item.$1);
                      } else {
                        _checkedBagItems.add(item.$1);
                      }
                    }),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            _checkedBagItems.contains(item.$1)
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 20,
                            color: _checkedBagItems.contains(item.$1)
                                ? c.primary
                                : c.textMuted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              item.$2,
                              style: tt.bodyMedium?.copyWith(
                                decoration: _checkedBagItems.contains(item.$1)
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: _checkedBagItems.contains(item.$1)
                                    ? c.textMuted
                                    : c.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          JagaSectionCard(
            padding: const EdgeInsets.all(14),
            radius: 16,
            child: Row(
              children: [
                Icon(Icons.phone_in_talk_outlined, color: c.dangerText),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Keadaan darurat jiwa: hubungi 112 atau ikuti arahan resmi PVMBG dan BPBD.',
                    style: tt.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
