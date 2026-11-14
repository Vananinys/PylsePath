import 'package:flutter/material.dart';

import '../models/activity_type.dart';
import '../models/saved_route.dart';
import '../services/record_progress.dart';

class PersonalRecordsPanel extends StatefulWidget {
  const PersonalRecordsPanel({
    super.key,
    required this.rides,
    required this.onOpen,
    this.now,
  });
  final List<SavedRoute> rides;
  final ValueChanged<SavedRoute> onOpen;
  final DateTime? now;
  @override
  State<PersonalRecordsPanel> createState() => _PersonalRecordsPanelState();
}

class _PersonalRecordsPanelState extends State<PersonalRecordsPanel> {
  ActivityType? _activity;
  RecordPeriod _period = RecordPeriod.all;
  String _km(double value) =>
      '${value.toStringAsFixed(1).replaceAll('.', ',')} км';
  String _month(DateTime date) =>
      '${const ['Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', 'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь'][date.month - 1]} ${date.year}';
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final types = ActivityType.values
        .where((a) => widget.rides.any((r) => r.activityType == a))
        .toList();
    if (types.isEmpty)
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Text(
          'Здесь появятся ваши личные результаты. Сохраните первую тренировку — история станет основой прогресса.',
        ),
      );
    final activity = types.contains(_activity)
        ? _activity!
        : widget.rides.first.activityType;
    final progress = RecordProgress.calculate(
      widget.rides,
      activity: activity,
      period: _period,
      now: widget.now,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Ваши личные результаты',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          'Рекорды — внутри одного вида активности и только по сохранённой истории.',
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<ActivityType>(
          key: ValueKey(activity),
          initialValue: activity,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Вид активности'),
          items: [
            for (final type in types)
              DropdownMenuItem(value: type, child: Text(type.label)),
          ],
          onChanged: (value) => setState(() => _activity = value),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final period in RecordPeriod.values)
              ChoiceChip(
                selected: _period == period,
                label: Text(switch (period) {
                  RecordPeriod.all => 'За всё время',
                  RecordPeriod.year => 'Этот год',
                  RecordPeriod.month => 'Этот месяц',
                }),
                onSelected: (_) => setState(() => _period = period),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [colors.primaryContainer, colors.surfaceContainerLow],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _km(progress.kilometers),
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: colors.onPrimaryContainer,
                ),
              ),
              Text(
                'Тренировок за выбранный период: ${progress.rides.length}',
                style: TextStyle(color: colors.onPrimaryContainer),
              ),
              const SizedBox(height: 16),
              Text(
                progress.bestMonth == null
                    ? 'Лучший месяц ещё впереди'
                    : 'Лучший месяц за всю историю · ${_month(progress.bestMonth!.date)}',
                style: TextStyle(
                  color: colors.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (progress.bestMonth != null)
                Text(
                  '${_km(progress.bestMonth!.kilometers)} · тренировок: ${progress.bestMonth!.count}',
                  style: TextStyle(color: colors.onPrimaryContainer),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Месяц к месяцу',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_month(progress.current.date)}: ${_km(progress.current.kilometers)}',
                ),
                Text(
                  '${_month(progress.previous.date)}: ${_km(progress.previous.kilometers)}',
                ),
                const SizedBox(height: 8),
                Text(
                  progress.previous.count == 0
                      ? 'В прошлом месяце нет тренировок для сравнения.'
                      : 'Разница: ${progress.current.kilometers >= progress.previous.kilometers ? '+' : ''}${_km(progress.current.kilometers - progress.previous.kilometers)}. Текущий месяц ещё может быть не завершён.',
                ),
              ],
            ),
          ),
        ),
        if (progress.undated > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Без известной даты: ${progress.undated}. Эти записи учитываются только в рекордах за всё время.',
            ),
          ),
        if (progress.records.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'За этот период пока недостаточно данных для рекордов.',
            ),
          ),
        for (final record in progress.records)
          Card(
            child: ListTile(
              leading: Icon(
                record.key.startsWith('power')
                    ? Icons.bolt_outlined
                    : Icons.emoji_events_outlined,
                color: colors.primary,
              ),
              title: Text(record.title),
              subtitle: Text(
                '${record.formatted}\n${record.ride.title.isEmpty ? 'Тренировка из истории' : record.ride.title}',
              ),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onOpen(record.ride),
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          'Отрезки на время требуют непрерывных GPS-данных. Оценочная мощность не равна измерению датчиком.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}
