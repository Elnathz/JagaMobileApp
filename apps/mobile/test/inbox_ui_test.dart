import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/errors/app_result.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/inbox/inbox_screen.dart';
import 'package:jaga_mobile/features/relawan/relawan_shell.dart';
import 'package:jaga_mobile/features/warga/warga_shell.dart';
import 'package:material_ui/material_ui.dart';

class _InboxTestRepository extends FakeJagaRepository {
  final List<AckCommand> capturedAcks = <AckCommand>[];
  final List<String> markedReadIds = <String>[];
  final _customInboxCtrl = StreamController<List<InboxItemView>>.broadcast();
  final _customSyncCtrl = StreamController<SyncView>.broadcast();
  SyncView _customSync = const SyncView(
    isSyncing: false,
    sseConnected: false,
    pendingCount: 0,
    relayedCount: 0,
    conflictCount: 0,
    rejectedCount: 0,
    reviewRequiredCount: 0,
  );
  List<InboxItemView> _customInbox = <InboxItemView>[];

  void seedInbox(List<InboxItemView> items) {
    _customInbox = items;
    if (!_customInboxCtrl.isClosed) {
      _customInboxCtrl.add(_customInbox);
    }
  }

  void setSync(SyncView sync) {
    _customSync = sync;
    if (!_customSyncCtrl.isClosed) {
      _customSyncCtrl.add(_customSync);
    }
  }

  @override
  Stream<List<InboxItemView>> watchInbox() async* {
    yield _customInbox;
    yield* _customInboxCtrl.stream;
  }

  @override
  Stream<SyncView> watchSync() async* {
    yield _customSync;
    yield* _customSyncCtrl.stream;
  }

  @override
  void dispose() {
    _customInboxCtrl.close();
    _customSyncCtrl.close();
    super.dispose();
  }

  @override
  Future<AppResult<void>> markInboxRead(String itemId) async {
    markedReadIds.add(itemId);
    _customInbox = _customInbox
        .map(
          (item) => item.id == itemId
              ? InboxItemView(
                  id: item.id,
                  kind: item.kind,
                  title: item.title,
                  body: item.body,
                  createdAtUtc: item.createdAtUtc,
                  isRead: true,
                )
              : item,
        )
        .toList(growable: false);
    return const AppSuccess<void>(null);
  }

  @override
  Future<AppResult<EventLocalReceipt>> enqueueAcknowledgement(
    AckCommand command,
  ) async {
    capturedAcks.add(command);
    return super.enqueueAcknowledgement(command);
  }
}

Widget _wrapScreen({
  required AppController controller,
  required Widget child,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? JagaTheme.light(),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => child,
    ),
  );
}

