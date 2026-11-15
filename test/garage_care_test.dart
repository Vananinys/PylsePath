import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulsepath/data/garage_reminder_preferences.dart';
import 'package:pulsepath/models/bike_equipment.dart';
import 'package:pulsepath/models/brake_load.dart';
import 'package:pulsepath/models/vehicle.dart';
import 'package:pulsepath/screens/vehicle_detail_screen.dart';
import 'package:pulsepath/services/garage_service.dart';
import 'package:pulsepath/services/garage_care_summary.dart';
import 'package:pulsepath/services/garage_maintenance_reminders.dart';
import 'package:pulsepath/ui/app_theme.dart';
import 'package:pulsepath/widgets/garage_care_panel.dart';
import 'package:pulsepath/widgets/garage_expense_editor.dart';

import 'support/load_ui_fonts.dart';

Vehicle bicycle({List<BikePart>? parts}) => Vehicle(
  id: 'bike',
  userId: 'a',
  name: 'Мой велосипед',
  transportType: 'roadCycling',
  totalDistance: 1000,
  recordedHours: 40,
  parts:
      parts ??
      [
        BikePart(
          id: 'chain',
          name: 'Цепь',
          intervalKm: 150,
          lastServiceKm: 800,
          lastServiceHours: 30,
          lastServiceAt: DateTime(2026, 10, 1),
          history: const [
            {
              'id': 'old',
              'at': '2026-11-10T12:00:00Z',
              'action': 'Обслуживание',
              'cost': 100,
              'currency': 'RUB',
              'note': 'Чистка и смазка',
            },
          ],
        ),
      ],
);

class CareGarage extends GarageService {
  CareGarage(this.value);
  Vehicle value;
  int saves = 0;
  @override
  String? get userId => 'a';
  @override
  Future<Vehicle> fetchVehicle(String id) async => value;
  @override
  Future<Vehicle> saveEquipment(Vehicle next) async {
    value = next;
    saves++;
    return value;
  }

  @override
  Future<List<Vehicle>> fetchVehicles() async => [value];
}

