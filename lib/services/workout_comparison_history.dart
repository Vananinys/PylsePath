import '../models/saved_route.dart';

/// Only dated, measurable workouts of the same activity can be compared.
List<SavedRoute> workoutComparisonHistory(
  SavedRoute current,
  Iterable<SavedRoute> history,
) {
  final date = current.recordedDateTime;
  if (date == null) return const [];
  final localIds = <String>{current.localId};
  final remoteIds = <String>{
    if (current.remoteId?.trim().isNotEmpty == true) current.remoteId!.trim(),
  };
  final result = <SavedRoute>[];
  for (final ride in history) {
    final remote = ride.remoteId?.trim();
    if (ride.activityType != current.activityType ||
        ride.recordedDateTime == null ||
        !ride.recordedDateTime!.isBefore(date) ||
        !ride.distanceKm.isFinite ||
        ride.distanceKm <= 0 ||
        !ride.durationMin.isFinite ||
        ride.durationMin <= 0)
      continue;
    final duplicate =
        localIds.contains(ride.localId) ||
        (remote != null && remote.isNotEmpty && remoteIds.contains(remote));
    localIds.add(ride.localId);
    if (remote != null && remote.isNotEmpty) remoteIds.add(remote);
    if (!duplicate) result.add(ride);
  }
  result.sort((a, b) => b.recordedDateTime!.compareTo(a.recordedDateTime!));
  return List.unmodifiable(result);
}
