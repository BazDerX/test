import 'furniture_colors.dart';

/// Stable category values shared by catalog records and existing controls.
abstract final class FurnitureCategory {
  static const bed = 'Ор';
  static const sofa = 'Буйдан';
  static const chair = 'Сандал';
  static const table = 'Ширээ';
  static const lighting = 'Гэрэл';
  static const bookshelf = 'Номын тавиур';
  static const mirror = 'Толь';
  static const values = [bed, sofa, chair, table, lighting, bookshelf, mirror];
}

class Furniture {
  const Furniture({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.category,
    required this.company,
    required this.imagePaths,
    required this.widthCm,
    required this.depthCm,
    required this.heightCm,
    required this.material,
    required this.color,
    required this.warrantyMonths,
    this.has3DModel = false,
    this.model3DPath,
    this.companyId = '',
    this.availableForPurchase = true,
    this.modelIsRepresentative = false,
    this.dimensionsVerified = false,
    this.dimensionsEstimated = false,
    this.priceEstimated = false,
    this.colorOptions = const [],
    this.dimensionLabel,
  });
  final String id, name, description, category, company, material, color;
  final int price, warrantyMonths;
  final List<String> imagePaths, colorOptions;
  Set<String> get colorGroups => (colorOptions.isEmpty ? [color] : colorOptions)
      .expand(furnitureColorGroups)
      .toSet();

  final double widthCm, depthCm, heightCm;
  final bool has3DModel, availableForPurchase, modelIsRepresentative;

  /// True only after real-world dimensions have been verified for this model.
  final bool dimensionsVerified;

  /// Dimensions inferred from the model rather than measured on a product.
  final bool dimensionsEstimated;

  /// Price inferred from comparable products; confirm with the seller.
  final bool priceEstimated;
  final String? model3DPath, dimensionLabel;
  String get dimensionText {
    if (dimensionLabel != null && dimensionLabel!.isNotEmpty) {
      return dimensionLabel!;
    }
    if (widthCm <= 0 || depthCm <= 0 || heightCm <= 0) return 'Тодорхойгүй';
    String cm(double value) =>
        value == value.roundToDouble() ? '${value.toInt()}' : '$value';
    return '${cm(widthCm)} × ${cm(depthCm)} × ${cm(heightCm)} см';
  }

  final String companyId;
  String get orderCompanyId =>
      companyId.isEmpty ? 'local:${Uri.encodeComponent(company)}' : companyId;
  bool get modelAvailable =>
      has3DModel && model3DPath != null && model3DPath!.isNotEmpty;
  // The catalog uses zero to represent an unknown price.
  bool get hasKnownPrice => price > 0;
  bool get canPurchase =>
      availableForPurchase &&
      hasKnownPrice &&
      companyId.trim().isNotEmpty &&
      company.trim().isNotEmpty;
}

enum FurnitureSort { recommended, lowestPrice, highestPrice }

class FurnitureFilters {
  const FurnitureFilters({
    this.category,
    this.minPrice = 0,
    this.maxPrice,
    this.maxWidth,
    this.maxDepth,
    this.maxHeight,
    this.materials = const {},
    this.colors = const {},
    this.company,
    this.companyId,
    this.only3D = false,
  });
  final String? category, company, companyId;
  final int minPrice;
  final int? maxPrice;
  final double? maxWidth, maxDepth, maxHeight;
  final Set<String> materials, colors;
  final bool only3D;
  int get activeCount => [
    category != null,
    minPrice > 0 || maxPrice != null,
    maxWidth != null,
    maxDepth != null,
    maxHeight != null,
    materials.isNotEmpty,
    colors.isNotEmpty,
    company != null || companyId != null,
    only3D,
  ].where((active) => active).length;
  bool matches(Furniture item) =>
      (category == null || item.category == category) &&
      ((minPrice == 0 && maxPrice == null) || item.hasKnownPrice) &&
      item.price >= minPrice &&
      (maxPrice == null || item.price <= maxPrice!) &&
      (maxWidth == null || (item.widthCm > 0 && item.widthCm <= maxWidth!)) &&
      (maxDepth == null || (item.depthCm > 0 && item.depthCm <= maxDepth!)) &&
      (maxHeight == null ||
          (item.heightCm > 0 && item.heightCm <= maxHeight!)) &&
      (materials.isEmpty ||
          materials.any(
            (material) =>
                item.material.toLowerCase().contains(material.toLowerCase()),
          )) &&
      (colors.isEmpty ||
          colors.expand(furnitureColorGroups).any(item.colorGroups.contains)) &&
      (company == null || item.company == company) &&
      (companyId == null || item.companyId == companyId) &&
      (!only3D || item.modelAvailable);
  FurnitureFilters withCategory(String? value) => FurnitureFilters(
    category: value,
    minPrice: minPrice,
    maxPrice: maxPrice,
    maxWidth: maxWidth,
    maxDepth: maxDepth,
    maxHeight: maxHeight,
    materials: materials,
    colors: colors,
    company: company,
    companyId: companyId,
    only3D: only3D,
  );

  FurnitureFilters withCompanyId(String? value) => FurnitureFilters(
    category: category,
    minPrice: minPrice,
    maxPrice: maxPrice,
    maxWidth: maxWidth,
    maxDepth: maxDepth,
    maxHeight: maxHeight,
    materials: materials,
    colors: colors,
    companyId: value,
    only3D: only3D,
  );
}
