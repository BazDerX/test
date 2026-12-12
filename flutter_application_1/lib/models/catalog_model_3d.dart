import 'furniture.dart';

/// Native AR transport derived from a furniture record.
class CatalogModel3d {
  const CatalogModel3d({
    required this.name,
    required this.assetPath,
    required this.productId,
    this.widthCm,
    this.depthCm,
    this.heightCm,
  });
  final String name, assetPath, productId;
  final double? widthCm, depthCm, heightCm;
}

List<CatalogModel3d> bundledArCatalog(Iterable<Furniture> products) {
  final result = <CatalogModel3d>[];
  final supportedPath = RegExp(r'^assets/models/[A-Za-z0-9_-]+\.glb$');
  double? positive(double value) => value.isFinite && value > 0 ? value : null;
  for (final product in products) {
    final path = product.model3DPath;
    if (!product.modelAvailable ||
        path == null ||
        !supportedPath.hasMatch(path) ||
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
        widthCm: exact ? positive(product.widthCm) : null,
        depthCm: exact ? positive(product.depthCm) : null,
        heightCm: exact ? positive(product.heightCm) : null,
      ),
    );
  }
  return List.unmodifiable(result);
}
