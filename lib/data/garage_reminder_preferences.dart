import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/bike_equipment.dart';
import '../models/vehicle.dart';
import 'user_scope.dart';

class GarageReminderDelay {
  const GarageReminderDelay(this.until, this.revision);
  final DateTime until;
  final String revision;
}

class GarageReminderPreferences {
  GarageReminderPreferences({String? owner, String? Function()? currentUser})
    : owner = owner ?? (currentUser ?? UserScope.currentUserId)(),
      _current = currentUser ?? UserScope.currentUserId;
  final String? owner;
  final String? Function() _current;
  static final _queues = <String, Future<void>>{};
  @visibleForTesting
  static void resetQueuesForTesting() => _queues.clear();
  String get key => UserScope.keyFor('garage_reminder_delays_v1', owner);
  bool get isCurrent => owner != null && owner == _current();
  void _check() {
    if (!isCurrent) {
      throw StateError('Аккаунт изменился. Откройте гараж заново.');
    }
  }

  static String partKey(Vehicle vehicle, BikePart part) =>
      jsonEncode([vehicle.id, part.id]);
  static String revision(BikePart part) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            part.lastServiceKm.toString(),
            part.lastServiceHours?.toString(),
            part.lastServiceAt?.toIso8601String(),
            part.intervalKm.toString(),
            part.intervalHours.toString(),
            part.intervalDays,
            part.brakeInspection?.toJson(),
            part.installedKm?.toString(),
            part.installedAt?.toIso8601String(),
            part.installedHours?.toString(),
          ]),
        ),
      )
      .toString();
  static bool isDelayed(
    Vehicle vehicle,
    BikePart part,
    Map<String, GarageReminderDelay> delays, {
    DateTime? now,
  }) {
    if (part.brakeInspection?.limitReached == true) return false;
    final delay = delays[partKey(vehicle, part)];
    final clock = now ?? DateTime.now();
    return delay != null &&
        delay.revision == revision(part) &&
        delay.until.isAfter(clock) &&
        delay.until.difference(clock) <= const Duration(days: 30);
  }

  Future<T> _serial<T>(Future<T> Function() op) {
    final result = (_queues[key] ?? Future<void>.value()).then((_) => op());
    _queues[key] = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<Map<String, GarageReminderDelay>> _read() async {
    _check();
    final prefs = await SharedPreferences.getInstance();
    _check();
    final raw = prefs.getString(key);
    if (raw == null) return {};
    if (raw.length > 500000) {
      throw const FormatException('Слишком большой список напоминаний');
    }
    final json = jsonDecode(raw);
    if (json is! Map ||
        json['version'] != 1 ||
        json['delays'] is! Map ||
        json.keys.any((key) => key != 'version' && key != 'delays')) {
      throw const FormatException('Не удалось прочитать настройки напоминаний');
    }
    final result = <String, GarageReminderDelay>{};
    for (final entry in (json['delays'] as Map).entries) {
      final value = entry.value;
      if (entry.key is! String ||
          value is! Map ||
          value['revision'] is! String ||
          value['until'] is! String ||
          value.keys.any((key) => key != 'revision' && key != 'until')) {
        throw const FormatException('Повреждена настройка напоминания');
      }
      final until = DateTime.tryParse(value['until'] as String);
      if (until == null || (value['revision'] as String).length > 100) {
        throw const FormatException('Некорректная дата напоминания');
      }
      result[entry.key as String] = GarageReminderDelay(
        until,
        value['revision'] as String,
      );
    }
    if (result.length > 1000) {
      throw const FormatException('Слишком много напоминаний');
    }
    return result;
  }

  Future<Map<String, GarageReminderDelay>> load() =>
      _serial(() async => Map.unmodifiable(await _read()));
  Future<void> change(
    Vehicle vehicle,
    BikePart part, {
    DateTime? until,
    DateTime? now,
  }) => _serial(() async {
    _check();
    if (vehicle.userId != owner || !vehicle.parts.any((p) => p.id == part.id)) {
      throw StateError('Деталь недоступна');
    }
    final clock = now ?? DateTime.now();
    if (until != null &&
        (!until.isAfter(clock) ||
            until.difference(clock) > const Duration(days: 30) ||
            part.brakeInspection?.limitReached == true)) {
      throw StateError('Проверьте срок напоминания и состояние детали');
    }
    final delays = await _read();
    delays.removeWhere((_, value) => !value.until.isAfter(clock));
    final identity = partKey(vehicle, part);
    if (until == null) {
      delays.remove(identity);
    } else {
      delays[identity] = GarageReminderDelay(until.toUtc(), revision(part));
    }
    if (delays.length > 1000) {
      throw StateError('Слишком много отложенных напоминаний');
    }
    final prefs = await SharedPreferences.getInstance();
    _check();
    if (!await prefs.setString(
      key,
      jsonEncode({
        'version': 1,
        'delays': {
          for (final e in delays.entries)
            e.key: {
              'until': e.value.until.toUtc().toIso8601String(),
              'revision': e.value.revision,
            },
        },
      }),
    )) {
      throw StateError('Не удалось сохранить напоминание');
    }
  });
}
