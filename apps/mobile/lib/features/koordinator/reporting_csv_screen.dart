import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// WBS 4.06 (`UI49`): Coordinator aggregate report export preview with `<5`
/// small-cell suppression, disclosure banner, and validated CSV roster import.
class ReportingCsvScreen extends StatefulWidget {
  const ReportingCsvScreen({
    super.key,
    required this.controller,
    this.initialTabIndex = 0,
  });

  final AppController controller;
  final int initialTabIndex;

  @override
  State<ReportingCsvScreen> createState() => _ReportingCsvScreenState();
}

class _ReportingCsvScreenState extends State<ReportingCsvScreen> {
  static const _uuid = Uuid();
  final _csvCtrl = TextEditingController();
  String? _checkedCsvText;
  String? _pendingIdempotencyKey;
  String? _localMessage;
  bool _initialLoadTriggered = false;

  @override
  void initState() {
    super.initState();
    _csvCtrl.addListener(_onCsvChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _initialLoadTriggered) return;
      _initialLoadTriggered = true;
      if (widget.controller.canManageAggregateReporting &&
          widget.controller.aggregateExport == null) {
        widget.controller.loadAggregateExport();
      }
    });
  }

  void _onCsvChanged() {
    if (_checkedCsvText != null && _csvCtrl.text != _checkedCsvText) {
      setState(() {
        _checkedCsvText = null;
        _pendingIdempotencyKey = null;
      });
      widget.controller.clearCsvPreview();
    }
  }

  @override
  void dispose() {
    _csvCtrl.removeListener(_onCsvChanged);
    _csvCtrl.dispose();
    super.dispose();
  }

  String _ageBandLabel(String raw) => switch (raw.trim().toUpperCase()) {
    'INFANT' => 'Bayi',
    'CHILD' => 'Anak',
    'ADULT' => 'Dewasa',
    'ELDERLY' => 'Lansia',
    '' => 'Belum diisi',
    _ => raw.trim(),
  };

  (String label, Color color) _rowStatusStyle(
    CsvPreviewRowStatus status,
    JagaColors c,
  ) => switch (status) {
    CsvPreviewRowStatus.valid => ('Siap disimpan', c.successText),
    CsvPreviewRowStatus.duplicateInFile => (
      'Duplikat di dalam teks CSV',
      c.warningText,
    ),
    CsvPreviewRowStatus.duplicateExisting => ('Sudah terdaftar', c.warningText),
    CsvPreviewRowStatus.invalid => ('Perlu diperbaiki', c.dangerText),
  };

  Future<void> _exportCsv() async {
    setState(() => _localMessage = null);
    final csv = await widget.controller.exportAggregateCsvText();
    if (!mounted || csv == null) return;
    final share = widget.controller.shareTextHandler;
    if (share != null) {
      await share(csv);
    }
    try {
      await Clipboard.setData(ClipboardData(text: csv));
    } catch (_) {
      // Clipboard platform channel may be unavailable in restricted hosts.
    }
    if (!mounted) return;
    setState(() {
      _localMessage =
          'Berkas CSV ringkasan wilayah sudah dibuat dan disalin ke papan klip.';
    });
  }

  Future<void> _previewCsv() async {
    setState(() => _localMessage = null);
    final text = _csvCtrl.text;
    final preview = await widget.controller.previewRosterCsv(text);
    if (!mounted || preview == null) return;
    setState(() {
      _checkedCsvText = text;
      _pendingIdempotencyKey = preview.canCommit ? _uuid.v4() : null;
    });
  }

  Future<void> _commitCsv() async {
    final text = _checkedCsvText;
    final key = _pendingIdempotencyKey;
    if (text == null || key == null) return;
    setState(() => _localMessage = null);
    final result = await widget.controller.commitRosterCsv(
      csvContent: text,
      idempotencyKey: key,
    );
    if (!mounted || result == null) return;
    setState(() {
      _checkedCsvText = null;
      _pendingIdempotencyKey = null;
      _localMessage =
          'Impor selesai: ${result.importedHouseholds} keluarga dan ${result.importedResidents} warga ditambahkan (${result.skippedDuplicates} duplikat dilewati).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final export = ctrl.aggregateExport;
        final preview = ctrl.csvPreview;
        final commit = ctrl.lastCsvCommit;

        return DefaultTabController(
          length: 2,
          initialIndex: widget.initialTabIndex.clamp(0, 1),
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Laporan & Impor Data'),
              bottom: const TabBar(
                tabs: [
                  Tab(
                    key: ValueKey('reporting-tab-export'),
                    icon: Icon(Icons.summarize_outlined),
                    text: 'Ringkasan Wilayah',
                  ),
                  Tab(
                    key: ValueKey('reporting-tab-import'),
                    icon: Icon(Icons.upload_file_outlined),
                    text: 'Impor CSV Warga',
                  ),
                ],
              ),
            ),
            body: SafeArea(
              child: ctrl.isDrillMode
                  ? ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        JagaSectionCard(
                          key: const ValueKey('reporting-drill-guard-card'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              JagaStatusDot(
                                label:
                                    'Mode latihan aktif. Bukan data operasi utama.',
                                color: c.warningText,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Laporan agregat wilayah dan impor daftar warga hanya dapat dijalankan pada mode operasi utama agar data latihan tidak tercampur dengan daftar resmi.',
                                style: tt.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : !ctrl.canManageGovernance
                  ? ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        JagaSectionCard(
                          key: const ValueKey('reporting-role-guard-card'),
                          child: Text(
                            'Hanya koordinator desa atau koordinator RT yang dapat melihat ringkasan agregat dan mengimpor daftar warga.',
                            style: tt.bodyMedium,
                          ),
                        ),
                      ],
                    )
                  : TabBarView(
                      children: [
                        _buildAggregateTab(context, c, tt, ctrl, export),
                        _buildCsvImportTab(
                          context,
                          c,
                          tt,
                          ctrl,
                          preview,
                          commit,
                        ),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAggregateTab(
    BuildContext context,
    JagaColors c,
    TextTheme tt,
    AppController ctrl,
    AggregateExportView? export,
  ) {
    final threshold = export?.suppressionThreshold ?? 5;
    final notice =
        export?.compatibilityNotice ??
        'Data agregat internal JAGA; belum terverifikasi kompatibel dengan format ekspor instansi pemerintah eksternal.';
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ctrl.lastError != null) ...[
            _NoticeBox(
              key: const ValueKey('reporting-error-banner'),
              icon: Icons.error_outline,
              text: ctrl.lastError!,
              borderColor: c.dangerText,
              backgroundColor: c.dangerTint,
              foregroundColor: c.dangerText,
            ),
            const SizedBox(height: 12),
          ],
          if (_localMessage != null) ...[
            _NoticeBox(
              key: const ValueKey('reporting-success-banner'),
              icon: Icons.check_circle_outline,
              text: _localMessage!,
              borderColor: c.successText,
              backgroundColor: c.successTint,
              foregroundColor: c.successText,
            ),
            const SizedBox(height: 12),
          ],
          _NoticeBox(
            key: const ValueKey('reporting-compatibility-notice'),
            icon: Icons.info_outline,
            text: notice,
            borderColor: c.warningText,
            backgroundColor: c.warningTint,
            foregroundColor: c.textPrimary,
          ),
          const SizedBox(height: 10),
          Text(
            'Kelompok dengan jumlah di bawah $threshold warga otomatis disembunyikan (< $threshold) untuk melindungi identitas warga.',
            style: tt.bodySmall?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('reporting-refresh-button'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: ctrl.isBusy
                    ? null
                    : () => ctrl.loadAggregateExport(),
                icon: const Icon(Icons.refresh),
                label: const Text('Muat ringkasan'),
              ),
              FilledButton.icon(
                key: const ValueKey('reporting-export-csv-button'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: ctrl.isBusy ? null : _exportCsv,
                icon: const Icon(Icons.copy_all_outlined),
                label: const Text('Ekspor & salin CSV'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (export == null)
            JagaSectionCard(
              key: const ValueKey('reporting-empty-card'),
              child: Text(
                ctrl.isBusy
                    ? 'Sedang memuat ringkasan agregat wilayah...'
                    : 'Tekan Muat ringkasan untuk melihat angka agregat per wilayah.',
                style: tt.bodyMedium,
              ),
            )
          else if (export.areas.isEmpty)
            JagaSectionCard(
              child: Text(
                'Belum ada wilayah terdaftar pada cakupan akun ini.',
                style: tt.bodyMedium,
              ),
            )
          else
            for (final area in export.areas) ...[
              JagaSectionCard(
                key: ValueKey('aggregate-area-${area.areaId}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            area.areaLabel,
                            style: tt.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (area.hasSuppressedCells) ...[
                      const SizedBox(height: 6),
                      JagaStatusDot(
                        label: 'Sebagian angka disembunyikan (< $threshold)',
                        color: c.infoText,
                      ),
                    ],
                    const SizedBox(height: 12),
                    _AggregateMetricRow(
                      label: 'Total keluarga',
                      value: '${area.totalHouseholds}',
                    ),
                    _AggregateMetricRow(
                      label: 'Total warga terdaftar',
                      value: '${area.totalResidents}',
                    ),
                    _AggregateMetricRow(
                      label: 'Warga lansia',
                      value: area.elderlyCount == null
                          ? '< $threshold (disembunyikan)'
                          : '${area.elderlyCount}',
                      suppressed: area.elderlyCount == null,
                    ),
                    _AggregateMetricRow(
                      label: 'Anak dan balita',
                      value: area.childOrInfantCount == null
                          ? '< $threshold (disembunyikan)'
                          : '${area.childOrInfantCount}',
                      suppressed: area.childOrInfantCount == null,
                    ),
                    _AggregateMetricRow(
                      label: 'Kebutuhan pendampingan aktif',
                      value: area.activeNeedsCount == null
                          ? '< $threshold (disembunyikan)'
                          : '${area.activeNeedsCount}',
                      suppressed: area.activeNeedsCount == null,
                    ),
                    _AggregateMetricRow(
                      label: 'Kebutuhan sudah diverifikasi',
                      value: area.verifiedNeedsCount == null
                          ? '< $threshold (disembunyikan)'
                          : '${area.verifiedNeedsCount}',
                      suppressed: area.verifiedNeedsCount == null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }

  Widget _buildCsvImportTab(
    BuildContext context,
    JagaColors c,
    TextTheme tt,
    AppController ctrl,
    CsvImportPreviewView? preview,
    CsvImportCommitResult? commit,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ctrl.lastError != null) ...[
            _NoticeBox(
              key: const ValueKey('csv-error-banner'),
              icon: Icons.error_outline,
              text: ctrl.lastError!,
              borderColor: c.dangerText,
              backgroundColor: c.dangerTint,
              foregroundColor: c.dangerText,
            ),
            const SizedBox(height: 12),
          ],
          if (_localMessage != null || commit != null) ...[
            _NoticeBox(
              key: const ValueKey('csv-commit-result-banner'),
              icon: Icons.check_circle_outline,
              text:
                  _localMessage ??
                  'Impor selesai: ${commit!.importedHouseholds} keluarga dan ${commit.importedResidents} warga ditambahkan.',
              borderColor: c.successText,
              backgroundColor: c.successTint,
              foregroundColor: c.successText,
            ),
            const SizedBox(height: 12),
          ],
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Format Teks CSV', style: tt.titleMedium),
                const SizedBox(height: 6),
                Text(
                  'Sertakan tepat 4 kolom pada baris pertama (area_label, household_code, display_name, age_band). Kelompok usia yang diterima: bayi, anak, dewasa, atau lansia (INFANT, CHILD, ADULT, ELDERLY). Kolom identitas pribadi sensitif atau medis tidak diperbolehkan.',
                  style: tt.bodySmall,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const ValueKey('csv-insert-header-button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: ctrl.isBusy
                      ? null
                      : () {
                          const header =
                              'area_label,household_code,display_name,age_band\n';
                          if (!_csvCtrl.text
                              .trimLeft()
                              .toLowerCase()
                              .startsWith('area_label,')) {
                            _csvCtrl.text = '$header${_csvCtrl.text}';
                          }
                        },
                  icon: const Icon(Icons.view_column_outlined, size: 18),
                  label: const Text('Sisipkan baris tajuk kolom'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('csv-import-input'),
                  controller: _csvCtrl,
                  minLines: 5,
                  maxLines: 10,
                  decoration: const InputDecoration(
                    labelText: 'Tempel teks CSV daftar warga di sini',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('csv-preview-button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: ctrl.isBusy ? null : _previewCsv,
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('Periksa CSV'),
                    ),
                    TextButton(
                      key: const ValueKey('csv-clear-button'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: ctrl.isBusy
                          ? null
                          : () {
                              _csvCtrl.clear();
                              _checkedCsvText = null;
                              _pendingIdempotencyKey = null;
                              ctrl.clearCsvPreview();
                              setState(() => _localMessage = null);
                            },
                      child: const Text('Bersihkan'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (preview != null) ...[
            const SizedBox(height: 16),
            JagaSectionCard(
              key: const ValueKey('csv-preview-summary-card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hasil Pemeriksaan CSV', style: tt.titleMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      JagaStatusDot(
                        label: 'Total baris: ${preview.totalRows}',
                        color: c.infoText,
                      ),
                      JagaStatusDot(
                        label: 'Siap disimpan: ${preview.validRows}',
                        color: preview.validRows > 0
                            ? c.successText
                            : c.warningText,
                      ),
                      if (preview.duplicateRows > 0)
                        JagaStatusDot(
                          label: 'Duplikat dilewati: ${preview.duplicateRows}',
                          color: c.warningText,
                        ),
                      if (preview.invalidRows > 0)
                        JagaStatusDot(
                          label: 'Perlu diperbaiki: ${preview.invalidRows}',
                          color: c.dangerText,
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const ValueKey('csv-commit-button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed:
                          (!ctrl.isBusy &&
                              preview.canCommit &&
                              _pendingIdempotencyKey != null)
                          ? _commitCsv
                          : null,
                      icon: const Icon(Icons.save_alt),
                      label: const Text('Simpan warga siap masuk'),
                    ),
                  ),
                  if (!preview.canCommit) ...[
                    const SizedBox(height: 8),
                    Text(
                      preview.invalidRows > 0
                          ? 'Perbaiki semua baris bermasalah sebelum menyimpan.'
                          : 'Minimal harus ada 1 baris baru yang valid untuk disimpan.',
                      style: tt.bodySmall?.copyWith(color: c.dangerText),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (final row in preview.rows) ...[
              JagaSectionCard(
                key: ValueKey('csv-row-${row.rowNumber}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Builder(
                      builder: (context) {
                        final style = _rowStatusStyle(row.status, c);
                        return JagaStatusDot(
                          label: 'Baris ${row.rowNumber} · ${style.$1}',
                          color: style.$2,
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      row.displayName.isEmpty
                          ? 'Nama warga belum terisi'
                          : row.displayName,
                      style: tt.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Wilayah: ${row.areaLabel.isEmpty ? "Belum diisi" : row.areaLabel} · Kode keluarga: ${row.householdCode.isEmpty ? "Belum diisi" : displayHouseholdCode(row.householdCode)} · Kelompok usia: ${_ageBandLabel(row.ageBand)}',
                      style: tt.bodySmall,
                    ),
                    if (row.reason != null && row.reason!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        row.reason!,
                        style: tt.bodySmall?.copyWith(
                          color: row.status == CsvPreviewRowStatus.invalid
                              ? c.dangerText
                              : c.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}

class _AggregateMetricRow extends StatelessWidget {
  const _AggregateMetricRow({
    required this.label,
    required this.value,
    this.suppressed = false,
  });

  final String label;
  final String value;
  final bool suppressed;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: Text(label, style: tt.bodyMedium)),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: tt.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: suppressed ? c.textMuted : c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeBox extends StatelessWidget {
  const _NoticeBox({
    super.key,
    required this.icon,
    required this.text,
    required this.borderColor,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String text;
  final Color borderColor;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: foregroundColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: tt.bodySmall?.copyWith(color: foregroundColor),
            ),
          ),
        ],
      ),
    );
  }
}
