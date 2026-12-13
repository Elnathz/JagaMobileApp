import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../database/jaga_database.dart';
import '../errors/app_result.dart';
import '../maps/location_service.dart';
import '../models/models.dart';
import '../network/api_client.dart';
import '../repository/fake_jaga_repository.dart';
import '../repository/http_jaga_repository.dart';
import '../repository/jaga_repository.dart';
import '../security/device_key_store.dart';
import '../security/road_report_draft_store.dart';

final appConfigProvider = Provider<AppConfig>(
  (ref) => AppConfig.fromEnvironment(),
);

/// One-shot location service. Presentation asks for a fix on user action only;
/// the returned coordinate is transient and never persisted.
final locationServiceProvider = Provider<LocationService>(
  (ref) => LocationService(),
);

final roadReportDraftStoreProvider = Provider<RoadReportDraftStore>(
  (ref) => RoadReportDraftStore(FlutterSecureSecretStore()),
);

final jagaDatabaseProvider = Provider<JagaDatabase>((ref) {
  final db = JagaDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Picks the repository from build configuration.
///
/// Without `API_URL` the app runs on [FakeJagaRepository] and stays labelled
/// SIMULASI. With it, the public catalogue is served by the real backend and
/// every unimplemented capability fails closed instead of mixing fixture data
/// into a server-backed session.
final jagaRepositoryProvider = Provider<JagaRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  final JagaRepository repo;
  if (config.hasApi) {
    repo = HttpJagaRepository(
      client: ApiClient.forBaseUrl(
        baseUrl: config.apiBaseUrl!,
        connectTimeout: config.connectTimeout,
        receiveTimeout: config.receiveTimeout,
      ),
      database: ref.watch(jagaDatabaseProvider),
      publicCommunity: config.community,
    );
  } else {
    repo = FakeJagaRepository();
  }
  ref.onDispose(repo.dispose);
  return repo;
});

/// Pick this up from the app shell to satisfy `PasswordChangeHandler`:
///
/// ```dart
/// JagaApp(passwordChangeHandler: ref.watch(passwordChangeHandlerProvider))
/// ```
///
/// The signature is intentionally identical to the presentation typedef, so no
/// adapter is needed and the UI never talks to HTTP directly.
final passwordChangeHandlerProvider =
    Provider<
      Future<AppResult<void>> Function({
        required String currentPassword,
        required String newPassword,
      })
    >((ref) {
      final repository = ref.watch(jagaRepositoryProvider);
      return ({required String currentPassword, required String newPassword}) =>
          repository.changePassword(
            currentPassword: currentPassword,
            newPassword: newPassword,
          );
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
