import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<String> retainPlacePhoto(Uint8List png, String owner, String id) async {
  if (!RegExp(r'^[a-zA-Z0-9-]{1,80}$').hasMatch(owner) ||
      !RegExp(r'^[a-zA-Z0-9-]{1,80}$').hasMatch(id) ||
      png.isEmpty ||
      png.length > 20 * 1024 * 1024) {
    throw const FormatException('Некорректное фото места');
  }
  final root = await getApplicationSupportDirectory();
  final folder = await Directory('${root.path}/place_photos/$owner')
      .create(recursive: true);
  final file = File('${folder.path}/$id.png');
  if (await file.exists())
    throw StateError('Фото с таким идентификатором уже сохранено');
  await file.writeAsBytes(png, flush: true);
  return file.path;
}
