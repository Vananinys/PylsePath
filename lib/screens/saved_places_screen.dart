import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../data/user_scope.dart';
import '../data/place_collections_repository.dart';
import '../models/place_collection.dart';
import '../services/place_library.dart';
import '../utils/adventure_photo.dart';
import '../utils/place_photo_store.dart';
import '../utils/ride_id.dart';
import '../widgets/saved_places_library.dart';
import '../widgets/chat_photo.dart';

import '../widgets/section_intro.dart';

import 'package:latlong2/latlong.dart';

import '../data/saved_places_repository.dart';
import '../models/saved_place.dart';

Future<SavedPlace?> showSavedPlaceEditor(
  BuildContext context, {
  required LatLng point,
  SavedPlace? existing,
  List<PlaceCollection>? collections,
  String? owner,
  bool Function()? isCurrent,
  String? initialCollectionId,
}) => showDialog<SavedPlace>(
  context: context,
  builder: (_) => _PlaceEditor(
    point: point,
    existing: existing,
    collections: collections,
    owner: owner ?? UserScope.currentUserId(),
    isCurrent: isCurrent,
    initialCollectionId: initialCollectionId,
  ),
);

class SavedPlacesScreen extends StatefulWidget {
  const SavedPlacesScreen({
    super.key,
    this.repository,
    this.locate,
    this.collectionsRepository,
    this.share,
  });
  final SavedPlacesRepository? repository;
  final Future<LatLng> Function()? locate;
  final PlaceCollectionsRepository? collectionsRepository;
  final Future<void> Function(String text)? share;
  @override
  State<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends State<SavedPlacesScreen> {
  late final _repository = widget.repository ?? SavedPlacesRepository();
  List<SavedPlace> _places = [];
  bool _loading = true, _busy = false;
  String? _error;
  late final _collectionRepository =
      widget.collectionsRepository ??
      PlaceCollectionsRepository(
        owner: _repository.owner,
        currentUser: () =>
            _repository.isCurrent ? _repository.owner : '__account_changed__',
      );
  List<PlaceCollection> _collections = [];
  String? _collectionId, _collectionError;
  SavedPlaceKind? _kind;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final places = await _repository.load();
      var collections = <PlaceCollection>[];
      String? collectionError;
      try {
        collections = await _collectionRepository.load();
      } catch (_) {
        collectionError = 'Коллекции не удалось прочитать. Места сохранены; попробуйте открыть раздел заново.';
      }
      if (!_repository.isCurrent) throw StateError('Account changed');
      if (mounted) {
        setState(() {
          _places = places;
          _collections = collections;
          _collectionError = collectionError;
          if (!_collections.any((c) => c.id == _collectionId))
            _collectionId = null;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          if (!_repository.isCurrent) _places = [];
          _error = 'Не удалось прочитать места. Данные не изменены.';
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([SavedPlace? place]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!_repository.isCurrent) throw StateError('Account changed');
      final point = place?.point ?? await widget.locate!();
      if (!mounted || !_repository.isCurrent) return;
      final updated = await showSavedPlaceEditor(
        context,
        point: point,
        existing: place,
        collections: _collections,
        owner: _repository.owner,
        isCurrent: () => _repository.isCurrent,
        initialCollectionId: _collectionId,
      );
      if (updated == null || !mounted) return;
      await _repository.save(updated);
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось сохранить место. Проверьте GPS, аккаунт и свободное место на телефоне.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(SavedPlace place) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить место?'),
        content: Text(place.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repository.remove(place.id);
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось удалить место. Попробуйте ещё раз.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editCollection([PlaceCollection? existing]) async {
    if (_busy || !_repository.isCurrent || _collectionError != null) return;
    var draftName = existing?.name ?? '';
    String? error;
    final name = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, change) => AlertDialog(
          title: Text(
            existing == null ? 'Новая коллекция' : 'Переименовать коллекцию',
          ),
          content: TextFormField(
            initialValue: draftName,
            onChanged: (v) => draftName = v,
            maxLength: 60,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Название коллекции',
              hintText: 'Например, виды у реки',
              errorText: error,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                final name = draftName.trim();
                if (name.isEmpty || name.length > 60) {
                  change(() => error = 'Введите название от 1 до 60 символов');
                  return;
                }
                Navigator.pop(dialog, name);
              },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || name == null || !_repository.isCurrent) return;
    setState(() => _busy = true);
    try {
      final collection = PlaceCollection(id: existing?.id, name: name);
      await _collectionRepository.save(collection);
      await _load();
      if (mounted && _repository.isCurrent)
        setState(() => _collectionId = collection.id);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось сохранить коллекцию. Проверьте название, аккаунт и свободное место.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePlaces(List<SavedPlace> places, String title) async {
    if (_busy || !_repository.isCurrent) return;
    var coordinates = true, notes = false;
    final text = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, change) => AlertDialog(
          title: const Text('Поделиться местами'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('$title · мест: ${places.length}'),
                const SizedBox(height: 8),
                const Text(
                  'Перед отправкой проверьте состав: координаты могут раскрыть ваш дом или работу. Фото не прикрепляются.',
                ),
                for (final p in places.take(5))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(p.name),
                  ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Координаты и ссылка на карту'),
                  value: coordinates,
                  onChanged: (v) => change(() => coordinates = v!),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Личные заметки'),
                  value: notes,
                  onChanged: (v) => change(() => notes = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: places.isEmpty
                  ? null
                  : () => Navigator.pop(
                      dialog,
                      placeLibraryShareText(
                        places,
                        title: title,
                        coordinates: coordinates,
                        notes: notes,
                      ),
                    ),
              child: const Text('Поделиться'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || text == null || !_repository.isCurrent) return;
    try {
      if (widget.share != null) {
        await widget.share!(text);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            text: text,
            sharePositionOrigin: Rect.fromCenter(
              center: MediaQuery.sizeOf(context).center(Offset.zero),
              width: 1,
              height: 1,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось открыть отправку. Попробуйте ещё раз.'),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Мои места')),
    body: !_repository.isCurrent
        ? const Center(
            child: Text('Аккаунт изменился. Откройте «Мои места» заново.'),
          )
        : _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!),
                TextButton(onPressed: _load, child: const Text('Повторить')),
              ],
            ),
          )
        : SavedPlacesLibrary(
            places: _places,
            collections: _collections,
            query: _query,
            collectionId: _collectionId,
            kind: _kind,
            busy: _busy,
            collectionError: _collectionError,
            onQuery: (v) => setState(() => _query = v),
            onKind: (v) => setState(() => _kind = v),
            onCollection: (v) => setState(() => _collectionId = v),
            onCreateCollection: () => _editCollection(),
            onRenameCollection: () {
              final c = _collections
                  .where((c) => c.id == _collectionId)
                  .firstOrNull;
              if (c != null) _editCollection(c);
            },
            onShareCollection: () {
              final c = _collections
                  .where((c) => c.id == _collectionId)
                  .firstOrNull;
              if (c != null)
                _sharePlaces(
                  _places.where((p) => p.collectionId == c.id).toList(),
                  c.name,
                );
            },
            onEdit: _edit,
            onRemove: _remove,
            onShare: (p) => _sharePlaces([p], p.name),
            onSelect: (p) {
              if (_repository.isCurrent) {
                Navigator.pop(context, p);
              } else {
                _load();
              }
            },
          ),
    floatingActionButton: widget.locate == null
        ? null
        : FloatingActionButton(
            tooltip: 'Сохранить мою позицию',
            onPressed: _busy || _loading || _error != null
                ? null
                : () => _edit(),
            child: const Icon(Icons.add_location_alt_outlined),
          ),
  );

  // Retained while the collection layout is evaluated on the device.
  // ignore: unused_element
  Widget _legacyBuild(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Мои места')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: SectionIntro(
                    compact: true,
                    icon: Icons.bookmark_border,
                    eyebrow: 'ЛИЧНЫЕ ТОЧКИ',
                    title: 'Мои места',
                    description: 'Выберите место, чтобы построить маршрут. Точки хранятся на этом устройстве для вашего аккаунта. Для построения по дорогам нужен интернет.',
                  ),
                ),
              ),
              SliverFillRemaining(
                child: _error != null
                    ? Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center),
                              TextButton(
                                onPressed: _load,
                                child: const Text('Повторить'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _places.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Пока нет сохранённых мест.\nСохраните свою позицию или удерживайте нужную точку на карте.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 100),
                        itemCount: _places.length,
                        itemBuilder: (context, index) {
                          final place = _places[index];
                          return ListTile(
                            key: ValueKey(place.id),
                            leading: Icon(place.kind.icon),
                            title: Text(
                              place.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${place.kind.label} · ${place.latitude.toStringAsFixed(5)}, ${place.longitude.toStringAsFixed(5)}',
                            ),
                            onTap: _busy
                                ? null
                                : () {
                                    if (_repository.isCurrent) {
                                      Navigator.pop(context, place);
                                    } else {
                                      _load();
                                    }
                                  },
                            trailing: PopupMenuButton<String>(
                              tooltip: 'Действия с местом',
                              enabled: !_busy,
                              onSelected: (action) {
                                if (action == 'edit') {
                                  _edit(place);
                                } else {
                                  _remove(place);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Изменить'),
                                ),
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Удалить место'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
    floatingActionButton: widget.locate == null
        ? null
        : FloatingActionButton(
            tooltip: 'Сохранить мою позицию',
            onPressed: _busy || _loading || _error != null
                ? null
                : () => _edit(),
            child: const Icon(Icons.add_location_alt_outlined),
          ),
  );
}

class _PlaceEditor extends StatefulWidget {
  const _PlaceEditor({
    required this.point,
    this.existing,
    this.collections,
    this.owner,
    this.isCurrent,
    this.initialCollectionId,
  });
  final LatLng point;
  final SavedPlace? existing;
  final List<PlaceCollection>? collections;
  final String? owner;
  final bool Function()? isCurrent;
  final String? initialCollectionId;
  @override
  State<_PlaceEditor> createState() => _PlaceEditorState();
}

class _PlaceEditorState extends State<_PlaceEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late SavedPlaceKind _kind = widget.existing?.kind ?? SavedPlaceKind.other;
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late String? _collection = widget.existing == null
      ? widget.initialCollectionId
      : widget.existing!.collectionId;
  late String? _photoPath = widget.existing?.photoPath;
  Uint8List? _photo;
  List<PlaceCollection> _collections = [];
  bool _busy = false;
  String? _error;
  bool get _isCurrent =>
      widget.isCurrent?.call() ?? (widget.owner == UserScope.currentUserId());
  @override
  void initState() {
    super.initState();
    _collections = widget.collections ?? [];
    if (widget.collections == null) _loadCollections();
  }

  Future<void> _loadCollections() async {
    try {
      final rows = await PlaceCollectionsRepository(owner: widget.owner).load();
      if (mounted && _isCurrent) setState(() => _collections = rows);
    } catch (_) {
      if (mounted)
        setState(
          () => _error =
              'Коллекции недоступны. Текущее назначение места сохранится.',
        );
    }
  }

  Future<void> _pickPhoto() async {
    if (_busy || !_isCurrent) return;
    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted || !_isCurrent) return;
      if (await file.length() > 20 * 1024 * 1024)
        throw const FormatException('Фото слишком большое');
      final bytes = await prepareAdventurePhoto(await file.readAsBytes());
      if (mounted && _isCurrent) setState(() => _photo = bytes);
    } catch (_) {
      if (mounted)
        setState(
          () => _error =
              'Не удалось открыть фото. Выберите изображение до 20 МБ.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || _form.currentState?.validate() != true) return;
    if (!_isCurrent || _note.text.length > 1000) {
      setState(
        () => _error = 'Проверьте аккаунт и длину заметки (до 1000 символов).',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final bytes = _photo;
      final path = bytes == null
          ? _photoPath
          : await retainPlacePhoto(bytes, widget.owner ?? 'guest', newRideId());
      if (!mounted || !_isCurrent) return;
      Navigator.pop(
        context,
        SavedPlace(
          id: widget.existing?.id,
          name: _name.text,
          latitude: widget.point.latitude,
          longitude: widget.point.longitude,
          kind: _kind,
          note: _note.text,
          collectionId: _collection,
          photoPath: path,
          extra: widget.existing?.extra ?? const {},
        ),
      );
    } catch (_) {
      if (mounted)
        setState(
          () => _error = 'Не удалось подготовить место. Проверьте поля и свободное место на телефоне.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_isCurrent
      ? AlertDialog(
          title: const Text('Аккаунт изменился'),
          content: const Text(
            'Закройте окно и откройте место из своего аккаунта.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Закрыть'),
            ),
          ],
        )
      : AlertDialog(
          title: Text(
            widget.existing == null ? 'Сохранить место' : 'Изменить место',
          ),
          content: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _name,
                    enabled: !_busy,
                    maxLength: 80,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Название',
                      hintText: 'Например, любимый старт',
                    ),
                    validator: (value) {
                      final name = (value ?? '').trim();
                      if (name.isEmpty) return 'Введите название';
                      if (name.length > 80) return 'Название слишком длинное';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<SavedPlaceKind>(
                    initialValue: _kind,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Категория места',
                    ),
                    items: [
                      for (final kind in SavedPlaceKind.values)
                        DropdownMenuItem(
                          value: kind,
                          child: Text(
                            kind.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _kind = value;
                          if (_name.text.trim().isEmpty &&
                              value != SavedPlaceKind.other) {
                            _name.text = value.label;
                          }
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(_collection),
                    initialValue: _collection ?? '',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Коллекция'),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Без коллекции'),
                      ),
                      if (_collection != null &&
                          !_collections.any((c) => c.id == _collection))
                        DropdownMenuItem(
                          value: _collection,
                          child: const Text('Прежняя коллекция'),
                        ),
                      for (final c in _collections)
                        DropdownMenuItem(
                          value: c.id,
                          child: Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) =>
                              setState(() => _collection = v == '' ? null : v),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _note,
                    maxLength: 1000,
                    maxLines: 3,
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: 'Личная заметка',
                      hintText: 'Где набрать воду, когда красивый свет, как найти вход…',
                    ),
                  ),
                  if (_photo != null || _photoPath != null) ...[
                    SizedBox(
                      height: 140,
                      child: _photo != null
                          ? Image.memory(_photo!, fit: BoxFit.cover)
                          : ChatPhoto(
                              source: _photoPath!,
                              onRetry: () async {},
                              compact: true,
                            ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _photo = null;
                              _photoPath = null;
                            }),
                      child: const Text('Убрать фото из места'),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: _busy || kIsWeb ? null : _pickPhoto,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(_busy ? 'Подготовка…' : 'Выбрать фото'),
                  ),
                  if (kIsWeb)
                    const Text(
                      'Фото места сохраняются в мобильном приложении. В браузере доступны коллекции и заметки.',
                    ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    '${widget.point.latitude.toStringAsFixed(5)}, ${widget.point.longitude.toStringAsFixed(5)}',
                  ),
                  const Text(
                    'Только на этом устройстве. Не публикуется на общей карте.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Сохранить'),
            ),
          ],
        );
}
