import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/qr/qr_relay_screen.dart';
import 'package:jaga_mobile/features/shared_screens/sync_and_profile_screens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

class _VerifiedQrFakeRepository extends FakeJagaRepository {
  bool nextSignatureVerified = true;
  bool nextDuplicate = false;
  int importCalls = 0;

  @override
  Future<AppResult<QrPreview>> inspectQr(String rawEnvelope) async {
    final base = await super.inspectQr(rawEnvelope);
    return switch (base) {
      AppSuccess<QrPreview>(data: final p) => AppSuccess(
        QrPreview(
          rawEnvelope: p.rawEnvelope,
          eventId: p.eventId,
          type: p.type,
          subjectId: p.subjectId,
          actorId: p.actorId,
          occurredAtUtc: p.occurredAtUtc,
          bodySha256Hex: p.bodySha256Hex,
          signatureVerifiedLocally: nextSignatureVerified,
          isDuplicateLocally: nextDuplicate,
        ),
      ),
      AppError<QrPreview>(failure: final f) => AppError(f),
    };
  }

  @override
  Future<AppResult<RelayReceipt>> importQr(QrPreview preview) async {
    importCalls++;
    return AppSuccess(
      RelayReceipt(
        eventId: preview.eventId,
        status: OutboxStatus.relayed,
        importedAtUtc: DateTime.now().toUtc(),
        wasDuplicate: preview.isDuplicateLocally,
      ),
    );
  }
}

