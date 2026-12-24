import 'dart:async';

import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'photo_placement_scene.dart';

class PhotoPlacementSurface extends StatefulWidget {
  const PhotoPlacementSurface({
    super.key,
    required this.photo,
    required this.onReady,
    required this.onError,
  });
  final Uint8List photo;
  final void Function(PhotoPlacementScene) onReady;
  final void Function(Object) onError;

  @override
  State<PhotoPlacementSurface> createState() => _PhotoPlacementSurfaceState();
}

class _PhotoPlacementSurfaceState extends State<PhotoPlacementSurface> {
  Future<void> _attach(int id) async {
    final scene = _AndroidPlacementScene(
      MethodChannel('sanaa/photo_placement/$id'),
    );
    try {
      await scene.channel
          .invokeMethod<void>('ready')
          .timeout(const Duration(seconds: 35));
      if (mounted) widget.onReady(scene);
    } catch (error) {
      if (mounted) widget.onError(error);
    }
  }

  @override
  Widget build(BuildContext context) => AndroidView(
    viewType: 'sanaa/photo_placement',
    creationParams: widget.photo,
    creationParamsCodec: const StandardMessageCodec(),
    hitTestBehavior: PlatformViewHitTestBehavior.transparent,
    onPlatformViewCreated: _attach,
  );
}

class _AndroidPlacementScene implements PhotoPlacementScene {
  _AndroidPlacementScene(this.channel);
  final MethodChannel channel;
  (String, int, int)? _lastDraw;

  @override
  Future<String> load(String assetPath) async {
    _lastDraw = null;
    return (await channel.invokeMethod<String>('load', assetPath))!;
  }

  @override
  void draw(String placements, int width, int height) {
    final next = (placements, width, height);
    if (next == _lastDraw) return;
    _lastDraw = next;
    unawaited(
      channel
          .invokeMethod<void>('draw', [placements, width, height])
          .catchError((Object _) {}),
    );
  }

  @override
  Future<String?> pick(double x, double y) => channel
      .invokeMethod<String>('pick', [x, y])
      .timeout(const Duration(seconds: 4));

  @override
  Future<Uint8List> preview(Uint8List photo) async => (await channel
      .invokeMethod<Uint8List>('preview')
      .timeout(const Duration(seconds: 12)))!;

  @override
  void dispose() {
    // Flutter owns the platform view and destroys it with the surface widget.
  }
}
