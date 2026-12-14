import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

enum QrRelayTab { export, scan }

typedef QrCameraScannerBuilder =
    Widget Function(
      BuildContext context,
      void Function(String rawEnvelope) onDetect,
      VoidCallback onClose,
    );

/// Full-screen wrapper for WBS 3.07 QR Export & Relay Import (`UI17`, `UI24`),
/// accessible from [SyncCenterScreen] across Coordinator/Posko/Volunteer roles.
class QrRelayScreen extends StatelessWidget {
  const QrRelayScreen({
    super.key,
    required this.controller,
    this.initialTab = QrRelayTab.export,
    this.cameraBuilder,
  });

  final AppController controller;
  final QrRelayTab initialTab;
  final QrCameraScannerBuilder? cameraBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kirim catatan lewat QR')),
      body: QrRelayPanel(
        controller: controller,
        initialTab: initialTab,
        showHeaderTitle: false,
        cameraBuilder: cameraBuilder,
      ),
    );
  }
}

/// Reusable panel embedded inside [RelawanShell] (`_QrOfflineTab`) and
/// [QrRelayScreen] for signing/exporting local events (`UI17`) and inspecting/
/// importing peer-signed JAGA2 envelopes (`UI24`).
class QrRelayPanel extends StatefulWidget {
  const QrRelayPanel({
    super.key,
    required this.controller,
    this.initialTab = QrRelayTab.export,
    this.showHeaderTitle = true,
    this.cameraBuilder,
  });

  final AppController controller;
  final QrRelayTab initialTab;
  final bool showHeaderTitle;
  final QrCameraScannerBuilder? cameraBuilder;

  @override
  State<QrRelayPanel> createState() => _QrRelayPanelState();
}

class _QrRelayPanelState extends State<QrRelayPanel> {
  late QrRelayTab _tab = widget.initialTab;
  final _manualInputCtrl = TextEditingController();
  final _qrImageKey = GlobalKey();
  String? _exportedEnvelope;
  EventLocalReceipt? _exportedReceipt;
  QrPreview? _inspectedPreview;
  bool _showCamera = false;
  String? _feedbackMessage;
  String? _errorMessage;

  @override
  void dispose() {
    _manualInputCtrl.dispose();
    super.dispose();
  }

  String _shortCode(String id) {
    final clean = id.replaceAll('-', '').toUpperCase();
    if (clean.length <= 8) return clean;
    return clean.substring(0, 8);
  }

  Future<void> _exportEvent(EventLocalReceipt receipt) async {
    final envelope = await widget.controller.exportOutboxEventQr(
      receipt.eventId,
    );
    if (!mounted) return;
    setState(() {
      if (envelope != null) {
        _errorMessage = null;
        _feedbackMessage = null;
        _exportedEnvelope = envelope;
        _exportedReceipt = receipt;
      } else {
        _errorMessage =
            widget.controller.lastError ?? 'Gagal membuat QR catatan lokal.';
      }
    });
  }

