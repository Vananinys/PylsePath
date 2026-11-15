import '../models/place_collection.dart';
import '../models/saved_place.dart';

String _search(String value) => value.toLowerCase().replaceAll('ё', 'е').trim();

List<SavedPlace> filterPlaceLibrary(
  List<SavedPlace> places,
  List<PlaceCollection> collections, {
  String query = '',
  String? collectionId,
  SavedPlaceKind? kind,
}) {
  final names = {for (final c in collections) c.id: c.name};
  final words = _search(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  return places.where((p) {
    if (collectionId != null && p.collectionId != collectionId) return false;
    if (kind != null && p.kind != kind) return false;
    final text = _search(
      '${p.name} ${p.note} ${p.kind.label} ${names[p.collectionId] ?? ''}',
    );
    return words.every(text.contains);
  }).toList();
}

/// Only explicitly requested data. Photos and private metadata never leak here.
String placeLibraryShareText(
  List<SavedPlace> places, {
  required String title,
  bool coordinates = true,
  bool notes = false,
}) => [
  title,
  for (final place in places)
    [
      '${place.name} · ${place.kind.label}',
      if (coordinates)
        'https://www.openstreetmap.org/?mlat=${place.latitude.toStringAsFixed(6)}&mlon=${place.longitude.toStringAsFixed(6)}#map=17/${place.latitude.toStringAsFixed(6)}/${place.longitude.toStringAsFixed(6)}',
      if (notes && place.note.isNotEmpty) place.note,
    ].join('\n'),
].join('\n\n');
