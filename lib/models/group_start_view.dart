enum GroupStartPhase { invitation, gathering, preparing, countdown, recording }

enum GroupParticipantStage { invited, accepted, ready, recording, failed }

class GroupStartParticipant {
  const GroupStartParticipant({
    required this.id,
    required this.name,
    required this.stage,
  });
  final String id, name;
  final GroupParticipantStage stage;
  bool get accepted => stage != GroupParticipantStage.invited;
}

/// Presentation contract, not an authority to start any recorder.
class GroupStartView {
  const GroupStartView({
    required this.title,
    required this.ownerId,
    required this.currentUserId,
    required this.phase,
    required this.participants,
    this.meetingLabel,
    this.meetingHasPoint = false,
    this.meetingAt,
    this.routeTitle,
    this.localPreparationValid = false,
    this.secondsRemaining = 0,
    this.busy = false,
    this.notice,
    this.launchSupported = true,
  });
  final String title, ownerId, currentUserId;
  final GroupStartPhase phase;
  final List<GroupStartParticipant> participants;
  final String? meetingLabel, routeTitle, notice;
  final DateTime? meetingAt;
  final bool meetingHasPoint, localPreparationValid, busy, launchSupported;
  final int secondsRemaining;
  bool get isHost => ownerId == currentUserId;
  List<GroupStartParticipant> get accepted =>
      participants.where((p) => p.accepted).toList();
  int get readyCount =>
      accepted.where((p) => p.stage == GroupParticipantStage.ready).length;
  int get recordingCount =>
      accepted.where((p) => p.stage == GroupParticipantStage.recording).length;
  GroupStartParticipant? get own =>
      participants.where((p) => p.id == currentUserId).firstOrNull;
  bool get canPrepare =>
      !busy &&
      isHost &&
      own?.accepted == true &&
      phase == GroupStartPhase.gathering &&
      accepted.length >= 2 &&
      launchSupported;
  bool get canConfirmReady =>
      !busy &&
      phase == GroupStartPhase.preparing &&
      own?.stage == GroupParticipantStage.accepted &&
      localPreparationValid &&
      launchSupported;
  static String meetingTime(DateTime at, {Duration? offset}) {
    final local = offset == null ? at.toLocal() : at.toUtc().add(offset);
    final zone = offset ?? local.timeZoneOffset;
    final minutes = zone.inMinutes.abs();
    final suffix =
        'UTC${zone.isNegative ? '-' : '+'}${minutes ~/ 60}${minutes % 60 == 0 ? '' : ':${(minutes % 60).toString().padLeft(2, '0')}'}';
    return '${local.day.toString().padLeft(2, '0')}.${local.month.toString().padLeft(2, '0')}.${local.year} · ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')} ($suffix)';
  }
}