void main() {
  setUpAll(loadUiFonts);
  final now = DateTime(2026, 11, 15, 12);
  String? owner = 'a';
  GarageReminderPreferences prefs() =>
      GarageReminderPreferences(currentUser: () => owner);
  setUp(() {
    owner = 'a';
    SharedPreferences.setMockInitialValues({});
    GarageReminderPreferences.resetQueuesForTesting();
  });
  test('Costs deduplicate ids and legacy numeric variants, keep currencies separate and filter calendar periods', () {
    final legacy = {
      'at': '2026-10-10T12:00:00Z',
      'action': 'Проверка',
      'cost': 50,
      'currency': 'RUB',
    };
    final v = bicycle(
      parts: [
        BikePart(
          id: 'chain',
          name: 'Цепь',
          history: [
            {
              'id': 'a',
              'at': '2026-11-10T12:00:00Z',
              'cost': 100.5,
              'currency': 'RUB',
            },
            {
              'id': 'a',
              'at': '2026-11-10T12:00:00Z',
              'cost': 100.5,
              'currency': 'RUB',
            },
            legacy,
            {...legacy, 'cost': 50.0},
            {
              'id': 'usd',
              'at': '2026-11-11T12:00:00Z',
              'cost': 20,
              'currency': 'USD',
            },
            {'id': 'undated', 'cost': 30, 'currency': 'RUB'},
            {
              'id': 'future',
              'at': '2027-01-01T12:00:00Z',
              'cost': 99999,
              'currency': 'RUB',
            },
            {'id': 'bad', 'cost': double.infinity, 'currency': 'RUB'},
            {'id': 'unknown', 'cost': 99},
          ],
        ),
      ],
    );
    final all = GarageCareSummary.calculate(v, now: now);
    expect(all.totals, {'RUB': 18050, 'USD': 2000});
    expect(all.future, 1);
    expect(all.unpriced, 2);
    final month = GarageCareSummary.calculate(
      v,
      period: GarageJournalPeriod.month,
      now: now,
    );
    expect(month.totals, {'RUB': 10050, 'USD': 2000});
    final year = GarageCareSummary.calculate(
      v,
      period: GarageJournalPeriod.year,
      now: now,
    );
    expect(year.totals, {'RUB': 15050, 'USD': 2000});
    expect(GarageCareSummary.dayFor({'local_day': 12}), isNull);
    expect(GarageCareSummary.dayFor({'at': '2026-02-31T00:00:00Z'}), isNull);
    expect(
      GarageCareSummary.dayFor({
        'local_day': '2025-12-31',
        'at': '2026-01-01T00:30:00Z',
      }),
      DateTime(2025, 12, 31),
    );
  });
  test('Money parser keeps cents exact and expense events do not contain mileage resets', () {
    expect(GarageExpenseDraft.parseAmount('1 200,50'), 120050);
    for (final value in ['0', '-1', '1.001', 'Infinity', '100000000.01']) {
      expect(GarageExpenseDraft.parseAmount(value), isNull);
    }
    final event = GarageExpenseDraft(
      'chain',
      120050,
      'RUB',
      'Смазка',
      DateTime(2026, 10, 1),
    ).toEvent(id: 'new', createdAt: now);
    expect(event['cost'], 1200.5);
    expect(event['local_day'], '2026-10-01');
    expect(event.containsKey('last_km'), isFalse);
  });
  test('Delay persists, expires and is invalidated by service without modifying vehicle history', () async {
    final v = bicycle();
    final p = v.parts.single;
    final original = v.toRow(userId: 'a');
    await prefs().change(
      v,
      p,
      until: now.add(const Duration(days: 7)),
      now: now,
    );
    final loaded = await prefs().load();
    expect(GarageReminderPreferences.isDelayed(v, p, loaded, now: now), isTrue);
    expect(
      GarageMaintenanceReminders.dueLines([v], delays: loaded, now: now),
      isEmpty,
    );
    expect(
      GarageMaintenanceReminders.dueLines(
        [v],
        delays: loaded,
        now: now.add(const Duration(days: 8)),
      ),
      ['Мой велосипед: Цепь'],
    );
    expect(
      GarageReminderPreferences.isDelayed(
        v,
        p.copyWith(lastServiceAt: now),
        loaded,
        now: now,
      ),
      isFalse,
    );
    expect(v.toRow(userId: 'a'), original);
    expect(
      p.due(v.totalDistance, now: now, totalHours: v.recordedHours),
      isTrue,
    );
    await prefs().change(v, p, now: now);
    expect(await prefs().load(), isEmpty);
  });
  test('Account isolation, invalid delays and damaged preferences preserve original data', () async {
    final repo = prefs();
    final v = bicycle(), p = bicycle().parts.single;
    await expectLater(
      repo.change(v, p, until: now.add(const Duration(days: 31)), now: now),
      throwsStateError,
    );
    await repo.change(v, p, until: now.add(const Duration(days: 1)), now: now);
    owner = 'b';
    expect(await prefs().load(), isEmpty);
    await expectLater(repo.load(), throwsStateError);
    owner = 'a';
    final storage = await SharedPreferences.getInstance();
    const raw = '{"version":2,"delays":{}}';
    await storage.setString(repo.key, raw);
    await expectLater(repo.change(v, p, now: now), throwsFormatException);
    expect(storage.getString(repo.key), raw);
  });
  test('Brake inspection limit cannot be silenced by a delay', () async {
    final inspection = BrakeInspection(
      at: now,
      measuredMm: 1,
      minimumMm: 1,
      newMm: 4,
      basis: 'friction',
    );
    final part = BikePart(
      id: 'pads',
      name: 'Передние колодки',
      templateId: 'front_pads',
      history: [inspection.toJson()],
    );
    final v = bicycle(parts: [part]);
    expect(part.brakeInspection!.limitReached, isTrue);
    await expectLater(
      prefs().change(
        v,
        part,
        until: now.add(const Duration(days: 1)),
        now: now,
      ),
      throwsStateError,
    );
    final forged = {
      GarageReminderPreferences.partKey(v, part): GarageReminderDelay(
        now.add(const Duration(days: 1)),
        GarageReminderPreferences.revision(part),
      ),
    };
    expect(GarageMaintenanceReminders.dueLines([v], delays: forged, now: now), [
      'Мой велосипед: Передние колодки',
    ]);
  });
  testWidgets(
    'Record expense through vehicle screen, preserving service baseline and odometer',
    (t) async {
      final service = CareGarage(bicycle());
      final previous = service.value.parts.single;
      await t.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          home: VehicleDetailScreen(vehicle: service.value, service: service),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Обслуживание и расходы'));
      await t.pumpAndSettle();
      await t.tap(find.text('Записать расход'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '123,45');
      await t.tap(find.text('Записать'));
      await t.pumpAndSettle();
      expect(service.saves, 1);
      expect(service.value.totalDistance, 1000);
      expect(service.value.recordedHours, 40);
      final saved = service.value.parts.single;
      expect(saved.lastServiceKm, previous.lastServiceKm);
      expect(saved.lastServiceAt, previous.lastServiceAt);
      expect(saved.installedKm, previous.installedKm);
      expect(saved.history.first['action'], 'Расход');
      expect(saved.history.first['cost'], 123.45);
      expect(saved.history.length, 2);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Reminder delay action persists and leaves the due state visible',
    (t) async {
      final v = bicycle();
      await t.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: GarageCarePanel(
                vehicle: v,
                preferences: prefs(),
                now: now,
                onOpenPart: (_) {},
                onAddExpense: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Напомнить позже'));
      await t.tap(find.text('Напомнить позже'));
      await t.pumpAndSettle();
      await t.tap(find.text('Напомнить через неделю'));
      await t.pumpAndSettle();
      expect(
        GarageReminderPreferences.isDelayed(
          v,
          v.parts.single,
          await prefs().load(),
          now: now,
        ),
        isTrue,
      );
      expect(find.textContaining('Статус детали не изменён'), findsOneWidget);
      expect(find.text('Проверить деталей: 1 · всего: 1'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Public vehicle view does not render personal cost journal', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: pulsePathTheme(),
        home: VehicleDetailScreen(vehicle: bicycle(), readOnly: true),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(GarageCarePanel), findsNothing);
    expect(find.text('Расходы по журналу'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Cancel expense does not write a journal entry', (t) async {
    final service = CareGarage(bicycle());
    await t.pumpWidget(
      MaterialApp(
        theme: pulsePathTheme(),
        home: VehicleDetailScreen(vehicle: service.value, service: service),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Обслуживание и расходы'));
    await t.pumpAndSettle();
    await t.tap(find.text('Записать расход'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '2500');
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(service.saves, 0);
    expect(service.value.parts.single.history.length, 1);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Expense editor fits narrow screen at 200% and rejects fractional cents',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: GarageExpenseEditor(parts: bicycle().parts, now: now),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '1,001');
      await t.tap(find.text('Записать'));
      await t.pumpAndSettle();
      expect(find.textContaining('точностью до двух знаков'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets('Care dashboard visual ${brightness.name} and 200% layout', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const key = Key('care-visual');
      Widget app(double scale) => RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: pulsePathTheme(brightness: brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            appBar: AppBar(title: const Text('Умный гараж')),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: GarageCarePanel(
                vehicle: bicycle(),
                preferences: prefs(),
                now: now,
                onOpenPart: (_) {},
                onAddExpense: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpWidget(app(1));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.runAsync(() async {
        final image = await t
            .renderObject<RenderRepaintBoundary>(find.byKey(key))
            .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/qa').create(recursive: true);
        await File('build/qa/garage-care-${brightness.name}.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      await t.pumpWidget(app(2));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Журнал обслуживания и расходов'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
}
