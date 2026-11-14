import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pulsepath/models/saved_route.dart';
import 'package:pulsepath/models/activity_type.dart';
import 'package:pulsepath/models/workout_details.dart';
import 'package:pulsepath/services/workout_replay_navigation.dart';
import 'package:pulsepath/widgets/workout_replay_sheet.dart';

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulsepath/controllers/map_navigation_controller.dart';
import 'package:pulsepath/data/workout_history_repository.dart';

import 'start_draft_guard_test.dart' show uid, draft;
import 'support/load_ui_fonts.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:pulsepath/ui/app_theme.dart';

SavedRoute ride({List<LatLng>? points, List<int> starts = const []}) =>
    SavedRoute(
      localId: 'original',
      title: 'Вечерний круг',
      distance: '8 км',
      duration: '30 мин',
      surfaceSummary: '',
      finishPoint: const LatLng(56, 84),
      routePoints:
          points ??
          [
            const LatLng(56, 84),
            const LatLng(56.01, 84.01),
            const LatLng(56.02, 84.02),
          ],
      activityType: ActivityType.cycling,
      workoutDetails: WorkoutDetails(segmentStarts: starts),
    );
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadUiFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WorkoutHistoryRepository.resetInstancesForTesting();
  });
  test('Controller prepares track without starting, bookmarking or replacing a recovery draft', () async {
    final controller = MapNavigationController(ownerResolver: () => uid);
    addTearDown(controller.dispose);
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(draft('unfinished').toJson());
    await prefs.setString('workout_draft_$uid', raw);
    expect(controller.prepareReplayRoute(ride(starts: [2])), true);
    expect(controller.isWorkoutActive, false);
    expect(controller.isWorkoutPaused, false);
    expect(controller.isBookmarked, false);
    expect(controller.isNavigating, false);
    expect(controller.routeSegmentStarts, [2]);
    expect(prefs.getString('workout_draft_$uid'), raw);
    await expectLater(controller.startWorkoutSafely(), throwsStateError);
    expect(prefs.getString('workout_draft_$uid'), raw);
  });
  test('Active recording cannot be replaced by replay', () {
    final controller = MapNavigationController(ownerResolver: () => uid);
    addTearDown(controller.dispose);
    controller.loadSavedRoute(ride());
    controller.startWorkout();
    final session = controller.workoutSessionId;
    final points = List.of(controller.routePoints);
    expect(
      controller.prepareReplayRoute(
        ride(points: [const LatLng(1, 1), const LatLng(2, 2)]),
      ),
      false,
    );
    expect(controller.workoutSessionId, session);
    expect(controller.routePoints, points);
  });
  test('A replay cannot change the route while a safe start is awaiting its draft check', () async {
    final controller = MapNavigationController(ownerResolver: () => uid);
    addTearDown(controller.dispose);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'workout_draft_$uid',
      jsonEncode(draft('unfinished').toJson()),
    );
    final pending = controller.startWorkoutSafely();
    expect(controller.prepareReplayRoute(ride()), false);
    await expectLater(pending, throwsStateError);
  });
  test('Replay needs continuous, finite GPS geometry', () {
    expect(WorkoutReplayNavigation.hasTrack(ride()), true);
    expect(WorkoutReplayNavigation.hasTrack(ride(points: [])), false);
    expect(
      WorkoutReplayNavigation.hasTrack(
        ride(points: [const LatLng(1, 1), const LatLng(1, 1)]),
      ),
      false,
    );
    expect(
      WorkoutReplayNavigation.hasTrack(
        ride(points: [const LatLng(1, 1), const LatLng(2, 2)], starts: [1]),
      ),
      false,
    );
  });
  test(
    'Account change blocks a stale history request before calling the map',
    () {
      var calls = 0;
      final navigation = WorkoutReplayNavigation(
        currentOwner: () => 'new-owner',
      );
      navigation.attach(Object(), (_) {
        calls++;
        return null;
      });
      expect(navigation.prepare(ride(), owner: 'old-owner'), isNotNull);
      expect(calls, 0);
    },
  );
  test(
    'Replay supplies a snapshot preserving track gaps and never edits history',
    () {
      final navigation = WorkoutReplayNavigation(currentOwner: () => 'owner');
      final original = ride(starts: [2]);
      SavedRoute? received;
      navigation.attach(Object(), (r) {
        received = r;
        return null;
      });
      expect(navigation.prepare(original, owner: 'owner'), isNull);
      expect(identical(original, received), false);
      expect(received!.workoutDetails.segmentStarts, [2]);
      received!.routePoints.clear();
      expect(original.routePoints.length, 3);
      expect(original.localId, 'original');
    },
  );
  test('A late disposed map cannot detach a newer map', () {
    final navigation = WorkoutReplayNavigation(currentOwner: () => 'owner');
    final old = Object(), current = Object();
    navigation.attach(old, (_) => 'old');
    navigation.attach(current, (_) => 'current');
    navigation.detach(old);
    expect(navigation.prepare(ride(), owner: 'owner'), 'current');
    navigation.detach(current);
    expect(navigation.prepare(ride(), owner: 'owner'), isNotNull);
  });
  testWidgets(
    'Replay review shows gaps, previous metrics, explicit prepare and cancel at 200%',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showWorkoutReplaySheet(
                  context,
                  ride(starts: [2]),
                  owner: 'owner',
                ),
                child: const Text('Повтор'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Повтор'));
      await tester.pumpAndSettle();
      expect(find.text('Ранее: 8 км'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('К подготовке'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Пока не повторять'));
      await tester.tap(find.text('Пока не повторять'));
      await tester.pumpAndSettle();
      expect(find.text('Повтор'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Replay review visual layout on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const key = Key('replay-preview');
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: pulsePathTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showWorkoutReplaySheet(
                  context,
                  ride(starts: [2]),
                  owner: 'owner',
                ),
                child: const Text('Повтор'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Повтор'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/qa').create(recursive: true);
      await File('build/qa/workout-replay.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    await tester.pumpWidget(const SizedBox());
  });
}
