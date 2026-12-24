import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/catalog_model_3d.dart';
import 'package:flutter_application_1/data/furniture_catalog.dart';
import 'package:model_viewer_plus/src/html_builder.dart';
import 'package:flutter_application_1/screens/furnish_options.dart';
import 'package:flutter_application_1/screens/furniture_details_screen.dart';
import 'package:flutter_application_1/screens/furniture_listing_screen.dart';
import 'package:flutter_application_1/screens/furniture_model_viewer_screen.dart';
import 'package:flutter_application_1/services/furniture_store.dart';

void main() {
  test('AR catalog is derived from the same furniture records', () {
    final models = bundledArCatalog(furnitureCatalog);
    expect(
      models.length,
      furnitureCatalog.where((p) => p.modelAvailable).length,
    );
    for (final model in models) {
      final product = furnitureCatalog.singleWhere(
        (p) => p.id == model.productId,
      );
      expect(model.assetPath, product.model3DPath);
      expect(model.thumbnailPath, product.imagePaths.first);
      expect(model.category, product.category);
      expect(model.modelIsRepresentative, product.modelIsRepresentative);
      if (product.modelIsRepresentative) {
        expect(
          [model.widthCm, model.depthCm, model.heightCm],
          [null, null, null],
        );
      }
    }
    expect(
      furnitureCatalog.map((p) => p.id).toSet().length,
      furnitureCatalog.length,
    );
  });

  test('Model Viewer emits valid lighting attributes', () {
    final html = HTMLBuilder.build(
      htmlTemplate: '<html><body><!-- body --></body></html>',
      src: 'model.glb',
      environmentImage: 'neutral',
      exposure: 1.0,
      shadowIntensity: 1.0,
      shadowSoftness: 0.8,
    );
    expect(html, contains('environment-image="neutral"'));
    expect(html, contains('exposure="1.0"'));
    expect(html, contains('shadow-intensity="1.0"'));
    expect(html, contains('shadow-softness="0.8"'));
    expect(html, isNot(contains('1.0}"')));
    expect(html, isNot(contains('0.8}"')));
  });
  testWidgets(
    'All product previews and representative sample models are bundled',
    (tester) async {
      final store = FurnitureStore();
      addTearDown(store.dispose);
      for (final item in store.products) {
        expect(
          (await rootBundle.load(item.imagePaths.first)).lengthInBytes,
          greaterThan(100),
        );
        if (item.modelAvailable) {
          final model = await rootBundle.load(item.model3DPath!);
          expect(model.getUint32(0, Endian.little), 0x46546c67);
        }
      }
    },
  );
  testWidgets('All catalog models are bundled GLB 2 files', (tester) async {
    expect(furnitureCatalog, isNotEmpty);
    for (final model in furnitureCatalog.where((p) => p.modelAvailable)) {
      final bytes = await rootBundle.load(model.model3DPath!);
      expect(bytes.lengthInBytes, greaterThan(20));
      expect(bytes.getUint32(0, Endian.little), 0x46546c67);
      expect(bytes.getUint32(4, Endian.little), 2);
      expect(bytes.getUint32(8, Endian.little), bytes.lengthInBytes);
    }
  });

  testWidgets('Catalog opens the selected product and its 3D model', (
    tester,
  ) async {
    final store = FurnitureStore();
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(home: FurnitureListingScreen(store: store)),
    );
    expect(find.text('3D загварууд'), findsNothing);
    await tester.enterText(find.byType(TextField), 'WOO Lake S');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('WOO Lake S 160'));
    await tester.tap(find.text('WOO Lake S 160'));
    await tester.pumpAndSettle();
    expect(find.text('9,550,000 ₮'), findsOneWidget);
    expect(find.text('Сагсанд нэмэх'), findsOneWidget);
    await tester.ensureVisible(find.text('3D загварыг эргүүлж үзэх'));
    await tester.tap(find.text('3D загварыг эргүүлж үзэх'));
    await tester.pumpAndSettle();
    final viewer = tester.widget<FurnitureModelViewerScreen>(
      find.byType(FurnitureModelViewerScreen),
    );
    expect(viewer.modelPath, 'assets/models/woo_lake_s_160.glb');
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));
  testWidgets(
    'Details sends exactly one AR launch for each available product',
    (tester) async {
      const channel = MethodChannel('sanaa/furniture_ar');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final ids = furnitureCatalog
          .where((p) => p.modelAvailable)
          .map((p) => p.id);
      for (final item in furnitureCatalog) {
        await tester.pumpWidget(
          MaterialApp(
            home: FurnitureDetailsScreen(key: ValueKey(item.id), product: item),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.text('AR-аар турших');
        if (!item.modelAvailable) {
          expect(button, findsNothing);
          expect(find.text('3D загваргүй'), findsOneWidget);
          continue;
        }
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(calls.single.method, 'open', reason: item.name);
        final args = calls.removeLast().arguments as Map;
        expect(args['initialProductId'], item.id);
        final models = (args['models'] as List).cast<Map>();
        expect(models.map((m) => m['productId']), unorderedEquals(ids));
        final selected = models.singleWhere((m) => m['productId'] == item.id);
        expect(selected['assetPath'], item.model3DPath);
        expect(selected['category'], item.category);
        expect(selected['thumbnailPath'], item.imagePaths.first);
        expect(
          selected['widthM'],
          item.widthCm > 0 ? item.widthCm / 100 : null,
        );
        expect(
          selected['heightM'],
          item.heightCm > 0 ? item.heightCm / 100 : null,
        );
        expect(
          selected['depthM'],
          item.depthCm > 0 ? item.depthCm / 100 : null,
        );
        expect(find.byType(FurnitureDetailsScreen), findsOneWidget);
        expect(find.byType(FurnitureModelViewerScreen), findsNothing);
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('Details explains unsupported AR without leaving the product', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FurnitureDetailsScreen(product: furnitureCatalog.first),
      ),
    );
    final button = find.text('AR-аар турших');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(find.textContaining('ARCore дэмждэг Android'), findsOneWidget);
    expect(find.byType(FurnitureDetailsScreen), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));

  testWidgets('Main AR action sends the available models to native AR', (
    tester,
  ) async {
    const channel = MethodChannel('sanaa/furniture_ar');
    MethodCall? received;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          received = call;
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FurnishOptions())),
    );
    await tester.tap(find.text('AR'));
    await tester.pumpAndSettle();
    expect(received?.method, 'open');
    expect(received!.arguments as Map, isNot(contains('initialProductId')));
    final models = (received!.arguments as Map)['models'] as List;
    expect(
      models,
      hasLength(bundledArCatalog(FurnitureStore.instance.products).length),
    );
    expect(models.singleWhere((m) => m['productId'] == '3d:woo_root'), {
      'name': 'WOO Root',
      'productId': '3d:woo_root',
      'assetPath': 'assets/models/woo_root.glb',
      'thumbnailPath': 'assets/images/woo_root.jpeg',
      'category': 'Ширээ',
      'dimensionsVerified': false,
      'dimensionsEstimated': false,
      'modelIsRepresentative': false,
    });
    expect(models.singleWhere((m) => m['productId'] == '3d:woo_lake_s_160'), {
      'name': 'WOO Lake S 160',
      'productId': '3d:woo_lake_s_160',
      'assetPath': 'assets/models/woo_lake_s_160.glb',
      'thumbnailPath': 'assets/images/bed-lakes.jpg',
      'category': 'Ор',
      'dimensionsVerified': true,
      'dimensionsEstimated': false,
      'modelIsRepresentative': false,
      'widthM': 1.76,
      'depthM': 2.38,
      'heightM': 0.82,
    });
    final chair = models.singleWhere(
      (m) => m['productId'] == '3d:woo_balance_chair',
    );
    expect(chair, containsPair('dimensionsVerified', true));
    expect(chair, containsPair('widthM', 0.64));
    expect(chair, containsPair('depthM', 0.535));
    expect(chair, containsPair('heightM', 0.69));
    expect(find.byType(FurnitureModelCatalogScreen), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('Main AR action explains unsupported platforms', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FurnishOptions())),
    );
    await tester.tap(find.text('AR'));
    await tester.pump();
    expect(find.textContaining('ARCore дэмждэг Android'), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));
}
