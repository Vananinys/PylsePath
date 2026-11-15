import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:pulsepath/models/activity_type.dart';
import 'package:pulsepath/models/adventure_card_data.dart';
import 'package:pulsepath/models/saved_route.dart';
import 'package:pulsepath/models/workout_details.dart';
import 'package:pulsepath/ui/app_theme.dart';
import 'package:pulsepath/utils/adventure_photo.dart';
import 'package:pulsepath/widgets/adventure_share_card.dart';
import 'package:pulsepath/widgets/adventure_share_preview.dart';

import 'support/load_ui_fonts.dart';

SavedRoute source({List<LatLng>? points, List<int> gaps = const []}) =>
    SavedRoute(
      localId: 'adventure-test',
      activityType: ActivityType.cycling,
      title: 'Утро у реки',
      distance: '15,4 км',
      duration: '1 ч',
      distanceMeters: 15400,
      durationSeconds: 3600,
      elevationGainMeters: 215,
      surfaceSummary: '',
      finishPoint: const LatLng(56, 84),
      routePoints:
          points ??
          const [
            LatLng(56, 84),
            LatLng(56.01, 84.01),
            LatLng(56.02, 84),
            LatLng(56.015, 83.99),
          ],
      workoutDetails: WorkoutDetails(segmentStarts: gaps),
    );

