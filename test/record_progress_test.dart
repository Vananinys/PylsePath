import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pulsepath/models/activity_type.dart';
import 'package:pulsepath/models/saved_route.dart';
import 'package:pulsepath/services/record_progress.dart';
import 'package:pulsepath/widgets/personal_records_panel.dart';
import 'package:pulsepath/ui/app_theme.dart';

import 'support/load_ui_fonts.dart';

SavedRoute ride(
  String id, {
  double km = 10,
  DateTime? date,
  String? remote,
  ActivityType type = ActivityType.cycling,
  String? localDay,
}) => SavedRoute(
  localId: id,
  remoteId: remote,
  title: 'Поездка $id',
  distance: '$km км',
  duration: '30 мин',
  distanceMeters: km * 1000,
  durationSeconds: 1800,
  surfaceSummary: '',
  finishPoint: const LatLng(56, 84),
  routePoints: const [],
  activityType: type,
  createdAt: date,
  activityLocalDay: localDay,
);
void main() {
  setUpAll(loadUiFonts);
  final now = DateTime(2026, 1, 15);
  for (final brightness in Brightness.values) {
    testWidgets('Records visual preview and period selection: $brightness', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const key = Key('records-preview');
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: pulsePathTheme(brightness: brightness),
            home: Scaffold(
              appBar: AppBar(title: const Text('Рекорды')),
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: PersonalRecordsPanel(
                  rides: [
                    ride('Набережная', date: DateTime(2026, 1, 10)),
                    ride('Парк', km: 20, date: DateTime(2025, 12, 10)),
                  ],
                  now: now,
                  onOpen: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Этот месяц'));
      await tester.pumpAndSettle();
      expect(find.text('10,0 км'), findsOneWidget);
      expect(find.text('Тренировок за выбранный период: 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(key))
            .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/qa').create(recursive: true);
        await File('build/qa/records-${brightness.name}.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.pumpWidget(const SizedBox());
    });
  }
  test('Activity, missing dates and future records cannot inflate monthly progress', () {
    final rows = [
      ride('jan', date: DateTime(2026, 1, 10)),
      ride('dec', km: 20, date: DateTime(2025, 12, 10)),
      ride('old', km: 100),
      ride('future', km: 500, date: DateTime(2027, 1, 1)),
      ride(
        'run',
        km: 300,
        date: DateTime(2026, 1, 10),
        type: ActivityType.running,
      ),
    ];
    final result = RecordProgress.calculate(
      rows,
      activity: ActivityType.cycling,
      now: now,
    );
    expect(result.kilometers, 130);
    expect(result.undated, 1);
    expect(result.current.kilometers, 10);
    expect(result.previous.kilometers, 20);
    expect(result.bestMonth!.date, DateTime(2025, 12));
    final month = RecordProgress.calculate(
      rows,
      activity: ActivityType.cycling,
      period: RecordPeriod.month,
      now: now,
    );
    expect(month.rides.map((r) => r.localId), ['jan']);
    expect(month.records.firstWhere((r) => r.key == 'distance').value, 10);
  });
  test('Local/cloud duplicates count once and empty remote ids do not merge unrelated rides', () {
    final result = RecordProgress.calculate(
      [
        ride('a', remote: 'server'),
        ride('b', remote: 'server'),
        ride('a'),
        ride('c', remote: ''),
        ride('d', remote: ''),
      ],
      activity: ActivityType.cycling,
      now: now,
    );
    expect(result.rides.length, 3);
    expect(result.kilometers, 30);
  });
  test('Recorded local calendar month is stable and invalid dates fall back safely', () {
    expect(
      RecordProgress.day(
        ride('a', date: DateTime(2026, 1, 1), localDay: '2025-12-31'),
      ),
      DateTime(2025, 12, 31),
    );
    expect(RecordProgress.day(ride('a', localDay: '2026-02-31')), isNull);
  });
  test('Negative and nonfinite distances do not poison totals or records', () {
    final result = RecordProgress.calculate(
      [
        ride('bad', km: double.infinity),
        ride('negative', km: -2),
        ride('good', km: 5),
      ],
      activity: ActivityType.cycling,
      now: now,
    );
    expect(result.kilometers, 5);
    expect(result.records.firstWhere((r) => r.key == 'distance').value, 5);
  });
  test('Year filter and tied best months are deterministic', () {
    final result = RecordProgress.calculate(
      [
        ride('dec', date: DateTime(2025, 12, 1)),
        ride('jan', date: DateTime(2026, 1, 1)),
      ],
      activity: ActivityType.cycling,
      period: RecordPeriod.year,
      now: now,
    );
    expect(result.rides.map((r) => r.localId), ['jan']);
    expect(result.bestMonth!.date, DateTime(2026, 1));
  });
  testWidgets('Records panel fits 360px at 200% and opens the source workout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SavedRoute? opened;
    final source = ride('source', date: DateTime(2026, 1, 10));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: PersonalRecordsPanel(
                rides: [source],
                now: now,
                onOpen: (r) => opened = r,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Самая длинная тренировка'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Самая длинная тренировка'));
    expect(opened, source);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
