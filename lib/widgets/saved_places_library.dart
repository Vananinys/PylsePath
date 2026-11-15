import 'package:flutter/material.dart';

import '../models/saved_place.dart';
import '../models/place_collection.dart';
import '../services/place_library.dart';
import 'chat_photo.dart';

class SavedPlacesLibrary extends StatelessWidget {
  const SavedPlacesLibrary({
    super.key,
    required this.places,
    required this.collections,
    required this.query,
    required this.collectionId,
    required this.kind,
    required this.busy,
    required this.onQuery,
    required this.onCollection,
    required this.onKind,
    required this.onSelect,
    required this.onEdit,
    required this.onRemove,
    required this.onShare,
    required this.onCreateCollection,
    required this.onRenameCollection,
    required this.onShareCollection,
    this.collectionError,
  });
  final List<SavedPlace> places;
  final List<PlaceCollection> collections;
  final String query;
  final String? collectionId, collectionError;
  final SavedPlaceKind? kind;
  final bool busy;
  final ValueChanged<String> onQuery;
  final ValueChanged<String?> onCollection;
  final ValueChanged<SavedPlaceKind?> onKind;
  final ValueChanged<SavedPlace> onSelect, onEdit, onRemove, onShare;
  final VoidCallback onCreateCollection, onRenameCollection, onShareCollection;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final filtered = filterPlaceLibrary(
      places,
      collections,
      query: query,
      collectionId: collectionId,
      kind: kind,
    );
    final names = {for (final c in collections) c.id: c.name};
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          sliver: SliverList.list(
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    colors: [
                      colors.primaryContainer,
                      colors.surfaceContainerLow,
                    ],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.explore_outlined,
                      color: colors.onPrimaryContainer,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Места, к которым хочется вернуться',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Сохранено мест: ${places.length} · коллекций: ${collections.length}',
                      style: TextStyle(color: colors.onPrimaryContainer),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Личная коллекция на этом устройстве. Нажмите на место, чтобы построить маршрут.',
                      style: TextStyle(color: colors.onPrimaryContainer),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Поиск мест и заметок',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: onQuery,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(collectionId),
                initialValue: collectionId ?? '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Коллекция'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Все места')),
                  for (final c in collections)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (v) => onCollection(v == '' ? null : v),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(
                      Icons.create_new_folder_outlined,
                      size: 18,
                    ),
                    label: const Text('Новая коллекция'),
                    onPressed: busy || collectionError != null
                        ? null
                        : onCreateCollection,
                  ),
                  if (collectionId != null) ...[
                    ActionChip(
                      label: const Text('Переименовать'),
                      onPressed: busy ? null : onRenameCollection,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.ios_share, size: 18),
                      label: const Text('Поделиться коллекцией'),
                      onPressed: busy ? null : onShareCollection,
                    ),
                  ],
                ],
              ),
              if (collectionError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    collectionError!,
                    style: TextStyle(color: colors.error),
                  ),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(kind),
                initialValue: kind?.name ?? '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Категория'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Все категории'),
                  ),
                  for (final k in SavedPlaceKind.values)
                    DropdownMenuItem(value: k.name, child: Text(k.label)),
                ],
                onChanged: (v) => onKind(
                  SavedPlaceKind.values.where((k) => k.name == v).firstOrNull,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Найдено: ${filtered.length}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                places.isEmpty
                    ? 'Пока нет сохранённых мест.\nСохраните свою позицию или удерживайте нужную точку на карте.'
                    : 'Мест по этим условиям нет. Попробуйте другую коллекцию, категорию или запрос.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          sliver: SliverList.builder(
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final p = filtered[index];
              return Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (p.photoPath != null)
                      ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                        ),
                        child: SizedBox(
                          height: 150,
                          child: ChatPhoto(
                            source: p.photoPath!,
                            onRetry: () async {},
                            compact: true,
                            decodeWidth: 700,
                          ),
                        ),
                      ),
                    ListTile(
                      key: ValueKey(p.id),
                      leading: Icon(p.kind.icon, color: colors.primary),
                      title: Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        [
                          p.kind.label,
                          if (names[p.collectionId] != null)
                            names[p.collectionId]!,
                          if (p.note.isNotEmpty) p.note,
                        ].join(' · '),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: busy ? null : () => onSelect(p),
                      trailing: PopupMenuButton<String>(
                        tooltip: 'Действия с местом',
                        enabled: !busy,
                        onSelected: (v) {
                          if (v == 'edit') {
                            onEdit(p);
                          } else if (v == 'share') {
                            onShare(p);
                          } else {
                            onRemove(p);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Изменить')),
                          PopupMenuItem(
                            value: 'share',
                            child: Text('Поделиться'),
                          ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text('Удалить место'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