void main() {
  group('WBS 3.08 / UI31: Inbox & Realtime UI', () {
    testWidgets(
      'Warga and Relawan headers expose Inbox bell with unread badge and open InboxScreen',
      (tester) async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);
        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);

        await controller.signIn(username: 'warga', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: WargaShell(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        final wargaInboxBtn = find.byKey(const ValueKey('open-inbox-button'));
        expect(wargaInboxBtn, findsOneWidget);
        expect(controller.unreadInboxCount, 1);

        await tester.tap(wargaInboxBtn);
        await tester.pumpAndSettle();
        expect(find.byType(InboxScreen), findsOneWidget);
        // Never leak forbidden placeholder words from fixture text
        expect(find.textContaining('Simulasi'), findsNothing);
        expect(find.textContaining('simulasi'), findsNothing);

        await tester.pageBack();
        await tester.pumpAndSettle();

        await controller.signIn(username: 'relawan', password: 'demo-password');
        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: RelawanShell(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('open-inbox-button')), findsOneWidget);
      },
    );

    testWidgets(
      'Deduplicates items, translates kind labels, shows honest SSE states, and local mark-read never triggers ACK',
      (tester) async {
        final repo = _InboxTestRepository();
        addTearDown(repo.dispose);
        final now = DateTime.utc(2026, 12, 12, 5, 0);
        repo.seedInbox([
          InboxItemView(
            id: 'item-1',
            kind: 'report_version',
            title: 'Pembaruan laporan gunung api',
            body: 'Ada catatan baru dari pemantauan.',
            createdAtUtc: now,
            isRead: false,
          ),
          InboxItemView(
            id: 'item-1',
            kind: 'report_version',
            title: 'Duplikat laporan',
            body: 'Seharusnya tidak tampil ganda.',
            createdAtUtc: now,
            isRead: false,
          ),
          InboxItemView(
            id: 'item-2',
            kind: 'task',
            title: 'Tugas pendampingan baru',
            body: 'Perlu kunjungan ke keluarga RT 02.',
            createdAtUtc: now.subtract(const Duration(minutes: 15)),
            isRead: true,
          ),
        ]);
        repo.setSync(
          SyncView(
            isSyncing: false,
            sseConnected: false,
            pendingCount: 0,
            relayedCount: 0,
            conflictCount: 0,
            rejectedCount: 0,
            reviewRequiredCount: 0,
            lastServerContactUtc: now,
          ),
        );

        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        await controller.signIn(username: 'warga', password: 'demo-password');

        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: InboxScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // Honest disconnected SSE state
        expect(
          find.textContaining('Pembaruan langsung tidak tersambung'),
          findsOneWidget,
        );
        expect(find.textContaining('Kontak server terakhir'), findsOneWidget);
        expect(
          find.textContaining(
            'Membaca pesan tidak otomatis mengirim konfirmasi penerimaan informasi.',
          ),
          findsOneWidget,
        );

        // Deduplication + translated kind labels
        expect(find.text('Pembaruan laporan gunung api'), findsOneWidget);
        expect(find.text('Duplikat laporan'), findsNothing);
        expect(find.text('Pembaruan laporan'), findsOneWidget);
        expect(find.text('Tugas lapangan'), findsOneWidget);

        // Filter Belum dibaca hides read items
        await tester.tap(find.byKey(const ValueKey('inbox-filter-unread')));
        await tester.pumpAndSettle();
        expect(find.text('Pembaruan laporan gunung api'), findsOneWidget);
        expect(find.text('Tugas pendampingan baru'), findsNothing);

        // Mark read locally -> updates state, never calls enqueueAcknowledgement
        await tester.tap(find.byKey(const ValueKey('inbox-mark-read-item-1')));
        await tester.pumpAndSettle();
        expect(repo.markedReadIds, ['item-1']);
        expect(repo.capturedAcks, isEmpty);
        expect(controller.pendingCount, 0);
        expect(find.textContaining('Semua pesan sudah dibaca'), findsOneWidget);
      },
    );

    testWidgets(
      'Shows connected foreground-only state when SSE is connected and opens report detail without auto-ack',
      (tester) async {
        final repo = _InboxTestRepository();
        addTearDown(repo.dispose);
        final now = DateTime.utc(2026, 12, 12, 6, 0);
        repo.setSync(
          SyncView(
            isSyncing: false,
            sseConnected: true,
            pendingCount: 0,
            relayedCount: 0,
            conflictCount: 0,
            rejectedCount: 0,
            reviewRequiredCount: 0,
            lastServerContactUtc: now,
          ),
        );
        repo.seedInbox([
          InboxItemView(
            id: 'rep-1',
            kind: 'report_version',
            title: 'Pembaruan laporan aktivitas',
            body: 'Periksa rincian pembaruan gunung api.',
            createdAtUtc: now,
            isRead: false,
          ),
        ]);

        final controller = AppController(repository: repo);
        addTearDown(controller.dispose);
        await controller.signIn(username: 'warga', password: 'demo-password');

        await tester.pumpWidget(
          _wrapScreen(
            controller: controller,
            child: InboxScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Pembaruan langsung tersambung'),
          findsOneWidget,
        );
        expect(
          find.textContaining('hanya saat aplikasi terbuka'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('inbox-open-target-rep-1')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Konfirmasi penerimaan informasi'),
          findsWidgets,
        );
        expect(repo.capturedAcks, isEmpty);
      },
    );

    for (final isDark in [false, true]) {
      testWidgets(
        'Responsive QA at 320dp with 200% text scaling (dark=$isDark) has zero overflow',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(username: 'warga', password: 'demo-password');

          await tester.pumpWidget(
            _wrapScreen(
              controller: controller,
              theme: isDark ? JagaTheme.dark() : JagaTheme.light(),
              textScale: 2.0,
              child: InboxScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
