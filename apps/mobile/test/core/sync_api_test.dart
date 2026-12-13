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

final _eventBodyBytes = utf8.encode(
  '{"event_id":"10000000-0000-4000-8000-000000000001"}',
);

final _event = SignedEventEnvelope(
  eventId: '10000000-0000-4000-8000-000000000001',
  bodySha256Hex: Jaga2Codec.sha256Hex(_eventBodyBytes),
  canonicalBodyBytes: _eventBodyBytes,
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
  bool duplicate = false,
}) => {
  'event_id': eventId,
  'body_sha256_hex': bodyHash ?? _event.bodySha256Hex,
  'result': result,
  'applied': applied,
  'duplicate': duplicate,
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
      'rejects event id or hash that disagrees with signed bytes preflight',
      () async {
        final adapter = _SyncAdapter((_) async => _json(_envelope({})));
        final api = SyncApi(_client(adapter));
        final wrongId = SignedEventEnvelope(
          eventId: '10000000-0000-4000-8000-000000000002',
          bodySha256Hex: _event.bodySha256Hex,
          canonicalBodyBytes: _event.canonicalBodyBytes,
          signatureBytes: _event.signatureBytes,
        );
        final wrongHash = SignedEventEnvelope(
          eventId: _event.eventId,
          bodySha256Hex: List<String>.filled(64, 'b').join(),
          canonicalBodyBytes: _event.canonicalBodyBytes,
          signatureBytes: _event.signatureBytes,
        );

        for (final event in [wrongId, wrongHash]) {
          await expectLater(
            api.submitEvents(
              events: [event],
              accessToken: 'access-token',
              expectedDataMode: DataMode.fixture,
              expectedScopeEpoch: 8,
            ),
            throwsA(isA<AppFailure>()),
          );
        }
        expect(adapter.requests, isEmpty);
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
          expectedEpoch: 3,
          lastCommittedSequence: 11,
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
          expectedEpoch: 3,
          lastCommittedSequence: 0,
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

    test('parses server receipt results and duplicate semantics', () async {
      final cases = <({String result, bool applied, bool duplicate})>[
        (result: 'accepted', applied: true, duplicate: false),
        (result: 'accepted', applied: false, duplicate: false),
        (result: 'accepted', applied: true, duplicate: true),
        (result: 'conflict', applied: false, duplicate: false),
        (result: 'rejected', applied: false, duplicate: false),
        (result: 'review_required', applied: false, duplicate: false),
        (result: 'retryable', applied: false, duplicate: false),
      ];

      for (final receiptCase in cases) {
        final adapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'receipts': [
                _receipt(
                  result: receiptCase.result,
                  applied: receiptCase.applied,
                  duplicate: receiptCase.duplicate,
                ),
              ],
            }),
          ),
        );

        final result = await SyncApi(_client(adapter)).submitEvents(
          events: [_event],
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
        );
        final receipt = result.receipts.single;

        expect(receipt.result, receiptCase.result);
        expect(receipt.applied, receiptCase.applied);
        expect(receipt.duplicate, receiptCase.duplicate);
      }
    });

    test('rejects a contradictory applied receipt before local use', () async {
      final adapter = _SyncAdapter(
        (_) async => _json(
          _envelope({
            'receipts': [_receipt(result: 'conflict', applied: true)],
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
        throwsA(isA<AppFailure>()),
      );
    });

    test('uses initial cursor as an opaque server cursor', () async {
      final adapter = _SyncAdapter(
        (_) async => _json(
          _envelope({
            'mode': 'operational',
            'epoch': 1,
            'scope_epoch': 8,
            'last_seq': 0,
            'next_cursor': 'opaque-initial-cursor',
            'has_more': false,
            'items': <Object?>[],
          }),
        ),
      );

      final page = await SyncApi(_client(adapter)).pullPage(
        cursor: 'initial',
        mode: AppMode.operational,
        accessToken: 'access-token',
        expectedDataMode: DataMode.fixture,
        expectedScopeEpoch: 8,
        expectedEpoch: 1,
        lastCommittedSequence: 0,
      );

      expect(adapter.requests.single.queryParameters['cursor'], 'initial');
      expect(page.changes, isEmpty);
      expect(page.nextCursor, 'opaque-initial-cursor');
    });

    test(
      'accepts a non-empty has-more page and rejects empty has-more',
      () async {
        final adapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 1,
              'scope_epoch': 8,
              'last_seq': 2,
              'next_cursor': 'opaque-page-2',
              'has_more': true,
              'items': [
                {
                  'seq': 2,
                  'entity_kind': 'task',
                  'entity_id': '20000000-0000-4000-8000-000000000001',
                  'op': 'upsert',
                  'entity_version': 2,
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
          cursor: 'opaque-page-1',
          mode: AppMode.operational,
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
          expectedEpoch: 1,
          lastCommittedSequence: 1,
        );
        expect(page.hasMore, isTrue);
        expect(page.nextCursor, 'opaque-page-2');

        final emptyAdapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 1,
              'scope_epoch': 8,
              'last_seq': 2,
              'next_cursor': 'opaque-page-1',
              'has_more': true,
              'items': <Object?>[],
            }),
          ),
        );
        await expectLater(
          SyncApi(_client(emptyAdapter)).pullPage(
            cursor: 'opaque-page-1',
            mode: AppMode.operational,
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
            expectedEpoch: 1,
            lastCommittedSequence: 2,
          ),
          throwsA(isA<AppFailure>()),
        );
      },
    );

    test(
      'rejects a populated final page that does not advance its cursor',
      () async {
        final adapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 1,
              'scope_epoch': 8,
              'last_seq': 2,
              'next_cursor': 'opaque-current-cursor',
              'has_more': false,
              'items': [
                {
                  'seq': 2,
                  'entity_kind': 'task',
                  'entity_id': '20000000-0000-4000-8000-000000000001',
                  'op': 'upsert',
                  'entity_version': 2,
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

        await expectLater(
          SyncApi(_client(adapter)).pullPage(
            cursor: 'opaque-current-cursor',
            mode: AppMode.operational,
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
            expectedEpoch: 1,
            lastCommittedSequence: 1,
          ),
          throwsA(isA<AppFailure>()),
        );
      },
    );

    test('requires the durable epoch before accepting a pull page', () async {
      final adapter = _SyncAdapter(
        (_) async => _json(
          _envelope({
            'mode': 'operational',
            'epoch': 4,
            'scope_epoch': 8,
            'last_seq': 0,
            'next_cursor': 'opaque-reset-cursor',
            'has_more': false,
            'items': <Object?>[],
          }),
        ),
      );

      await expectLater(
        SyncApi(_client(adapter)).pullPage(
          cursor: 'opaque-old-cursor',
          mode: AppMode.operational,
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
          expectedEpoch: 3,
          lastCommittedSequence: 0,
        ),
        throwsA(
          isA<AppFailure>().having(
            (failure) => failure.code,
            'code',
            'CURSOR_RESET_REQUIRED',
          ),
        ),
      );
    });

    test('rejects sequence rollback and inconsistent page watermark', () async {
      final rollbackAdapter = _SyncAdapter(
        (_) async => _json(
          _envelope({
            'mode': 'operational',
            'epoch': 3,
            'scope_epoch': 8,
            'last_seq': 12,
            'next_cursor': 'opaque-repeated-cursor',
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
                'entity': {'id': 'task-1'},
              },
            ],
          }),
        ),
      );
      await expectLater(
        SyncApi(_client(rollbackAdapter)).pullPage(
          cursor: 'opaque-current-cursor',
          mode: AppMode.operational,
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
          expectedEpoch: 3,
          lastCommittedSequence: 12,
        ),
        throwsA(isA<AppFailure>()),
      );

      final watermarkAdapter = _SyncAdapter(
        (_) async => _json(
          _envelope({
            'mode': 'operational',
            'epoch': 3,
            'scope_epoch': 8,
            'last_seq': 13,
            'next_cursor': 'opaque-watermark-cursor',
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
                'entity': {'id': 'task-1'},
              },
            ],
          }),
        ),
      );
      await expectLater(
        SyncApi(_client(watermarkAdapter)).pullPage(
          cursor: 'opaque-current-cursor',
          mode: AppMode.operational,
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
          expectedEpoch: 3,
          lastCommittedSequence: 11,
        ),
        throwsA(isA<AppFailure>()),
      );
    });

    test(
      'rejects malformed entity_id and invalid/empty scope UUIDs in pull items',
      () async {
        for (final badField in <({String key, String value})>[
          (key: 'entity_id', value: 'task-1'),
          (key: 'entity_id', value: 'not-a-uuid'),
          (key: 'scope_area_id', value: ''),
          (key: 'scope_area_id', value: 'bad-area-uuid'),
          (key: 'scope_operation_id', value: ''),
          (key: 'scope_operation_id', value: 'bad-op-uuid'),
          (key: 'scope_site_id', value: ''),
          (key: 'scope_site_id', value: 'bad-site-uuid'),
        ]) {
          final item = <String, Object?>{
            'seq': 12,
            'entity_kind': 'task',
            'entity_id': '20000000-0000-4000-8000-000000000001',
            'op': 'upsert',
            'entity_version': 3,
            'scope_area_id': null,
            'scope_operation_id': null,
            'scope_site_id': null,
            'created_at': '2026-12-12T09:00:00Z',
            'entity': {'id': 'task-1'},
          };
          item[badField.key] = badField.value;

          final adapter = _SyncAdapter(
            (_) async => _json(
              _envelope({
                'mode': 'operational',
                'epoch': 3,
                'scope_epoch': 8,
                'last_seq': 12,
                'next_cursor': 'opaque-next',
                'has_more': false,
                'items': [item],
              }),
            ),
          );

          await expectLater(
            SyncApi(_client(adapter)).pullPage(
              cursor: 'opaque-current-cursor',
              mode: AppMode.operational,
              accessToken: 'access-token',
              expectedDataMode: DataMode.fixture,
              expectedScopeEpoch: 8,
              expectedEpoch: 3,
              lastCommittedSequence: 11,
            ),
            throwsA(
              isA<AppFailure>().having(
                (f) => f.kind,
                'kind',
                AppFailureKind.malformedPayload,
              ),
            ),
            reason: 'must reject invalid ${badField.key}=${badField.value}',
          );
        }
      },
    );

    test(
      'accepts verified backend entity kinds, delete op, and valid scope UUIDs',
      () async {
        final adapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 3,
              'scope_epoch': 8,
              'last_seq': 14,
              'next_cursor': 'opaque-next-verified',
              'has_more': false,
              'items': [
                {
                  'seq': 12,
                  'entity_kind': 'cycle',
                  'entity_id': '20000000-0000-4000-8000-000000000011',
                  'op': 'upsert',
                  'entity_version': 1,
                  'scope_area_id': '20000000-0000-4000-8000-000000000021',
                  'scope_operation_id': '20000000-0000-4000-8000-000000000031',
                  'scope_site_id': '20000000-0000-4000-8000-000000000041',
                  'created_at': '2026-12-12T16:00:00+07:00',
                  'entity': {
                    'id': '20000000-0000-4000-8000-000000000011',
                    'community_id': '20000000-0000-4000-8000-000000000099',
                    'mode': 'operational',
                  },
                },
                {
                  'seq': 13,
                  'entity_kind': 'road_restriction',
                  'entity_id': '20000000-0000-4000-8000-000000000012',
                  'op': 'delete',
                  'entity_version': null,
                  'scope_area_id': null,
                  'scope_operation_id': null,
                  'scope_site_id': null,
                  'created_at': '2026-12-12T09:05:00Z',
                  'entity': null,
                },
                {
                  'seq': 14,
                  'entity_kind': 'recovery_case',
                  'entity_id': '20000000-0000-4000-8000-000000000013',
                  'op': 'upsert',
                  'entity_version': 2,
                  'scope_area_id': '20000000-0000-4000-8000-000000000021',
                  'scope_operation_id': '20000000-0000-4000-8000-000000000031',
                  'scope_site_id': null,
                  'created_at': '2026-12-12T09:10:00Z',
                  'entity': {'case_id': 'c1', 'mode': 'operational'},
                },
              ],
            }),
          ),
        );

        final page = await SyncApi(_client(adapter)).pullPage(
          cursor: 'opaque-current-cursor',
          mode: AppMode.operational,
          accessToken: 'access-token',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 8,
          expectedEpoch: 3,
          lastCommittedSequence: 11,
          expectedCommunityId: '20000000-0000-4000-8000-000000000099',
        );

        expect(page.changes, hasLength(3));
        expect(page.changes.first.createdAtUtc, DateTime.utc(2026, 12, 12, 9));
        expect(
          page.changes.first.scopeAreaId,
          '20000000-0000-4000-8000-000000000021',
        );
        expect(page.changes[1].operation, 'delete');
      },
    );

    test(
      'rejects unknown entity_kind, unknown op, and zero/negative entity_version',
      () async {
        final badItems = <({String label, Map<String, Object?> patch})>[
          (label: 'unknown entity_kind', patch: {'entity_kind': 'magic_node'}),
          (label: 'unknown op', patch: {'op': 'patch'}),
          (label: 'entity_version 0', patch: {'entity_version': 0}),
          (label: 'entity_version -1', patch: {'entity_version': -1}),
        ];

        for (final entry in badItems) {
          final item = <String, Object?>{
            'seq': 12,
            'entity_kind': 'task',
            'entity_id': '20000000-0000-4000-8000-000000000001',
            'op': 'upsert',
            'entity_version': 1,
            'scope_area_id': null,
            'scope_operation_id': null,
            'scope_site_id': null,
            'created_at': '2026-12-12T09:00:00Z',
            'entity': {'id': 'task-1'},
            ...entry.patch,
          };

          final adapter = _SyncAdapter(
            (_) async => _json(
              _envelope({
                'mode': 'operational',
                'epoch': 3,
                'scope_epoch': 8,
                'last_seq': 12,
                'next_cursor': 'opaque-next',
                'has_more': false,
                'items': [item],
              }),
            ),
          );

          await expectLater(
            SyncApi(_client(adapter)).pullPage(
              cursor: 'opaque-current-cursor',
              mode: AppMode.operational,
              accessToken: 'access-token',
              expectedDataMode: DataMode.fixture,
              expectedScopeEpoch: 8,
              expectedEpoch: 3,
              lastCommittedSequence: 11,
            ),
            throwsA(
              isA<AppFailure>().having(
                (f) => f.kind,
                'kind',
                AppFailureKind.malformedPayload,
              ),
            ),
            reason: 'must reject ${entry.label}',
          );
        }
      },
    );

    test(
      'rejects timestamps without timezone offset or invalid calendar dates',
      () async {
        for (final badTimestamp in [
          '2026-12-12T09:00:00',
          '2026-12-12',
          '2026-02-30T09:00:00Z',
          '2026-13-01T09:00:00Z',
          '2026-12-12T25:00:00Z',
          'not-a-timestamp',
        ]) {
          final adapter = _SyncAdapter(
            (_) async => _json(
              _envelope({
                'mode': 'operational',
                'epoch': 3,
                'scope_epoch': 8,
                'last_seq': 12,
                'next_cursor': 'opaque-next',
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
                    'created_at': badTimestamp,
                    'entity': {'id': 'task-1'},
                  },
                ],
              }),
            ),
          );

          await expectLater(
            SyncApi(_client(adapter)).pullPage(
              cursor: 'opaque-current-cursor',
              mode: AppMode.operational,
              accessToken: 'access-token',
              expectedDataMode: DataMode.fixture,
              expectedScopeEpoch: 8,
              expectedEpoch: 3,
              lastCommittedSequence: 11,
            ),
            throwsA(
              isA<AppFailure>().having(
                (f) => f.kind,
                'kind',
                AppFailureKind.malformedPayload,
              ),
            ),
            reason: 'must reject invalid created_at=$badTimestamp',
          );
        }
      },
    );

    test(
      'rejects data-mode, app-mode, and community mismatches on pull response',
      () async {
        final dataModeAdapter = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 3,
              'scope_epoch': 8,
              'last_seq': 0,
              'next_cursor': 'opaque-next',
              'has_more': false,
              'items': <Object?>[],
            }, dataMode: 'live'),
          ),
        );
        await expectLater(
          SyncApi(_client(dataModeAdapter)).pullPage(
            cursor: 'opaque-current-cursor',
            mode: AppMode.operational,
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
            expectedEpoch: 3,
            lastCommittedSequence: 0,
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'DATA_MODE_MISMATCH',
            ),
          ),
        );

        final wrongEntityCommunity = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 3,
              'scope_epoch': 8,
              'last_seq': 12,
              'next_cursor': 'opaque-next',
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
                  'entity': {
                    'id': 'task-1',
                    'community_id': '99999999-0000-4000-8000-000000000099',
                    'mode': 'operational',
                  },
                },
              ],
            }),
          ),
        );
        await expectLater(
          SyncApi(_client(wrongEntityCommunity)).pullPage(
            cursor: 'opaque-current-cursor',
            mode: AppMode.operational,
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
            expectedEpoch: 3,
            lastCommittedSequence: 11,
            expectedCommunityId: '20000000-0000-4000-8000-000000000099',
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.kind,
              'kind',
              AppFailureKind.malformedPayload,
            ),
          ),
        );

        final wrongEntityMode = _SyncAdapter(
          (_) async => _json(
            _envelope({
              'mode': 'operational',
              'epoch': 3,
              'scope_epoch': 8,
              'last_seq': 12,
              'next_cursor': 'opaque-next',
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
                  'entity': {'id': 'task-1', 'mode': 'drill'},
                },
              ],
            }),
          ),
        );
        await expectLater(
          SyncApi(_client(wrongEntityMode)).pullPage(
            cursor: 'opaque-current-cursor',
            mode: AppMode.operational,
            accessToken: 'access-token',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 8,
            expectedEpoch: 3,
            lastCommittedSequence: 11,
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.kind,
              'kind',
              AppFailureKind.malformedPayload,
            ),
          ),
        );
      },
    );
  });
}
