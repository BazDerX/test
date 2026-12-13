import 'package:flutter_application_1/data/furniture_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/furniture.dart';
import 'package:flutter_application_1/models/catalog_model_3d.dart';
import 'package:flutter_application_1/services/furniture_store.dart';

Furniture product(
  String id,
  String category, {
  String name = 'Product',
  String companyId = 'seller',
  String company = 'Студи',
  int price = 100,
  double width = 20,
  double depth = 30,
  double height = 40,
  String material = 'Мод, Даавуу',
  String color = 'Цөцгий',
  bool available = true,
  bool representative = false,
  List<String> images = const ['assets/images/chair1.png'],
}) => Furniture(
  id: id,
  name: name,
  category: category,
  companyId: companyId,
  company: company,
  price: price,
  description: '',
  imagePaths: images,
  widthCm: width,
  depthCm: depth,
  heightCm: height,
  material: material,
  color: color,
  warrantyMonths: 0,
  availableForPurchase: available,
  has3DModel: true,
  model3DPath: 'assets/models/$id.glb',
  modelIsRepresentative: representative,
  dimensionsVerified: true,
);

void main() {
  test('removed development products stay out of active catalog', () {
    final ids = furnitureCatalog.map((p) => p.id).toSet();
    expect(
      ids.intersection({
        'cloud-sofa',
        'round-table',
        'number-chair',
        'ray-lamp',
        '3d:bed',
        '3d:bed_180x200',
        '3d:sofa_301x97x80',
        '3d:armchair',
        '3d:l-shaped-sofa',
        '3d:imported_sofa',
        '3d:tv',
        '3d:chair2',
        '3d:steel-frame-shelves-01',
        '3d:wooden-display-shelves-01',
      }),
      isEmpty,
    );
    expect(ids, contains('3d:lighting1'));
  });

  test('categories filter explicit metadata and all includes unclassified', () {
    final records = [
      for (var i = 0; i < FurnitureCategory.values.length; i++)
        product('item$i', FurnitureCategory.values[i]),
      product('unknown', ''),
    ];
    final store = FurnitureStore(products: records);
    addTearDown(store.dispose);
    for (var i = 0; i < FurnitureCategory.values.length; i++) {
      store.applyFilters(
        FurnitureFilters(category: FurnitureCategory.values[i]),
      );
      expect(store.visibleProducts.single.id, 'item$i');
    }
    store.applyFilters(const FurnitureFilters());
    expect(store.visibleProducts.length, FurnitureCategory.values.length + 1);
  });

  test('search fields combine with filters and clear without losing them', () {
    final store = FurnitureStore(
      products: [
        product('a', FurnitureCategory.sofa, name: 'Үүл', company: 'Гэр студи'),
        product('b', FurnitureCategory.chair, name: 'Номер', company: 'Мод'),
      ],
    );
    addTearDown(store.dispose);
    store.applyFilters(
      const FurnitureFilters(category: FurnitureCategory.sofa),
    );
    for (final query in ['  ҮҮЛ  ', 'БУЙДАН', 'СТУДИ', 'ДААВУУ', 'ЦӨЦГИЙ']) {
      store.setQuery(query);
      expect(store.visibleProducts.single.id, 'a', reason: query);
    }
    store.setQuery('Номер');
    expect(store.visibleProducts, isEmpty);
    store.setQuery('');
    expect(store.visibleProducts.single.id, 'a');
  });

  test('combined filters exclude unknown price and each unknown dimension', () {
    final store = FurnitureStore(
      products: [
        product('match', FurnitureCategory.sofa),
        product('unpriced', FurnitureCategory.sofa, price: 0, available: false),
        product('width', FurnitureCategory.sofa, width: 0),
        product('depth', FurnitureCategory.sofa, depth: 0),
        product('height', FurnitureCategory.sofa, height: 0),
        product('wrong-company', FurnitureCategory.sofa, companyId: 'other'),
        product('priced-unavailable', FurnitureCategory.sofa, available: false),
      ],
    );
    addTearDown(store.dispose);
    const filter = FurnitureFilters(
      category: FurnitureCategory.sofa,
      minPrice: 50,
      maxPrice: 200,
      maxWidth: 20,
      maxDepth: 30,
      maxHeight: 40,
      materials: {'Даавуу'},
      colors: {'Цөцгий'},
      companyId: 'seller',
      only3D: true,
    );
    expect(store.matching(filter).map((p) => p.id), [
      'match',
      'priced-unavailable',
    ]);
    expect(store.matching(const FurnitureFilters()).length, 7);
    store.applyFilters(filter);
    store.setSort(FurnitureSort.lowestPrice);
    expect(store.visibleProducts.length, 2);
    store.addToCart('unpriced');
    store.addToCart('priced-unavailable');
    expect(store.cartCount, 0);
  });

  test('company identity and filter options derive from records', () {
    final store = FurnitureStore(
      products: [
        product('a', FurnitureCategory.sofa),
        product('b', FurnitureCategory.chair),
        product('c', FurnitureCategory.table, companyId: '', company: ''),
      ],
    );
    addTearDown(store.dispose);
    expect(store.catalogCompanies, {'seller': 'Студи'});
    expect(store.materials, containsAll(['Мод', 'Даавуу']));
    expect(store.colors, ['Цагаан / цөцгий']);
    expect(
      store.matching(const FurnitureFilters(companyId: 'seller')).length,
      2,
    );
    final filters = const FurnitureFilters(maxWidth: 50)
        .withCompanyId('seller');
    expect(filters.maxWidth, 50);
    expect(filters.companyId, 'seller');
    expect(
      () => FurnitureStore(
        products: [store.products.first, store.products.first],
      ),
      throwsArgumentError,
    );
  });

  test(
    'AR adapter uses selected record and excludes representative dimensions',
    () {
      final models = bundledArCatalog([
        product('a', FurnitureCategory.sofa),
        product('b', FurnitureCategory.chair, representative: true),
        product('missing-thumbnail', FurnitureCategory.chair, images: const []),
      ]);
      expect(models, hasLength(2));
      expect(models.first.productId, 'a');
      expect(models.first.assetPath, 'assets/models/a.glb');
      expect(models.first.widthCm, 20);
      expect(models.first.thumbnailPath, 'assets/images/chair1.png');
      expect(models.first.category, FurnitureCategory.sofa);
      expect(models.last.productId, 'b');
      expect(models.last.widthCm, isNull);
    },
  );
  test('AR keeps distinct product records that share a model', () {
    final first = product('shared', FurnitureCategory.sofa);
    final second = Furniture(
      id: 'other-id',
      name: 'Other',
      category: FurnitureCategory.chair,
      company: '',
      price: 0,
      description: '',
      imagePaths: const ['assets/images/chair1.png'],
      widthCm: 0,
      depthCm: 0,
      heightCm: 0,
      material: '',
      color: '',
      warrantyMonths: 0,
      has3DModel: true,
      model3DPath: first.model3DPath,
      availableForPurchase: false,
    );
    expect(bundledArCatalog([first, second]).map((m) => m.productId), [
      'shared',
      'other-id',
    ]);
  });
}
