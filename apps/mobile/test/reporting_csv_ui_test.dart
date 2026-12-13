import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/app/state/app_controller.dart';
import 'package:jaga_mobile/app/theme/jaga_theme.dart';
import 'package:jaga_mobile/core/core.dart';
import 'package:jaga_mobile/features/koordinator/koordinator_shell.dart';
import 'package:jaga_mobile/features/koordinator/reporting_csv_screen.dart';
import 'package:material_ui/material_ui.dart';

const _community = '00000000-0000-4000-8000-000000000003';
const _account = '00000000-0000-4000-8000-000000000001';
const _membership = '00000000-0000-4000-8000-000000000002';
const _device = '00000000-0000-4000-8000-000000000005';
const _lease = '00000000-0000-4000-8000-000000000006';
const _serverKey = '00000000-0000-4000-8000-000000000007';
const _area1 = '00000000-0000-4000-8000-000000000101';

String _utc(DateTime value) => value.toUtc().toIso8601String();

class _ReportingTransport implements HttpClientAdapter {
  String role = 'coordinator';
  String? lastCommitIdempotencyKey;
  int commitCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/api/v1/reports/aggregate/export' &&
        options.queryParameters['format'] == 'csv') {
      return ResponseBody.fromString(
        'area_label,total_households,total_residents,elderly_count,child_or_infant_count,active_needs_count,verified_needs_count,compatibility_notice\n'
        '"RT 01",6,12,<5,0,<5,0,"Data agregat internal; belum terverifikasi kompatibel dengan sistem pemerintah."\n',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/csv; charset=utf-8'],
        },
      );
    }

    final (status, data) = await _route(options);
    return ResponseBody.fromString(
      jsonEncode(
        status >= 400
            ? data
            : {
                'data': data,
                'meta': {
                  'request_id': 'rep-req',
                  'server_time': _utc(DateTime.now()),
                  'mode': 'fixture',
                  'scope_epoch': 2,
                },
              },
      ),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  Future<(int, Object)> _route(RequestOptions options) async {
    switch (options.path) {
      case '/api/v1/auth/login':
        return (
          200,
          {
            'account_id': _account,
            'membership_id': _membership,
            'community_id': _community,
            'role': role,
            'area_id': null,
            'household_id': null,
            'must_change_password': false,
            'device_registered': false,
            'access_token': 'rep-access',
            'access_expires_in': 900,
            'refresh_token': 'rep-refresh',
            'refresh_expires_in': 86400,
          },
        );
      case '/api/v1/devices/provision':
        final keyId = (options.data as Map)['key_id'] as String;
        final engine = Ed25519();
        final server = await engine.newKeyPair();
        final publicKey = await server.extractPublicKey();
        final now = DateTime.now().toUtc();
        final issued = _utc(now);
        final expires = _utc(now.add(const Duration(hours: 24)));
        final claims = JcsCanonicalizer.canonicalizeToBytes({
          'v': 2,
          'actor_id': _account,
          'community_id': _community,
          'membership_id': _membership,
          'device_id': _device,
          'key_id': keyId,
          'lease_id': _lease,
          'scope_epoch': 2,
          'roster_version': 1,
          'server_key_id': _serverKey,
          'issued_at': issued,
          'expires_at': expires,
        });
        final signature = await engine.sign([
          ...utf8.encode('JAGA-LEASE-V2\u0000'),
          ...claims,
        ], keyPair: server);
        return (
          201,
          {
            'device_id': _device,
            'key_id': keyId,
            'lease': {
              'lease_id': _lease,
              'claims_b64': Jaga2Codec.encodeBase64UrlNoPad(claims),
              'signature_b64': Jaga2Codec.encodeBase64UrlNoPad(signature.bytes),
              'server_key_id': _serverKey,
              'server_public_key_b64': Jaga2Codec.encodeBase64UrlNoPad(
                publicKey.bytes,
              ),
              'issued_at': issued,
              'expires_at': expires,
              'scope_epoch': 2,
              'roster_version': 1,
            },
          },
        );
      case '/api/v1/reports/aggregate/export':
        return (
          200,
          {
            'mode': 'operational',
            'suppression_threshold': 5,
            'compatibility_notice':
                'Data agregat internal; belum terverifikasi kompatibel dengan sistem pemerintah.',
            'areas': [
              {
                'area_id': _area1,
                'area_label': '=RT 01',
                'total_households': 6,
                'total_residents': 12,
                'elderly_count': null,
                'child_or_infant_count': 0,
                'active_needs_count': null,
                'verified_needs_count': 0,
                'suppressed_fields': ['elderly_count', 'active_needs_count'],
              },
            ],
          },
        );
      case '/api/v1/roster/import/preview':
        return (
          200,
          {
            'total_rows': 2,
            'valid_rows': 1,
            'duplicate_rows': 0,
            'invalid_rows': 1,
            'can_commit': false,
            'rows': [
              {
                'row_number': 2,
                'area_label': 'RT 01',
                'household_code': 'KK-99',
                'display_name': 'Siti Rahma',
                'age_band': 'ELDERLY',
                'status': 'valid',
                'reason': null,
              },
              {
                'row_number': 3,
                'area_label': '',
                'household_code': '',
                'display_name': '',
                'age_band': '',
                'status': 'invalid',
                'reason': 'Jumlah kolom tidak sesuai header.',
              },
            ],
          },
        );
      case '/api/v1/roster/import/commit':
        commitCalls++;
        lastCommitIdempotencyKey =
            options.headers['Idempotency-Key'] as String?;
        return (
          201,
          {
            'imported_households': 1,
            'imported_residents': 1,
            'skipped_duplicates': 0,
          },
        );
      case '/api/v1/public/volcanoes':
      case '/api/v1/public/guides':
      case '/api/v1/public/sites':
        return (200, const <Object>[]);
      default:
        return (
          404,
          {
            'error': {
              'code': 'NOT_FOUND',
              'message': 'Not mocked',
              'request_id': 'rep-req',
            },
          },
        );
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('WBS 4.06 Aggregate Reporting & CSV Import', () {
    test(
      'HttpJagaRepository parses suppressed aggregates, neutralizes CSV formulas, sends Idempotency-Key, and enforces role/mode guards',
      () async {
        final db = JagaDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final secrets = InMemorySecretStore();
        final transport = _ReportingTransport();
        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.test'))
          ..httpClientAdapter = transport;
        final client = ApiClient(dio);
        final authApi = AuthApi(client);
        final sessionClient = AuthSessionClient(
          api: authApi,
          store: SessionStore(secrets),
          deviceKeys: DeviceKeyManager(secrets),
        );
        final repo = HttpJagaRepository(
          client: client,
          database: db,
          sessionClient: sessionClient,
          projectionSecrets: secrets,
          authApi: authApi,
        );
        addTearDown(repo.dispose);

        expect(
          await repo.login(
            username: 'koordinator',
            password: 'password',
            deviceLabel: 'Tablet',
          ),
          isA<AppSuccess<SessionState>>(),
        );

        // Operational aggregate fetch preserves small-cell nulls & sanitizes CSV formulas.
        final exportRes = await repo.fetchAggregateExport();
        expect(exportRes, isA<AppSuccess<AggregateExportView>>());
        final view = exportRes.dataOrNull!;
        expect(view.suppressionThreshold, 5);
        expect(view.compatibilityNotice, contains('belum terverifikasi'));
        expect(view.areas.single.elderlyCount, isNull);
        expect(view.areas.single.hasSuppressedCells, isTrue);
        final sanitizedCsv = view.toCsvString();
        expect(sanitizedCsv, contains('"\'=RT 01"'));
        expect(sanitizedCsv, contains(',<5,0,<5,0,'));

        // Backend CSV download endpoint works cleanly.
        final csvRes = await repo.exportAggregateCsv();
        expect(csvRes, isA<AppSuccess<String>>());
        expect(csvRes.dataOrNull, contains('area_label,total_households'));

        // Preview parses empty strings on invalid rows without throwing malformedPayload.
        final previewRes = await repo.previewCsvImport(
          csvContent:
              'area_label,household_code,display_name,age_band\nRT 01,KK-99,Siti Rahma,ELDERLY\nbad',
        );
        expect(previewRes, isA<AppSuccess<CsvImportPreviewView>>());
        expect(previewRes.dataOrNull!.canCommit, isFalse);
        expect(
          previewRes.dataOrNull!.rows.last.status,
          CsvPreviewRowStatus.invalid,
        );

        // Commit forwards Idempotency-Key header.
        const idemKey = '11111111-1111-4111-8111-111111111111';
        final commitRes = await repo.commitCsvImport(
          csvContent:
              'area_label,household_code,display_name,age_band\nRT 01,KK-99,Siti Rahma,ELDERLY',
          idempotencyKey: idemKey,
        );
        expect(commitRes, isA<AppSuccess<CsvImportCommitResult>>());
        expect(commitRes.dataOrNull!.importedResidents, 1);
        expect(transport.lastCommitIdempotencyKey, idemKey);

        // Rejects drill mode fail-closed.
        final drillErr = await repo.fetchAggregateExport(mode: AppMode.drill);
        expect(drillErr, isA<AppError<AggregateExportView>>());

        // Rejects non-coordinator roles fail-closed.
        transport.role = 'resident';
        final wargaRepo = HttpJagaRepository(
          client: client,
          database: JagaDatabase(NativeDatabase.memory()),
          sessionClient: AuthSessionClient(
            api: authApi,
            store: SessionStore(InMemorySecretStore()),
            deviceKeys: DeviceKeyManager(InMemorySecretStore()),
          ),
          projectionSecrets: InMemorySecretStore(),
          authApi: authApi,
        );
        addTearDown(wargaRepo.dispose);
        await wargaRepo.login(
          username: 'warga',
          password: 'password',
          deviceLabel: 'HP',
        );
        final wargaDenied = await wargaRepo.fetchAggregateExport();
        expect(wargaDenied, isA<AppError<AggregateExportView>>());
        expect((wargaDenied as AppError).failure.code, 'FORBIDDEN');
      },
    );

    testWidgets(
      'ReportingCsvScreen renders suppressed summary, compatibility disclosure, validates & commits CSV, and guards drill mode',
      (tester) async {
        final sharedCsvOutputs = <String>[];
        final repo = FakeJagaRepository();
        final controller = AppController(
          repository: repo,
          shareTextHandler: (text) async => sharedCsvOutputs.add(text),
        );
        addTearDown(() async {
          controller.dispose();
          repo.dispose();
        });

        expect(
          await controller.signIn(
            username: 'koor_desa',
            password: 'demo-password',
          ),
          isTrue,
        );
        await tester.pump();

        await tester.pumpWidget(
          MaterialApp(
            theme: JagaTheme.light(),
            home: ReportingCsvScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('reporting-compatibility-notice')),
          findsOneWidget,
        );
        expect(find.textContaining('belum terverifikasi'), findsOneWidget);
        expect(find.textContaining('< 5 (disembunyikan)'), findsWidgets);

        final exportBtn = find.byKey(
          const ValueKey('reporting-export-csv-button'),
        );
        await tester.ensureVisible(exportBtn);
        await tester.tap(exportBtn);
        await tester.pumpAndSettle();
        expect(
          sharedCsvOutputs,
          hasLength(1),
          reason: 'controller.lastError=${controller.lastError}',
        );
        expect(sharedCsvOutputs.single, contains('<5'));

        // Switch to CSV import tab.
        await tester.tap(find.byKey(const ValueKey('reporting-tab-import')));
        await tester.pumpAndSettle();

        // Preview invalid row -> commit disabled.
        await tester.enterText(
          find.byKey(const ValueKey('csv-import-input')),
          'area_label,household_code,display_name,age_band\n'
          '"RT 01, Desa Tanjungreka",RT01-HH99,Warga Invalid,\n',
        );
        final previewBtn = find.byKey(const ValueKey('csv-preview-button'));
        await tester.ensureVisible(previewBtn);
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Perlu diperbaiki: 1'),
          findsOneWidget,
          reason: 'err1=${controller.lastError}',
        );
        final disabledCommit = tester.widget<FilledButton>(
          find.byKey(const ValueKey('csv-commit-button')),
        );
        expect(disabledCommit.onPressed, isNull);

        // Fix CSV row and add duplicate in file -> preview shows 1 valid & 1 duplicate, commit enabled.
        await tester.enterText(
          find.byKey(const ValueKey('csv-import-input')),
          'area_label,household_code,display_name,age_band\n'
          '"RT 01, Desa Tanjungreka",RT01-HH99,Mbah Karso,ELDERLY\n'
          '"RT 01, Desa Tanjungreka",RT01-HH99,Mbah Karso,ELDERLY\n',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(previewBtn);
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        final summaryCard = find.byKey(
          const ValueKey('csv-preview-summary-card'),
        );
        await tester.ensureVisible(summaryCard);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Siap disimpan: 1'),
          findsOneWidget,
          reason:
              'err2=${controller.lastError}; preview=${controller.csvPreview?.validRows}/${controller.csvPreview?.invalidRows}',
        );
        expect(find.textContaining('Duplikat dilewati: 1'), findsOneWidget);
        final commitBtn = find.byKey(const ValueKey('csv-commit-button'));
        expect(tester.widget<FilledButton>(commitBtn).onPressed, isNotNull);

        await tester.ensureVisible(commitBtn);
        await tester.tap(commitBtn);
        await tester.pumpAndSettle();

        final commitBanner = find.byKey(
          const ValueKey('csv-commit-result-banner'),
        );
        await tester.ensureVisible(commitBanner);
        await tester.pumpAndSettle();
        expect(commitBanner, findsOneWidget);
        expect(
          find.textContaining('1 keluarga dan 1 warga ditambahkan'),
          findsOneWidget,
        );
        expect(
          controller.scopedResidents.any((r) => r.displayName == 'Mbah Karso'),
          isTrue,
        );

        // Drill mode blocks aggregate reporting & CSV import fail-closed.
        controller.setDrillMode(true);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('reporting-drill-guard-card')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'KoordinatorShell opens ReportingCsvScreen and passes 320dp 200% textScale QA in light & dark themes',
      (tester) async {
        for (final brightness in Brightness.values) {
          final repo = FakeJagaRepository();
          final controller = AppController(repository: repo);
          expect(
            await controller.signIn(
              username: 'koor_desa',
              password: 'demo-password',
            ),
            isTrue,
          );

          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;

          final theme = brightness == Brightness.light
              ? JagaTheme.light()
              : JagaTheme.dark();

          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: MaterialApp(
                theme: theme,
                home: ReportingCsvScreen(controller: controller),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey('reporting-tab-import')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Verify KoordinatorShell button wiring.
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: KoordinatorShell(controller: controller),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Operasi').last);
          await tester.pumpAndSettle();
          final openReporting = find.byKey(
            const ValueKey('coordinator-open-reporting-button'),
          );
          await tester.scrollUntilVisible(
            openReporting,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -180),
          );
          await tester.pumpAndSettle();
          await tester.tap(openReporting);
          await tester.pumpAndSettle();
          expect(find.byType(ReportingCsvScreen), findsOneWidget);
          expect(tester.takeException(), isNull);

          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          controller.dispose();
          repo.dispose();
        }
      },
    );
  });
}
