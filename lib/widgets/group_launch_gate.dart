import 'dart:async';

import 'package:flutter/material.dart';

import '../models/group_launch.dart';
import '../services/group_launch_service.dart';

/// Opened only after the normal local preflight. Consent dies with this route.
class GroupLaunchGate extends StatefulWidget {
  const GroupLaunchGate({super.key, required this.service});
  final GroupLaunchService service;
  @override
  State<GroupLaunchGate> createState() => _GroupLaunchGateState();
}

class _GroupLaunchGateState extends State<GroupLaunchGate>
    with WidgetsBindingObserver {
  Timer? _timer;
  GroupLaunch? _data;
  bool _busy = false, _ready = false, _claimed = false, _leaving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _leave();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    _timer?.cancel();
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> _refresh({bool consent = false}) async {
    if (_busy || _leaving) return;
    _busy = true;
    try {
      final previous = _data?.session;
      final value = await widget.service.command(
        consent || _ready ? 'ready' : 'view',
        session: previous,
      );
      if (!mounted || _leaving) return;
      if (previous != null && previous != value.session) {
        _ready = false;
        _error = 'План или участники изменились. Подтвердите готовность снова.';
      } else {
        if (consent) _ready = true;
        _error = null;
      }
      _data = value;
      if (_ready &&
          value.phase == 'countdown' &&
          value.startsAt != null &&
          !value.startsAt!.isAfter(value.serverNow)) {
        final ticket = await widget.service.command(
          'claim',
          session: value.session,
        );
        if (!mounted || _leaving) return;
        if (ticket.phase == 'authorized' &&
            ticket.session == value.session &&
            ticket.startsAt != null &&
            ticket.serverNow.difference(ticket.startsAt!).inMilliseconds >= 0 &&
            ticket.serverNow.difference(ticket.startsAt!).inMilliseconds <=
                3000) {
          _claimed = true;
          _timer?.cancel();
          Navigator.pop(context, true);
          return;
        }
      }
    } catch (_) {
      _ready = false;
      _error = 'Готовность не подтверждена. Проверьте связь и повторите.';
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (!_claimed && _data != null) {
      unawaited(
        widget.service
            .command('withdraw', session: _data!.session)
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Общий старт'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'После готовности всех участников начнётся общий отсчёт. Держите приложение открытым.',
          ),
          const SizedBox(height: 16),
          if (_data != null)
            Text(
              'Готовы: ${_data!.readyIds.length} из ${widget.service.group.members.length}',
            ),
          for (final member in widget.service.group.members)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _data?.readyIds.contains(member.userId) == true
                    ? Icons.check_circle_outline
                    : Icons.person_outline,
              ),
              title: Text(member.username),
              subtitle: Text(
                _data?.readyIds.contains(member.userId) == true
                    ? 'Готов к общему старту'
                    : 'Настраивает тренировку',
              ),
            ),
          if (_data?.phase == 'countdown')
            Center(
              child: Text(
                '${_data!.secondsRemaining}',
                style: Theme.of(context).textTheme.displayLarge,
              ),
            ),
          if (_data?.phase == 'gathering')
            const Text('Организатор должен нажать «Приготовиться» в группе.'),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _leave,
        child: Text(_ready ? 'Снять готовность' : 'Отмена'),
      ),
      FilledButton(
        onPressed: _busy || _ready || _data?.phase != 'preparing'
            ? null
            : () => _refresh(consent: true),
        child: const Text('Я готов. Стартовать со всеми'),
      ),
    ],
  );
}
