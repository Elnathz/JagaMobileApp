import 'dart:convert';

import 'sse_frame.dart';

/// Recognised wake hints. The server hint is intentionally generic (`changes
/// available`) and never carries private payload, so an unknown kind degrades to
/// [RealtimeHintKind.unknown] rather than failing the stream.
enum RealtimeHintKind { changesAvailable, unknown }

class RealtimeHint {
  const RealtimeHint({required this.kind});

  final RealtimeHintKind kind;

  /// Parses a frame into a hint, or returns null when the frame is not a JAGA
  /// wake (comment/heartbeat or an unrelated event name).
  static RealtimeHint? fromFrame(SseFrame frame) {
    if (frame.event != 'invalidate') return null;
    final data = frame.data;
    if (data == null || data.trim().isEmpty) {
      // A bare `invalidate` is still a valid wake.
      return const RealtimeHint(kind: RealtimeHintKind.changesAvailable);
    }
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map && decoded['kind'] == 'changes_available') {
        return const RealtimeHint(kind: RealtimeHintKind.changesAvailable);
      }
    } on FormatException {
      return const RealtimeHint(kind: RealtimeHintKind.unknown);
    }
    return const RealtimeHint(kind: RealtimeHintKind.unknown);
  }
}
