import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/group_launch.dart';
import 'group_ride_service.dart';

/// Captures account and room, so a resumed response cannot authorize another ride.
class GroupLaunchService {
  GroupLaunchService(this.group)
    : room = group.activeRoomId,
      owner = group.userId,
      revision = group.membershipRevision;
  final GroupRideService group;
  final String? room, owner;
  final int revision;
  bool get valid =>
      owner != null &&
      room != null &&
      owner == group.userId &&
      room == group.activeRoomId &&
      revision == group.membershipRevision;
  Future<GroupLaunch> command(String action, {String? session}) async {
    if (!valid) {
      throw const GroupRideException('Комната или аккаунт изменились.');
    }
    final elapsed = Stopwatch()..start();
    final raw = await Supabase.instance.client
        .rpc(
          'group_launch_action',
          params: {'p_room': room, 'p_action': action, 'p_session': session},
        )
        .timeout(const Duration(seconds: 10));
    if (action == 'claim' && elapsed.elapsed > const Duration(seconds: 2)) {
      throw const GroupRideException(
        'Подтверждение старта опоздало. Подготовьтесь снова.',
      );
    }
    if (!valid) {
      throw const GroupRideException('Комната или аккаунт изменились.');
    }
    return GroupLaunch.fromJson(raw as Map);
  }
}
