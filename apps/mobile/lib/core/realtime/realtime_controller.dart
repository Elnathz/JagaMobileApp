import 'dart:async';
import 'dart:math' as math;

import '../errors/app_failure.dart';
import 'background_push_port.dart';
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
/// - a wake hint is generic and triggers a single-flight pull; hints that arrive
///   during a pull cause one trailing pull so the last wake is not lost;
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
    required Future<void> Function(int generation, bool Function() isCurrent)
    onPull,
    RealtimeNotifier? notifier,
    BackgroundPushPort? backgroundPush,
    void Function(bool connected)? onConnectionChanged,
    void Function()? onLocked,
    void Function(Object error, StackTrace stackTrace)? onPullError,
    bool initialForeground = true,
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
       _backgroundPush = backgroundPush ?? const DisabledBackgroundPushPort(),
       _onConnectionChanged = onConnectionChanged,
       _onLocked = onLocked,
       _onPullError = onPullError,
       _foreground = initialForeground,
       _jitter = jitter ?? _defaultJitter,
       _heartbeatTimeout = heartbeatTimeout,
       _backoff = backoff,
       _fallbackPollMin = fallbackPollMin,
       _fallbackPollMax = fallbackPollMax {
    if (_backgroundPush.isEnabled) {
      _pushSub = _backgroundPush.wakes.listen(_onBackgroundWake);
    }
  }

  final SseTransport _transport;
  final Future<String?> Function() _readAccessToken;
  final Future<String> Function() _refreshAfterUnauthorized;
  final Future<void> Function(int generation, bool Function() isCurrent)
  _onPull;
  final RealtimeNotifier _notifier;
  final BackgroundPushPort _backgroundPush;
  final void Function(bool connected)? _onConnectionChanged;
  final void Function()? _onLocked;
  final void Function(Object error, StackTrace stackTrace)? _onPullError;
  final double Function() _jitter;
  final Duration _heartbeatTimeout;
  final List<Duration> _backoff;
  final Duration _fallbackPollMin;
  final Duration _fallbackPollMax;

  static final math.Random _random = math.Random();

  static double _defaultJitter() => _random.nextDouble();

  StreamSubscription<SseFrame>? _subscription;
  StreamSubscription<BackgroundPushWake>? _pushSub;
  Timer? _reconnectTimer;
  Timer? _idleTimer;
  Timer? _fallbackTimer;
  final Map<int, Future<void>> _pullsInFlight = <int, Future<void>>{};
  final Set<int> _pullPending = <int>{};
  Future<void> _cancelInFlight = Future<void>.value();
  bool _cancellationFailed = false;
  bool _pendingBackgroundWake = false;

  bool _foreground;
  bool _authenticated = false;
  bool _running = false;
  bool _connected = false;
  bool _disposed = false;
  bool _locked = false;
  bool _refreshedThisCycle = false;
  bool _hasSessionIdentity = false;
  Object? _sessionIdentity;
  int _lifecycleGeneration = 0;
  int _connectionSequence = 0;
  int? _activeConnection;
  int _attempt = 0;

  bool get isConnected => _connected;

  bool _isCurrent(int generation) =>
      !_disposed &&
      _running &&
      _authenticated &&
      _foreground &&
      !_locked &&
      generation == _lifecycleGeneration;

  /// Foreground/background switch. The wake stream only runs in the foreground.
  void setForeground(bool isForeground) {
    if (_foreground == isForeground) return;
    _foreground = isForeground;
    _invalidateLifecycle();
    if (isForeground && _authenticated) {
      final flushBackgroundWake = _pendingBackgroundWake;
      _pendingBackgroundWake = false;
      final generation = _lifecycleGeneration;
      unawaited(_startLoop());
      if (flushBackgroundWake && _isCurrent(generation)) {
        unawaited(_pullSingleFlight(generation));
      }
    }
  }

  /// Cancels any sleeping reconnect backoff timer and reconnects immediately
  /// when authenticated, in foreground, and not scope-locked (WBS 4.11).
  void reconnectNow() {
    if (_disposed || !_authenticated || !_foreground || _locked) return;
    if (_activeConnection != null && _connected) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _attempt = 0;
    if (!_running) {
      unawaited(_startLoop());
      return;
    }
    if (_activeConnection == null) {
      unawaited(_connect(_lifecycleGeneration));
    }
  }

  void _onBackgroundWake(BackgroundPushWake _) {
    if (_disposed || !_authenticated || _locked || !_backgroundPush.isEnabled) {
      return;
    }
    if (_foreground && _isCurrent(_lifecycleGeneration)) {
      _notifier.notifyReceivedUpdate();
      unawaited(_pullSingleFlight(_lifecycleGeneration));
    } else {
      // Never open SSE or run private foreground pulls in background; record
      // one wake so foreground resume triggers a single-flight catch-up pull.
      _pendingBackgroundWake = true;
    }
  }

  /// Login/logout switch. A repository-provided identity distinguishes two
  /// authenticated sessions even when logout and login overlap async work.
  void setAuthenticated(bool isAuthenticated, {Object? sessionIdentity}) {
    final identityChanged =
        isAuthenticated &&
        sessionIdentity != null &&
        (!_hasSessionIdentity || _sessionIdentity != sessionIdentity);
    if (_authenticated == isAuthenticated && !identityChanged) return;

    _authenticated = isAuthenticated;
    if (isAuthenticated) {
      if (sessionIdentity != null) {
        _sessionIdentity = sessionIdentity;
        _hasSessionIdentity = true;
      }
      _locked = false;
    } else {
      _sessionIdentity = null;
      _hasSessionIdentity = false;
      _locked = false;
      _pendingBackgroundWake = false;
    }

    _invalidateLifecycle();
    if (isAuthenticated && _foreground) unawaited(_startLoop());
  }

  void _invalidateLifecycle() {
    _lifecycleGeneration++;
    _stopLoop();
  }

  Future<void> _startLoop() async {
    if (_disposed || _running || !_authenticated || !_foreground || _locked) {
      return;
    }
    _running = true;
    _attempt = 0;
    _refreshedThisCycle = false;
    final generation = _lifecycleGeneration;
    _scheduleFallbackPoll(generation);
    await _connect(generation);
  }

  void _stopLoop() {
    _running = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    _teardownStream();
  }

  Future<void> _connect(int generation) async {
    if (!_isCurrent(generation) || _activeConnection != null) return;
    try {
      await _cancelInFlight;
    } catch (_) {
      // An uncertain cancellation is fail-closed: do not open a second stream.
      return;
    }
    if (_cancellationFailed ||
        !_isCurrent(generation) ||
        _activeConnection != null) {
      return;
    }

    final String? token;
    try {
      token = await _readAccessToken();
    } on AppFailure {
      if (_isCurrent(generation)) _scheduleReconnect(generation: generation);
      return;
    }
    if (!_isCurrent(generation)) return;
    if (token == null || token.isEmpty) {
      // Session not usable yet; retry rather than pretend to be connected.
      _scheduleReconnect(generation: generation);
      return;
    }

    final Stream<SseFrame> stream;
    try {
      stream = _transport.connect(accessToken: token);
    } on AppFailure catch (failure) {
      _handleFailure(failure, generation, null);
      return;
    }

    final connection = ++_connectionSequence;
    _activeConnection = connection;
    _subscription = stream.listen(
      (frame) => _onFrame(frame, generation, connection),
      onError: (Object error, StackTrace _) => _handleFailure(
        error is AppFailure ? error : AppFailure.unexpected(),
        generation,
        connection,
      ),
      onDone: () => _handleDone(generation, connection),
      cancelOnError: true,
    );
    // Arm the watchdog, but do NOT announce "connected" yet: the transport
    // request is async, so a slow or failing server must not look healthy
    // before its first signal. Connected is announced on the first frame.
    _resetIdleTimer(generation, connection);
  }

  void _onFrame(SseFrame frame, int generation, int connection) {
    if (!_isCurrent(generation) || _activeConnection != connection) return;
    // Any server signal (including a comment heartbeat) proves the stream is
    // healthy: announce connected, clear the backoff and allow one fresh refresh
    // for the next 401 cycle.
    _attempt = 0;
    _refreshedThisCycle = false;
    if (!_connected) _setConnected(true);
    _resetIdleTimer(generation, connection);
    // A bare heartbeat refreshes liveness only; it must not wake listeners.
    if (frame.heartbeat) return;
    final hint = RealtimeHint.fromFrame(frame);
    if (hint == null) return;
    _notifier.notifyReceivedUpdate();
    unawaited(_pullSingleFlight(generation));
  }

  void _handleDone(int generation, int connection) {
    if (!_isCurrent(generation) || _activeConnection != connection) return;
    _teardownStream(connection);
    _scheduleReconnect(generation: generation);
  }

  void _handleFailure(AppFailure failure, int generation, int? connection) {
    if (!_isCurrent(generation)) return;
    if (connection != null && _activeConnection != connection) return;
    _teardownStream(connection);
    if (failure.kind == AppFailureKind.forbidden) {
      // 403: scope revoked or refused. Lock and stop; do not retry.
      _lockAndStop(generation);
    } else if (failure.kind == AppFailureKind.unauthorized) {
      // 401: one refresh attempt, then reconnect.
      unawaited(_recoverUnauthorized(generation));
    } else {
      // Transient transport failure (offline/timeout/429/5xx/malformed):
      // bounded jittered backoff.
      _scheduleReconnect(generation: generation);
    }
  }

  Future<void> _recoverUnauthorized(int generation) async {
    if (!_isCurrent(generation)) return;
    if (_refreshedThisCycle) {
      // Already refreshed once this cycle and still unauthorized: lock.
      _lockAndStop(generation);
      return;
    }
    _refreshedThisCycle = true;
    try {
      await _refreshAfterUnauthorized();
    } on AppFailure {
      if (_isCurrent(generation)) _lockAndStop(generation);
      return;
    } catch (_) {
      if (_isCurrent(generation)) _lockAndStop(generation);
      return;
    }
    if (_isCurrent(generation)) {
      _scheduleReconnect(delay: Duration.zero, generation: generation);
    }
  }

  void _lockAndStop(int generation) {
    if (!_isCurrent(generation)) return;
    _locked = true;
    _invalidateLifecycle();
    _onLocked?.call();
  }

  void _teardownStream([int? connection]) {
    if (connection != null && _activeConnection != connection) return;
    _activeConnection = null;
    final subscription = _subscription;
    _subscription = null;
    _idleTimer?.cancel();
    _idleTimer = null;
    if (subscription != null) {
      _cancelInFlight = _cancelInFlight.then((_) async {
        try {
          await subscription.cancel();
        } catch (_) {
          _cancellationFailed = true;
        }
      });
    }
    _setConnected(false);
  }

  void _resetIdleTimer(int generation, int connection) {
    _idleTimer?.cancel();
    _idleTimer = Timer(_heartbeatTimeout, () {
      // No frame (heartbeat counts) inside the window: treat the stream as dead.
      if (!_isCurrent(generation) || _activeConnection != connection) return;
      _teardownStream(connection);
      _scheduleReconnect(generation: generation);
    });
  }

  void _scheduleReconnect({Duration? delay, required int generation}) {
    if (!_isCurrent(generation)) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay ?? _nextBackoff(), () {
      _reconnectTimer = null;
      if (_isCurrent(generation)) unawaited(_connect(generation));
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

  void _scheduleFallbackPoll(int generation) {
    _fallbackTimer?.cancel();
    if (!_isCurrent(generation) || _connected) return;
    final span = (_fallbackPollMax - _fallbackPollMin).inMilliseconds;
    final waitMs =
        _fallbackPollMin.inMilliseconds +
        (span * _jitter().clamp(0.0, 1.0)).round();
    _fallbackTimer = Timer(Duration(milliseconds: waitMs), () {
      _fallbackTimer = null;
      if (!_isCurrent(generation)) return;
      if (!_connected) unawaited(_pullSingleFlight(generation));
      _scheduleFallbackPoll(generation);
    });
  }

  Future<void> _pullSingleFlight(int generation) {
    if (!_isCurrent(generation)) return Future<void>.value();
    final existing = _pullsInFlight[generation];
    if (existing != null) {
      _pullPending.add(generation);
      return existing;
    }

    late final Future<void> attempt;
    attempt = _drainPulls(generation).whenComplete(() {
      if (!identical(_pullsInFlight[generation], attempt)) return;
      _pullsInFlight.remove(generation);
      // A hint can arrive after the drain's last check but before this future
      // clears its slot. Start one more pull instead of dropping that wake.
      if (_pullPending.remove(generation) && _isCurrent(generation)) {
        unawaited(_pullSingleFlight(generation));
      }
    });
    _pullsInFlight[generation] = attempt;
    return attempt;
  }

  Future<void> _drainPulls(int generation) async {
    do {
      _pullPending.remove(generation);
      if (!_isCurrent(generation)) return;
      try {
        await _onPull(generation, () => _isCurrent(generation));
      } catch (error, stackTrace) {
        // Pull failures must never escape unawaited wakes/fallback timers or
        // stop trailing wake drains; repository guards report sync errors.
        _onPullError?.call(error, stackTrace);
      }
    } while (_pullPending.remove(generation) && _isCurrent(generation));
  }

  void _setConnected(bool connected) {
    if (_connected == connected) return;
    _connected = connected;
    if (connected) {
      _fallbackTimer?.cancel();
      _fallbackTimer = null;
    } else if (_running) {
      _scheduleFallbackPoll(_lifecycleGeneration);
    }
    _onConnectionChanged?.call(connected);
  }

  Future<void> dispose() async {
    _disposed = true;
    _lifecycleGeneration++;
    _stopLoop();
    await _pushSub?.cancel();
    _pushSub = null;
    await _cancelInFlight;
  }
}
