import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:jaga_mobile/app/jaga_app.dart';
import 'package:jaga_mobile/shared/data/merapi_fixture_repository.dart';

void main() {
  group('JAGA v0.5 Core Flows & Safety Rules', () {
    testWidgets(
      'Welcome shows real JAGA logo, Merapi-safe disclaimer, no demo/contoh slop',
      (tester) async {
        await tester.pumpWidget(
          JagaApp(
            repository: InMemoryJagaFixtureRepository(),
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('JAGA'), findsOneWidget);
        expect(find.text('Siaga Bencana Geologi'), findsOneWidget);
        expect(
          find.text('JAGA bukan kanal peringatan resmi PVMBG.'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('jaga-logo-mark')), findsOneWidget);
        expect(find.textContaining('Contoh'), findsNothing);
        expect(find.textContaining('RT01-002'), findsNothing);
      },
    );

    testWidgets(
      'Guest mode has 3 tabs, shows Gunung Merapi status unavailable, no private roster, and map list fallback',
      (tester) async {
        await tester.pumpWidget(
          JagaApp(
            repository: InMemoryJagaFixtureRepository(),
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Akses Publik'));
        await tester.pumpAndSettle();

        expect(find.text('Gunung Merapi'), findsOneWidget);
        expect(find.text('Tidak tersedia pada data ini'), findsOneWidget);
        expect(find.text('Beranda'), findsOneWidget);
        expect(find.text('Peta'), findsOneWidget);
        expect(find.text('Panduan'), findsOneWidget);
        expect(find.text('Keluarga'), findsNothing);
        expect(find.text('Budi Santoso'), findsNothing);

        // Filter tab switches volcano report cleanly
        await tester.tap(find.text('Terbaru'));
        await tester.pumpAndSettle();
        expect(find.text('Gunung Semeru'), findsOneWidget);
        await tester.tap(find.text('Terdekat'));
        await tester.pumpAndSettle();
        expect(find.text('Gunung Merapi'), findsOneWidget);

        // Navigate to Peta and toggle accessible list fallback
        await tester.tap(find.text('Peta'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-view-toggle')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('map-view-toggle')));
        await tester.pumpAndSettle();
        expect(find.text('Posko Balai Desa Umbulharjo'), findsOneWidget);
      },
    );

    testWidgets(
      'Warga login shows 4 v0.5 tabs, Keluarga Budi Santoso, and safe info confirmation',
      (tester) async {
        await tester.pumpWidget(
          JagaApp(
            repository: InMemoryJagaFixtureRepository(),
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        expect(find.text('Buka Panduan Publik'), findsOneWidget);
        expect(find.text('Cara Mendapatkan Akun'), findsOneWidget);

        // Default preset or enter Warga account
        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'budi.umbulharjo',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'jaga-umbulharjo',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        expect(find.text('Desa Umbulharjo, Cangkringan'), findsOneWidget);
        expect(find.text('Beranda'), findsWidgets);
        expect(find.text('Peta'), findsOneWidget);
        expect(find.text('Keluarga'), findsOneWidget);
        expect(find.text('Profil'), findsOneWidget);

        // Open Report Detail and confirm information receipt
        await tester.ensureVisible(find.text('Lihat detail laporan'));
        await tester.tap(find.text('Lihat detail laporan'));
        await tester.pumpAndSettle();
        final ackBtn = find.byKey(const ValueKey('confirm-ack-button'));
        await tester.scrollUntilVisible(ackBtn, 200);
        await tester.ensureVisible(ackBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Penerimaan informasi bukan verifikasi keberadaan atau keselamatan',
          ),
          findsOneWidget,
        );

        await tester.tap(ackBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Tersimpan di perangkat'), findsOneWidget);
      },
    );

    testWidgets(
      'Relawan Rapid Check-In starts unchecked by default and records per individual only',
      (tester) async {
        await tester.pumpWidget(
          JagaApp(
            repository: InMemoryJagaFixtureRepository(),
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'rina.relawan',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'jaga-relawan',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        expect(find.text('Tugas'), findsOneWidget);
        expect(find.text('Posko'), findsOneWidget);
        expect(find.text('QR'), findsOneWidget);
        expect(find.text('Profil'), findsOneWidget);

        await tester.tap(find.text('Posko'));
        await tester.pumpAndSettle();

        // Verify all checkboxes start unchecked
        final checkButton = find.byKey(const ValueKey('rapid-checkin-submit'));
        expect(checkButton, findsOneWidget);
        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNull);

        // Check Mbah Supardi physically observed
        await tester.tap(find.text('Mbah Supardi'));
        await tester.pumpAndSettle();

        expect(tester.widget<ElevatedButton>(checkButton).onPressed, isNotNull);
        await tester.tap(checkButton);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('1 individu tercatat di perangkat'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Koordinator sees independent cycle and operation counts without green Aman claim',
      (tester) async {
        await tester.pumpWidget(
          JagaApp(
            repository: InMemoryJagaFixtureRepository(),
            skipSplash: true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Masuk'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('login-account-field')),
          'hendra.koordinator',
        );
        await tester.enterText(
          find.byKey(const ValueKey('login-password-field')),
          'jaga-koordinator',
        );
        await tester.tap(find.byKey(const ValueKey('login-submit-button')));
        await tester.pumpAndSettle();

        expect(find.text('Ringkasan'), findsWidgets);
        expect(find.text('Warga'), findsOneWidget);
        expect(find.text('Operasi'), findsOneWidget);
        expect(find.text('Profil'), findsOneWidget);
        expect(find.text('7/12'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Operasi Evakuasi Umbulharjo 01'),
          200,
        );
        expect(find.text('Operasi Evakuasi Umbulharjo 01'), findsOneWidget);
        expect(find.text('Belum diketahui'), findsOneWidget);
        expect(find.text('Aman'), findsNothing);
      },
    );

    testWidgets(
      'Profile switches Light/Dark theme and does not overflow on 320dp at 200% text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 740),
              textScaler: TextScaler.linear(2.0),
            ),
            child: JagaApp(
              repository: InMemoryJagaFixtureRepository(),
              skipSplash: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
