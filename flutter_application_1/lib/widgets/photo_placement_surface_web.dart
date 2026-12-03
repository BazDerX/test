import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'photo_placement_scene.dart';

@JS('sanaaPlacement.create')
external JSPromise<_WebScene> _createScene(JSObject canvas);

extension type _WebScene(JSObject _) implements JSObject {
  external JSString dimensions();
  external void draw(JSString placements, int width, int height);
  external JSString? pick(double x, double y);
  external JSPromise<JSUint8Array> preview(JSUint8Array photo);
  external void dispose();
}

class _WebPlacementScene implements PhotoPlacementScene {
  _WebPlacementScene(this.scene);
  final _WebScene scene;

  @override
  void draw(String placements, int width, int height) =>
      scene.draw(placements.toJS, width, height);

  @override
  String? pick(double x, double y) => scene.pick(x, y)?.toDart;

  @override
  Future<Uint8List> preview(Uint8List photo) async =>
      (await scene.preview(photo.toJS).toDart).toDart;

  @override
  void dispose() => scene.dispose();
}

class PhotoPlacementSurface extends StatefulWidget {
  const PhotoPlacementSurface({
    super.key,
    required this.photo,
    required this.onReady,
    required this.onError,
  });
  final Uint8List photo;
  final void Function(PhotoPlacementScene, String) onReady;
  final void Function(Object) onError;

  @override
  State<PhotoPlacementSurface> createState() => _PhotoPlacementSurfaceState();
}

class _PhotoPlacementSurfaceState extends State<PhotoPlacementSurface> {
  Future<void> _attach(Object element) async {
    try {
      final scene = await _createScene(element as JSObject).toDart;
      if (!mounted) {
        scene.dispose();
        return;
      }
      widget.onReady(_WebPlacementScene(scene), scene.dimensions().toDart);
    } catch (error) {
      if (mounted) widget.onError(error);
    }
  }

  @override
  Widget build(BuildContext context) =>
      HtmlElementView.fromTagName(tagName: 'canvas', onElementCreated: _attach);
}
