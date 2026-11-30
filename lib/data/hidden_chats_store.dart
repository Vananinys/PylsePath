import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'user_scope.dart';

/// Per-account chat-list dismissals. A chat reappears when a newer message
/// arrives, while the friendship itself remains untouched.
class HiddenChatsStore {
  const HiddenChatsStore(this.owner);

  final String? owner;
  String get _key => UserScope.keyFor('hidden_chats_v1', owner);

  Future<Map<String, DateTime>> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return {};
    try {
      final values = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return {
        for (final entry in values.entries)
          if (entry.value is String)
            entry.key: DateTime.parse(entry.value as String),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> hide(String peer, {DateTime? at}) async {
    final hidden = await read();
    hidden[peer] = (at ?? DateTime.now()).toUtc();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        for (final entry in hidden.entries)
          entry.key: entry.value.toUtc().toIso8601String(),
      }),
    );
  }

  Future<void> unhide(String peer) async {
    final hidden = await read()
      ..remove(peer);
    final prefs = await SharedPreferences.getInstance();
    if (hidden.isEmpty) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(
        _key,
        jsonEncode({
          for (final entry in hidden.entries)
            entry.key: entry.value.toUtc().toIso8601String(),
        }),
      );
    }
  }
}
