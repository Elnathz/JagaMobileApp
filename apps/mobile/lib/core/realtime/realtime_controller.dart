import 'dart:async';
import 'dart:math' as math;

import '../errors/app_failure.dart';
import 'realtime_hint.dart';
import 'realtime_notifier.dart';
import 'sse_frame.dart';
import 'sse_transport.dart';

/// Owns the authenticated foreground SSE lifecycle for one account.
///
/// Behaviour is dictated by `docs/ARCHITECTURE_DEPLOYMENT.md` (Realtime),
/// `docs/TDD.md` §5/§11, PRD FR16/FR30 and DECISIONS D06:
/// - bearer token in the header only, never the URL;
/// - exactly one active stream per account, foreground-only;
/// - the server heartbeat is 20s; a stream idle for longer than
///   [heartbeatTimeout] is treated as dead and reconnected;
/// - reconnect uses a jittered backoff (1/2/4/8/16/30s cap), reset on any frame;
/// - a wake hint is generic and only triggers a single-flight pull;
/// - "connected" is announced only after the first server signal (a wake or a
///   comment heartbeat), never merely because the request was dispatched;
/// - 401 -> exactly one refresh then reconnect; 403 -> lock and stop, no retry;
/// - while the stream is down and the app is foreground, poll our own backend
///   with a 30-60s jittered interval. Never poll MAGMA per user.
///
/// The stream is a hint, not a source of truth: nothing here applies data, and
/// no payload is logged. All timing is injectable so the loop is testable
/// without real time.
class RealtimeController {
  RealtimeController({
    required SseTransport transport,
    required Future<String?> Function() readAccessToken,
    required Future<String> Function() refreshAfterUnauthorized,
    required Future<void> Function() onPull,
    RealtimeNotifier? notifier,
    void Function(bool connected)? onConnectionChanged,
    void Function()? onLocked,
    double Function()? jitter,
    Duration heartbeatTimeout = const Duration(seconds: 75),
    List<Duration> backoff = const <Duration>[
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 16),
      Duration(seconds: 30),
    ],
    Duration fallbackPollMin = const Duration(seconds: 30),
    Duration fallbackPollMax = const Duration(seconds: 60),
  }) : _transport = transport,
       _readAccessToken = readAccessToken,
       _refreshAfterUnauthorized = refreshAfterUnauthorized,
       _onPull = onPull,
       _notifier = notifier ?? const NoopRealtimeNotifier(),
       _onConnectionChanged = onConnectionChanged,
       _onLocked = onLocked,
       _jitter = jitter ?? _defaultJitter,
       _heartbeatTimeout = heartbeatTimeout,
       _backoff = backoff,
       _fallbackPollMin = fallbackPollMin,
       _fallbackPollMax = fallbackPollMax;

  final SseTransport _transport;
  final Future<String?> Function() _readAccessToken;
  final Future<String> Function() _refreshAfterUnauthorized;
  final Future<void> Function() _onPull;
  final RealtimeNotifier _notifier;
  final void Function(bool connected)? _onConnectionChanged;
  final void Function()? _onLocked;
  final double Function() _jitter;
  final Duration _heartbeatTimeout;
  final List<Duration> _backoff;
  final Duration _fallbackPollMin;
  final Duration _fallbackPollMax;

  static final math.Random _random = math.Random();

  static double _defaultJitter() => _random.nextDouble();

  StreamSubscription<SseFrame>? _subscription;
  Timer? _reconnectTimer;
  Timer? _idleTimer;
  Timer? _fallbackTimer;
  Future<void>? _pullInFlight;

  bool _foreground = true;
  bool _authenticated = false;
  bool _running = false;
  bool _connected = false;
  bool _disposed = false;
  bool _refreshedThisCycle = false;
  int _attempt = 0;

  bool get isConnected => _connected;

  /// Foreground/background switch. The wake stream only runs in the foreground.
  void setForeground(bool isForeground) {
    _foreground = isForeground;
    if (!isForeground) {
      _stopLoop();
      return;
    }
    if (_authenticated) unawaited(_startLoop());
  }

  /// Login/logout switch. Must be false once the session is cleared so a stale
  /// stream token cannot be reused.
  void setAuthenticated(bool isAuthenticated) {
    _authenticated = isAuthenticated;
    if (!isAuthenticated) {
      _stopLoop();
      return;
    }
    if (_foreground) unawaited(_startLoop());
  }

  Future<void> _startLoop() async {
    if (_disposed || _running || !_authenticated || !_foreground) return;
    _running = true;
    _attempt = 0;
    _refreshedThisCycle = false;
    _scheduleFallbackPoll();
    await _connect();
  }

  void _stopLoop() {
    _running = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    _teardownStream();
  }

  Future<void> _connect() async {
    if (_disposed || !_running || !_authenticated || !_foreground) return;
    if (_subscription != null) return;
    final String? token;
    try {
      token = await _readAccessToken();
    } on AppFailure {
      _scheduleReconnect();
      return;
    }
    if (_disposed || !_running || !_authenticated || !_foreground) return;
    if (token == null || token.isEmpty) {
      // Session not usable yet; retry rather than pretend to be connected.
      _scheduleReconnect();
      return;
    }
    final Stream<SseFrame> stream;
    try {
      stream = _transport.connect(accessToken: token);
    } on AppFailure catch (failure) {
      _handleFailure(failure);
      return;
    }
    _subscription = stream.listen(
      _onFrame,
      onError: (Object error, StackTrace _) =>
          _handleFailure(error is AppFailure ? error : AppFailure.unexpected()),
      onDone: _handleDone,
      cancelOnError: true,
    );
    // Arm the watchdog, but do NOT announce "connected" yet: the transport
    // request is async, so a slow or failing server must not look healthy
    // before its first signal. Connected is announced on the first frame.
    _resetIdleTimer();
  }

  void _onFrame(SseFrame frame) {
    // Any server signal (including a comment heartbeat) proves the stream is
    // healthy: announce connected, clear the backoff and allow one fresh refresh
    // for the next 401 cycle.
    _attempt = 0;
    _refreshedThisCycle = false;
    if (!_connected) _setConnected(true);
    _resetIdleTimer();
    // A bare heartbeat refreshes liveness only; it must not wake listeners.
    if (frame.heartbeat) return;
    final hint = RealtimeHint.fromFrame(frame);
    if (hint == null) return;
    _notifier.notifyReceivedUpdate();
    unawaited(_pullSingleFlight());
  }

  void _handleDone() {
    _teardownStream();
    _scheduleReconnect();
  }

  void _handleFailure(AppFailure failure) {
    _teardownStream();
    if (failure.kind == AppFailureKind.forbidden) {
      // 403: scope revoked or refused. Lock and stop; do not retry.
      _lockAndStop();
    } else if (failure.kind == AppFailureKind.unauthorized) {
      // 401: one refresh attempt, then reconnect.
      unawaited(_recoverUnauthorized());
    } else {
      // Transient transport failure (offline/timeout/429/5xx/malformed):
      // bounded jittered backoff.
      _scheduleReconnect();
    }
  }

  Future<void> _recoverUnauthorized() async {
    if (_refreshedThisCycle) {
      // Already refreshed once this cycle and still unauthorized: lock.
      _lockAndStop();
      return;
    }
    _refreshedThisCycle = true;
    try {
      await _refreshAfterUnauthorized();
    } on AppFailure {
      _lockAndStop();
      return;
    } catch (_) {
      _lockAndStop();
      return;
    }
    _scheduleReconnect(delay: Duration.zero);
  }

  void _lockAndStop() {
    _stopLoop();
    _onLocked?.call();
  }

  void _teardownStream() {
    _subscription?.cancel();
    _subscription = null;
    _idleTimer?.cancel();
    _idleTimer = null;
    _setConnected(false);
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_heartbeatTimeout, () {
      // No frame (heartbeat counts) inside the window: treat the stream as dead.
      _teardownStream();
      _scheduleReconnect();
    });
  }

  void _scheduleReconnect({Duration? delay}) {
    if (_disposed || !_running) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay ?? _nextBackoff(), () {
      _reconnectTimer = null;
      unawaited(_connect());
    });
  }

  Duration _nextBackoff() {
    final index = math.min(_attempt, _backoff.length - 1);
    final base = _backoff[index];
    _attempt += 1;
    // Jitter keeps reconnects from synchronising; the factor stays <= 1 so the
    // configured value is a hard cap.
    final factor = 0.5 + 0.5 * _jitter().clamp(0.0, 1.0);
    return Duration(milliseconds: (base.inMilliseconds * factor).round());
  }

  void _scheduleFallbackPoll() {
    _fallbackTimer?.cancel();
    if (_disposed || !_running || _connected) return;
    final span = (_fallbackPollMax - _fallbackPollMin).inMilliseconds;
    final waitMs =
        _fallbackPollMin.inMilliseconds +
        (span * _jitter().clamp(0.0, 1.0)).round();
    _fallbackTimer = Timer(Duration(milliseconds: waitMs), () {
      _fallbackTimer = null;
      if (!_connected && _running) unawaited(_pullSingleFlight());
      _scheduleFallbackPoll();
    });
  }

  Future<void> _pullSingleFlight() {
    final existing = _pullInFlight;
    if (existing != null) return existing;
    late final Future<void> attempt;
    attempt = _onPull().whenComplete(() {
      if (identical(_pullInFlight, attempt)) _pullInFlight = null;
    });
    _pullInFlight = attempt;
    return attempt;
  }

  void _setConnected(bool connected) {
    if (_connected == connected) return;
    _connected = connected;
    if (connected) {
      _fallbackTimer?.cancel();
      _fallbackTimer = null;
    } else {
      _scheduleFallbackPoll();
    }
    _onConnectionChanged?.call(connected);
  }

  Future<void> dispose() async {
    _disposed = true;
    _stopLoop();
    await _subscription?.cancel();
    _subscription = null;
  }
}
