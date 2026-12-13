import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/realtime/realtime_hint.dart';
import 'package:jaga_mobile/core/realtime/sse_frame.dart';

void main() {
  group('SseFrameParser', () {
    test('parses a single invalidate frame', () {
      final parser = SseFrameParser();
      final frames = parser.add(
        'event: invalidate\ndata: {"kind":"changes_available"}\n\n',
      );
      expect(frames, hasLength(1));
      expect(frames.single.event, 'invalidate');
      expect(frames.single.data, '{"kind":"changes_available"}');
    });

    test('joins multi-line data with a newline', () {
      final parser = SseFrameParser();
      final frames = parser.add('data: line1\ndata: line2\n\n');
      expect(frames.single.data, 'line1\nline2');
      expect(frames.single.event, isNull);
    });

    test('comment/heartbeat blocks surface a heartbeat frame', () {
      final parser = SseFrameParser();
      final colon = parser.add(':\n\n');
      expect(colon, hasLength(1));
      expect(colon.single.heartbeat, isTrue);
      expect(colon.single.isEmpty, isFalse);
      final keepAlive = parser.add(': keep-alive\n\n');
      expect(keepAlive, hasLength(1));
      expect(keepAlive.single.heartbeat, isTrue);
    });

    test('a truly blank block is dropped', () {
      final parser = SseFrameParser();
      expect(parser.add('\n\n'), isEmpty);
    });

    test('keeps a partial block buffered across chunks', () {
      final parser = SseFrameParser();
      expect(parser.add('event: invalidate\ndata: {"kind":'), isEmpty);
      final frames = parser.add('"changes_available"}\n\n');
      expect(frames.single.event, 'invalidate');
      expect(frames.single.data, '{"kind":"changes_available"}');
    });

    test('handles CRLF delimiters', () {
      final parser = SseFrameParser();
      final frames = parser.add(
        'event: invalidate\r\ndata: {"kind":"changes_available"}\r\n\r\n',
      );
      expect(frames.single.event, 'invalidate');
      expect(frames.single.data, '{"kind":"changes_available"}');
    });

    test('strips exactly one leading space after the colon', () {
      final parser = SseFrameParser();
      final frames = parser.add('event:  two-spaces\n\n');
      expect(frames.single.event, ' two-spaces');
    });

    test('ignores unknown fields and retry hints', () {
      final parser = SseFrameParser();
      final frames = parser.add(
        'retry: 5000\nfoo: bar\nevent: invalidate\ndata: x\n\n',
      );
      expect(frames.single.event, 'invalidate');
      expect(frames.single.data, 'x');
    });
  });

  group('RealtimeHint', () {
    test('recognises changes_available', () {
      final hint = RealtimeHint.fromFrame(
        const SseFrame(
          event: 'invalidate',
          data: '{"kind":"changes_available"}',
        ),
      );
      expect(hint?.kind, RealtimeHintKind.changesAvailable);
    });

    test('a bare invalidate is still a valid wake', () {
      final hint = RealtimeHint.fromFrame(const SseFrame(event: 'invalidate'));
      expect(hint?.kind, RealtimeHintKind.changesAvailable);
    });

    test('an unknown kind degrades instead of throwing', () {
      final hint = RealtimeHint.fromFrame(
        const SseFrame(event: 'invalidate', data: '{"kind":"something_else"}'),
      );
      expect(hint?.kind, RealtimeHintKind.unknown);
    });

    test('malformed JSON data is handled safely', () {
      final hint = RealtimeHint.fromFrame(
        const SseFrame(event: 'invalidate', data: '{not json'),
      );
      expect(hint?.kind, RealtimeHintKind.unknown);
    });

    test('non-invalidate frames are not wakes', () {
      expect(RealtimeHint.fromFrame(const SseFrame(event: 'ping')), isNull);
      expect(RealtimeHint.fromFrame(const SseFrame(data: 'x')), isNull);
    });
  });
}
