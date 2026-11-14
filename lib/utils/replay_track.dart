import '../models/saved_route.dart';

bool hasReplayTrack(SavedRoute route) {
  final points = route.routePoints;
  if (points.length < 2 ||
      points.any(
        (p) =>
            !p.latitude.isFinite ||
            !p.longitude.isFinite ||
            p.latitude.abs() > 90 ||
            p.longitude.abs() > 180,
      ))
    return false;
  final starts = route.workoutDetails.segmentStarts.toSet();
  for (var i = 1; i < points.length; i++) {
    if (!starts.contains(i) &&
        (points[i].latitude != points[i - 1].latitude ||
            points[i].longitude != points[i - 1].longitude))
      return true;
  }
  return false;
}
