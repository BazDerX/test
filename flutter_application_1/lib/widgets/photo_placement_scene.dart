import 'dart:async';
import 'dart:typed_data';

abstract interface class PhotoPlacementScene {
  Future<String> load(String assetPath);
  void draw(String placements, int width, int height);
  FutureOr<String?> pick(double x, double y);
  Future<Uint8List> preview(Uint8List photo);
  void dispose();
}
