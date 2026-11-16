import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pulsepath/models/gps_signal.dart';
import 'package:pulsepath/services/map_recenter_animation.dart';
import 'package:pulsepath/widgets/gps_accuracy_layer.dart';

void main() {
  test('accuracy is the reported meter radius and expires with GPS', () {
    final now = DateTime.now();
    expect(
      GpsAccuracyLayer.radius(GpsSignal(accuracy: 37, updatedAt: now), now),
      37,
    );
    expect(
      GpsAccuracyLayer.radius(
        GpsSignal(
          accuracy: 37,
          updatedAt: now.subtract(const Duration(seconds: 31)),
        ),
        now,
      ),
      isNull,
    );
    expect(
      GpsAccuracyLayer.radius(
        GpsSignal(accuracy: double.nan, updatedAt: now),
        now,
      ),
      isNull,
    );
    expect(
      GpsAccuracyLayer.radius(GpsSignal(accuracy: -1, updatedAt: now), now),
      isNull,
    );
    expect(
      GpsAccuracyLayer.radius(
        GpsSignal(accuracy: 5, updatedAt: now, unavailable: true),
        now,
      ),
      isNull,
    );
    expect(GpsAccuracyLayer.radius(const GpsSignal(accuracy: 5), now), isNull);
  });
  test('rotation follows the short arc across north', () {
    expect(MapRecenterAnimation.angle(350, 10, .5), closeTo(360, .001));
    expect(MapRecenterAnimation.angle(10, 350, .5), closeTo(0, .001));
  });
  testWidgets(
    'camera moves progressively, ends at target and cancellation preserves gesture',
    (t) async {
      final map = MapController();
      await t.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 400,
            height: 600,
            child: FlutterMap(
              mapController: map,
              options: const MapOptions(
                initialCenter: LatLng(55, 83),
                initialZoom: 10,
              ),
              children: const [],
            ),
          ),
        ),
      );
      final animation = MapRecenterAnimation(vsync: t, map: map);
      animation.start(
        target: () => const LatLng(55.01, 83.01),
        zoom: 17,
        rotation: () => 0,
        offset: () => Offset.zero,
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 375));
      expect(map.camera.zoom, greaterThan(10));
      expect(map.camera.zoom, lessThan(17));
      await t.pump(const Duration(milliseconds: 500));
      expect(map.camera.zoom, closeTo(17, .001));
      expect(map.camera.center.latitude, closeTo(55.01, .00001));
      animation.start(
        target: () => const LatLng(55.02, 83.02),
        zoom: 18,
        rotation: () => 0,
        offset: () => Offset.zero,
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      animation.cancel();
      map.move(const LatLng(54, 82), 12);
      await t.pump(const Duration(seconds: 1));
      expect(map.camera.zoom, 12);
      expect(map.camera.center.latitude, 54);
      animation.start(
        target: () => const LatLng(55, 83),
        zoom: 16,
        rotation: () => 0,
        offset: () => Offset.zero,
        reducedMotion: true,
      );
      expect(animation.isAnimating, false);
      expect(map.camera.zoom, 16);
      animation.dispose();
      await t.pumpWidget(const SizedBox());
      map.dispose();
    },
  );
  testWidgets(
    'accuracy circle keeps ground meters while zoom and radius change',
    (t) async {
      final point = ValueNotifier(const LatLng(55, 83));
      final signal = ValueNotifier(
        GpsSignal(accuracy: 50, updatedAt: DateTime.now()),
      );
      final map = MapController();
      await t.pumpWidget(
        MaterialApp(
          home: FlutterMap(
            mapController: map,
            options: const MapOptions(
              initialCenter: LatLng(55, 83),
              initialZoom: 12,
            ),
            children: [GpsAccuracyLayer(position: point, signal: signal)],
          ),
        ),
      );
      CircleMarker circle() =>
          t.widget<CircleLayer>(find.byType(CircleLayer)).circles.single;
      expect(circle().radius, 50);
      expect(circle().useRadiusInMeter, true);
      map.move(point.value, 17);
      await t.pump();
      expect(circle().radius, 50);
      signal.value = GpsSignal(accuracy: 8, updatedAt: DateTime.now());
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      expect(circle().radius, greaterThan(8));
      expect(circle().radius, lessThan(50));
      await t.pump(const Duration(milliseconds: 300));
      expect(circle().radius, 8);
      signal.value = const GpsSignal(unavailable: true);
      await t.pump();
      expect(find.byType(CircleLayer), findsNothing);
      await t.pumpWidget(const SizedBox());
      point.dispose();
      signal.dispose();
      map.dispose();
    },
  );
}
