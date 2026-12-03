import 'dart:typed_data';

import 'room_image_service.dart';

Future<String> storePlacementImage(Uint8List bytes) =>
    throw UnsupportedError('Browser image storage requires Flutter Web');

Future<RoomImage?> readPlacementImage(String path) async => null;

Future<void> deletePlacementImage(String path) async {}
