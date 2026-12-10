import 'package:material_ui/material_ui.dart';

import '../../shared/data/merapi_fixture_repository.dart';
import '../../shared/models/jaga_models.dart';

class AppController extends ChangeNotifier {
  AppController({required this.repository});

  final JagaUiFixtureSource repository;

  ThemeMode _themeMode = ThemeMode.light;
  bool _reducedMotion = false;
  bool _isDrillMode = false;
  bool _isBusy = false;
  String? _lastError;
  AppSession? _session;

  ThemeMode get themeMode => _themeMode;
  bool get reducedMotion => _reducedMotion;
  bool get isDrillMode => _isDrillMode;
  bool get isBusy => _isBusy;
  String? get lastError => _lastError;
  AppSession? get session => _session;

  VolcanoReport get primaryReport => repository.getPrimaryReport();
  List<VolcanoReport> get publicReports => repository.getPublicReports();
  List<ShelterSite> get verifiedSites => repository.getVerifiedSites();
  List<GuideItem> get offlineGuides => repository.getOfflineGuides();
  List<VolunteerTask> get volunteerTasks => repository.getVolunteerTasks();
  OperationSnapshot get operationSnapshot => repository.getOperationSnapshot();
  List<SyncQueueItem> get syncQueue => repository.getSyncQueue();
  bool get isInfoConfirmedLocally => repository.isInfoConfirmedLocally;

  int get pendingCount => syncQueue.where((item) => item.isPending).length;

  List<ResidentProfile> get scopedResidents =>
      repository.getScopedResidents(_session?.role ?? JagaRole.guest);

  void enterGuestMode() {
    _session = AppSession.guest;
    _isDrillMode = false;
    _lastError = null;
    notifyListeners();
  }

  Future<bool> signIn({
    required String accountId,
    required String password,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      _session = await repository.signIn(
        accountId: accountId,
        password: password,
      );
      return true;
    } on JagaFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Tidak dapat memproses masuk saat ini. Coba lagi nanti.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void signOut() {
    _session = null;
    _isDrillMode = false;
    _lastError = null;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    notifyListeners();
  }

  void setReducedMotion(bool enabled) {
    _reducedMotion = enabled;
    notifyListeners();
  }

  void setDrillMode(bool enabled) {
    if (_session?.role == JagaRole.koordinator) {
      _isDrillMode = enabled;
      notifyListeners();
    }
  }

  Future<bool> confirmInformationReceipt() async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await repository.confirmInformationReceipt();
      return true;
    } on JagaFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Catatan konfirmasi gagal disimpan di perangkat.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> submitAssistanceRequest({
    required String memberName,
    required String category,
    required String note,
  }) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await repository.submitAssistanceRequest(
        memberName: memberName,
        category: category,
        note: note,
      );
      return true;
    } on JagaFailure catch (failure) {
      _lastError = failure.userMessage;
      return false;
    } catch (_) {
      _lastError = 'Permintaan pendampingan gagal disimpan.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<int> recordRapidCheckIn({
    required String siteName,
    required List<String> residentIds,
  }) async {
    if (residentIds.isEmpty) return 0;
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final created = await repository.recordRapidCheckIn(
        siteName: siteName,
        residentIds: residentIds,
      );
      return created.length;
    } on JagaFailure catch (failure) {
      _lastError = failure.userMessage;
      return 0;
    } catch (_) {
      _lastError = 'Catatan kedatangan gagal disimpan.';
      return 0;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }
}
