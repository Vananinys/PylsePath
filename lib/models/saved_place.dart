import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../utils/ride_id.dart';

enum SavedPlaceKind {
  home('Дом', Icons.home_outlined),
  work('Работа', Icons.work_outline),
  start('Место старта', Icons.flag_outlined),
  water('Вода', Icons.water_drop_outlined),
  scenic('Красивый вид', Icons.landscape_outlined),
  rest('Отдых', Icons.park_outlined),
  repair('Ремонт', Icons.build_outlined),
  parking('Мой велосипед', Icons.pedal_bike),
  other('Другое', Icons.bookmark_outline);

  const SavedPlaceKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Personal device-only point; never part of public map reports or ride exports.
class SavedPlace {
  factory SavedPlace({
    String? id,
    required String name,
    required double latitude,
    required double longitude,
    SavedPlaceKind kind = SavedPlaceKind.other,
    String note = '',
    String? collectionId,
    String? photoPath,
    Map<String, dynamic> extra = const {},
  }) {
    final clean = name.trim();
    final identity = id ?? newRideId();
    if (identity.isEmpty ||
        identity.length > 80 ||
        clean.isEmpty ||
        clean.length > 80 ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180 ||
        note.length > 1000 ||
        (collectionId != null &&
            (collectionId.isEmpty || collectionId.length > 80)) ||
        (photoPath != null &&
            (photoPath.isEmpty ||
                photoPath.length > 4096 ||
                RegExp(
                  r'^(https?:|chat:)',
                  caseSensitive: false,
                ).hasMatch(photoPath)))) {
      throw const FormatException('Некорректное название или координаты места');
    }
    return SavedPlace._(
      identity,
      clean,
      latitude,
      longitude,
      kind,
      note.trim(),
      collectionId,
      photoPath,
      Map.unmodifiable(extra),
    );
  }

  const SavedPlace._(
    this.id,
    this.name,
    this.latitude,
    this.longitude,
    this.kind,
    this.note,
    this.collectionId,
    this.photoPath,
    this.extra,
  );
  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final SavedPlaceKind kind;
  final String note;
  final String? collectionId, photoPath;
  final Map<String, dynamic> extra;
  LatLng get point => LatLng(latitude, longitude);

  Map<String, dynamic> toJson() => {
    ...extra,
    'id': id,
    'name': name,
    'latitude': latitude,
    'longitude': longitude,
    'kind': kind.name,
    if (note.isNotEmpty) 'note': note,
    if (collectionId != null) 'collection_id': collectionId,
    if (photoPath != null) 'photo_path': photoPath,
  };

  factory SavedPlace.fromJson(Map<String, dynamic> json) {
    final kind = SavedPlaceKind.values
        .where((k) => k.name == json['kind'])
        .firstOrNull;
    if (json['id'] is! String ||
        json['name'] is! String ||
        json['latitude'] is! num ||
        json['longitude'] is! num ||
        kind == null ||
        (json['note'] != null && json['note'] is! String) ||
        (json['collection_id'] != null && json['collection_id'] is! String) ||
        (json['photo_path'] != null && json['photo_path'] is! String)) {
      throw const FormatException('Повреждена запись места');
    }
    return SavedPlace(
      id: json['id'] as String,
      name: json['name'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      kind: kind,
      note: json['note'] as String? ?? '',
      collectionId: json['collection_id'] as String?,
      photoPath: json['photo_path'] as String?,
      extra: Map.fromEntries(
        json.entries.where(
          (e) => !const {
            'id',
            'name',
            'latitude',
            'longitude',
            'kind',
            'note',
            'collection_id',
            'photo_path',
          }.contains(e.key),
        ),
      ),
    );
  }
}
