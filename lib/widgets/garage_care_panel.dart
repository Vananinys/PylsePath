import 'package:flutter/material.dart';

import '../data/garage_reminder_preferences.dart';
import '../models/bike_equipment.dart';
import '../models/vehicle.dart';
import '../services/garage_care_summary.dart';

class GarageCarePanel extends StatefulWidget {
  const GarageCarePanel({
    super.key,
    required this.vehicle,
    required this.onOpenPart,
    required this.onAddExpense,
    this.preferences,
    this.onPreferencesChanged,
    this.enabled = true,
    this.now,
  });
  final Vehicle vehicle;
  final ValueChanged<String> onOpenPart;
  final VoidCallback onAddExpense;
  final GarageReminderPreferences? preferences;
  final VoidCallback? onPreferencesChanged;
  final bool enabled;
  final DateTime? now;
  @override
  State<GarageCarePanel> createState() => _GarageCarePanelState();
}

class _GarageCarePanelState extends State<GarageCarePanel> {
  late final _preferences =
      widget.preferences ??
      GarageReminderPreferences(owner: widget.vehicle.userId);
  Map<String, GarageReminderDelay> _delays = {};
  GarageJournalPeriod _period = GarageJournalPeriod.all;
  int _limit = 20;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final delays = await _preferences.load();
      if (mounted) {
        setState(() {
          _delays = delays;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Настройки напоминаний не прочитаны. Статусы деталей показаны без отсрочки.',
        );
      }
    }
  }

  Future<void> _delay(BikePart part, int days) async {
    if (_busy || !widget.enabled || !_preferences.isCurrent) return;
    setState(() => _busy = true);
    try {
      final now = widget.now ?? DateTime.now();
      await _preferences.change(
        widget.vehicle,
        part,
        until: days == 0 ? null : now.add(Duration(days: days)),
        now: now,
      );
      await _load();
      if (mounted && _preferences.isCurrent) {
        widget.onPreferencesChanged?.call();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Не удалось изменить напоминание. Проверьте аккаунт и свободное место.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_preferences.isCurrent) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Войдите в свой аккаунт для просмотра журнала гаража.'),
      );
    }
    final v = widget.vehicle, now = widget.now ?? DateTime.now();
    final colors = Theme.of(context).colorScheme;
    final summary = GarageCareSummary.calculate(v, period: _period, now: now);
    final due = v.parts
        .where(
          (p) => p.due(v.totalDistance, totalHours: v.recordedHours, now: now),
        )
        .toList();
    final enabled = widget.enabled && !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Гараж под контролем',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text('Проверить деталей: ${due.length} · всего: ${v.parts.length}'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final period in GarageJournalPeriod.values)
              ChoiceChip(
                label: Text(switch (period) {
                  GarageJournalPeriod.all => 'За всё время',
                  GarageJournalPeriod.month => 'Этот месяц',
                  GarageJournalPeriod.year => 'Этот год',
                }),
                selected: _period == period,
                onSelected: (_) => setState(() {
                  _period = period;
                  _limit = 20;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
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
              Text(
                'Расходы по журналу',
                style: TextStyle(
                  color: colors.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              if (summary.totals.isEmpty)
                Text(
                  'Суммы пока не записаны',
                  style: TextStyle(
                    fontSize: 22,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              for (final total in summary.totals.entries)
                Text(
                  GarageCareSummary.money(total.value, total.key),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Только сохранённые записи. Валюты считаются отдельно.',
                style: TextStyle(color: colors.onPrimaryContainer),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: enabled && v.parts.isNotEmpty ? widget.onAddExpense : null,
          icon: const Icon(Icons.receipt_long_outlined),
          label: const Text('Записать расход'),
        ),
        if (v.parts.isEmpty)
          const Text(
            'Сначала добавьте деталь для учёта расходов и обслуживания.',
          ),
        const SizedBox(height: 16),
        const Text(
          'Что требует внимания',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        if (due.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'По заданным интервалам просроченных проверок нет. Фактическое состояние деталей оценивайте отдельно.',
            ),
          ),
        for (final part in due)
          Builder(
            builder: (context) {
              final delayed = GarageReminderPreferences.isDelayed(
                v,
                part,
                _delays,
                now: now,
              );
              final until = _delays[GarageReminderPreferences.partKey(v, part)]
                  ?.until
                  .toLocal();
              final critical = part.brakeInspection?.limitReached == true;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(part.name),
                        subtitle: Text(
                          part.serviceStatus(v.totalDistance, v.recordedHours),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: enabled
                            ? () => widget.onOpenPart(part.id)
                            : null,
                      ),
                      if (delayed)
                        Text(
                          'Напоминание отложено до ${until!.toIso8601String().split('T').first}. Статус детали не изменён.',
                        ),
                      if (critical)
                        const Text(
                          'Достигнут предел по замеру тормоза. Напоминание об этом не откладывается.',
                        ),
                      if (!critical)
                        PopupMenuButton<int>(
                          enabled: enabled && _error == null,
                          onSelected: (days) => _delay(part, days),
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 1,
                              child: Text('Напомнить через день'),
                            ),
                            const PopupMenuItem(
                              value: 7,
                              child: Text('Напомнить через неделю'),
                            ),
                            if (delayed)
                              const PopupMenuItem(
                                value: 0,
                                child: Text('Вернуть напоминание сейчас'),
                              ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              delayed
                                  ? 'Изменить напоминание'
                                  : 'Напомнить позже',
                              style: TextStyle(color: colors.primary),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        const Text(
          'Напоминания проверяются при обновлении гаража. Отсрочка хранится на этом устройстве и не меняет срок обслуживания.',
          style: TextStyle(fontSize: 12),
        ),
        if (_error != null)
          Text(_error!, style: TextStyle(color: colors.error)),
        const SizedBox(height: 20),
        const Text(
          'Журнал обслуживания и расходов',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        if (summary.undated > 0)
          Text(
            'Без даты: ${summary.undated}. Они учитываются только за всё время.',
          ),
        if (summary.future > 0)
          Text(
            'Записей с будущей датой: ${summary.future}. В расходы они пока не включены.',
          ),
        if (summary.unpriced > 0)
          Text(
            'Некорректная сумма или неуказанная валюта: ${summary.unpriced}. Эти суммы не включены в итог.',
          ),
        if (summary.entries.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('За этот период записей пока нет.'),
          ),
        for (final event in summary.entries.take(_limit))
          Card(
            child: ListTile(
              title: Text('${event.action} · ${event.part.name}'),
              subtitle: Text(
                [
                  event.day?.toIso8601String().split('T').first ??
                      'Дата неизвестна',
                  if (event.minorUnits != null)
                    GarageCareSummary.money(event.minorUnits!, event.currency!),
                  if (event.note.isNotEmpty) event.note,
                ].join('\n'),
              ),
              isThreeLine: event.note.isNotEmpty,
              trailing: const Icon(Icons.chevron_right),
              onTap: enabled ? () => widget.onOpenPart(event.part.id) : null,
            ),
          ),
        if (summary.entries.length > _limit)
          TextButton(
            onPressed: () => setState(() => _limit += 20),
            child: const Text('Показать ещё 20 записей'),
          ),
      ],
    );
  }
}
