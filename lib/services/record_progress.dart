import '../models/activity_type.dart';
import '../models/saved_route.dart';
import 'personal_records.dart';

enum RecordPeriod { all, year, month }

class RecordMonth {
  RecordMonth(this.date);
  final DateTime date;
  double kilometers = 0;
  int count = 0;
}

/// Read-only calculations over the account-scoped history snapshot.
class RecordProgress {
  RecordProgress._(
    this.rides,
    this.records,
    this.current,
    this.previous,
    this.bestMonth,
    this.undated,
  );
  final List<SavedRoute> rides;
  final List<PersonalRecord> records;
  final RecordMonth current, previous;
  final RecordMonth? bestMonth;
  final int undated;
  double get kilometers => rides.fold(0, (sum, r) => sum + validDistance(r));
  static double validDistance(SavedRoute r) =>
      r.distanceKm.isFinite && r.distanceKm > 0 ? r.distanceKm : 0;
  static DateTime? day(SavedRoute ride) {
    final raw = ride.activityLocalDay;
    if (raw != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
      final parts = raw.split('-').map(int.parse).toList();
      final date = DateTime(parts[0], parts[1], parts[2]);
      if (date.year == parts[0] &&
          date.month == parts[1] &&
          date.day == parts[2])
        return date;
    }
    final recorded = ride.recordedDateTime?.toLocal();
    return recorded == null
        ? null
        : DateTime(recorded.year, recorded.month, recorded.day);
  }

  factory RecordProgress.calculate(
    List<SavedRoute> source, {
    required ActivityType activity,
    RecordPeriod period = RecordPeriod.all,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final lastDay = DateTime(today.year, today.month, today.day);
    final current = RecordMonth(DateTime(today.year, today.month));
    final previous = RecordMonth(DateTime(today.year, today.month - 1));
    final months = <DateTime, RecordMonth>{};
    final localIds = <String>{}, remoteIds = <String>{};
    final filtered = <SavedRoute>[];
    var undated = 0;
    for (final ride in source.where((r) => r.activityType == activity)) {
      final local = ride.localId.trim(), remote = ride.remoteId?.trim();
      final duplicate =
          (local.isNotEmpty && localIds.contains(local)) ||
          (remote != null && remote.isNotEmpty && remoteIds.contains(remote));
      if (local.isNotEmpty) localIds.add(local);
      if (remote != null && remote.isNotEmpty) remoteIds.add(remote);
      if (duplicate) continue;
      final date = day(ride);
      if (date != null && date.isAfter(lastDay)) continue;
      if (date == null) {
        undated++;
      } else {
        final month = DateTime(date.year, date.month);
        final aggregate = months.putIfAbsent(month, () => RecordMonth(month));
        aggregate.count++;
        aggregate.kilometers += validDistance(ride);
        for (final target in [current, previous]) {
          if (target.date == month) {
            target.count++;
            target.kilometers += validDistance(ride);
          }
        }
      }
      if (period == RecordPeriod.all ||
          (date != null &&
              date.year == today.year &&
              (period == RecordPeriod.year || date.month == today.month)))
        filtered.add(ride);
    }
    final candidates = months.values.where((m) => m.kilometers > 0).toList()
      ..sort((a, b) {
        final distance = b.kilometers.compareTo(a.kilometers);
        return distance == 0 ? b.date.compareTo(a.date) : distance;
      });
    return RecordProgress._(
      List.unmodifiable(filtered),
      List.unmodifiable(PersonalRecords.calculate(filtered)),
      current,
      previous,
      candidates.firstOrNull,
      undated,
    );
  }
}
