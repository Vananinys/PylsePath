import 'package:flutter/animation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'smooth_map_position.dart';

/// Animates display camera only; gestures can cancel without changing GPS data.
class MapRecenterAnimation {
  MapRecenterAnimation({required TickerProvider vsync, required this.map}) {
    _animation = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 750),
    )..addListener(_tick);
  }
  final MapController map;
  late final AnimationController _animation;
  late LatLng _from;
  late double _zoom, _rotation, _targetZoom;
  late LatLng Function() _target;
  late double Function() _targetRotation;
  late Offset Function() _offset;
  bool get isAnimating => _animation.isAnimating;
  static double angle(double start, double end, double t) =>
      start + ((end - start + 540) % 360 - 180) * t;
  void start({
    required LatLng Function() target,
    required double zoom,
    required double Function() rotation,
    required Offset Function() offset,
    bool reducedMotion = false,
  }) {
    cancel();
    _from = map.camera.center;
    _zoom = map.camera.zoom;
    _rotation = map.camera.rotation;
    _target = target;
    _targetZoom = zoom;
    _targetRotation = rotation;
    _offset = offset;
    if (reducedMotion) {
      _move(1);
    } else {
      _animation.forward(from: 0);
    }
  }

  void _tick() => _move(Curves.easeInOutCubic.transform(_animation.value));
  void _move(double t) {
    map.rotate(angle(_rotation, _targetRotation(), t));
    map.move(
      SmoothMapPosition.interpolate(_from, _target(), t),
      _zoom + (_targetZoom - _zoom) * t,
      offset: _offset() * t,
    );
  }

  void cancel() => _animation.stop();
  void dispose() => _animation.dispose();
}
