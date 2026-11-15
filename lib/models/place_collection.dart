import '../utils/ride_id.dart';

class PlaceCollection {
  PlaceCollection({String? id, required String name})
    : id = id ?? newRideId(),
      name = name.trim() {
    if (this.id.isEmpty ||
        this.id.length > 80 ||
        this.name.isEmpty ||
        this.name.length > 60) {
      throw const FormatException(
        'Название коллекции должно содержать от 1 до 60 символов',
      );
    }
  }
  final String id, name;
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory PlaceCollection.fromJson(Map<String, dynamic> json) {
    if (json['id'] is! String ||
        json['name'] is! String ||
        json.keys.any((key) => key != 'id' && key != 'name')) {
      throw const FormatException('Не удалось прочитать коллекцию');
    }
    return PlaceCollection(
      id: json['id'] as String,
      name: json['name'] as String,
    );
  }
}
