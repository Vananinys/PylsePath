/// A short-lived server permission. Client readiness never creates a ticket.
class GroupLaunch {
  const GroupLaunch({
    required this.session,
    required this.phase,
    required this.readyIds,
    required this.serverNow,
    this.startsAt,
  });
  final String session, phase;
  final Set<String> readyIds;
  final DateTime serverNow;
  final DateTime? startsAt;
  factory GroupLaunch.fromJson(Map raw) => GroupLaunch(
    session: raw['session'] as String,
    phase: raw['phase'] as String,
    readyIds: (raw['ready'] as List? ?? []).map((e) => e.toString()).toSet(),
    serverNow: DateTime.parse(raw['server_now'] as String),
    startsAt: DateTime.tryParse(raw['starts_at']?.toString() ?? ''),
  );
  int get secondsRemaining => startsAt == null
      ? 0
      : ((startsAt!.difference(serverNow).inMilliseconds / 1000).ceil()).clamp(
          0,
          99,
        );
}
