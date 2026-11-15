import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsepath/models/friend_profile.dart';
import 'package:pulsepath/widgets/adventure_friends_sheet.dart';
import 'package:pulsepath/widgets/adventure_share_preview.dart';
import 'package:pulsepath/widgets/community_feed.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'adventure_share_test.dart' show source, fixturePhoto;
import 'support/load_ui_fonts.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'Friends and community receive the same configured PNG only after a tap',
    (t) async {
      Uint8List? friends, community;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdventureSharePreview(
              route: source(),
              onShareToFriends: (png) async {
                friends = png;
                return false;
              },
              onShareToCommunity: (png) async {
                community = png;
                return false;
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(friends, isNull);
      expect(community, isNull);
      Future<void> tapAndWait(String label, bool Function() ready) async {
        await t.ensureVisible(find.text(label));
        await t.tap(find.text(label));
        for (var i = 0; i < 100 && !ready(); i++) {
          await t.pump();
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await t.pumpAndSettle();
      }

      await tapAndWait('Друзьям', () => friends != null);
      expect(friends, isNotNull);
      expect(community, isNull);
      await tapAndWait('В сообщество', () => community != null);
      expect(community, orderedEquals(friends!));
      expect(find.text('Карточка приключения'), findsOneWidget);
      expect(find.text('Карточка опубликована в сообществе'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Friend search, loading retry, duplicate tap and failed send reuse message id',
    (t) async {
      var loads = 0, sends = 0;
      final ids = <String>[];
      final pending = Completer<void>();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdventureFriendsSheet(
              png: Uint8List.fromList([1]),
              currentOwner: () => 'owner',
              loadFriends: () async {
                if (++loads == 1) throw StateError('offline');
                return [
                  const FriendProfile(id: 'a', username: 'Анна'),
                  const FriendProfile(id: 'b', username: 'Борис'),
                ];
              },
              send: (friend, owner, id, png) async {
                sends++;
                ids.add(id);
                expect(friend, 'a');
                expect(owner, 'owner');
                if (sends == 1) await pending.future;
                throw StateError('offline');
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(sends, 0);
      await t.tap(find.text('Повторить загрузку'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'ан');
      await t.pumpAndSettle();
      expect(find.text('Борис'), findsNothing);
      await t.tap(find.text('Анна'));
      await t.pump();
      await t.tap(find.text('Анна'));
      await t.pump();
      expect(sends, 1);
      pending.complete();
      await t.pumpAndSettle();
      await t.tap(find.text('Анна'));
      await t.pumpAndSettle();
      expect(sends, 2);
      expect(ids[0], ids[1]);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Account change while friends load exposes no previous recipients',
    (t) async {
      var owner = 'old';
      final pending = Completer<List<FriendProfile>>();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdventureFriendsSheet(
              png: Uint8List.fromList([1]),
              currentOwner: () => owner,
              loadFriends: () => pending.future,
              send: (_, _, _, _) async => fail('Must not send'),
            ),
          ),
        ),
      );
      await t.pump();
      owner = 'new';
      pending.complete([
        const FriendProfile(id: 'secret', username: 'Прежний друг'),
      ]);
      await t.pumpAndSettle();
      // Force a rebuild as navigation/auth state normally does.
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: AdventureFriendsSheet(
              png: Uint8List.fromList([1]),
              currentOwner: () => owner,
              loadFriends: () => pending.future,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Прежний друг'), findsNothing);
      expect(find.textContaining('Войдите в свой аккаунт'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Recipient sheet scrolls at 320px and 200% text', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: AdventureFriendsSheet(
            png: Uint8List.fromList([1]),
            currentOwner: () => 'owner',
            loadFriends: () async => [],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Закрыть'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Community composer seeds only the PNG, defaults to friends and blocks stale owner',
    (t) async {
      final photo = await t.runAsync(fixturePhoto);
      await t.runAsync(() async {
        await Directory('build/qa').create(recursive: true);
        await File('build/qa/community-adventure.png').writeAsBytes(photo!);
      });
      final path = File('build/qa/community-adventure.png').absolute.path;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showCommunityComposer(
                  context,
                  initialPhotoPath: path,
                  expectedOwner: 'previous-owner',
                ),
                child: const Text('Новая карточка'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Новая карточка'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final images = t.widgetList<Image>(find.byType(Image));
      expect(
        images.any(
          (image) =>
              image.image is FileImage &&
              (image.image as FileImage).file.path == path,
        ),
        isTrue,
      );
      expect(find.text('Только друзья'), findsOneWidget);
      final publish = t.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Опубликовать'),
      );
      expect(publish.onPressed, isNull);
      expect(
        find.textContaining('Аккаунт изменился или нет входа'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
