import 'package:flutter/material.dart';

import '../models/furniture.dart';
import '../screens/furniture_model_viewer_screen.dart';

import 'furniture_ar_service.dart';

abstract interface class FurniturePreviewService {
  Future<void> showModel(BuildContext context, Furniture product);
  Future<void> placeInRoom(BuildContext context, Furniture product);
}

class UnavailableFurniturePreview implements FurniturePreviewService {
  const UnavailableFurniturePreview();
  Future<void> _message(BuildContext context, String message) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('3D / AR загвар'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Ойлголоо'),
            ),
          ],
        ),
      );
  @override
  Future<void> showModel(BuildContext context, Furniture product) =>
      _message(context, '3D загвар бэлэн болоогүй байна.');
  @override
  Future<void> placeInRoom(BuildContext context, Furniture product) => _message(
    context,
    'AR-аар байрлуулах боломж бэлэн болоогүй байна. Тохирох 3D загвар болон AR холболт шаардлагатай.',
  );
}

/// Keeps the 3D viewer separate from native room placement.
class ModelViewerFurniturePreview implements FurniturePreviewService {
  const ModelViewerFurniturePreview();

  Future<void> _open(BuildContext context, Furniture product) {
    if (!product.modelAvailable) {
      return const UnavailableFurniturePreview().showModel(context, product);
    }
    return Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FurnitureModelViewerScreen(
          name: product.name,
          modelPath: product.model3DPath!,
          imagePath: product.imagePaths.isEmpty
              ? null
              : product.imagePaths.first,
        ),
      ),
    );
  }

  @override
  Future<void> showModel(BuildContext context, Furniture product) =>
      _open(context, product);

  @override
  Future<void> placeInRoom(BuildContext context, Furniture product) =>
      FurnitureArService.open(context, initialProduct: product);
}
