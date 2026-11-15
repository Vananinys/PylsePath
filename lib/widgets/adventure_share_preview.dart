import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../data/ride_media_repository.dart';
import '../data/user_scope.dart';
import '../models/adventure_card_data.dart';
import '../models/ride_media.dart';
import '../models/saved_route.dart';
import '../utils/adventure_photo.dart';
import '../utils/chat_media_files.dart';
import '../utils/ride_id.dart';
import 'adventure_friends_sheet.dart';
import 'community_feed.dart';
import 'adventure_share_card.dart';

class AdventureSharePreview extends StatefulWidget {
  const AdventureSharePreview({
    super.key,
    required this.route,
    this.onShare,
    this.pickPhoto,
    this.onShareToFriends,
    this.onShareToCommunity,
  });
  final SavedRoute route;
  final Future<void> Function(Uint8List png, Rect origin)? onShare;
  final Future<Uint8List?> Function()? pickPhoto;
  final Future<bool> Function(Uint8List png)? onShareToFriends;
  final Future<bool> Function(Uint8List png)? onShareToCommunity;
  @override
  State<AdventureSharePreview> createState() => _AdventureSharePreviewState();
}

class _AdventureSharePreviewState extends State<AdventureSharePreview> {
  final _imageKey = GlobalKey();
  final _shareButtonKey = GlobalKey();
  late final String? _owner;
  late final _title = TextEditingController(
    text: widget.route.title.trim().isEmpty
        ? 'Моё приключение'
        : widget.route.title.trim().characters.take(90).toString(),
  );
  late final _trace = AdventureCardData.traceFor(widget.route);
  AdventureComposition _composition = AdventureComposition.journey;
  final List<Uint8List> _photos = [];
  bool _track = false, _distance = true, _duration = true, _elevation = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _owner = UserScope.currentUserId();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  bool get _isCurrent => mounted && _owner == UserScope.currentUserId();
  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<Uint8List?> _choosePhoto() async {
    if (widget.pickPhoto != null) return widget.pickPhoto!();
    List<RideMedia> photos = [];
    var unavailable = false;
    try {
      photos = (await RideMediaRepository(
        widget.route.localId,
      ).load()).where((m) => m.kind == RideMediaKind.photo).toList();
    } catch (_) {
      unavailable = true;
    }
    if (!mounted || !_isCurrent) return null;
    final choice = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => SizedBox(
        height: MediaQuery.sizeOf(sheet).height * .6,
        child: ListView(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Выберите фото для карточки'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Из галереи'),
              onTap: () => Navigator.pop(sheet, -1),
            ),
            if (unavailable)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Фото тренировки не удалось прочитать. Можно выбрать фото из галереи.',
                ),
              ),
            for (var i = 0; i < photos.length; i++)
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(
                  photos[i].caption.isEmpty
                      ? 'Фото тренировки ${i + 1}'
                      : photos[i].caption,
                ),
                onTap: () => Navigator.pop(sheet, i),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !_isCurrent) return null;
    final file = choice == -1
        ? await ImagePicker().pickImage(source: ImageSource.gallery)
        : XFile(photos[choice].localPath);
    if (file == null || !_isCurrent) return null;
    if (await file.length() > 20 * 1024 * 1024) {
      throw const FormatException('Фото слишком большое');
    }
    return file.readAsBytes();
  }

  Future<void> _addPhoto() async {
    if (_busy || _photos.length >= 3) return;
    setState(() => _busy = true);
    try {
      final bytes = await _choosePhoto();
      if (bytes == null || !_isCurrent) return;
      final png = await prepareAdventurePhoto(bytes);
      if (!mounted || !_isCurrent) return;
      Object? imageError;
      await precacheImage(
        MemoryImage(png),
        context,
        onError: (error, _) => imageError = error,
      );
      if (imageError != null) throw StateError('Photo decode failed');
      if (_isCurrent) setState(() => _photos.add(png));
    } catch (_) {
      _message(
        'Не удалось открыть фото. Выберите другое изображение до 20 МБ.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share({String destination = 'external'}) async {
    if (_busy) return;
    if (!_isCurrent) {
      _message('Аккаунт изменился. Откройте тренировку заново.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      // Freeze all choices until the exact visible boundary has been encoded.
      await WidgetsBinding.instance.endOfFrame;
      if (!_isCurrent) return;
      final boundary = _imageKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary || boundary.debugNeedsPaint) {
        throw StateError('Preview is not ready');
      }
      final anchor = _shareButtonKey.currentContext?.findRenderObject();
      final origin = anchor is RenderBox
          ? anchor.localToGlobal(Offset.zero) & anchor.size
          : boundary.localToGlobal(Offset.zero) & boundary.size;
      final image = await boundary.toImage(
        pixelRatio: 1080 / boundary.size.width,
      );
      late final Uint8List png;
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('PNG encoding failed');
        png = bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
      if (!_isCurrent) return;
      if (destination == 'friends') {
        if (_owner == null && widget.onShareToFriends == null) {
          _message('Войдите в аккаунт для отправки друзьям.');
          return;
        }
        if (!mounted) return;
        final sent =
            await (widget.onShareToFriends?.call(png) ??
                showAdventureFriendsSheet(context, png, expectedOwner: _owner));
        if (_isCurrent && sent) _message('Карточка отправлена другу');
      } else if (destination == 'community') {
        bool published;
        if (widget.onShareToCommunity != null) {
          published = await widget.onShareToCommunity!(png);
        } else {
          if (_owner == null) {
            _message('Войдите в аккаунт для публикации.');
            return;
          }
          final path = await retainChatMedia(
            XFile.fromData(
              png,
              name: 'pulsepath-adventure.png',
              mimeType: 'image/png',
            ),
            _owner,
            newRideId(),
            '.png',
            editedBytes: png,
          );
          if (!mounted || !_isCurrent) return;
          published = await showCommunityComposer(
            context,
            initialPhotoPath: path,
            expectedOwner: _owner,
          );
        }
        if (_isCurrent && published) {
          _message('Карточка опубликована в сообществе');
        }
      } else if (widget.onShare != null) {
        await widget.onShare!(png, origin);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(png, mimeType: 'image/png')],
            fileNameOverrides: ['pulsepath-adventure.png'],
            sharePositionOrigin: origin,
          ),
        );
      }
    } catch (_) {
      _message('Не удалось подготовить карточку. Попробуйте ещё раз.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AdventureCardData(
      title: _title.text,
      activity: widget.route.activityType.label,
      metrics: AdventureCardData.metricsFor(
        widget.route,
        distance: _distance,
        duration: _duration,
        elevation: _elevation,
      ),
      trace: _track ? _trace : const [],
      photos: List.unmodifiable(_photos),
    );
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Карточка приключения',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              const Text(
                'Настройте картинку перед отправкой. Предпросмотр ниже — то, что увидит получатель.',
              ),
              const SizedBox(height: 16),
              AbsorbPointer(
                absorbing: _busy,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final value in AdventureComposition.values)
                          ChoiceChip(
                            label: Text(value.label),
                            selected: _composition == value,
                            onSelected: (_) =>
                                setState(() => _composition = value),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    RepaintBoundary(
                      key: _imageKey,
                      child: MediaQuery.withNoTextScaling(
                        child: AdventureShareCard(
                          data: data,
                          composition: _composition,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Размер текста на карточке фиксирован для экспорта.',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _title,
                      maxLength: 90,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Заголовок карточки',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Что показать',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Дистанция'),
                      value: _distance,
                      onChanged: (v) => setState(() => _distance = v!),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Время движения'),
                      value: _duration,
                      onChanged: (v) => setState(() => _duration = v!),
                    ),
                    if (widget.route.elevationGainMeters.isFinite &&
                        widget.route.elevationGainMeters > 0)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Набор высоты'),
                        value: _elevation,
                        onChanged: (v) => setState(() => _elevation = v!),
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Схема трека'),
                      subtitle: Text(
                        _trace.isEmpty ? 'Нет пригодного GPS-трека' : 'Форма пути может раскрывать знакомые места. Разрывы GPS сохраняются.',
                      ),
                      value: _track,
                      onChanged: _trace.isEmpty
                          ? null
                          : (v) => setState(() => _track = v),
                    ),
                    OutlinedButton.icon(
                      onPressed: _photos.length >= 3 ? null : _addPhoto,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text('Добавить фото · ${_photos.length}/3'),
                    ),
                    for (var i = 0; i < _photos.length; i++)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            _photos[i],
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                          ),
                        ),
                        title: Text('Фото ${i + 1}'),
                        trailing: IconButton(
                          tooltip: 'Убрать фото ${i + 1}',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _photos.removeAt(i)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Экспортируется PNG: выбранные фото, видимые показатели и включённая схема. Проверьте заголовок и сами фотографии: в них могут быть личные сведения. Исходные файлы и их метаданные не прикладываются.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : () => _share(destination: 'friends'),
                icon: const Icon(Icons.send_outlined),
                label: const Text('Друзьям'),
              ),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _share(destination: 'community'),
                icon: const Icon(Icons.groups_outlined),
                label: const Text('В сообщество'),
              ),
              FilledButton.icon(
                key: _shareButtonKey,
                onPressed: _busy ? null : _share,
                icon: const Icon(Icons.ios_share),
                label: Text(_busy ? 'Подготовка…' : 'Поделиться картинкой'),
              ),
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Закрыть'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
