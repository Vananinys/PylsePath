import 'package:flutter/material.dart';

enum AppPalette {
  forest('Лес', Color(0xFF196B62)),
  ocean('Океан', Color(0xFF2456A6)),
  sunset('Закат', Color(0xFFA84327)),
  lavender('Лаванда', Color(0xFF7050A0)),
  berry('Ягода', Color(0xFF9D3561)),
  graphite('Графит', Color(0xFF52616B));

  const AppPalette(this.label, this.color);
  final String label;
  final Color color;
}

enum WorkoutFocus { speed, distance, time }

/// Installation preferences; never modifies profile privacy or recording data.
class AppStyle {
  const AppStyle({
    this.palette = AppPalette.forest,
    this.amoled = false,
    this.compact = false,
    this.reduceMotion = false,
    this.weather = true,
    this.chatTint = true,
    this.chatText = 15,
    this.focus = WorkoutFocus.speed,
  });
  final AppPalette palette;
  final bool amoled, compact, reduceMotion, weather, chatTint;
  final double chatText;
  final WorkoutFocus focus;
  AppStyle copyWith({
    AppPalette? palette,
    bool? amoled,
    bool? compact,
    bool? reduceMotion,
    bool? weather,
    bool? chatTint,
    double? chatText,
    WorkoutFocus? focus,
  }) => AppStyle(
    palette: palette ?? this.palette,
    amoled: amoled ?? this.amoled,
    compact: compact ?? this.compact,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    weather: weather ?? this.weather,
    chatTint: chatTint ?? this.chatTint,
    chatText: chatText ?? this.chatText,
    focus: focus ?? this.focus,
  );
  Map<String, dynamic> toJson() => {
    'palette': palette.name,
    'amoled': amoled,
    'compact': compact,
    'reduceMotion': reduceMotion,
    'weather': weather,
    'chatTint': chatTint,
    'chatText': chatText,
    'focus': focus.name,
  };
  factory AppStyle.fromJson(Map<String, dynamic> row) => AppStyle(
    palette:
        AppPalette.values.where((v) => v.name == row['palette']).firstOrNull ??
        AppPalette.forest,
    focus:
        WorkoutFocus.values.where((v) => v.name == row['focus']).firstOrNull ??
        WorkoutFocus.speed,
    amoled: row['amoled'] == true,
    compact: row['compact'] == true,
    reduceMotion: row['reduceMotion'] == true,
    weather: row['weather'] != false,
    chatTint: row['chatTint'] != false,
    chatText: row['chatText'] is num && (row['chatText'] as num).isFinite
        ? (row['chatText'] as num).toDouble().clamp(13, 20)
        : 15,
  );
}
