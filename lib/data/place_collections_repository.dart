import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/place_collection.dart';
import 'user_scope.dart';

class PlaceCollectionsRepository {
  PlaceCollectionsRepository({String? owner, String? Function()? currentUser})
    : _current = currentUser ?? UserScope.currentUserId,
      owner = owner ?? (currentUser ?? UserScope.currentUserId)();
  final String? owner;
  final String? Function() _current;
  static final _queues = <String, Future<void>>{};
  @visibleForTesting
  static void resetQueuesForTesting() => _queues.clear();
  String get key => UserScope.keyFor('place_collections_v1', owner);
  bool get isCurrent => owner == _current();
  void _check() {
    if (!isCurrent) throw StateError('Аккаунт изменился');
  }

  Future<T> _serial<T>(Future<T> Function() op) {
    final result = (_queues[key] ?? Future<void>.value()).then((_) => op());
    _queues[key] = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<List<PlaceCollection>> _read() async {
    _check();
    final prefs = await SharedPreferences.getInstance();
    _check();
    final raw = prefs.getString(key);
    if (raw == null) return [];
    if (raw.length > 20000)
      throw const FormatException('Слишком много данных коллекций');
    final json = jsonDecode(raw);
    if (json is! Map ||
        json['version'] != 1 ||
        json['collections'] is! List ||
        json.keys.any((key) => !const {'version', 'collections'}.contains(key)))
      throw const FormatException(
        'Коллекции не удалось прочитать. Исходник сохранён.',
      );
    final rows = (json['collections'] as List)
        .map(
          (r) => PlaceCollection.fromJson(Map<String, dynamic>.from(r as Map)),
        )
        .toList();
    if (rows.length > 40 || rows.map((r) => r.id).toSet().length != rows.length)
      throw const FormatException('Некорректный список коллекций');
    return rows;
  }

  Future<List<PlaceCollection>> load() =>
      _serial(() async => List.unmodifiable(await _read()));
  Future<void> save(PlaceCollection collection) => _serial(() async {
    final rows = await _read();
    if (rows.any(
      (r) =>
          r.id != collection.id &&
          r.name.toLowerCase() == collection.name.toLowerCase(),
    ))
      throw StateError('Коллекция с таким названием уже есть');
    final index = rows.indexWhere((r) => r.id == collection.id);
    if (index < 0) {
      if (rows.length >= 40) throw StateError('Можно создать до 40 коллекций');
      rows.add(collection);
    } else {
      rows[index] = collection;
    }
    _check();
    final prefs = await SharedPreferences.getInstance();
    _check();
    if (!await prefs.setString(
      key,
      jsonEncode({
        'version': 1,
        'collections': rows.map((r) => r.toJson()).toList(),
      }),
    ))
      throw StateError('Не удалось сохранить коллекции');
  });
}
