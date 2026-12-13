import 'dart:convert';

import '../network/api_client.dart';
import 'sse_frame.dart';

/// Opens the authenticated foreground wake stream.
///
/// The concrete transport owns only the wire concern: open the stream with a
/// bearer header, decode UTF-8, and emit [SseFrame]s. Failures must surface as a
/// typed `AppFailure` on the stream so the lifecycle controller can classify
/// them; a raw transport exception must never escape.
abstract interface class SseTransport {
  Stream<SseFrame> connect({required String accessToken});
}

/// [SseTransport] over the shared [ApiClient] transport boundary.
class DioSseTransport implements SseTransport {
  DioSseTransport(this._client);

  final ApiClient _client;

  @override
  Stream<SseFrame> connect({required String accessToken}) async* {
    final parser = SseFrameParser();
    final text = const Utf8Decoder(
      allowMalformed: true,
    ).bind(_client.openEventStream('/api/v1/stream', accessToken: accessToken));
    await for (final chunk in text) {
      for (final frame in parser.add(chunk)) {
        yield frame;
      }
    }
  }
}
