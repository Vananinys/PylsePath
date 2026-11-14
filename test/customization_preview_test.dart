import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulsepath/ui/app_appearance.dart';
import 'package:pulsepath/ui/app_style.dart';
import 'package:pulsepath/ui/app_theme.dart';
import 'package:pulsepath/screens/interface_style_screen.dart';

import 'support/load_ui_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadUiFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppAppearance.instance.load();
  });
  test(
    'Legacy theme is retained and custom style survives a restart',
    () async {
      SharedPreferences.setMockInitialValues({
        AppAppearance.preferenceKey: 'dark',
        'unrelated-user-data': 'keep',
      });
      final a = AppAppearance();
      await a.load();
      expect(a.mode, ThemeMode.dark);
      await a.apply(
        ThemeMode.dark,
        const AppStyle(
          palette: AppPalette.ocean,
          amoled: true,
          chatText: 19,
          focus: WorkoutFocus.distance,
          weather: false,
        ),
      );
      final b = AppAppearance();
      await b.load();
      expect(b.style.palette, AppPalette.ocean);
      expect(b.style.amoled, true);
      expect(b.style.chatText, 19);
      expect(b.style.focus, WorkoutFocus.distance);
      expect(b.style.weather, false);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'unrelated-user-data',
        ),
        'keep',
      );
      a.dispose();
      b.dispose();
    },
  );
  test(
    'Damaged settings preserve legacy theme and use readable defaults',
    () async {
      SharedPreferences.setMockInitialValues({
        AppAppearance.preferenceKey: 'dark',
        AppAppearance.styleKey: 'broken',
      });
      final a = AppAppearance();
      await a.load();
      expect(a.mode, ThemeMode.dark);
      expect(a.style.palette, AppPalette.forest);
      expect(
        (await SharedPreferences.getInstance()).getString(
          AppAppearance.styleKey,
        ),
        'broken',
      );
      final repaired = AppStyle.fromJson({
        'palette': 'unknown',
        'chatText': 300,
      });
      expect(repaired.chatText, 20);
      a.dispose();
    },
  );
  test('Queued saves restore the last complete choice', () async {
    final a = AppAppearance();
    await Future.wait([
      a.apply(ThemeMode.light, const AppStyle(palette: AppPalette.ocean)),
      a.apply(ThemeMode.dark, const AppStyle(palette: AppPalette.berry)),
    ]);
    final b = AppAppearance();
    await b.load();
    expect(b.mode, ThemeMode.dark);
    expect(b.style.palette, AppPalette.berry);
    a.dispose();
    b.dispose();
  });
  for (final palette in AppPalette.values) {
    test('${palette.label} keeps text contrast in light, dark and AMOLED', () {
      for (final brightness in Brightness.values) {
        final t = pulsePathTheme(
          brightness: brightness,
          style: AppStyle(palette: palette, amoled: true),
        );
        double contrast(Color a, Color b) {
          final x = a.computeLuminance(), y = b.computeLuminance();
          return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
        }

        expect(
          contrast(t.colorScheme.onSurface, t.colorScheme.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrast(t.colorScheme.onPrimary, t.colorScheme.primary),
          greaterThanOrEqualTo(4.5),
        );
        if (brightness == Brightness.dark)
          expect(t.scaffoldBackgroundColor, Colors.black);
      }
    });
  }
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'Style preview fits 360px at $scale and saves only after apply',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const key = Key('customization-shot');
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: const RepaintBoundary(
                key: key,
                child: InterfaceStyleScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Ночной'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ночной'));
        await tester.pumpAndSettle();
        expect(AppAppearance.instance.mode, ThemeMode.system);
        expect(
          (await SharedPreferences.getInstance()).getString(
            AppAppearance.styleKey,
          ),
          isNull,
        );
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          await tester.tap(find.text('Применить оформление'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();
        expect(AppAppearance.instance.mode, ThemeMode.dark);
        expect(AppAppearance.instance.style.amoled, true);
        expect(
          jsonDecode(
            (await SharedPreferences.getInstance()).getString(
              AppAppearance.styleKey,
            )!,
          )['palette'],
          'lavender',
        );
        if (scale == 1) {
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(key),
            );
            final img = await boundary.toImage();
            final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
            await Directory('build/qa').create(recursive: true);
            await File('build/qa/customization-preview.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            img.dispose();
          });
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('Leaving a draft keeps the previously saved appearance', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const InterfaceStyleScreen(),
                ),
              ),
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Ночной'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ночной'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await tester.pumpAndSettle();
    expect(find.text('Выйти без применения?'), findsOneWidget);
    await tester.tap(find.text('Выйти'));
    await tester.pumpAndSettle();
    expect(AppAppearance.instance.mode, ThemeMode.system);
    expect(
      (await SharedPreferences.getInstance()).getString(AppAppearance.styleKey),
      isNull,
    );
    expect(find.text('Открыть'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
