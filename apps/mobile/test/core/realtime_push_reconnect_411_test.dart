import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _FakeSseTransport implements SseTransport {
  final List<StreamController<SseFrame>> connections =
      <StreamController<SseFrame>>[];

  @override
  Stream<SseFrame> connect({required String accessToken}) {
    final ctrl = StreamController<SseFrame>();
    connections.add(ctrl);
    return ctrl.stream;
  }
}

class _EnabledFakePushPort implements BackgroundPushPort {
  final _ctrl = StreamController<BackgroundPushWake>.broadcast();
  BackgroundPushStatus _status = BackgroundPushStatus.registered;

  @override
  BackgroundPushStatus get status => _status;

  @override
  bool get isEnabled => true;

  @override
  Stream<BackgroundPushWake> get wakes => _ctrl.stream;

  void emitWake([String? hint]) {
    _ctrl.add(
      BackgroundPushWake(
        receivedAtUtc: DateTime.utc(2026, 12, 13, 15, 0),
        hint: hint,
      ),
    );
  }

  @override
  Future<BackgroundPushStatus> registerIfAuthorized({
    required String accountId,
    required String communityId,
  }) async {
    _status = BackgroundPushStatus.registered;
    return _status;
  }

  @override
  Future<void> unregister() async {
    _status = BackgroundPushStatus.unregistered;
  }

  @override
  void dispose() {
    _ctrl.close();
  }
}

void main() {
  group('WBS 4.11 Conditional Background Push & Reconnect Refinement', () {
    test(
      'DisabledBackgroundPushPort and AppConfig fail closed under G18',
      () async {
        const port = DisabledBackgroundPushPort();
        expect(port.isEnabled, isFalse);
        expect(port.status, BackgroundPushStatus.disabledGated);
        expect(
          await port.registerIfAuthorized(
            accountId: 'acc-1',
            communityId: 'c-1',
          ),
          BackgroundPushStatus.disabledGated,
        );
        expect(await port.wakes.isEmpty, isTrue);

        final cfg = AppConfig.fromEnvironment();
        expect(cfg.enableBackgroundPush, isFalse);
      },
    );

    test(
      'reconnectNow() bypasses sleeping backoff when foregrounded and ignores when backgrounded/locked',
      () async {
        final transport = _FakeSseTransport();
        var pullCount = 0;
        final ctrl = RealtimeController(
          transport: transport,
          readAccessToken: () async => 'tok-1',
          refreshAfterUnauthorized: () async => 'tok-2',
          onPull: (_, _) async {
            pullCount += 1;
          },
          backoff: const <Duration>[Duration(seconds: 30)],
          jitter: () => 0.0,
        );
        addTearDown(ctrl.dispose);

        // Ignored before auth
        ctrl.reconnectNow();
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections, isEmpty);

        ctrl.setAuthenticated(true, sessionIdentity: 'acc-1');
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 1);

        // Drop first connection -> sleeps on 30s backoff
        transport.connections.first.addError(AppFailure.offline());
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 1);

        // Backgrounded -> reconnectNow must NOT open stream
        ctrl.setForeground(false);
        ctrl.reconnectNow();
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 1);

        // Foregrounded -> starts immediately, drop again -> 30s backoff,
        // reconnectNow() cancels sleeping 30s timer and opens a fresh stream immediately.
        ctrl.setForeground(true);
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 2);

        transport.connections[1].addError(AppFailure.offline());
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 2);

        ctrl.reconnectNow();
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 3);

        // 403 locks stream; reconnectNow must stay locked
        transport.connections[2].addError(AppFailure.forbidden());
        await Future<void>.delayed(Duration.zero);
        ctrl.reconnectNow();
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 3);
        expect(pullCount, 0);
      },
    );

    test(
      'Conditional BackgroundPushPort queues wake while backgrounded and pulls once on foreground resume',
      () async {
        final transport = _FakeSseTransport();
        final push = _EnabledFakePushPort();
        addTearDown(push.dispose);
        var pullCount = 0;

        final ctrl = RealtimeController(
          transport: transport,
          readAccessToken: () async => 'tok-1',
          refreshAfterUnauthorized: () async => 'tok-2',
          onPull: (_, _) async {
            pullCount += 1;
          },
          backgroundPush: push,
          initialForeground: false,
        );
        addTearDown(ctrl.dispose);

        ctrl.setAuthenticated(true, sessionIdentity: 'acc-1');
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections, isEmpty);

        // Background wake must NOT open SSE or pull in background
        push.emitWake('cycle_update');
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections, isEmpty);
        expect(pullCount, 0);

        // Foreground resume flushes one catch-up pull and opens SSE
        ctrl.setForeground(true);
        await Future<void>.delayed(Duration.zero);
        expect(transport.connections.length, 1);
        expect(pullCount, 1);
      },
    );
  });
}
