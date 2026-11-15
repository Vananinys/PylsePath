import 'dart:typed_data';

import 'place_photo_store_io.dart'
    if (dart.library.html) 'place_photo_store_web.dart'
    as impl;

/// Durable photos use a separate directory from outgoing chat files.
Future<String> retainPlacePhoto(Uint8List png, String owner, String id) =>
    impl.retainPlacePhoto(png, owner, id);
