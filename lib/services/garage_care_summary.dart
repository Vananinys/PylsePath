import 'dart:convert';

import '../models/bike_equipment.dart';
import '../models/vehicle.dart';

enum GarageJournalPeriod { all, month, year }

class GarageJournalEntry {
  GarageJournalEntry(
    this.part,
    this.row,
    this.day,
    this.minorUnits,
    this.currency,
  );
  final BikePart part;
  final Map<String, dynamic> row;
  final DateTime? day;
  final int? minorUnits;
  final String? currency;
  String get action =>
      row['action'] is String ? row['action'] as String : 'Запись';
  String get note => row['note'] is String ? row['note'] as String : '';
}

class GarageCareSummary {
  GarageCareSummary._(
    this.entries,
    this.totals,
    this.undated,
    this.future,
    this.unpriced,
  );
  final List<GarageJournalEntry> entries;

  /// Monetary values are rounded to minor units and never combined across currencies.
  final Map<String, int> totals;
  final int undated, future, unpriced;

  static DateTime? _calendar(String? raw) {
    if (raw == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
      return null;
    }
    final parts = raw.split('-').map(int.parse).toList();
    final day = DateTime(parts[0], parts[1], parts[2]);
    return day.year == parts[0] && day.month == parts[1] && day.day == parts[2]
        ? day
        : null;
  }

  static DateTime? dayFor(Map<String, dynamic> row) {
    final local = _calendar(
      row['local_day'] is String ? row['local_day'] as String : null,
    );
    if (local != null) return local;
    final raw = row['at'];
    if (raw is! String ||
        raw.length < 10 ||
        _calendar(raw.substring(0, 10)) == null) {
      return null;
    }
    final at = DateTime.tryParse(raw)?.toLocal();
    return at == null ? null : DateTime(at.year, at.month, at.day);
  }

  factory GarageCareSummary.calculate(
    Vehicle vehicle, {
    GarageJournalPeriod period = GarageJournalPeriod.all,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final lastDay = DateTime(today.year, today.month, today.day);
    final entries = <GarageJournalEntry>[];
    final totals = <String, int>{};
    final seen = <String>{};
    var undated = 0, future = 0, unpriced = 0;
    for (final part in vehicle.parts) {
      for (final row in part.history) {
        final id = row['id'];
        final identity = id is String && id.trim().isNotEmpty
            ? 'id:${id.trim()}'
            : jsonEncode([
                for (final key in [
                  'at',
                  'local_day',
                  'action',
                  'note',
                  'cost',
                  'currency',
                  'km',
                  'hours',
                  'part_name',
                  'brand',
                  'model',
                ])
                  row[key] is num && (row[key] as num).isFinite
                      ? (row[key] as num).toDouble().toString()
                      : row[key]?.toString(),
              ]);
        if (!seen.add('${part.id}:$identity')) continue;
        final day = dayFor(row);
        if (day != null && day.isAfter(lastDay)) {
          future++;
          continue;
        }
        if (day == null) undated++;
        if (period != GarageJournalPeriod.all &&
            (day == null ||
                day.year != today.year ||
                (period == GarageJournalPeriod.month &&
                    day.month != today.month))) {
          continue;
        }
        final cost = row['cost'];
        final code = row['currency'];
        final currency = code is String && RegExp(r'^[A-Z]{3}$').hasMatch(code)
            ? code
            : null;
        final minor =
            cost is num &&
                cost.isFinite &&
                cost >= 0 &&
                cost <= 1e8 &&
                currency != null
            ? (cost * 100).round()
            : null;
        if (minor != null) {
          totals.update(currency!, (v) => v + minor, ifAbsent: () => minor);
        } else if (cost != null) {
          unpriced++;
        }
        entries.add(
          GarageJournalEntry(part, Map.unmodifiable(row), day, minor, currency),
        );
      }
    }
    entries.sort((a, b) {
      if (a.day == null) return b.day == null ? 0 : 1;
      if (b.day == null) return -1;
      final day = b.day!.compareTo(a.day!);
      return day != 0
          ? day
          : '${b.row['at'] ?? ''}'.compareTo('${a.row['at'] ?? ''}');
    });
    return GarageCareSummary._(
      List.unmodifiable(entries),
      Map.unmodifiable(totals),
      undated,
      future,
      unpriced,
    );
  }

  static String money(int minorUnits, String currency) =>
      '${(minorUnits / 100).toStringAsFixed(2).replaceAll('.', ',')} ${currency == 'RUB' ? '₽' : currency}';
}
