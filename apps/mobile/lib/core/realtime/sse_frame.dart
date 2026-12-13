/// Server-Sent Events frame parser for the JAGA foreground wake stream.
///
/// The stream is a wake hint only: JAGA sends `event: invalidate` with a
/// generic JSON `data` payload and never carries names, health, or exact
/// location. This parser follows enough of the SSE wire format to survive real
/// proxies — `field: value` lines, multi-line `data:` concatenation, `id:`,
/// `retry:`, comment lines (`:` heartbeat), CR/LF/CRLF line endings and a blank
/// line as the frame delimiter — and it ignores unknown fields so a future
/// server addition cannot break the client.
library;

/// One decoded SSE frame. A frame carries an optional `event` name, the joined
/// `data` payload (multi-line `data:` fields joined with `\n`), and an optional
/// `id`.
class SseFrame {
  const SseFrame({this.event, this.data, this.id, this.heartbeat = false});

  final String? event;
  final String? data;
  final String? id;

  /// True for a comment-only block (`:` heartbeat). It proves the stream is
  /// alive but carries no payload, so the controller resets its watchdog on it
  /// without notifying listeners or triggering a pull.
  final bool heartbeat;

  /// A frame is empty only when it carries neither a payload nor a heartbeat.
  bool get isEmpty => !heartbeat && event == null && data == null && id == null;

  @override
  String toString() =>
      'SseFrame(event: ${event ?? '-'}, hasData: ${data != null}, heartbeat: $heartbeat)';
}

/// Incremental SSE parser. Feed decoded UTF-8 text chunks in order; receive
/// every frame that the chunk completed.
class SseFrameParser {
  final StringBuffer _buffer = StringBuffer();

  /// Appends [chunk] and returns all frames completed by it. A partial trailing
  /// block is kept buffered until the next call.
  List<SseFrame> add(String chunk) {
    if (chunk.isEmpty) return const <SseFrame>[];
    _buffer.write(chunk);
    final normalized = _buffer
        .toString()
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final blocks = normalized.split('\n\n');
    // The final block has no terminating blank line yet, so it may be
    // incomplete; keep it for the next chunk.
    final remainder = blocks.removeLast();
    _buffer
      ..clear()
      ..write(remainder);
    final frames = <SseFrame>[];
    for (final block in blocks) {
      final frame = _parseBlock(block);
      if (frame != null) frames.add(frame);
    }
    return frames;
  }

  SseFrame? _parseBlock(String block) {
    String? event;
    String? id;
    final data = StringBuffer();
    var hasData = false;
    var hasComment = false;
    for (final line in block.split('\n')) {
      if (line.isEmpty) {
        continue; // blank padding between fields
      }
      if (line.startsWith(':')) {
        hasComment = true; // comment / heartbeat line
        continue;
      }
      final separator = line.indexOf(':');
      final String field;
      var value = '';
      if (separator == -1) {
        field = line;
      } else {
        field = line.substring(0, separator);
        value = line.substring(separator + 1);
        if (value.startsWith(' ')) value = value.substring(1);
      }
      if (field == 'event') {
        event = value;
      } else if (field == 'data') {
        if (hasData) data.write('\n');
        data.write(value);
        hasData = true;
      } else if (field == 'id') {
        id = value;
      }
      // `retry` and any unknown field are ignored for forward compatibility.
    }
    if (!hasData && event == null && id == null) {
      // A comment-only block is a heartbeat: surface it so the caller can reset
      // liveness without treating it as a wake. Truly blank blocks are dropped.
      return hasComment ? const SseFrame(heartbeat: true) : null;
    }
    return SseFrame(
      event: event,
      data: hasData ? data.toString() : null,
      id: id,
    );
  }
}
