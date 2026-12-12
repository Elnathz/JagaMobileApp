import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.07 — public catalogue: strict DTO parsing plus snapshot cache rules.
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

Map<String, Object?> volcanoJson({
  String id = 'v-1',
  String mode = 'fixture',
}) => {
  'id': id,
  'source_key': 'gunung-contoh',
  'name': 'Gunung Contoh',
  'latitude': -7.5,
  'longitude': 110.4,
  'coords_verified': true,
  'mode': mode,
};

Map<String, Object?> reportJson({
  String id = 'r-3',
  String volcanoId = 'v-1',
  String freshness = 'partial',
  bool isCurrent = true,
  int versionSeq = 3,
  String mode = 'fixture',
}) => {
  'id': id,
  'volcano_id': volcanoId,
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
      expect(volcano.dataMode, DataMode.fixture);
      expect(volcano.latestLevelRaw, isNull);
      expect(page.dataMode, DataMode.fixture);
    });

    test('maps report freshness and current flag from the server', () async {
      final reports = await apiReturning([reportJson(freshness: 'cached')])
          .fetchReports(
            'v-1',
            volcanoName: 'Gunung Contoh',
            expectedMode: DataMode.fixture,
          );

      final report = reports.single;
      expect(report.freshness, FreshnessState.cached);
      expect(report.isCurrent, isTrue);
      expect(report.volcanoName, 'Gunung Contoh');
      expect(report.fetchedAtUtc, DateTime.utc(2026, 12, 10, 5, 2));
    });

    test('unknown freshness value fails closed instead of guessing', () {
      expect(
        () => apiReturning([reportJson(freshness: 'terbaru-sekali')])
            .fetchReports(
              'v-1',
              volcanoName: 'Gunung Contoh',
              expectedMode: DataMode.fixture,
            ),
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
        () => apiReturning([broken]).fetchReports(
          'v-1',
          volcanoName: 'Gunung Contoh',
          expectedMode: DataMode.fixture,
        ),
        throwsA(isA<AppFailure>()),
      );
    });
  });

  group('WBS 2.07 public snapshot cache', () {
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
      required String volcanoId,
      required int versionSeq,
      required bool isCurrent,
      FreshnessState freshness = FreshnessState.partial,
      DateTime? issuedAtUtc,
      DataMode dataMode = DataMode.fixture,
    }) => ReportVersionView(
      id: id,
      volcanoId: volcanoId,
      volcanoName: 'Gunung $volcanoId',
      versionSeq: versionSeq,
      sourceLabel: 'SIMULASI',
      freshness: freshness,
      dataMode: dataMode,
      isCurrent: isCurrent,
      issuedAtUtc: issuedAtUtc,
    );

    test('writes one snapshot and streams it back', () async {
      await cache.replaceSnapshot(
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
        reports: [
          report(id: 'r-1', volcanoId: 'v-1', versionSeq: 1, isCurrent: true),
        ],
        dataMode: DataMode.fixture,
        cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
      );

      final rows = await cache.watchVolcanoes().first;
      expect(rows.single.name, 'Gunung Contoh');
      expect(await cache.lastWriteUtc(), DateTime.utc(2026, 12, 10, 12));
      expect(await cache.watchCurrentReports().first, hasLength(1));
    });

    test('a delayed report is never surfaced as a head', () async {
      await cache.replaceSnapshot(
        volcanoes: const <VolcanoView>[],
        reports: [
          report(
            id: 'r-current',
            volcanoId: 'v-1',
            versionSeq: 2,
            isCurrent: true,
          ),
          report(
            id: 'r-delayed',
            volcanoId: 'v-1',
            versionSeq: 9,
            isCurrent: false,
          ),
        ],
        dataMode: DataMode.fixture,
        cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
      );

      final heads = await cache.watchCurrentReports().first;
      expect(heads.single.id, 'r-current');
    });

    test('each volcano keeps its own head', () async {
      await cache.replaceSnapshot(
        volcanoes: const <VolcanoView>[],
        reports: [
          // High version number, older issue date.
          report(
            id: 'a-99',
            volcanoId: 'v-a',
            versionSeq: 99,
            isCurrent: true,
            issuedAtUtc: DateTime.utc(2026, 12, 9),
          ),
          // Low version number, newer issue date.
          report(
            id: 'b-2',
            volcanoId: 'v-b',
            versionSeq: 2,
            isCurrent: true,
            issuedAtUtc: DateTime.utc(2026, 12, 10),
          ),
        ],
        dataMode: DataMode.fixture,
        cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
      );

      final heads = await cache.watchCurrentReports().first;
      expect(heads, hasLength(2));
      expect(
        await cache.watchCurrentReportFor('v-a').first.then((r) => r?.id),
        'a-99',
      );
      // Global "latest" follows the issue date, not a cross-volcano version sort.
      expect(await cache.watchLatestReport().first.then((r) => r?.id), 'b-2');
    });

    test(
      'disk-origin live data is downgraded, never shown as current',
      () async {
        await cache.replaceSnapshot(
          volcanoes: const <VolcanoView>[],
          reports: [
            report(
              id: 'r-live',
              volcanoId: 'v-1',
              versionSeq: 1,
              isCurrent: true,
              freshness: FreshnessState.live,
            ),
          ],
          dataMode: DataMode.fixture,
          cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
        );

        final head = await cache.watchLatestReport().first;
        expect(head?.freshness, FreshnessState.cached);
      },
    );

    test(
      'a mixed-mode snapshot is rejected and leaves the old one intact',
      () async {
        await cache.replaceSnapshot(
          volcanoes: const <VolcanoView>[],
          reports: [
            report(
              id: 'r-old',
              volcanoId: 'v-1',
              versionSeq: 1,
              isCurrent: true,
            ),
          ],
          dataMode: DataMode.fixture,
          cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
        );

        await expectLater(
          cache.replaceSnapshot(
            volcanoes: const <VolcanoView>[],
            reports: [
              report(
                id: 'r-live',
                volcanoId: 'v-1',
                versionSeq: 2,
                isCurrent: true,
                dataMode: DataMode.live,
              ),
            ],
            dataMode: DataMode.fixture,
            cachedAtUtc: DateTime.utc(2026, 12, 10, 13),
          ),
          throwsA(
            isA<AppFailure>().having((f) => f.code, 'code', 'MIXED_DATA_MODE'),
          ),
        );

        final head = await cache.watchLatestReport().first;
        expect(head?.id, 'r-old');
      },
    );

    test(
      'a generation change during cache replacement rolls back the snapshot',
      () async {
        await cache.replaceSnapshot(
          volcanoes: const [
            VolcanoView(
              id: 'v-old',
              sourceKey: 'old',
              name: 'Snapshot lama',
              dataMode: DataMode.fixture,
              coordsVerified: true,
              latitude: -7.5,
              longitude: 110.4,
            ),
          ],
          reports: const <ReportVersionView>[],
          dataMode: DataMode.fixture,
          cachedAtUtc: DateTime.utc(2026, 12, 10, 12),
        );

        var checks = 0;
        final committed = await cache.replaceSnapshot(
          volcanoes: const [
            VolcanoView(
              id: 'v-new',
              sourceKey: 'new',
              name: 'Snapshot baru',
              dataMode: DataMode.fixture,
              coordsVerified: true,
              latitude: -7.5,
              longitude: 110.4,
            ),
          ],
          reports: const <ReportVersionView>[],
          dataMode: DataMode.fixture,
          cachedAtUtc: DateTime.utc(2026, 12, 10, 13),
          canCommit: () => ++checks < 3,
        );

        expect(committed, isFalse);
        final rows = await cache.watchVolcanoes().first;
        expect(rows.single.id, 'v-old');
        expect(rows.single.name, 'Snapshot lama');
      },
    );
  });
}
