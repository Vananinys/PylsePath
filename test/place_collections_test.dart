import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';

// Test-only platform override for a local application-support folder.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pulsepath/utils/place_photo_store.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulsepath/data/place_collections_repository.dart';
import 'package:pulsepath/data/saved_places_repository.dart';
import 'package:pulsepath/models/place_collection.dart';
import 'package:pulsepath/models/saved_place.dart';
import 'package:pulsepath/screens/saved_places_screen.dart';
import 'package:pulsepath/services/place_library.dart';
import 'package:pulsepath/ui/app_theme.dart';

import 'support/load_ui_fonts.dart';

class PlacePhotoPaths extends PathProviderPlatform {
  PlacePhotoPaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  setUpAll(loadUiFonts);
  String? user = 'a';
  SavedPlacesRepository places() =>
      SavedPlacesRepository(currentUser: () => user);
  PlaceCollectionsRepository collections() =>
      PlaceCollectionsRepository(currentUser: () => user);
  setUp(() {
    user = 'a';
    SharedPreferences.setMockInitialValues({});
    SavedPlacesRepository.resetQueuesForTesting();
    PlaceCollectionsRepository.resetQueuesForTesting();
  });
  test(
    'Photos remain in durable account folders after repository recreation',
    () async {
      final previous = PathProviderPlatform.instance;
      final root = await Directory('build/qa/place-photo-storage')
          .create(recursive: true);
      PathProviderPlatform.instance = PlacePhotoPaths(root.absolute.path);
      addTearDown(() => PathProviderPlatform.instance = previous);
      final id = 'photo-${DateTime.now().microsecondsSinceEpoch}';
      final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
      final path = await retainPlacePhoto(png, 'a', id);
      await places().save(
        SavedPlace(
          id: 'photo',
          name: 'Берег',
          latitude: 56,
          longitude: 84,
          photoPath: path,
        ),
      );
      final loaded = (await places().load()).single;
      expect(await File(loaded.photoPath!).readAsBytes(), png);
      expect(path.replaceAll('\\', '/'), contains('/place_photos/a/'));
      await expectLater(retainPlacePhoto(png, 'a', id), throwsStateError);
      expect(await File(path).readAsBytes(), png);
      await expectLater(
        retainPlacePhoto(png, '../other', 'bad'),
        throwsFormatException,
      );
    },
  );
  testWidgets(
    'Create a collection and save a new GPS point inside the selected collection',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          home: SavedPlacesScreen(
            repository: places(),
            collectionsRepository: collections(),
            locate: () async => const LatLng(56, 84),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Новая коллекция'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Новая коллекция'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'Остановки у реки');
      await t.tap(find.text('Сохранить'));
      await t.pumpAndSettle();
      final c = (await collections().load()).single;
      await t.tap(find.byTooltip('Сохранить мою позицию'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'Родник');
      await t.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Личная заметка',
        ),
        'За деревом',
      );
      await t.tap(find.text('Сохранить'));
      await t.pumpAndSettle();
      final p = (await places().load()).single;
      expect(p.collectionId, c.id);
      expect(p.note, 'За деревом');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Sharing is explicit, cancellation sends nothing and notes remain optional',
    (t) async {
      String? sent;
      await places().save(
        SavedPlace(
          id: 'p',
          name: 'Родник',
          latitude: 56,
          longitude: 84,
          note: 'Личная заметка',
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          home: SavedPlacesScreen(
            repository: places(),
            collectionsRepository: collections(),
            share: (text) async => sent = text,
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> open() async {
        await t.scrollUntilVisible(
          find.byTooltip('Действия с местом'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(find.byTooltip('Действия с местом'));
        await t.pumpAndSettle();
        await t.tap(find.text('Поделиться'));
        await t.pumpAndSettle();
      }

      await open();
      await t.tap(find.text('Отмена'));
      await t.pumpAndSettle();
      expect(sent, isNull);
      await open();
      await t.tap(find.text('Координаты и ссылка на карту'));
      await t.pumpAndSettle();
      await t.tap(find.text('Поделиться'));
      await t.pumpAndSettle();
      expect(sent, contains('Родник'));
      expect(sent, isNot(contains('Личная заметка')));
      expect(sent, isNot(contains('56.000000')));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('Collections survive recreation, rename preserves identity, duplicates and stale owners are rejected', () async {
    final repo = collections();
    final c = PlaceCollection(name: 'Вдоль реки');
    await repo.save(c);
    await collections().save(PlaceCollection(id: c.id, name: 'У реки'));
    expect((await collections().load()).single.id, c.id);
    expect((await collections().load()).single.name, 'У реки');
    await expectLater(
      collections().save(PlaceCollection(name: 'у реки')),
      throwsStateError,
    );
    user = 'b';
    expect(await collections().load(), isEmpty);
    await expectLater(
      repo.save(PlaceCollection(name: 'Нельзя')),
      throwsStateError,
    );
    user = null;
    expect(await collections().load(), isEmpty);
    user = 'a';
    expect((await collections().load()).single.name, 'У реки');
  });
  test('Concurrent collections stay intact and corrupt/unknown envelopes are not overwritten', () async {
    await Future.wait(
      List.generate(
        12,
        (i) => collections().save(PlaceCollection(name: 'Коллекция $i')),
      ),
    );
    expect(await collections().load(), hasLength(12));
    final prefs = await SharedPreferences.getInstance();
    for (final raw in [
      '{broken',
      '{"version":2,"collections":[]}',
      '{"version":1,"collections":[],"future":true}',
    ]) {
      await prefs.setString(collections().key, raw);
      await expectLater(
        collections().save(PlaceCollection(name: 'Новая')),
        throwsA(anything),
      );
      expect(prefs.getString(collections().key), raw);
    }
  });
  test('Legacy places retain identity and future row fields while new metadata survives reload', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      places().key,
      jsonEncode({
        'version': 1,
        'places': [
          {
            'id': 'old',
            'name': 'Парк',
            'kind': 'other',
            'latitude': 56,
            'longitude': 84,
            'future': {'flag': true},
          },
        ],
      }),
    );
    final old = (await places().load()).single;
    await places().save(
      SavedPlace(
        id: old.id,
        name: old.name,
        latitude: old.latitude,
        longitude: old.longitude,
        note: 'Вход со двора',
        collectionId: 'river',
        photoPath: '/local/private/photo.png',
        extra: old.extra,
      ),
    );
    final loaded = (await places().load()).single;
    expect(loaded.note, 'Вход со двора');
    expect(loaded.collectionId, 'river');
    expect(loaded.photoPath, '/local/private/photo.png');
    expect(loaded.extra['future'], {'flag': true});
    expect(loaded.id, 'old');
  });
  test('Offline search combines category, collection and notes; export excludes private fields by default', () {
    final c = PlaceCollection(id: 'river', name: 'Берег реки');
    final a = SavedPlace(
      id: 'a',
      name: 'Родник',
      latitude: 56,
      longitude: 84,
      kind: SavedPlaceKind.water,
      note: 'За берёзой',
      collectionId: c.id,
      photoPath: '/private/photo.png',
    );
    final b = SavedPlace(id: 'b', name: 'Дом', latitude: 55, longitude: 83);
    expect(
      filterPlaceLibrary(
        [a, b],
        [c],
        query: 'березой реки',
        collectionId: c.id,
        kind: SavedPlaceKind.water,
      ),
      [a],
    );
    final text = placeLibraryShareText([a], title: 'Место', coordinates: false);
    expect(text, contains('Родник'));
    expect(text, isNot(contains('берёзой')));
    expect(text, isNot(contains('56.000')));
    expect(text, isNot(contains('/private')));
    expect(text, isNot(contains('Дом')));
    expect(
      placeLibraryShareText([a], title: 'Место', notes: true),
      contains('За берёзой'),
    );
  });
  testWidgets(
    'Create collection, edit note and retain membership on subsequent edits',
    (t) async {
      await collections().save(PlaceCollection(id: 'river', name: 'У реки'));
      await places().save(
        SavedPlace(
          id: 'p',
          name: 'Старт',
          latitude: 56,
          longitude: 84,
          collectionId: 'river',
          note: 'Встреча у моста',
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: pulsePathTheme(),
          home: SavedPlacesScreen(
            repository: places(),
            collectionsRepository: collections(),
            locate: () async => const LatLng(56, 84),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Старт'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.byTooltip('Действия с местом'));
      await t.pumpAndSettle();
      await t.tap(find.text('Изменить'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), 'Старт у воды');
      await t.tap(find.text('Сохранить'));
      await t.pumpAndSettle();
      final p = (await places().load()).single;
      expect(p.name, 'Старт у воды');
      expect(p.note, 'Встреча у моста');
      expect(p.collectionId, 'river');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Editor fits 200% text and hides the previous place after an account change',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      var current = true;
      SavedPlace? result;
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showSavedPlaceEditor(
                    context,
                    point: const LatLng(56, 84),
                    owner: 'a',
                    isCurrent: () => current,
                    collections: [],
                    existing: SavedPlace(
                      name: 'Длинное название личного места',
                      latitude: 56,
                      longitude: 84,
                      note: 'Приватная заметка',
                    ),
                  );
                },
                child: const Text('Место'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Место'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      current = false;
      await t.tap(find.text('Сохранить'));
      await t.pumpAndSettle();
      expect(find.text('Аккаунт изменился'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(result, isNull);
      await t.tap(find.text('Закрыть'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets('Collection layout ${brightness.name} at narrow width', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await collections().save(
        PlaceCollection(id: 'river', name: 'Виды у реки'),
      );
      await places().save(
        SavedPlace(
          name: 'Тихий берег',
          latitude: 56,
          longitude: 84,
          kind: SavedPlaceKind.scenic,
          note: 'Закат после 19:00',
          collectionId: 'river',
        ),
      );
      const key = Key('library-visual');
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: pulsePathTheme(brightness: brightness),
            home: SavedPlacesScreen(
              repository: places(),
              collectionsRepository: collections(),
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
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/qa').create(recursive: true);
        await File('build/qa/place-library-${brightness.name}.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      await t.pumpWidget(const SizedBox());
    });
  }
}