void _usePhoneViewport(WidgetTester tester, {double width = 390}) {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _tapScrollable(WidgetTester tester, Finder finder) async {
  final scrollable = find.byType(Scrollable).first;
  for (var i = 0; i < 10 && finder.evaluate().isEmpty; i++) {
    await tester.drag(scrollable, const Offset(0, -240));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget _wrapQrScreen({
  required AppController controller,
  QrRelayTab initialTab = QrRelayTab.export,
  QrCameraScannerBuilder? cameraBuilder,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? JagaTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: QrRelayScreen(
      controller: controller,
      initialTab: initialTab,
      cameraBuilder: cameraBuilder,
    ),
  );
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('WBS 3.07 / UI17, UI24 & Outbox Receipt Stream (#23, #25)', () {
    testWidgets(
      'Issues #23 & #25: watchOutboxReceipts updates SyncCenterScreen receipts live across enqueue, syncNow, and mode switch',
      (tester) async {
        _usePhoneViewport(tester);
        final repo = FakeJagaRepository();
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);

        expect(
          await controller.signIn(
            username: 'relawan',
            password: 'demo-password',
          ),
          isTrue,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: JagaTheme.light(),
            home: SyncCenterScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // Record a local task action while offline and check immediate live receipt.
        repo.simulateOffline = true;
        final task = controller.scopedTasks.first;
        expect(await controller.startTask(task), isTrue);
        await tester.pumpAndSettle();

        expect(controller.recentReceipts, hasLength(1));
        expect(controller.recentReceipts.first.status, OutboxStatus.pending);
        expect(find.text('Menunggu terkirim'), findsOneWidget);

        // Come back online and syncNow(): watchOutboxReceipts updates receipt status to synced automatically.
        repo.simulateOffline = false;
        await tester.tap(find.byKey(const ValueKey('sync-now-button')));
        await tester.pumpAndSettle();

        expect(controller.recentReceipts.first.status, OutboxStatus.synced);
        expect(find.text('Sudah terkirim'), findsOneWidget);
        expect(controller.exportableOutboxReceipts, isEmpty);
      },
    );

    testWidgets(
      'UI17: Volunteer exports local pending event to crisp QR without clearing queue or fake server ack',
      (tester) async {
        _usePhoneViewport(tester);
        final repo = FakeJagaRepository();
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);

        expect(
          await controller.signIn(
            username: 'relawan',
            password: 'demo-password',
          ),
          isTrue,
        );
        expect(
          await controller.startTask(controller.scopedTasks.first),
          isTrue,
        );
        final pendingId = controller.exportableOutboxReceipts.first.eventId;

        await tester.pumpWidget(_wrapQrScreen(controller: controller));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Ekspor tidak menghapus antrean lokal'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(ValueKey('qr-export-button-$pendingId')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('qr-export-card')), findsOneWidget);
        expect(find.byType(QrImageView), findsOneWidget);
        expect(find.text('Belum diterima JAGA'), findsOneWidget);
        // Export must keep item pending in outbox.
        expect(controller.exportableOutboxReceipts, hasLength(1));

        // Relawan cannot import/scan relay packages (role-gated UI24).
        await tester.tap(find.byKey(const ValueKey('qr-tab-scan')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('qr-scan-forbidden-card')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'UI24: Coordinator inspects camera/manual JAGA2 QR, blocks unverified/invalid, and imports verified relay without PII',
      (tester) async {
        _usePhoneViewport(tester);
        final repo = _VerifiedQrFakeRepository();
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        addTearDown(repo.dispose);

        expect(
          await controller.signIn(
            username: 'relawan',
            password: 'demo-password',
          ),
          isTrue,
        );
        expect(
          await controller.startTask(controller.scopedTasks.first),
          isTrue,
        );
        final exportedId = controller.recentReceipts.first.eventId;
        final validEnvelope = await controller.exportOutboxEventQr(exportedId);
        expect(validEnvelope, isNotNull);

        expect(
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          ),
          isTrue,
        );

        await tester.pumpWidget(
          _wrapQrScreen(
            controller: controller,
            initialTab: QrRelayTab.scan,
            cameraBuilder: (context, onDetect, onClose) => Center(
              child: ElevatedButton(
                key: const ValueKey('mock-camera-detect-button'),
                onPressed: () => onDetect(validEnvelope!),
                child: const Text('Simulasi Deteksi'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // A saved training image must be selectable without opening a camera.
        expect(
          find.byKey(const ValueKey('qr-pick-training-image-button')),
          findsOneWidget,
        );

        // Malformed envelope produces danger error cleanly.
        await tester.enterText(
          find.byKey(const ValueKey('qr-manual-input-field')),
          'NOT_A_JAGA_CODE',
        );
        await _tapScrollable(
          tester,
          find.byKey(const ValueKey('qr-inspect-button')),
        );
        expect(find.byKey(const ValueKey('qr-error-banner')), findsOneWidget);
        expect(find.byKey(const ValueKey('qr-preview-card')), findsNothing);

        // Unverified signature disables import button cleanly.
        repo.nextSignatureVerified = false;
        await tester.enterText(
          find.byKey(const ValueKey('qr-manual-input-field')),
          validEnvelope!,
        );
        await _tapScrollable(
          tester,
          find.byKey(const ValueKey('qr-inspect-button')),
        );
        await _tapScrollable(
          tester,
          find.byKey(const ValueKey('qr-preview-card')),
        );
        expect(
          find.text('Tanda tangan belum terverifikasi di perangkat ini'),
          findsOneWidget,
        );
        final disabledImportBtn = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('qr-import-button')),
        );
        expect(disabledImportBtn.onPressed, isNull);

        // Camera scanner detection on verified QR enables import CTA cleanly.
        repo.nextSignatureVerified = true;
        final scrollable = find.byType(Scrollable).first;
        for (
          var i = 0;
          i < 6 &&
              find
                  .byKey(const ValueKey('qr-open-camera-button'))
                  .evaluate()
                  .isEmpty;
          i++
        ) {
          await tester.drag(scrollable, const Offset(0, 260));
          await tester.pumpAndSettle();
        }
        await _tapScrollable(
          tester,
          find.byKey(const ValueKey('qr-open-camera-button')),
        );
        await tester.tap(
          find.byKey(const ValueKey('mock-camera-detect-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Tanda tangan perangkat terverifikasi'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Belum dikonfirmasi server'),
          findsOneWidget,
        );
        await _tapScrollable(
          tester,
          find.byKey(const ValueKey('qr-import-button')),
        );

        expect(repo.importCalls, 1);
        expect(
          find.byKey(const ValueKey('qr-feedback-banner')),
          findsOneWidget,
        );
      },
    );

    for (final dark in [false, true]) {
      testWidgets(
        'Responsive QA at 320dp 200% text scaling for QrRelayScreen (dark=$dark) has zero overflow',
        (tester) async {
          _usePhoneViewport(tester, width: 320);
          final repo = FakeJagaRepository();
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          addTearDown(repo.dispose);

          expect(
            await controller.signIn(
              username: 'koor_desa',
              password: 'demo-password',
            ),
            isTrue,
          );
          await tester.pumpWidget(
            _wrapQrScreen(
              controller: controller,
              theme: dark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await _tapScrollable(
            tester,
            find.byKey(const ValueKey('qr-tab-scan')),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
