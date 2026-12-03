import 'dart:js_interop';
import 'dart:typed_data';

import 'room_image_service.dart';

@JS('sanaaPlacement.writeImage')
external JSPromise<JSString> _write(JSString key, JSUint8Array bytes);

@JS('sanaaPlacement.readImage')
external JSPromise<JSUint8Array?> _read(JSString key);

@JS('sanaaPlacement.deleteImage')
external JSPromise<JSAny?> _delete(JSString key);

const _prefix = 'sanaa-image:';
int _nextId = 0;

Future<String> storePlacementImage(Uint8List bytes) async {
  final key = '$_prefix${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';
  await _write(key.toJS, bytes.toJS).toDart;
  return key;
}

Future<RoomImage?> readPlacementImage(String path) async {
  if (!path.startsWith(_prefix)) return null;
  final bytes = await _read(path.toJS).toDart;
  return bytes == null ? null : RoomImage(path: path, bytes: bytes.toDart);
}

Future<void> deletePlacementImage(String path) async {
  if (path.startsWith(_prefix)) await _delete(path.toJS).toDart;
}
