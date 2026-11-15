import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'saved_route.dart';

enum AdventureComposition {
  journey('Путешествие'),
  journal('Журнал'),
  minimal('Минимализм');

  const AdventureComposition(this.label);
  final String label;
}

class AdventureMetric {
  const AdventureMetric(this.label, this.value);
  final String label, value;
}

/// Only explicit export choices: no account, media paths or private notes.
class AdventureCardData {
  const AdventureCardData({
    required this.title,
    required this.activity,
    this.metrics = const [],
    this.trace = const [],
    this.photos = const [],
  });
  final String title, activity;
  final List<AdventureMetric> metrics;
  final List<List<Offset>> trace;
  final List<Uint8List> photos;

  static List<AdventureMetric> metricsFor(
    SavedRoute route, {
    bool distance = true,
    bool duration = true,
    bool elevation = false,
  }) {
    final km = route.distanceKm;
    final minutes = route.durationMin;
    return [
      if (distance && km.isFinite && km >= 0)
        AdventureMetric(
          'Дистанция',
          '${km.toStringAsFixed(1).replaceAll('.', ',')} км',
        ),
      if (duration && minutes.isFinite && minutes >= 0)
        AdventureMetric('В движении', _time((minutes * 60).round())),
      if (elevation &&
          route.elevationGainMeters.isFinite &&
          route.elevationGainMeters > 0)
        AdventureMetric(
          'Набор высоты',
          '${route.elevationGainMeters.round()} м',
        ),
    ];
  }

  static String _time(int seconds) {
    final hours = seconds ~/ 3600, minutes = (seconds % 3600) ~/ 60;
    return hours > 0
        ? '$hours ч ${minutes.toString().padLeft(2, '0')} мин'
        : '$minutes мин ${seconds % 60} с';
  }

  /// Normalize without retaining coordinates, skipping invalid points and never
  /// joining GPS gaps. Bound the total painter work even for very long rides.
  static List<List<Offset>> traceFor(SavedRoute route) {
    final segments = <List<Offset>>[];
    var segment = <Offset>[];
    final starts = route.workoutDetails.segmentStarts.toSet();
    double? longitude, cosine;
    for (var i = 0; i < route.routePoints.length; i++) {
      final point = route.routePoints[i];
      final valid =
          point.latitude.isFinite &&
          point.longitude.isFinite &&
          point.latitude.abs() <= 90 &&
          point.longitude.abs() <= 180;
      if (starts.contains(i) || !valid) {
        if (segment.length > 1) segments.add(segment);
        segment = [];
      }
      if (!valid) continue;
      longitude ??= point.longitude;
      cosine ??= math.cos(point.latitude * math.pi / 180).abs().clamp(.01, 1);
      segment.add(
        Offset(
          ((point.longitude - longitude + 540) % 360 - 180) * cosine,
          -point.latitude,
        ),
      );
    }
    if (segment.length > 1) segments.add(segment);
    if (segments.isEmpty) return const [];
    final all = segments.expand((s) => s);
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final p in all) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    final span = math.max(maxX - minX, maxY - minY);
    if (span < .000000001) return const [];
    final stride = (route.routePoints.length / 1200).ceil().clamp(1, 1000000);
    return List.unmodifiable([
      for (final part in segments.take(300))
        List<Offset>.unmodifiable([
          for (var i = 0; i < part.length; i += stride)
            Offset(
              (.5 + (part[i].dx - (minX + maxX) / 2) / span).clamp(0, 1),
              (.5 + (part[i].dy - (minY + maxY) / 2) / span).clamp(0, 1),
            ),
          Offset(
            (.5 + (part.last.dx - (minX + maxX) / 2) / span).clamp(0, 1),
            (.5 + (part.last.dy - (minY + maxY) / 2) / span).clamp(0, 1),
          ),
        ]),
    ]);
  }
}