  Future<void> _inspectEnvelope(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _errorMessage = 'Tempel atau pindai kode QR estafet terlebih dahulu.';
        _feedbackMessage = null;
      });
      return;
    }
    final preview = await widget.controller.inspectRelayedQr(trimmed);
    if (!mounted) return;
    setState(() {
      _showCamera = false;
      if (preview != null) {
        _errorMessage = null;
        _feedbackMessage = null;
        _inspectedPreview = preview;
        _manualInputCtrl.clear();
        FocusManager.instance.primaryFocus?.unfocus();
      } else {
        _inspectedPreview = null;
        _errorMessage =
            widget.controller.lastError ?? 'Kode QR tidak valid atau rusak.';
      }
    });
  }

  Future<void> _shareTrainingQr() async {
    if (!widget.controller.canExportQr ||
        !(widget.controller.isDrillMode || widget.controller.isFixtureMode)) {
      return;
    }
    final boundary = _qrImageKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return;
    try {
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (!mounted ||
            bytes == null ||
            !widget.controller.canExportQr ||
            !(widget.controller.isDrillMode ||
                widget.controller.isFixtureMode)) {
          return;
        }
        await Share.shareXFiles(
          [
            XFile.fromData(
              bytes.buffer.asUint8List(),
              mimeType: 'image/png',
              name: 'jaga-qr-latihan.png',
            ),
          ],
          fileNameOverrides: const ['jaga-qr-latihan.png'],
        );
      } finally {
        image.dispose();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = 'Gambar QR belum bisa dibagikan. Coba lagi.',
        );
      }
    }
  }

  Future<void> _scanQrImage() async {
    if (!widget.controller.canImportQr) return;
    final scanner = MobileScannerController(autoStart: false);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (!mounted || file == null) return;
      final capture = await scanner.analyzeImage(
        file.path,
        formats: const [BarcodeFormat.qrCode],
      );
      final value = capture?.barcodes
          .map((barcode) => barcode.rawValue)
          .nonNulls
          .firstOrNull;
      if (!mounted) return;
      if (value == null) {
        setState(
          () => _errorMessage =
              'Gambar ini tidak memuat kode QR yang bisa dibaca.',
        );
        return;
      }
      await _inspectEnvelope(value);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Gambar belum bisa dibuka. Coba pilih gambar lain.',
        );
      }
    } finally {
      await scanner.dispose();
    }
  }

  Future<void> _importPreview(QrPreview preview) async {
    final receipt = await widget.controller.importRelayedQr(preview);
    if (!mounted) return;
    setState(() {
      if (receipt != null) {
        _errorMessage = null;
        _inspectedPreview = null;
        _manualInputCtrl.clear();
        _feedbackMessage = receipt.wasDuplicate
            ? 'Catatan ini sudah tersimpan di perangkat Anda.'
            : 'Catatan tersimpan di HP. Kirim saat tersambung kembali.';
      } else {
        _errorMessage =
            widget.controller.lastError ??
            'Catatan QR tidak dapat diimpor di perangkat ini.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = context.jaga;
        final tt = Theme.of(context).textTheme;
        final controller = widget.controller;
        final exportables = controller.exportableOutboxReceipts;

        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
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
              if (widget.showHeaderTitle) ...[
                Text('Kirim catatan lewat QR', style: tt.headlineMedium),
                const SizedBox(height: 4),
              ],
              Text(
                'Teruskan catatan antarperangkat saat jaringan terputus tanpa membocorkan data pribadi warga.',
                style: tt.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    key: const ValueKey('qr-tab-export'),
                    label: const Text('Ekspor QR'),
                    selected: _tab == QrRelayTab.export,
                    onSelected: (_) => setState(() {
                      _tab = QrRelayTab.export;
                      _showCamera = false;
                    }),
                  ),
                  ChoiceChip(
                    key: const ValueKey('qr-tab-scan'),
                    label: const Text('Pindai QR'),
                    selected: _tab == QrRelayTab.scan,
                    onSelected: (_) => setState(() {
                      _tab = QrRelayTab.scan;
                    }),
                  ),
                ],
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('qr-error-banner'),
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
              ],
              if (_feedbackMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('qr-feedback-banner'),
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
                    label: _feedbackMessage!,
                    color: c.successText,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_tab == QrRelayTab.export)
                ..._buildExportTab(context, controller, exportables)
              else
                ..._buildScanTab(context, controller),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildExportTab(
    BuildContext context,
    AppController controller,
    List<EventLocalReceipt> exportables,
  ) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.warningTint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.warningText.withValues(alpha: 0.4)),
        ),
        child: JagaStatusDot(
          label:
              'Ekspor tidak menghapus antrean lokal dan belum menandai data diterima server.',
          color: c.warningText,
        ),
      ),
      if (controller.canExportQr &&
          _exportedEnvelope != null &&
          _exportedReceipt != null) ...[
        const SizedBox(height: 14),
        JagaSectionCard(
          key: const ValueKey('qr-export-card'),
          child: Column(
            children: [
              // High-contrast white quiet zone ensures scanability in both light and dark modes.
              RepaintBoundary(
                key: _qrImageKey,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.borderControl),
                  ),
                  child: QrImageView(
                    data: _exportedEnvelope!,
                    version: QrVersions.auto,
                    size: 216,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                localEventTypeLabel(_exportedReceipt!.type),
                style: tt.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                'Dicatat ${formatUtcTimestamp(_exportedReceipt!.savedAtUtc)}',
                style: tt.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              JagaStatusDot(label: 'Belum diterima JAGA', color: c.warningText),
              const SizedBox(height: 6),
              Text(
                'Tunjukkan kode ini ke petugas yang akan membawa catatan ke tempat bersinyal.',
                style: tt.bodySmall,
              ),
              const SizedBox(height: 12),
              if (controller.isDrillMode || controller.isFixtureMode)
                TextButton.icon(
                  onPressed: _shareTrainingQr,
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Bagikan gambar QR latihan'),
                ),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const ValueKey('qr-export-close-button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => setState(() {
                    _exportedEnvelope = null;
                    _exportedReceipt = null;
                  }),
                  child: const Text('Tutup kode QR'),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      Text(
        'Catatan yang bisa dibawa (${exportables.length})',
        style: tt.titleMedium,
      ),
      const SizedBox(height: 8),
      if (!controller.canExportQr)
        JagaSectionCard(
          key: const ValueKey('qr-export-disabled-card'),
          child: Text(
            'Akun ini belum bisa menampilkan kode QR catatan.',
            style: tt.bodyMedium,
          ),
        )
      else if (exportables.isEmpty)
        JagaSectionCard(
          key: const ValueKey('qr-export-empty-card'),
          child: Text(
            'Belum ada catatan lokal yang menunggu dikirim untuk dibuatkan kode QR.',
            style: tt.bodyMedium,
          ),
        )
      else
        for (final receipt in exportables) ...[
          JagaSectionCard(
            key: ValueKey('qr-export-item-${receipt.eventId}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JagaStatusDot(
                  label: outboxStatusLabel(receipt.status),
                  color: receipt.status == OutboxStatus.pending
                      ? c.warningText
                      : c.infoText,
                ),
                const SizedBox(height: 6),
                Text(localEventTypeLabel(receipt.type), style: tt.titleMedium),
                const SizedBox(height: 2),
                Text(
                  'Dicatat ${formatUtcTimestamp(receipt.savedAtUtc)}',
                  style: tt.bodySmall,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: ValueKey('qr-export-button-${receipt.eventId}'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: controller.isBusy
                        ? null
                        : () => _exportEvent(receipt),
                    icon: const Icon(Icons.qr_code_2, size: 18),
                    label: const Text('Tampilkan QR'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
    ];
  }

  List<Widget> _buildScanTab(BuildContext context, AppController controller) {
    final tt = Theme.of(context).textTheme;
    if (!controller.canImportQr) {
      return [
        JagaSectionCard(
          key: const ValueKey('qr-scan-forbidden-card'),
          child: Text(
            'Pemindaian dan penerimaan estafet QR hanya tersedia untuk Petugas Posko dan Koordinator dengan akses aktif.',
            style: tt.bodyMedium,
          ),
        ),
      ];
    }

    return [
      JagaSectionCard(
        key: const ValueKey('qr-camera-rationale-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pindai kode dari petugas lain', style: tt.titleMedium),
            const SizedBox(height: 6),
            Text(
              'Kamera dipakai hanya untuk memindai kode QR estafet dari petugas lain. Tidak ada foto atau video yang disimpan.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_showCamera) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: 240,
                  width: double.infinity,
                  child: widget.cameraBuilder != null
                      ? widget.cameraBuilder!(
                          context,
                          (raw) => _inspectEnvelope(raw),
                          () => setState(() => _showCamera = false),
                        )
                      : _DefaultMobileScannerBox(
                          onDetect: (raw) => _inspectEnvelope(raw),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const ValueKey('qr-camera-close-button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => setState(() => _showCamera = false),
                  child: const Text('Tutup kamera pemindai'),
                ),
              ),
            ] else
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const ValueKey('qr-open-camera-button'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => setState(() => _showCamera = true),
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  label: const Text('Buka pemindai kamera'),
                ),
              ),
            if (controller.isDrillMode || controller.isFixtureMode) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('qr-pick-training-image-button'),
                  onPressed: _scanQrImage,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Pilih gambar QR latihan'),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      JagaSectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pemeriksaan Manual Kode Estafet', style: tt.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Jika kamera bermasalah, tempel teks kode estafet yang diterima untuk diperiksa tanda tangannya.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('qr-manual-input-field'),
              controller: _manualInputCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Kode QR estafet',
                hintText: 'Tempel kode estafet terverifikasi',
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                key: const ValueKey('qr-inspect-button'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: controller.isBusy
                    ? null
                    : () => _inspectEnvelope(_manualInputCtrl.text),
                child: const Text('Periksa tanda tangan QR'),
              ),
            ),
          ],
        ),
      ),
      if (_inspectedPreview != null) ...[
        const SizedBox(height: 14),
        _buildPreviewCard(context, controller, _inspectedPreview!),
      ],
    ];
  }

  Widget _buildPreviewCard(
    BuildContext context,
    AppController controller,
    QrPreview preview,
  ) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final verified = preview.signatureVerifiedLocally;
    return JagaSectionCard(
      key: const ValueKey('qr-preview-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JagaStatusDot(
            label: verified
                ? 'Tanda tangan perangkat terverifikasi'
                : 'Tanda tangan belum terverifikasi di perangkat ini',
            color: verified ? c.successText : c.dangerText,
          ),
          const SizedBox(height: 8),
          Text(localEventTypeLabel(preview.type), style: tt.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Kode catatan #${_shortCode(preview.eventId)} · Pengirim #${_shortCode(preview.actorId)}',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 2),
          Text(
            'Waktu tercatat: ${formatUtcTimestamp(preview.occurredAtUtc)}',
            style: tt.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Belum dikonfirmasi server (estafet antarperangkat).',
            style: tt.bodySmall?.copyWith(color: c.warningText),
          ),
          if (preview.isDuplicateLocally) ...[
            const SizedBox(height: 8),
            Text(
              'Catatan ini sudah pernah tersimpan di perangkat ini sehingga tidak akan digandakan.',
              style: tt.bodySmall?.copyWith(color: c.infoText),
            ),
          ] else if (!verified) ...[
            const SizedBox(height: 8),
            Text(
              'Perangkat pengirim tidak ditemukan di daftar tepercaya aktif, kedaluwarsa, atau tanda tangan tidak cocok.',
              style: tt.bodySmall?.copyWith(color: c.dangerText),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton(
                key: const ValueKey('qr-import-button'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed:
                    (!verified ||
                        preview.isDuplicateLocally ||
                        controller.isBusy)
                    ? null
                    : () => _importPreview(preview),
                child: const Text('Simpan catatan estafet'),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => setState(() => _inspectedPreview = null),
                child: const Text('Tutup pratinjau'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DefaultMobileScannerBox extends StatefulWidget {
  const _DefaultMobileScannerBox({required this.onDetect});

  final void Function(String raw) onDetect;

  @override
  State<_DefaultMobileScannerBox> createState() =>
      _DefaultMobileScannerBoxState();
}

class _DefaultMobileScannerBoxState extends State<_DefaultMobileScannerBox> {
  final _scannerController = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return MobileScanner(
      controller: _scannerController,
      onDetect: (capture) {
        if (_handled) return;
        for (final barcode in capture.barcodes) {
          final raw = barcode.rawValue;
          if (raw != null && raw.trim().isNotEmpty) {
            _handled = true;
            widget.onDetect(raw.trim());
            break;
          }
        }
      },
      errorBuilder: (context, error, child) {
        return ColoredBox(
          color: c.surfaceSecondary,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Kamera tidak tersedia pada perangkat ini. Gunakan pemeriksaan manual di bawah.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        );
      },
    );
  }
}
