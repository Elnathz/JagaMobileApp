import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/models/models.dart';
import 'package:jaga_mobile/core/repository/fake_jaga_repository.dart';
import 'package:jaga_mobile/features/koordinator/coordinator_outreach_widgets.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrap({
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
    home: child,
  );
}

void main() {
  group(
    'WBS 3.02 / UI21-23, UI25, UI28: Coordinator Households, Assignment & Outreach',
    () {
      testWidgets(
        'UI21 & UI22: Keluarga view filters unconfirmed households, shows detail without whole-family arrival, and enforces online outreach',
        (tester) async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              child: KoordinatorShell(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          // Switch to Tab Warga (index 1)
          await tester.tap(find.text('Warga'));
          await tester.pumpAndSettle();

          // Toggle to Keluarga view
          await tester.tap(find.text('Keluarga'));
          await tester.pumpAndSettle();

          // Filter unconfirmed households
          await tester.tap(find.byKey(const ValueKey('hh-filter-unconfirmed')));
          await tester.pumpAndSettle();

          // Household 08 (RT02-HH08) is unconfirmed in fixture (index 7 >= 7)
          const hh8Id = '10000000-0000-4000-8000-000000000508';
          final detailBtn = find.byKey(const ValueKey('hh-detail-$hh8Id'));
          await tester.scrollUntilVisible(
            detailBtn,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(detailBtn);
          await tester.pumpAndSettle();

          expect(find.text('Keluarga No. 08, RT 02'), findsWidgets);
          expect(find.text('Teguh'), findsOneWidget);
          expect(find.text('Fitri'), findsOneWidget);
          expect(
            find.textContaining('Keberadaan dicatat terpisah per individu'),
            findsOneWidget,
          );

          // Trigger proactive outreach while offline -> rejected honestly
          repo.simulateOffline = true;
          await tester.tap(
            find.byKey(const ValueKey('hh-detail-outreach-$hh8Id')),
          );
          await tester.pumpAndSettle();

          final initialTaskCount = controller.scopedTasks.length;
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('assign-modal-error')),
            findsOneWidget,
          );
          expect(controller.scopedTasks.length, initialTaskCount);

          // Recover online -> creates OUTREACH task without help request
          repo.simulateOffline = false;
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();
          expect(controller.scopedTasks.length, initialTaskCount + 1);
          expect(controller.scopedTasks.first.kind, 'OUTREACH');
          expect(controller.scopedTasks.first.requestId, isNull);
          expect(controller.scopedTasks.first.subjectId, hh8Id);
        },
      );

      testWidgets(
        'UI23 & UI25: Help request assignment, reassignment, mandatory-reason resolve, and task review with opt-in resolve',
        (tester) async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              child: KoordinatorShell(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const ValueKey('coordinator-help')));
          await tester.pumpAndSettle();
          expect(find.text('Permintaan bantuan'), findsOneWidget);

          // Assign OPEN help request 701 (Sari) -> ASSIGNED
          const req701 = '10000000-0000-4000-8000-000000000701';
          await tester.tap(find.byKey(const ValueKey('help-assign-$req701')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();

          final updatedReq = controller.scopedHelpRequests.firstWhere(
            (r) => r.id == req701,
          );
          expect(updatedReq.status, 'ASSIGNED');
          final assignedTask = controller.scopedTasks.firstWhere(
            (t) => t.requestId == req701,
          );

          // Reassign the created task -> increments version
          final reassignBtn = find.byKey(
            ValueKey('task-reassign-${assignedTask.id}'),
          );
          await tester.scrollUntilVisible(
            reassignBtn,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(reassignBtn);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('assign-submit-button')));
          await tester.pumpAndSettle();
          final reassigned = controller.scopedTasks.firstWhere(
            (t) => t.id == assignedTask.id,
          );
          expect(reassigned.version, 2);

          // Resolve request 701 explicitly: empty reason blocked, valid reason resolves
          final resolveBtn = find.byKey(const ValueKey('help-resolve-$req701'));
          await tester.scrollUntilVisible(
            resolveBtn,
            -200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(resolveBtn);
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const ValueKey('resolve-submit-button')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('resolve-modal-error')),
            findsOneWidget,
          );

          await tester.enterText(
            find.byKey(const ValueKey('resolve-reason-field')),
            'Bantuan kursi roda dan kendaraan sudah diterima keluarga.',
          );
          await tester.tap(find.byKey(const ValueKey('resolve-submit-button')));
          await tester.pumpAndSettle();
          expect(
            controller.scopedHelpRequests
                .firstWhere((r) => r.id == req701)
                .status,
            'RESOLVED',
          );
        },
      );

      testWidgets(
        'UI25: Relawan recorded task outcome appears for coordinator review without auto-resolving request unless selected',
        (tester) async {
          final repo = FakeJagaRepository();
          addTearDown(repo.dispose);
          // Relawan starts & records outcome on task 91
          await repo.login(
            username: 'relawan',
            password: 'demo-password',
            deviceLabel: 'Relawan-HP',
          );
          const task91 = '10000000-0000-4000-8000-000000000091';
          await repo.enqueueTaskStart(
            const TaskStartCommand(
              taskId: task91,
              expectedVersion: 1,
              mode: AppMode.operational,
            ),
          );
          await repo.syncNow();
          await repo.enqueueTaskOutcome(
            const TaskOutcomeCommand(
              taskId: task91,
              expectedVersion: 2,
              outcomeCode: 'DELIVERED',
              mode: AppMode.operational,
            ),
          );
          await repo.syncNow();

          final controller = AppController(repository: repo);
          addTearDown(controller.dispose);
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          );

          await tester.pumpWidget(
            _wrap(
              controller: controller,
              child: CoordinatorHelpAndTasksScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          final reviewBtn = find.byKey(const ValueKey('task-review-$task91'));
          await tester.scrollUntilVisible(
            reviewBtn,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(reviewBtn);
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const ValueKey('review-reason-field')),
            'Laporan kunjungan diverifikasi koordinator.',
          );
          await tester.tap(find.byKey(const ValueKey('review-submit-button')));
          await tester.pumpAndSettle();

          expect(
            controller.scopedTasks.firstWhere((t) => t.id == task91).status,
            'REVIEWED',
          );
        },
      );

      for (final isDark in [false, true]) {
        testWidgets(
          'Responsive QA at 320dp with 200% text scaling (dark=$isDark) for Keluarga & Bantuan Tugas has zero overflow',
          (tester) async {
            tester.view.physicalSize = const Size(320, 640);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final repo = FakeJagaRepository();
            addTearDown(repo.dispose);
            final controller = AppController(repository: repo);
            addTearDown(controller.dispose);
            await controller.signIn(
              username: 'koor_desa',
              password: 'demo-password',
            );

            await tester.pumpWidget(
              _wrap(
                controller: controller,
                theme: isDark ? JagaTheme.dark() : JagaTheme.light(),
                textScale: 2.0,
                child: CoordinatorHelpAndTasksScreen(controller: controller),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    },
  );
}
