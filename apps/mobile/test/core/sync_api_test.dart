import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _SyncAdapter implements HttpClientAdapter {
  _SyncAdapter(this.respond);

  final Future<ResponseBody> Function(RequestOptions options) respond;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

final _event = SignedEventEnvelope(
  eventId: '10000000-0000-4000-8000-000000000001',
  bodySha256Hex: List<String>.filled(64, 'a').join(),
  canonicalBodyBytes: utf8.encode(
    '{"event_id":"10000000-0000-4000-8000-000000000001"}',
  ),
  signatureBytes: List<int>.filled(64, 7),
);

Map<String, Object?> _envelope(
  Object? data, {
  int scopeEpoch = 8,
  String dataMode = 'fixture',
}) => {
  'data': data,
  'meta': {
    'request_id': 'req-sync',
    'server_time': '2026-12-12T09:00:00Z',
    'mode': dataMode,
    'scope_epoch': scopeEpoch,
  },
};

ResponseBody _json(Object? body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: const {
    'content-type': ['application/json'],
  },
);

Map<String, Object?> _receipt({
  String eventId = '10000000-0000-4000-8000-000000000001',
  String? bodyHash,
  String result = 'accepted',
  bool applied = true,
}) => {
  'event_id': eventId,
  'body_sha256_hex': bodyHash ?? _event.bodySha256Hex,
  'result': result,
  'applied': applied,
  'duplicate': false,
  'code': result.toUpperCase(),
  'server_received_at': '2026-12-12T09:00:00Z',
  'change_seq': 12,
  'resource_version': 3,
};

ApiClient _client(_SyncAdapter adapter) {
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = adapter;
  return ApiClient(dio);
}

void main() {
  group('WBS 2.10 sync wire contract', () {
    test(
      'submits exact signed bytes and validates matching receipts',
      () async {
        final adapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'receipts': [_receipt()],
            }),
          ),
        );
        final api = SyncApi(_client(adapter));

        final result = await api.submitEvents(
          events: [_event],
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
        );

        final body = adapter.requests.single.data as Map<String, dynamic>;
        final submitted =
            (body['events'] as List).single as Map<String, dynamic>;
        expect(
          submitted['body_b64'],
          base64Url.encode(_event.canonicalBodyBytes).replaceAll('=', ''),
        );
        expect(
          submitted['signature_b64'],
          base64Url.encode(_event.signatureBytes).replaceAll('=', ''),
        );
        expect(adapter.requests.single.path, '/api/v1/sync/events');
        expect(
          adapter.requests.single.headers['Authorization'],
          'Bearer access-token',
        );
        expect(result.receipts.single.eventId, _event.eventId);
        expect(result.receipts.single.changeSeq, 12);
        expect(result.scopeEpoch, 8);
      },
    );

    test(
      'rejects a receipt that does not match the submitted body hash',
      () async {
        final adapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'receipts': [
                _receipt(bodyHash: List<String>.filled(64, 'b').join()),
              ],
            }),
          ),
        );

        await expectLater(
          SyncApi(_client(adapter)).submitEvents(
            events: [_event],
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
          ),
          throwsA(
            isA<AppFailure>().having(
              (failure) => failure.kind,
              'kind',
              AppFailureKind.malformedPayload,
            ),
          ),
        );
      },
    );

    test(
      'repeating after a lost response resends the identical event batch',
      () async {
        var attempt = 0;
        final adapter = _SyncAdapter((options) async {
          attempt++;
          if (attempt == 1) {
            throw DioException(
              requestOptions: options,
              type: DioExceptionType.receiveTimeout,
            );
          }
          return _json(
            _envelope({
              'receipts': [
                _receipt(
                  eventId: _event.eventId,
                  bodyHash: _event.bodySha256Hex,
                ),
              ],
            }),
          );
        });
        final api = SyncApi(_client(adapter));

        await expectLater(
          api.submitEvents(
            events: [_event],
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
          ),
          throwsA(isA<AppFailure>()),
        );
        await api.submitEvents(
          events: [_event],
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
        );

        expect(adapter.requests, hasLength(2));
        expect(adapter.requests[0].data, adapter.requests[1].data);
        expect(
          ((adapter.requests[1].data as Map<String, dynamic>)['events'] as List)
              .single['body_b64'],
          base64Url.encode(_event.canonicalBodyBytes).replaceAll('=', ''),
        );
      },
    );

    test(
      'pulls a typed scoped page without interpreting the opaque cursor',
      () async {
        final adapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 3,
              'scope_epoch': 8,
              'last_seq': 12,
              'next_cursor': 'opaque-next-cursor',
              'has_more': false,
              'items': [
                {
                  'seq': 12,
                  'entity_kind': 'task',
                  'entity_id': '20000000-0000-4000-8000-000000000001',
                  'op': 'upsert',
                  'entity_version': 3,
                  'scope_area_id': null,
                  'scope_operation_id': null,
                  'scope_site_id': null,
                  'created_at': '2026-12-12T09:00:00Z',
                  'entity': {'id': 'task-1', 'status': 'ASSIGNED'},
                },
              ],
            }),
          ),
        );

        final page = await SyncApi(_client(adapter)).pullPage(
          cursor: 'opaque-current-cursor',
          mode: AppMode.operational,
          limit: 25,
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
        );

        expect(adapter.requests.single.path, '/api/v1/sync/pull');
        expect(
          adapter.requests.single.queryParameters['cursor'],
          'opaque-current-cursor',
        );
        expect(adapter.requests.single.queryParameters['mode'], 'operational');
        expect(page.nextCursor, 'opaque-next-cursor');
        expect(page.changes.single.sequence, 12);
        expect(page.changes.single.entity?['status'], 'ASSIGNED');
        expect(page.scopeEpoch, 8);
      },
    );

    test('rejects a pull page from a different scope epoch', () async {
      final adapter = _SyncAdapter(
        (_) async => _json(
          _envelope({
            'mode': 'operational',
            'epoch': 3,
            'scope_epoch': 9,
            'last_seq': 0,
            'next_cursor': 'opaque-next-cursor',
            'has_more': false,
            'items': <Object?>[],
          }, scopeEpoch: 9),
        ),
      );

      await expectLater(
        SyncApi(_client(adapter)).pullPage(
          cursor: 'opaque-current-cursor',
          mode: AppMode.operational,
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
        ),
        throwsA(
          isA<AppFailure>().having(
            (failure) => failure.code,
            'code',
            'SCOPE_EPOCH_MISMATCH',
          ),
        ),
      );
    });

    test(
      'rejects empty and oversized event batches before network access',
      () async {
        final adapter = _SyncAdapter((_) async => _json(_envelope({})));
        final api = SyncApi(_client(adapter));

        await expectLater(
          api.submitEvents(
            events: const [],
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
          ),
          throwsA(isA<AppFailure>()),
        );
        await expectLater(
          api.submitEvents(
            events: List<SignedEventEnvelope>.filled(26, _event),
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
          ),
          throwsA(isA<AppFailure>()),
        );
        await expectLater(
          api.submitEvents(
            events: [
              SignedEventEnvelope(
                eventId: _event.eventId,
                bodySha256Hex: _event.bodySha256Hex,
                canonicalBodyBytes: List<int>.filled(50 * 1024, 65),
                signatureBytes: _event.signatureBytes,
              ),
            ],
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
          ),
          throwsA(isA<AppFailure>()),
        );
        expect(adapter.requests, isEmpty);
      },
    );
  });
}
