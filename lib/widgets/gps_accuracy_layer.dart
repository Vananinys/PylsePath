import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/gps_signal.dart';

/// Horizontal uncertainty in ground meters, independent of screen zoom.
class GpsAccuracyLayer extends StatelessWidget {
  const GpsAccuracyLayer({
    super.key,
    required this.position,
    required this.signal,
  });
  final ValueListenable<LatLng> position;
  final ValueListenable<GpsSignal> signal;
  static double? radius(GpsSignal signal, DateTime now) {
    final current = signal.checkedAt(now);
    final meters = current.accuracy;
    if (current.quality == GpsQuality.lost ||
        current.updatedAt == null ||
        meters == null ||
        !meters.isFinite ||
        meters < 0 ||
        meters > 20000000) {
      return null;
    }
    return meters;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([position, signal]),
    builder: (context, _) {
      final meters = radius(signal.value, DateTime.now());
      if (meters == null) return const SizedBox.shrink();
      final color = signal.value.quality == GpsQuality.good
          ? Theme.of(context).colorScheme.primary
          : Colors.orange;
      return TweenAnimationBuilder<double>(
        tween: Tween<double>(end: meters),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
        builder: (context, animatedRadius, _) => IgnorePointer(
          child: CircleLayer(
            circles: [
              CircleMarker(
                point: position.value,
                radius: animatedRadius,
                useRadiusInMeter: true,
                color: color.withValues(alpha: .10),
                borderColor: color.withValues(alpha: .40),
                borderStrokeWidth: 1,
              ),
            ],
          ),
        ),
      );
    },
  );
}
