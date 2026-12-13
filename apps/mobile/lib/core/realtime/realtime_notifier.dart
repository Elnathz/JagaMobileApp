/// In-app reminder for an update that already arrived on the wake stream.
///
/// JAGA treats OS-level notifications as optional/P1: the P0 requirement
/// (FR16 "foreground/refresh reminder", FR30) is a foreground reminder. Wiring
/// `flutter_local_notifications` plus an Android 13 `POST_NOTIFICATIONS` gate is
/// a separate increment that needs pubspec/native coordination and physical test
/// T28, so this port keeps the default path dependency-free and never fabricates
/// a background push.
abstract interface class RealtimeNotifier {
  /// Called after a wake hint was received. Implementations must not receive or
  /// surface private payload, and must not trigger an emergency alarm.
  void notifyReceivedUpdate();
}

/// Default notifier that forwards to a callback (e.g. an in-app banner).
class InAppRealtimeNotifier implements RealtimeNotifier {
  InAppRealtimeNotifier(this._onReceived);

  final void Function() _onReceived;

  @override
  void notifyReceivedUpdate() => _onReceived();
}

/// No-op notifier for tests or environments with no reminder surface.
class NoopRealtimeNotifier implements RealtimeNotifier {
  const NoopRealtimeNotifier();

  @override
  void notifyReceivedUpdate() {}
}
