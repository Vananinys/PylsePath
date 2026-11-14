import 'package:flutter/material.dart';

import '../models/saved_route.dart';
import '../services/workout_replay_navigation.dart';
import 'route_trace_preview.dart';

Future<void> showWorkoutReplaySheet(
  BuildContext context,
  SavedRoute route, {
  required String? owner,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Знакомый путь, новая поездка',
              style: Theme.of(sheetContext).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(route.title.isEmpty ? 'Трек из вашей истории' : route.title),
            const SizedBox(height: 16),
            SizedBox(
              height: 160,
              child: RouteTracePreview(
                points: route.routePoints,
                segmentStarts: route.workoutDetails.segmentStarts,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                Chip(label: Text(route.activityType.label)),
                Chip(label: Text('Ранее: ${route.distance}')),
                Chip(label: Text('Ранее: ${route.duration}')),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Откроем прежний трек на карте и подготовку тренировки. Проверьте вид активности и технику. Запись начнётся только после вашего нажатия «Начать тренировку». Исходная тренировка сохранится.',
            ),
            const SizedBox(height: 8),
            Text(
              route.workoutDetails.segmentStarts.any((s) => s > 0)
                  ? 'В записи есть разрывы GPS. Между отдельными участками путь неизвестен.'
                  : 'Проходимость прежнего трека сейчас не проверялась. Проверьте условия перед поездкой.',
              style: TextStyle(
                color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.replay),
              label: const Text('К подготовке'),
              onPressed: () {
                final error = WorkoutReplayNavigation.instance.prepare(
                  route,
                  owner: owner,
                );
                if (error != null && sheetContext.mounted)
                  ScaffoldMessenger.of(sheetContext)
                      .showSnackBar(SnackBar(content: Text(error)));
              },
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext),
              child: const Text('Пока не повторять'),
            ),
          ],
        ),
      ),
    ),
  );
}
