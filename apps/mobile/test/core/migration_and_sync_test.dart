import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// WBS 2.07 — schema upgrade proof and single-flight catalogue refresh.
class _CountingAdapter implements HttpClientAdapter {
  _CountingAdapter(this._handle);

  final Future<ResponseBody> Function(String path) _handle;
  final Map<String, int> calls = <String, int>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    calls[path] = (calls[path] ?? 0) + 1;
    return _handle(path);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? data) => ResponseBody.fromString(
  jsonEncode({
    'data': data,
    'meta': {
      'request_id': 'req-1',
      'server_time': '2026-12-10T12:00:00Z',
      'mode': 'fixture',
    },
  }),
  200,
  headers: {
    'content-type': ['application/json'],
  },
);

/// Reverses the additive schema changes to exercise the full v1 upgrade.
void _downgradeToV1(File dbFile) {
  final raw = sqlite.sqlite3.open(dbFile.path);
  raw.execute('ALTER TABLE public_reports DROP COLUMN is_current');
  raw.execute('DROP TABLE scoped_sync_snapshots');
  raw.execute('ALTER TABLE outbox_events DROP COLUMN origin_data_mode');
  raw.execute('ALTER TABLE outbox_events DROP COLUMN origin_scope_epoch');
  raw.execute('DROP TABLE public_road_graphs');
  raw.execute('DROP TABLE road_report_drafts');
  raw.execute('ALTER TABLE public_volcanoes DROP COLUMN activity_since_utc');
  raw.execute(
    'ALTER TABLE public_volcanoes DROP COLUMN activity_checked_at_utc',
  );
  raw.execute(
    'ALTER TABLE public_volcanoes DROP COLUMN activity_valid_until_utc',
  );
  raw.execute('ALTER TABLE public_reports DROP COLUMN visual_observation');
  raw.execute(
    'ALTER TABLE public_reports DROP COLUMN seismic_observations_json',
  );
  raw.execute('''
    INSERT INTO outbox_events (
      event_id, account_id, community_id, mode, type, subject_kind, subject_id,
      actor_id, device_id, key_id, lease_id, origin, canonical_body_bytes,
      signature_bytes, body_sha256_hex, status, local_created_at_utc
    ) VALUES (
      'legacy-event', 'account', 'community', 'operational', 'ACK_RECEIVED',
      'household', 'subject', 'actor', 'device', 'key', 'lease', 'direct',
      x'010203', x'040506', 'fixture-hash', 'pending', 1797163200
    )
  ''');
  raw.execute('''
    INSERT INTO public_reports (
      id, volcano_id, volcano_name, version_seq, source_label,
      freshness, data_mode
    ) VALUES ('legacy-1', 'v-1', 'Gunung Contoh', 5, 'SIMULASI',
              'live', 'fixture')
  ''');
  raw.execute('PRAGMA user_version = 1');
  raw.close();
}

void main() {
  group('WBS 2.07 legacy schema migration', () {
    late Directory tempDir;
    late File dbFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('jaga_migration_');
      dbFile = File('${tempDir.path}/jaga_v1.sqlite');

      // Create the full schema first, then strip it down to v1. The query forces
      // the lazy connection open so `createAll` actually runs before close.
      final current = JagaDatabase(NativeDatabase(dbFile));
      await current.select(current.publicReports).get();
      await current.close();
      _downgradeToV1(dbFile);
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test(
      'legacy reports are not trusted as current heads after upgrade',
      () async {
        final upgraded = JagaDatabase(NativeDatabase(dbFile));
        addTearDown(upgraded.close);

        final rows = await upgraded.select(upgraded.publicReports).get();
        expect(rows, hasLength(1), reason: 'rows are preserved, not dropped');
        expect(
          rows.single.isCurrent,
          isFalse,
          reason: 'unvalidated legacy rows must not inherit is_current = true',
        );
        expect(await PublicCache(upgraded).watchLatestReport().first, isNull);
      },
    );

    test(
      'legacy outbox bytes survive without inventing source provenance',
      () async {
        final upgraded = JagaDatabase(NativeDatabase(dbFile));
        addTearDown(upgraded.close);

        final event = await upgraded.select(upgraded.outboxEvents).getSingle();
        expect(event.eventId, 'legacy-event');
        expect(event.canonicalBodyBytes, [1, 2, 3]);
        expect(event.signatureBytes, [4, 5, 6]);
        expect(event.status, 'pending');
        expect(event.originDataMode, isNull);
        expect(event.originScopeEpoch, isNull);
        expect(await upgraded.select(upgraded.eventReceipts).get(), isEmpty);
        expect(upgraded.schemaVersion, 6);
      },
    );
  });

  group('WBS 2.07 syncNow single-flight', () {
    late JagaDatabase db;

    setUp(() {
      db = JagaDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('two concurrent refreshes share one network round trip', () async {
      final adapter = _CountingAdapter((path) async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        if (path.endsWith('/reports')) {
          return _json([
            {
              'id': 'r-1',
              'volcano_id': 'v-1',
              'version_seq': 1,
              'is_current': true,
              'freshness': 'partial',
              'source': 'SIMULASI',
              'mode': 'fixture',
            },
          ]);
        }
        if (path == '/api/v1/public/guides' || path == '/api/v1/public/sites') {
          return _json(const <Object?>[]);
        }
        return _json([
          {
            'id': 'v-1',
            'source_key': 'gunung-contoh',
            'name': 'Gunung Contoh',
            'latitude': -7.5,
            'longitude': 110.4,
            'coords_verified': true,
            'mode': 'fixture',
          },
        ]);
      });
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://jaga.test',
          responseType: ResponseType.json,
        ),
      );
      dio.httpClientAdapter = adapter;

      final repository = HttpJagaRepository(
        client: ApiClient(dio),
        database: db,
      );
      addTearDown(repository.dispose);

      final results = await Future.wait([
        repository.syncNow(),
        repository.syncNow(),
      ]);

      expect(results.every((r) => r.isSuccess), isTrue);
      expect(adapter.calls['/api/v1/public/volcanoes'], 1);
      expect(await PublicCache(db).watchCurrentReports().first, hasLength(1));
    });
  });
}
