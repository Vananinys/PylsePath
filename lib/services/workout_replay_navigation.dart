import '../utils/replay_track.dart';
import '../data/user_scope.dart';
import '../models/saved_route.dart';

/// Routes an explicit request to the mounted map; never writes workout history.
class WorkoutReplayNavigation {
  WorkoutReplayNavigation({String? Function()? currentOwner})
    : _currentOwner = currentOwner ?? UserScope.currentUserId;
  static final instance = WorkoutReplayNavigation();
  final String? Function() _currentOwner;
  Object? _host;
  String? Function(SavedRoute)? _prepare;
  void attach(Object host, String? Function(SavedRoute) prepare) {
    _host = host;
    _prepare = prepare;
  }

  void detach(Object host) {
    if (identical(host, _host)) {
      _host = null;
      _prepare = null;
    }
  }

  static bool hasTrack(SavedRoute route) => hasReplayTrack(route);

  String? prepare(SavedRoute route, {required String? owner}) {
    if (owner == null || owner != _currentOwner())
      return 'Аккаунт изменился. Откройте историю заново.';
    if (!hasTrack(route))
      return 'В этой тренировке нет пригодного GPS-трека для повтора.';
    final handler = _prepare;
    if (handler == null) return 'Откройте основную карту и повторите действие.';
    return handler(SavedRoute.fromJson(route.toJson()));
  }
}
