import 'package:flutter/material.dart';

import '../models/group_start_view.dart';

/// Reusable screen body. All actions are explicit callbacks; this view never
/// joins a room, publishes coordinates or starts recording on its own.
class GroupStartPanel extends StatelessWidget {
  const GroupStartPanel({
    super.key,
    required this.view,
    this.onAccept,
    this.onDecline,
    this.onInvite,
    this.onPrepare,
    this.onConfigure,
    this.onReady,
    this.onWithdraw,
    this.onCancelPreparation,
    this.onEditMeeting,
    this.onShowMeeting,
    this.onRecover,
  });
  final GroupStartView view;
  final VoidCallback? onAccept,
      onDecline,
      onInvite,
      onPrepare,
      onConfigure,
      onReady,
      onWithdraw,
      onCancelPreparation,
      onEditMeeting,
      onShowMeeting,
      onRecover;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = switch (view.phase) {
      GroupStartPhase.invitation => 'Вас приглашают на тренировку',
      GroupStartPhase.gathering => 'Собираем участников',
      GroupStartPhase.preparing => 'Готовимся к общему старту',
      GroupStartPhase.countdown => 'Стартуем вместе',
      GroupStartPhase.recording => 'Проверяем запуск записи',
    };
    final description = switch (view.phase) {
      GroupStartPhase.invitation => 'Примите приглашение, чтобы появиться в списке участников. Запись пока не начнётся.',
      GroupStartPhase.gathering =>
        view.isHost
            ? 'Когда участники примут приглашения, нажмите «Приготовиться».'
            : 'Вы в группе. Организатор откроет подготовку, когда все соберутся.',
      GroupStartPhase.preparing => 'Каждый настраивает свою тренировку и подтверждает готовность. После готовности всех участников начнётся общий отсчёт.',
      GroupStartPhase.countdown => 'Дождитесь окончания отсчёта. Вы можете снять готовность и остановить общий отсчёт.',
      GroupStartPhase.recording =>
        'Ниже видно, какие телефоны подтвердили запуск записи.',
    };
    final enable = !view.busy;
    final ownReady = view.own?.stage == GroupParticipantStage.ready;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              colors: [colors.primaryContainer, colors.surfaceContainerLow],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.groups_2_outlined, color: colors.onPrimaryContainer),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                view.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                description,
                style: TextStyle(color: colors.onPrimaryContainer),
              ),
              if (view.phase == GroupStartPhase.preparing) ...[
                const SizedBox(height: 16),
                Text(
                  'Готовы ${view.readyCount} из ${view.accepted.length}',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ],
              if (view.phase == GroupStartPhase.recording) ...[
                const SizedBox(height: 16),
                Text(
                  'Запись идёт: ${view.recordingCount} из ${view.accepted.length}',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ],
              if (view.phase == GroupStartPhase.countdown)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '${view.secondsRemaining.clamp(0, 99)}',
                      style: TextStyle(
                        fontSize: 72,
                        fontWeight: FontWeight.w800,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      view.meetingHasPoint
                          ? Icons.place_outlined
                          : Icons.handshake_outlined,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        view.meetingHasPoint
                            ? 'Встреча на карте'
                            : 'Встречаемся сами',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (view.meetingLabel?.trim().isNotEmpty == true)
                  Text(view.meetingLabel!),
                if (!view.meetingHasPoint)
                  const Text(
                    'Общая точка сбора не требуется. Договоритесь, где встретитесь.',
                  ),
                if (view.meetingAt != null)
                  Text('Сбор: ${GroupStartView.meetingTime(view.meetingAt!)}'),
                if (view.routeTitle != null)
                  Text('Маршрут: ${view.routeTitle}'),
                if (view.meetingHasPoint)
                  TextButton.icon(
                    onPressed: enable ? onShowMeeting : null,
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Показать точку встречи'),
                  ),
                if (view.isHost && view.phase == GroupStartPhase.gathering)
                  TextButton(
                    onPressed: enable ? onEditMeeting : null,
                    child: const Text('Настроить встречу и маршрут'),
                  ),
                if (view.meetingAt != null)
                  const Text(
                    'Это время сбора. Запись начнётся после подтверждения готовности, а не по расписанию.',
                    style: TextStyle(fontSize: 12),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'В группе · ${view.accepted.length}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (view.participants.length > view.accepted.length)
          Text(
            'Ждём ответа · ${view.participants.length - view.accepted.length}',
          ),
        for (final person in view.participants)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: CircleAvatar(
              backgroundColor: colors.surfaceContainerHighest,
              child: Icon(
                person.stage == GroupParticipantStage.recording
                    ? Icons.fiber_manual_record
                    : person.stage == GroupParticipantStage.ready
                    ? Icons.check
                    : Icons.person_outline,
                color: person.stage == GroupParticipantStage.recording
                    ? colors.error
                    : colors.primary,
                size: 20,
              ),
            ),
            title: Text(
              '${person.name}${person.id == view.currentUserId ? ' · вы' : ''}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(switch (person.stage) {
              GroupParticipantStage.invited =>
                'Приглашение отправлено · ждём ответа',
              GroupParticipantStage.accepted =>
                view.phase == GroupStartPhase.recording
                    ? 'Ждём подтверждения запуска'
                    : 'Приглашение принято',
              GroupParticipantStage.ready =>
                view.phase == GroupStartPhase.recording
                    ? 'Ждём подтверждения запуска'
                    : 'Готов к общему старту',
              GroupParticipantStage.recording => 'Запись идёт',
              GroupParticipantStage.failed =>
                'Запись не началась · нужна проверка',
            }),
            trailing: person.id == view.ownerId
                ? const Tooltip(
                    message: 'Организатор',
                    child: Icon(Icons.star_outline, size: 20),
                  )
                : null,
          ),
        if (view.notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(view.notice!, style: TextStyle(color: colors.error)),
          ),
        const SizedBox(height: 12),
        if (view.phase == GroupStartPhase.invitation) ...[
          FilledButton.icon(
            onPressed: enable ? onAccept : null,
            icon: const Icon(Icons.check),
            label: const Text('Принять приглашение'),
          ),
          TextButton(
            onPressed: enable ? onDecline : null,
            child: const Text('Не смогу участвовать'),
          ),
        ],
        if (view.phase == GroupStartPhase.gathering && view.isHost) ...[
          OutlinedButton.icon(
            onPressed: enable ? onInvite : null,
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Пригласить друзей'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: view.canPrepare ? onPrepare : null,
            icon: const Icon(Icons.tune),
            label: const Text('Приготовиться'),
          ),
          if (view.accepted.length < 2)
            const Text('Для общего старта дождитесь хотя бы одного участника.'),
        ],
        if (!view.launchSupported)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Общий старт доступен после обновления приложения у всех участников.',
            ),
          ),
        if (view.phase == GroupStartPhase.preparing) ...[
          if (!ownReady) ...[
            OutlinedButton.icon(
              onPressed: enable ? onConfigure : null,
              icon: const Icon(Icons.directions_bike_outlined),
              label: const Text('Настроить мою тренировку'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: view.canConfirmReady ? onReady : null,
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Я готов. Стартовать со всеми'),
            ),
            if (!view.localPreparationValid)
              const Text(
                'Сначала выберите активность и технику и проверьте разрешения записи.',
              ),
          ] else ...[
            const Text('Вы готовы. Держите приложение открытым до старта.'),
            OutlinedButton(
              onPressed: enable ? onWithdraw : null,
              child: const Text('Пока не готов'),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'Подтверждая готовность, вы разрешаете начать вашу запись после общего отсчёта.',
            style: TextStyle(fontSize: 12),
          ),
          if (view.isHost)
            TextButton(
              onPressed: enable ? onCancelPreparation : null,
              child: const Text('Отменить подготовку'),
            ),
        ],
        if (view.phase == GroupStartPhase.countdown)
          OutlinedButton(
            onPressed: enable ? onWithdraw : null,
            child: const Text('Снять готовность и остановить отсчёт'),
          ),
        if (view.phase == GroupStartPhase.recording &&
            view.own?.stage == GroupParticipantStage.failed)
          FilledButton(
            onPressed: enable ? onRecover : null,
            child: const Text('Проверить и подключиться'),
          ),
        if (view.busy)
          const Padding(
            padding: EdgeInsets.all(12),
            child: LinearProgressIndicator(),
          ),
      ],
    );
  }
}
