import 'dart:convert';
import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/user_scope.dart';
import '../data/account_progress_cache.dart';
import '../models/vehicle.dart';
import '../data/garage_reminder_preferences.dart';
import '../models/bike_setup.dart';
import 'notification_service.dart';
import 'push_service.dart';

/// Uses existing garage refreshes; no GPS, background service or polling timer.
class GarageMaintenanceReminders {
  static bool _checking = false;
  static List<Vehicle>? _pendingVehicles;
  static String? _pendingOwner;

  /// Local preferences must take effect without waiting for a network refresh.
  static Future<void> refreshCached(String owner) async {
    if (UserScope.currentUserId() != owner) return;
    try {
      final rows = await AccountProgressCache('garage_rows', owner).read();
      if (rows is! List || UserScope.currentUserId() != owner) return;
      final vehicles = rows
          .map((r) => Vehicle.fromRow(Map<String, dynamic>.from(r as Map)))
          .toList();
      await check(vehicles);
    } catch (_) {
      debugPrint('[Garage] Cached reminders could not be refreshed.');
    }
  }

  static List<String> dueLines(
    List<Vehicle> vehicles, {
    Map<String, GarageReminderDelay> delays = const {},
    DateTime? now,
  }) => [
    for (final v in vehicles)
      if ((v.drivetrain?.setup ?? const BikeSetup()).maintenanceReminders)
        for (final p in v.parts)
          if (p.due(v.totalDistance, totalHours: v.recordedHours, now: now) &&
              !GarageReminderPreferences.isDelayed(v, p, delays, now: now))
            '${v.name}: ${p.name}',
  ];
  static Future<void> check(List<Vehicle> vehicles) async {
    final uid = UserScope.currentUserId();
    if (uid == null) return;
    if (_checking) {
      _pendingVehicles = List.of(vehicles);
      _pendingOwner = uid;
      return;
    }
    _checking = true;
    try {
      final own = vehicles.where((v) => v.userId == uid).toList();
      Map<String, GarageReminderDelay> delays = {};
      try {
        delays = await GarageReminderPreferences(owner: uid).load();
      } catch (_) {
        debugPrint(
          '[Garage] Reminder delays could not be read; due checks remain visible.',
        );
      }
      if (UserScope.currentUserId() != uid) return;
      final now = DateTime.now();
      final lines = dueLines(own, delays: delays, now: now);
      NotificationService.instance.bindToUser(uid);
      NotificationService.instance.setMaintenance(
        lines.isEmpty ? null : lines.join('\n'),
      );
      if (lines.isEmpty) {
        await PushService.instance.clearMaintenanceReminder();
        return;
      }
      final fingerprint = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                '${now.year}-${now.month}-${now.day}',
                for (final v in own)
                  for (final p in v.parts)
                    if ((v.drivetrain?.setup ?? const BikeSetup())
                            .maintenanceReminders &&
                        p.due(
                          v.totalDistance,
                          totalHours: v.recordedHours,
                          now: now,
                        ) &&
                        !GarageReminderPreferences.isDelayed(
                          v,
                          p,
                          delays,
                          now: now,
                        ))
                      [
                        v.id,
                        p.id,
                        p.lastServiceKm,
                        p.lastServiceHours,
                        p.lastServiceAt?.toIso8601String(),
                        p.intervalKm,
                        p.intervalHours,
                        p.intervalDays,
                        p.brakeInspection?.toJson(),
                      ],
              ]),
            ),
          )
          .toString();
      final prefs = await SharedPreferences.getInstance();
      final key = UserScope.keyFor('garage_maintenance_notice', uid);
      if (UserScope.currentUserId() != uid ||
          prefs.getString(key) == fingerprint) {
        return;
      }
      final shown = await PushService.instance.showMaintenanceReminder(
        uid,
        lines.take(4).join('\n') +
            (lines.length > 4
                ? '\nЕщё ${lines.length - 4} деталей в гараже'
                : ''),
      );
      if (shown && UserScope.currentUserId() == uid) {
        await prefs.setString(key, fingerprint);
      }
    } catch (error) {
      debugPrint('[Garage] reminders deferred: $error');
    } finally {
      _checking = false;
      final pending = _pendingVehicles, owner = _pendingOwner;
      _pendingVehicles = null;
      _pendingOwner = null;
      if (pending != null && owner == UserScope.currentUserId()) {
        unawaited(check(pending));
      }
    }
  }
}
