import 'dart:async';

/// Availability & registration state of the optional background push channel
/// (WBS 4.11 / Gate G18).
enum BackgroundPushStatus {
  /// Default fail-closed state while proprietary push providers are gated
  /// (`G18` / `RULEBOOK.md` Bagian II §10) or `ENABLE_BACKGROUND_PUSH=false`.
  disabledGated,
  unregistered,
  registered,
  denied,
  unavailable,
}

/// Generic wake hint delivered by an approved background push adapter.
///
/// Must never carry private household/resident payload or trigger an emergency
/// alarm; it only nudges the app to run a single-flight catch-up pull when
/// permitted.
class BackgroundPushWake {
  const BackgroundPushWake({required this.receivedAtUtc, this.hint});

  final DateTime receivedAtUtc;
  final String? hint;
}

/// Optional port for conditional background push wake notifications (WBS 4.11).
///
/// Implementations must remain fail-closed when [isEnabled] is false or when
/// `G18` committee/OSS approval is absent.
abstract interface class BackgroundPushPort {
  BackgroundPushStatus get status;
  bool get isEnabled;
  Stream<BackgroundPushWake> get wakes;

  Future<BackgroundPushStatus> registerIfAuthorized({
    required String accountId,
    required String communityId,
  });

  Future<void> unregister();

  void dispose();
}

/// Default fail-closed [BackgroundPushPort] used when `G18` is not approved or
/// `ENABLE_BACKGROUND_PUSH` is disabled. Never fabricates push delivery.
class DisabledBackgroundPushPort implements BackgroundPushPort {
  const DisabledBackgroundPushPort();

  @override
  BackgroundPushStatus get status => BackgroundPushStatus.disabledGated;

  @override
  bool get isEnabled => false;

  @override
  Stream<BackgroundPushWake> get wakes =>
      const Stream<BackgroundPushWake>.empty();

  @override
  Future<BackgroundPushStatus> registerIfAuthorized({
    required String accountId,
    required String communityId,
  }) async => BackgroundPushStatus.disabledGated;

  @override
  Future<void> unregister() async {}

  @override
  void dispose() {}
}
