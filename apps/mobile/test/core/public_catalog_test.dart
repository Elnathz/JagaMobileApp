import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.07 — public catalogue: strict DTO parsing plus Drift cache semantics.
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._respond);

  final ResponseBody Function(RequestOptions options) _respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => _respond(options);

  @override
  void close({bool force = false}) {}
}

PublicApi apiReturning(Object? data, {String mode = 'fixture'}) {
  final dio = Dio(
    BaseOptions(baseUrl: 'https://jaga.test', responseType: ResponseType.json),
  );
  dio.httpClientAdapter = _StubAdapter(
    (_) => ResponseBody.fromString(
      jsonEncode({
        'data': data,
        'meta': {
          'request_id': 'req-2',
          'server_time': '2026-12-10T12:00:00Z',
          'mode': mode,
        },
      }),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    ),
  );
  return PublicApi(ApiClient(dio));
}

Map<String, Object?> volcanoJson({String mode = 'fixture'}) => {
  'id': 'v-1',
  'source_key': 'gunung-contoh',
  'name': 'Gunung Contoh',
  'latitude': -7.5,
  'longitude': 110.4,
  'coords_verified': true,
  'mode': mode,
};

Map<String, Object?> reportJson({
  String freshness = 'partial',
  bool isCurrent = true,
  int versionSeq = 3,
  String mode = 'fixture',
}) => {
  'id': 'r-$versionSeq',
  'volcano_id': 'v-1',
  'version_seq': versionSeq,
  'is_current': isCurrent,
  'is_historical': !isCurrent,
  'title': 'Laporan contoh',
  'level_raw': null,
  'recommendation_raw': null,
  'issued_at': '2026-12-10T05:00:00Z',
  'updated_at': null,
  'received_at': '2026-12-10T05:01:00Z',
  'fetched_at': '2026-12-10T05:02:00Z',
  'freshness': freshness,
  'quality_flags': <String>[],
  'source': 'SIMULASI - bukan data resmi MAGMA Indonesia, PVMBG',
  'source_url': null,
  'disclaimer': 'JAGA bukan kanal peringatan resmi PVMBG',
  'mode': mode,
};

void main() {
  group('WBS 2.07 public DTO parsing', () {
    test('maps volcano fields and never invents an activity level', () async {
      final page = await apiReturning([volcanoJson()]).fetchVolcanoes();

      final volcano = page.volcanoes.single;
      expect(volcano.id, 'v-1');
      expect(volcano.sourceKey, 'gunung-contoh');
      expect(volcano.coordsVerified, isTrue);
      expect(volcano.latitude, -7.5);
      expect(volcano.dataMode, DataMode.fixture);
      expect(volcano.latestLevelRaw, isNull);
      expect(page.dataMode, DataMode.fixture);
    });

    test('maps report freshness and current flag from the server', () async {
      final reports = await apiReturning([
        reportJson(freshness: 'cached'),
      ]).fetchReports('v-1', volcanoName: 'Gunung Contoh');

      final report = reports.single;
      expect(report.freshness, FreshnessState.cached);
      expect(report.isCurrent, isTrue);
      expect(report.volcanoName, 'Gunung Contoh');
      expect(report.fetchedAtUtc, DateTime.utc(2026, 12, 10, 5, 2));
    });

    test('unknown freshness value fails closed instead of guessing', () {
      expect(
        () => apiReturning([
          reportJson(freshness: 'terbaru-sekali'),
        ]).fetchReports('v-1', volcanoName: 'Gunung Contoh'),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.malformedPayload,
          ),
        ),
      );
    });

    test('missing is_current fails closed', () {
      final broken = reportJson()..remove('is_current');

      expect(
        () => apiReturning([
          broken,
        ]).fetchReports('v-1', volcanoName: 'Gunung Contoh'),
        throwsA(
          isA<AppFailure>().having(
            (f) => f.kind,
            'kind',
            AppFailureKind.malformedPayload,
          ),
        ),
      );
    });
  });

  group('WBS 2.07 public cache semantics', () {
    late JagaDatabase db;
    late PublicCache cache;

    setUp(() {
      db = JagaDatabase(NativeDatabase.memory());
      cache = PublicCache(db);
    });

    tearDown(() async {
      await db.close();
    });

    ReportVersionView report({
      required String id,
      required int versionSeq,
      required bool isCurrent,
      FreshnessState freshness = FreshnessState.partial,
    }) => ReportVersionView(
      id: id,
      volcanoId: 'v-1',
      volcanoName: 'Gunung Contoh',
      versionSeq: versionSeq,
      sourceLabel: 'SIMULASI',
      freshness: freshness,
      dataMode: DataMode.fixture,
      isCurrent: isCurrent,
    );

    test('caches the catalogue and streams it back', () async {
      await cache.replaceVolcanoes(
        volcanoes: const [
          VolcanoView(
            id: 'v-1',
            sourceKey: 'gunung-contoh',
            name: 'Gunung Contoh',
            dataMode: DataMode.fixture,
            coordsVerified: true,
            latitude: -7.5,
            longitude: 110.4,
          ),
        ],
        cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
      );

      final rows = await cache.watchVolcanoes().first;
      expect(rows.single.name, 'Gunung Contoh');
      expect(await cache.lastWriteUtc(), DateTime.utc(2026, 12, 10, 12));
    });

    test('a delayed report is never surfaced as the current head', () async {
      await cache.replaceReports(
        reports: [
          report(id: 'r-current', versionSeq: 2, isCurrent: true),
          // Newer arrival, but flagged out-of-order by the server.
          report(id: 'r-delayed', versionSeq: 9, isCurrent: false),
        ],
        cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
      );

      final current = await cache.watchCurrentReport().first;
      expect(current?.id, 'r-current');
      expect(current?.isCurrent, isTrue);
    });

    test('freshness survives the cache round-trip unchanged', () async {
      await cache.replaceReports(
        reports: [
          report(
            id: 'r-cached',
            versionSeq: 1,
            isCurrent: true,
            freshness: FreshnessState.cached,
          ),
        ],
        cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
      );

      final current = await cache.watchCurrentReport().first;
      expect(current?.freshness, FreshnessState.cached);
    });
  });
}