Future<Uint8List> fixturePhoto() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 80, 60),
    Paint()..color = const Color(0xFF58AEAC),
  );
  canvas.drawCircle(
    const Offset(52, 20),
    10,
    Paint()..color = const Color(0xFFFFD884),
  );
  canvas.drawPath(
    Path()
      ..moveTo(0, 60)
      ..lineTo(30, 20)
      ..lineTo(80, 60)
      ..close(),
    Paint()..color = const Color(0xFF196B62),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(80, 60);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  setUpAll(loadUiFonts);
  test('Normalized trace preserves GPS gaps and never creates a route for missing/identical points', () {
    final trace = AdventureCardData.traceFor(source(gaps: [2]));
    expect(trace.length, 2);
    expect(
      trace
          .expand((s) => s)
          .every((p) => p.dx >= 0 && p.dx <= 1 && p.dy >= 0 && p.dy <= 1),
      isTrue,
    );
    expect(AdventureCardData.traceFor(source(points: [])), isEmpty);
    expect(
      AdventureCardData.traceFor(
        source(points: const [LatLng(56, 84), LatLng(56, 84)]),
      ),
      isEmpty,
    );
  });
  test('Explicit metric choices omit unselected values', () {
    final result = AdventureCardData.metricsFor(
      source(),
      distance: false,
      duration: false,
      elevation: true,
    );
    expect(result.map((m) => m.label), ['Набор высоты']);
    expect(result.single.value, '215 м');
  });
  testWidgets('Photo pixels are re-encoded and invalid images fail safely', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final photo = await prepareAdventurePhoto(await fixturePhoto());
      final codec = await ui.instantiateImageCodec(photo);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 80);
      expect(frame.image.height, 60);
      frame.image.dispose();
      codec.dispose();
      await expectLater(
        prepareAdventurePhoto(Uint8List.fromList([1, 2, 3])),
        throwsA(anything),
      );
    });
  });
  for (final brightness in Brightness.values) {
    for (final composition in AdventureComposition.values) {
      testWidgets(
        'Visual export ${composition.name} ${brightness.name} with photos and a long title',
        (tester) async {
          tester.view.physicalSize = const Size(360, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final bytes = await tester.runAsync(fixturePhoto);
          final data = AdventureCardData(
            title: 'Маленькое путешествие вдоль реки и через любимый парк',
            activity: 'Велосипед',
            metrics: AdventureCardData.metricsFor(source()),
            trace: AdventureCardData.traceFor(source()),
            photos: [bytes!, bytes],
          );
          const key = Key('adventure-visual');
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: pulsePathTheme(brightness: brightness),
                home: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: AdventureShareCard(
                      data: data,
                      composition: composition,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.runAsync(
            () => precacheImage(
              MemoryImage(bytes),
              tester.element(find.byType(AdventureShareCard)),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.runAsync(() async {
            final image = await tester
                .renderObject<RenderRepaintBoundary>(find.byKey(key))
                .toImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory('build/qa').create(recursive: true);
            await File(
              'build/qa/adventure-${composition.name}-${brightness.name}.png',
            ).writeAsBytes(png!.buffer.asUint8List());
            image.dispose();
          });
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
  testWidgets(
    'Empty track/photo layout fits a narrow editor at 200% text and cancel sends nothing',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => AdventureSharePreview(
                    route: source(points: []),
                    onShare: (_, _) async {
                      calls++;
                    },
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
      final card = tester.widget<AdventureShareCard>(
        find.byType(AdventureShareCard),
      );
      expect(card.data.trace, isEmpty);
      expect(card.data.photos, isEmpty);
      await tester.ensureVisible(find.text('Закрыть'));
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Photo limit, removal and invalid photo keep the editor usable', (
    tester,
  ) async {
    final photo = await tester.runAsync(fixturePhoto);
    var invalid = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: pulsePathTheme(),
        home: Scaffold(
          body: AdventureSharePreview(
            route: source(),
            pickPhoto: () async =>
                invalid ? Uint8List.fromList([1, 2, 3]) : photo,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> add(int count) async {
      final button = find.text('Добавить фото · $count/3');
      await tester.ensureVisible(button);
      await tester.tap(button);
      for (var i = 0; i < 60; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        if (find.text('Поделиться картинкой').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
    }

    await add(0);
    expect(
      tester
          .widget<AdventureShareCard>(find.byType(AdventureShareCard))
          .data
          .photos,
      isEmpty,
    );
    expect(find.textContaining('Не удалось открыть фото'), findsOneWidget);
    invalid = false;
    for (var i = 0; i < 3; i++) {
      await add(i);
    }
    expect(
      tester
          .widget<AdventureShareCard>(find.byType(AdventureShareCard))
          .data
          .photos
          .length,
      3,
    );
    final disabled = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Добавить фото · 3/3'),
    );
    expect(disabled.onPressed, isNull);
    await tester.ensureVisible(find.byTooltip('Убрать фото 2'));
    await tester.tap(find.byTooltip('Убрать фото 2'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AdventureShareCard>(find.byType(AdventureShareCard))
          .data
          .photos
          .length,
      2,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Editor exports exact visible choices as a 1080px PNG without controls',
    (tester) async {
      Uint8List? exported;
      final photo = await tester.runAsync(fixturePhoto);
      await tester.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          home: Scaffold(
            body: AdventureSharePreview(
              route: source(),
              pickPhoto: () async => photo,
              onShare: (bytes, origin) async {
                exported = bytes;
                expect(origin.width, greaterThan(0));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AdventureShareCard>(find.byType(AdventureShareCard))
            .data
            .trace,
        isEmpty,
      );
      await tester.ensureVisible(find.text('Схема трека'));
      await tester.tap(find.text('Схема трека'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Дистанция').last);
      await tester.tap(find.text('Дистанция').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Добавить фото · 0/3'));
      await tester.tap(find.text('Добавить фото · 0/3'));
      for (
        var i = 0;
        i < 100 &&
            tester
                .widget<AdventureShareCard>(find.byType(AdventureShareCard))
                .data
                .photos
                .isEmpty;
        i++
      ) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle();
      final card = tester.widget<AdventureShareCard>(
        find.byType(AdventureShareCard),
      );
      expect(card.data.trace, isNotEmpty);
      expect(card.data.photos.length, 1);
      expect(card.data.metrics.map((m) => m.label), ['В движении']);
      await tester.ensureVisible(find.text('Поделиться картинкой'));
      await tester.tap(find.text('Поделиться картинкой'));
      for (var i = 0; i < 100 && exported == null; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(exported, isNotNull);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find
            .ancestor(
              of: find.byType(AdventureShareCard),
              matching: find.byType(RepaintBoundary),
            )
            .first,
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(
          pixelRatio: 1080 / boundary.size.width,
        );
        final same = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        expect(exported, orderedEquals(same!.buffer.asUint8List()));
        final codec = await ui.instantiateImageCodec(exported!);
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 1080);
        frame.image.dispose();
        codec.dispose();
        await File('build/qa/adventure-export.png').writeAsBytes(exported!);
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
