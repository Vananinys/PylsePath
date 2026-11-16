import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsepath/models/group_start_view.dart';
import 'package:pulsepath/widgets/group_start_panel.dart';
import 'package:pulsepath/ui/app_theme.dart';

import 'support/load_ui_fonts.dart';

GroupStartView state(
  GroupStartPhase phase, {
  bool host = true,
  bool configured = true,
  bool supported = true,
}) => GroupStartView(
  title: 'Вечерний круг у реки',
  ownerId: 'host',
  currentUserId: host ? 'host' : 'friend',
  phase: phase,
  localPreparationValid: configured,
  launchSupported: supported,
  secondsRemaining: 5,
  meetingHasPoint: true,
  meetingLabel: 'У входа в парк',
  routeTitle: 'Набережная · 12 км',
  participants: [
    GroupStartParticipant(
      id: 'host',
      name: 'Организатор',
      stage: phase == GroupStartPhase.countdown
          ? GroupParticipantStage.ready
          : phase == GroupStartPhase.recording
          ? GroupParticipantStage.failed
          : GroupParticipantStage.accepted,
    ),
    GroupStartParticipant(
      id: 'friend',
      name: 'Анна',
      stage: phase == GroupStartPhase.invitation
          ? GroupParticipantStage.invited
          : phase == GroupStartPhase.gathering
          ? GroupParticipantStage.accepted
          : phase == GroupStartPhase.recording
          ? GroupParticipantStage.recording
          : GroupParticipantStage.ready,
    ),
    if (phase == GroupStartPhase.gathering)
      const GroupStartParticipant(
        id: 'pending',
        name: 'Михаил',
        stage: GroupParticipantStage.invited,
      ),
  ],
);
Widget app(
  GroupStartView view, {
  VoidCallback? prepare,
  VoidCallback? ready,
  VoidCallback? accept,
  double scale = 1,
}) => MaterialApp(
  theme: pulsePathTheme(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: GroupStartPanel(
        view: view,
        onPrepare: prepare,
        onReady: ready,
        onAccept: accept,
        onConfigure: () {},
        onInvite: () {},
        onWithdraw: () {},
        onCancelPreparation: () {},
      ),
    ),
  ),
);

void main() {
  setUpAll(loadUiFonts);
  test('Pending invitations never count as accepted or ready participants', () {
    final view = state(GroupStartPhase.gathering);
    expect(view.accepted.length, 2);
    expect(view.readyCount, 0);
    expect(view.canPrepare, isTrue);
    const solo = GroupStartView(
      title: 'Сбор',
      ownerId: 'host',
      currentUserId: 'host',
      phase: GroupStartPhase.gathering,
      participants: [
        GroupStartParticipant(
          id: 'host',
          name: 'Организатор',
          stage: GroupParticipantStage.accepted,
        ),
        GroupStartParticipant(
          id: 'pending',
          name: 'Друг',
          stage: GroupParticipantStage.invited,
        ),
      ],
    );
    expect(solo.canPrepare, isFalse);
    expect(state(GroupStartPhase.gathering, host: false).canPrepare, isFalse);
    expect(
      state(GroupStartPhase.gathering, supported: false).canPrepare,
      isFalse,
    );
  });
  test('Meeting time is the same instant with an explicit local timezone', () {
    final instant = DateTime.utc(2026, 11, 16, 18, 30);
    expect(
      GroupStartView.meetingTime(instant, offset: const Duration(hours: 7)),
      '17.11.2026 · 01:30 (UTC+7)',
    );
    expect(
      GroupStartView.meetingTime(instant, offset: const Duration(hours: -3)),
      '16.11.2026 · 15:30 (UTC-3)',
    );
  });
  testWidgets(
    'Accepting invitation is a separate explicit action from workout readiness',
    (t) async {
      var accepts = 0, ready = 0;
      await t.pumpWidget(
        app(
          state(GroupStartPhase.invitation, host: false),
          accept: () => accepts++,
          ready: () => ready++,
        ),
      );
      await t.pumpAndSettle();
      expect(accepts, 0);
      expect(ready, 0);
      await t.ensureVisible(find.text('Принять приглашение'));
      await t.tap(find.text('Принять приглашение'));
      expect(accepts, 1);
      expect(ready, 0);
      expect(find.text('Я готов. Стартовать со всеми'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Readiness remains disabled until local recording settings are confirmed',
    (t) async {
      var ready = 0;
      await t.pumpWidget(
        app(
          state(GroupStartPhase.preparing, configured: false),
          ready: () => ready++,
        ),
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Я готов. Стартовать со всеми'),
            )
            .onPressed,
        isNull,
      );
      expect(ready, 0);
      await t.pumpWidget(
        app(state(GroupStartPhase.preparing), ready: () => ready++),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Я готов. Стартовать со всеми'));
      await t.tap(find.text('Я готов. Стартовать со всеми'));
      expect(ready, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Recording status distinguishes actual recording from failed startup',
    (t) async {
      await t.pumpWidget(app(state(GroupStartPhase.recording)));
      await t.pumpAndSettle();
      expect(find.text('Запись идёт: 1 из 2'), findsOneWidget);
      expect(find.textContaining('Запись не началась'), findsOneWidget);
      expect(find.text('Проверить и подключиться'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Meeting without a shared point never shows a fake map destination',
    (t) async {
      await t.pumpWidget(
        app(
          const GroupStartView(
            title: 'Встречаемся сами',
            ownerId: 'host',
            currentUserId: 'host',
            phase: GroupStartPhase.gathering,
            participants: [],
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Показать точку встречи'), findsNothing);
      expect(
        find.textContaining('Общая точка сбора не требуется'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final phase in GroupStartPhase.values) {
    testWidgets('Stage ${phase.name} fits a 320px phone at 200%', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        app(state(phase, host: phase != GroupStartPhase.invitation), scale: 2),
      );
      await t.pumpAndSettle();
      await t.drag(find.byType(SingleChildScrollView), const Offset(0, -1200));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('Four real screen states form a reviewable visual flow', (
    t,
  ) async {
    t.view.physicalSize = const Size(1440, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    const key = Key('flow');
    final phases = [
      GroupStartPhase.gathering,
      GroupStartPhase.preparing,
      GroupStartPhase.countdown,
      GroupStartPhase.recording,
    ];
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: pulsePathTheme(),
          home: Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final phase in phases)
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              '0${phases.indexOf(phase) + 1}',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          GroupStartPanel(
                            view: state(phase),
                            onPrepare: () {},
                            onInvite: () {},
                            onConfigure: () {},
                            onReady: () {},
                            onWithdraw: () {},
                            onCancelPreparation: () {},
                            onRecover: () {},
                            onShowMeeting: () {},
                            onEditMeeting: () {},
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      final image = await t
          .renderObject<RenderRepaintBoundary>(find.byKey(key))
          .toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/qa').create(recursive: true);
      await File('build/qa/group-start-flow.png')
          .writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
    await t.pumpWidget(const SizedBox());
  });
}
