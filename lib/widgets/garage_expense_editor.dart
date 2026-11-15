import 'package:flutter/material.dart';

import '../models/bike_equipment.dart';

class GarageExpenseDraft {
  const GarageExpenseDraft(
    this.partId,
    this.minorUnits,
    this.currency,
    this.note,
    this.day,
  );
  final String partId, currency, note;
  final int minorUnits;
  final DateTime day;
  static int? parseAmount(String raw) {
    final text = raw.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.');
    if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(text)) return null;
    final pieces = text.split('.');
    final amount =
        int.parse(pieces[0]) * 100 +
        (pieces.length == 2 ? int.parse(pieces[1].padRight(2, '0')) : 0);
    return amount > 0 && amount <= 10000000000 ? amount : null;
  }

  Map<String, dynamic> toEvent({required String id, DateTime? createdAt}) => {
    'id': id,
    'at': (createdAt ?? DateTime.now()).toUtc().toIso8601String(),
    'local_day':
        '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
    'action': 'Расход',
    'cost': minorUnits / 100,
    'currency': currency,
    'note': note,
  };
}

class GarageExpenseEditor extends StatefulWidget {
  const GarageExpenseEditor({
    super.key,
    required this.parts,
    this.initialPartId,
    this.now,
  });
  final List<BikePart> parts;
  final String? initialPartId;
  final DateTime? now;
  @override
  State<GarageExpenseEditor> createState() => _GarageExpenseEditorState();
}

class _GarageExpenseEditorState extends State<GarageExpenseEditor> {
  final _amount = TextEditingController(), _note = TextEditingController();
  late String? _part =
      widget.parts.where((p) => p.id == widget.initialPartId).firstOrNull?.id ??
      widget.parts.firstOrNull?.id;
  String _currency = 'RUB';
  String? _error;
  late DateTime _day = widget.now ?? DateTime.now();
  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Записать расход'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Запись попадёт в журнал детали. Пробег и отметка обслуживания останутся прежними.',
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _part,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Деталь'),
            items: [
              for (final p in widget.parts)
                DropdownMenuItem(
                  value: p.id,
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _part = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Сумма',
              hintText: 'Например, 1200,50',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _currency,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Валюта'),
            items: [
              for (final code in ['RUB', 'USD', 'EUR', 'KZT', 'BYN'])
                DropdownMenuItem(
                  value: code,
                  child: Text(code == 'RUB' ? 'RUB · ₽' : code),
                ),
            ],
            onChanged: (v) => setState(() => _currency = v!),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Что купили или сделали',
            ),
          ),
          TextButton.icon(
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text('Дата: ${_day.toIso8601String().split('T').first}'),
            onPressed: () async {
              final today = widget.now ?? DateTime.now();
              final date = await showDatePicker(
                context: context,
                initialDate: _day,
                firstDate: DateTime(1970),
                lastDate: today,
              );
              if (date != null && mounted) setState(() => _day = date);
            },
          ),
          const Text(
            'Разные валюты считаются отдельно. Курс обмена не применяется.',
            style: TextStyle(fontSize: 12),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: () {
          final amount = GarageExpenseDraft.parseAmount(_amount.text);
          if (amount == null ||
              _part == null ||
              _note.text.characters.length > 500) {
            setState(
              () => _error = 'Укажите сумму больше нуля, до 100 млн, с точностью до двух знаков.',
            );
            return;
          }
          Navigator.pop(
            context,
            GarageExpenseDraft(
              _part!,
              amount,
              _currency,
              _note.text.trim(),
              _day,
            ),
          );
        },
        child: const Text('Записать'),
      ),
    ],
  );
}
