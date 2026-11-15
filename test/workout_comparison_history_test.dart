import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulsepath/data/workout_history_repository.dart';
import 'package:pulsepath/models/activity_type.dart';
import 'package:pulsepath/services/workout_comparison_history.dart';
import 'package:pulsepath/widgets/workout_comparison.dart';

import 'record_progress_test.dart' show ride;

void main() {
  testWidgets(
    'Explicit comparison selection changes the displayed baseline offline',
    (tester) async {
      WorkoutHistoryRepository.resetInstancesForTesting();
      final current = ride('current', date: DateTime(2026, 11, 15));
      SharedPreferences.setMockInitialValues({
        'workout_history_guest': jsonEncode({
          'version': 2,
          'deletedIds': [],
          'pendingDeletes': [],
          'workouts': [
            ride('latest', km: 10, date: DateTime(2026, 11, 14)).toJson(),
            ride('older', km: 20, date: DateTime(2026, 11, 13)).toJson(),
          ],
        }),
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WorkoutComparison(route: current),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Дистанция: 10.0 км · раньше 10.0 км'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Поездка older').last);
      await tester.pumpAndSettle();
      expect(find.text('Дистанция: 10.0 км · раньше 20.0 км'), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: WorkoutComparison(route: ride('unknown'))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Для сравнения нужны'), findsOneWidget);
      expect(find.text('Дистанция: 10.0 км · раньше 20.0 км'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test('Comparison excludes unknown/future dates, other sports and invalid distances', () {
    final current = ride('current', date: DateTime(2026, 11, 15));
    final previous = ride('previous', date: DateTime(2026, 11, 14));
    final result = workoutComparisonHistory(current, [
      current,
      previous,
      ride('unknown'),
      ride('future', date: DateTime(2026, 11, 16)),
      ride('running', date: DateTime(2026, 11, 14), type: ActivityType.running),
      ride('invalid', km: double.infinity, date: DateTime(2026, 11, 14)),
    ]);
    expect(result, [previous]);
    expect(workoutComparisonHistory(ride('undated'), [previous]), isEmpty);
  });
  test('Local/cloud copies count once, empty server ids stay separate and latest comes first', () {
    final result = workoutComparisonHistory(
      ride('current', remote: 'current-server', date: DateTime(2026, 11, 15)),
      [
        ride('a', remote: 'server', date: DateTime(2026, 11, 10)),
        ride('copy', remote: 'server', date: DateTime(2026, 11, 10)),
        ride('a', date: DateTime(2026, 11, 10)),
        ride(
          'current-copy',
          remote: 'current-server',
          date: DateTime(2026, 11, 10),
        ),
        ride('b', remote: '', date: DateTime(2026, 11, 11)),
        ride('c', remote: '', date: DateTime(2026, 11, 12)),
      ],
    );
    expect(result.map((r) => r.localId), ['c', 'b', 'a']);
  });
}
