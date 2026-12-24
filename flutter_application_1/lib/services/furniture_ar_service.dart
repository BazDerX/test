import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/catalog_model_3d.dart';
import '../models/furniture.dart';
import 'furniture_store.dart';

abstract final class FurnitureArService {
  static const _ar = MethodChannel('sanaa/furniture_ar');
  static bool _opening = false;

  static Future<void> open(
    BuildContext context, {
    Furniture? initialProduct,
  }) async {
    void show(String message) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }

    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      show('AR ашиглахад ARCore дэмждэг Android утас шаардлагатай.');
      return;
    }
    final models = bundledArCatalog(FurnitureStore.instance.products);
    if (models.isEmpty) {
      show('AR-д ашиглах 3D загвар одоогоор байхгүй байна.');
      return;
    }
    if (initialProduct != null &&
        !models.any(
          (model) =>
              model.productId == initialProduct.id &&
              model.assetPath == initialProduct.model3DPath,
        )) {
      show('Энэ тавилгыг AR-аар үзэх боломжгүй байна.');
      return;
    }
    if (_opening) return;
    _opening = true;
    try {
      await _ar.invokeMethod<void>('open', {
        if (initialProduct != null) 'initialProductId': initialProduct.id,
        'models': [
          for (final model in models)
            {
              'name': model.name,
              'assetPath': model.assetPath,
              'productId': model.productId,
              'thumbnailPath': model.thumbnailPath,
              'category': model.category,
              'dimensionsVerified': model.dimensionsVerified,
              'dimensionsEstimated': model.dimensionsEstimated,
              'modelIsRepresentative': model.modelIsRepresentative,
              // Include known catalog measurements for the requested product.
              // Android only scales from verified, non-representative dimensions.
              if (initialProduct != null &&
                  model.productId == initialProduct.id) ...{
                if (initialProduct.widthCm > 0)
                  'widthM': initialProduct.widthCm / 100,
                if (initialProduct.depthCm > 0)
                  'depthM': initialProduct.depthCm / 100,
                if (initialProduct.heightCm > 0)
                  'heightM': initialProduct.heightCm / 100,
              } else ...{
                if (model.widthCm != null) 'widthM': model.widthCm! / 100,
                if (model.depthCm != null) 'depthM': model.depthCm! / 100,
                if (model.heightCm != null) 'heightM': model.heightCm! / 100,
              },
            },
        ],
      });
    } on PlatformException {
      show('AR дэлгэцийг нээж чадсангүй. Дахин оролдоно уу.');
    } on MissingPluginException {
      show('Энэ хувилбарт Android AR холболт байхгүй байна.');
    } finally {
      _opening = false;
    }
  }
}
