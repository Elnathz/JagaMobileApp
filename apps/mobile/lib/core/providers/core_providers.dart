import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repository/fake_jaga_repository.dart';
import '../repository/jaga_repository.dart';

/// Root repository provider. Defaults to [FakeJagaRepository] (explicit SIMULASI)
/// until wired to Drift + Dio implementation in WBS 1.07 / 2.06.
final jagaRepositoryProvider = Provider<JagaRepository>((ref) {
  final repo = FakeJagaRepository();
  ref.onDispose(repo.dispose);
  return repo;
});

final sessionProvider = StreamProvider<SessionState>((ref) {
  return ref.watch(jagaRepositoryProvider).watchSession();
});

final publicVolcanoesProvider = StreamProvider<List<VolcanoView>>((ref) {
  return ref.watch(jagaRepositoryProvider).watchPublicVolcanoes();
});

final latestReportProvider = StreamProvider<ReportVersionView?>((ref) {
  return ref.watch(jagaRepositoryProvider).watchLatestReport();
});

final publicGuidesProvider = StreamProvider<List<GuideItemView>>((ref) {
  return ref.watch(jagaRepositoryProvider).watchPublicGuides();
});

final publicSitesProvider = StreamProvider<List<SiteView>>((ref) {
  return ref.watch(jagaRepositoryProvider).watchPublicSites();
});

final activeCycleProvider = StreamProvider<CycleView?>((ref) {
  return ref.watch(jagaRepositoryProvider).watchActiveCycle();
});

final activeOperationProvider = StreamProvider<OperationView?>((ref) {
  return ref.watch(jagaRepositoryProvider).watchActiveOperation();
});

final householdsProvider = StreamProvider<List<HouseholdView>>((ref) {
  return ref.watch(jagaRepositoryProvider).watchHouseholds();
});

final residentsProvider = StreamProvider<List<ResidentView>>((ref) {
  return ref.watch(jagaRepositoryProvider).watchResidents();
});

final tasksProvider = StreamProvider.family<List<TaskView>, TaskFilter>((
  ref,
  filter,
) {
  return ref.watch(jagaRepositoryProvider).watchTasks(filter);
});

final helpRequestsProvider = StreamProvider<List<HelpRequestView>>((ref) {
  return ref.watch(jagaRepositoryProvider).watchHelpRequests();
});

final dashboardProvider = StreamProvider<DashboardView>((ref) {
  return ref.watch(jagaRepositoryProvider).watchDashboard();
});

final syncStateProvider = StreamProvider<SyncView>((ref) {
  return ref.watch(jagaRepositoryProvider).watchSync();
});

final inboxProvider = StreamProvider<List<InboxItemView>>((ref) {
  return ref.watch(jagaRepositoryProvider).watchInbox();
});
