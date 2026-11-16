import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsepath/models/group_launch.dart';
import 'package:pulsepath/services/group_launch_service.dart';
import 'package:pulsepath/services/group_ride_service.dart';
import 'package:pulsepath/widgets/group_launch_gate.dart';

class LaunchFake implements GroupLaunchService {
  @override
  final group = GroupRideService.forTesting();
  final calls = <String>[];
  String session = 'one';
  String phase = 'preparing';
  bool fail = false;
  @override
  Future<GroupLaunch> command(String action, {String? session}) async {
    calls.add(action);
    if (fail) throw StateError('offline');
    return GroupLaunch(
      session: this.session,
      phase: action == 'claim' ? 'authorized' : phase,
      readyIds: action == 'ready' ? {'me'} : {},
      serverNow: DateTime.utc(2026),
      startsAt: phase == 'countdown' ? DateTime.utc(2026) : null,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> open(
    WidgetTester t,
    LaunchFake fake,
    ValueChanged<bool?> done,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => done(
                await showDialog<bool>(
                  context: context,
                  builder: (_) => GroupLaunchGate(service: fake),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
  }

  testWidgets('Opening and polling never imply consent or recording', (
    t,
  ) async {
    final fake = LaunchFake();
    await open(t, fake, (_) {});
    await t.pump(const Duration(seconds: 2));
    expect(fake.calls, everyElement('view'));
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(fake.calls, contains('withdraw'));
  });
  testWidgets('Only explicit readiness and a server claim return permission', (
    t,
  ) async {
    final fake = LaunchFake();
    bool? result;
    await open(t, fake, (value) => result = value);
    await t.tap(find.text('Я готов. Стартовать со всеми'));
    await t.pump();
    expect(result, isNull);
    fake.phase = 'countdown';
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(fake.calls, contains('claim'));
    expect(result, true);
    expect(fake.calls, isNot(contains('withdraw')));
  });
  testWidgets('A changed session requires new explicit consent', (t) async {
    final fake = LaunchFake();
    await open(t, fake, (_) {});
    await t.tap(find.text('Я готов. Стартовать со всеми'));
    await t.pump();
    fake.session = 'new-plan';
    fake.phase = 'countdown';
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(fake.calls, isNot(contains('claim')));
    expect(
      find.textContaining('План или участники изменились'),
      findsOneWidget,
    );
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
  });
  testWidgets(
    'Leaving foreground withdraws and never returns start permission',
    (t) async {
      final fake = LaunchFake();
      bool? result;
      await open(t, fake, (value) => result = value);
      await t.tap(find.text('Я готов. Стартовать со всеми'));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pumpAndSettle();
      expect(result, false);
      expect(fake.calls, contains('withdraw'));
      expect(fake.calls, isNot(contains('claim')));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );
  testWidgets('Network failure never authorizes recording', (t) async {
    final fake = LaunchFake();
    bool? result;
    await open(t, fake, (value) => result = value);
    fake.fail = true;
    await t.tap(find.text('Я готов. Стартовать со всеми'));
    await t.pump();
    expect(find.textContaining('Проверьте связь'), findsOneWidget);
    expect(result, isNull);
    expect(fake.calls, isNot(contains('claim')));
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
  });
}
