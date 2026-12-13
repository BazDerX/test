import 'furniture.dart';

/// Native AR transport derived from a furniture record.
class CatalogModel3d {
  const CatalogModel3d({
    required this.name,
    required this.assetPath,
    required this.productId,
    required this.thumbnailPath,
    required this.category,
    required this.dimensionsVerified,
    required this.dimensionsEstimated,
    required this.modelIsRepresentative,
    this.widthCm,
    this.depthCm,
    this.heightCm,
  });
  final String name, assetPath, productId, thumbnailPath, category;
  final bool dimensionsVerified, dimensionsEstimated, modelIsRepresentative;
  final double? widthCm, depthCm, heightCm;
}

List<CatalogModel3d> bundledArCatalog(Iterable<Furniture> products) {
  final result = <CatalogModel3d>[];
  final supportedPath = RegExp(r'^assets/models/[A-Za-z0-9_-]+\.glb$');
  final supportedThumbnail = RegExp(
    r'^assets/images/[A-Za-z0-9_-]+\.(png|jpe?g|webp)$',
    caseSensitive: false,
  );
  double? positive(double value) => value.isFinite && value > 0 ? value : null;
  for (final product in products) {
    final path = product.model3DPath;
    final thumbnail = product.imagePaths.firstOrNull;
    if (!product.modelAvailable ||
        path == null ||
        !supportedPath.hasMatch(path) ||
        thumbnail == null ||
        !supportedThumbnail.hasMatch(thumbnail) ||
        product.id.trim().isEmpty ||
        product.name.trim().isEmpty ||
        product.name.trim().length > 100) {
      continue;
    }
    final exact = !product.modelIsRepresentative && product.dimensionsVerified;
    result.add(
      CatalogModel3d(
        name: product.name,
        assetPath: path,
        productId: product.id,
        thumbnailPath: thumbnail,
        category: product.category,
        dimensionsVerified: exact,
        dimensionsEstimated: product.dimensionsEstimated,
        modelIsRepresentative: product.modelIsRepresentative,
        widthCm: exact ? positive(product.widthCm) : null,
        depthCm: exact ? positive(product.depthCm) : null,
        heightCm: exact ? positive(product.heightCm) : null,
      ),
    );
  }
  return List.unmodifiable(result);
}
