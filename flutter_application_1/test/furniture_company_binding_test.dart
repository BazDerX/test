import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/furniture.dart';
import 'package:flutter_application_1/services/furniture_store.dart';
import 'package:flutter_application_1/screens/furniture_companies_screen.dart';
import 'package:flutter_application_1/screens/furniture_listing_screen.dart';

Furniture item(String id, String companyId, String company, String category) =>
    Furniture(
      id: id,
      name: id,
      description: '',
      price: 100,
      category: category,
      companyId: companyId,
      company: company,
      imagePaths: const [],
      widthCm: 10,
      depthCm: 10,
      heightCm: 10,
      material: 'Мод',
      color: 'Модон',
      warrantyMonths: 0,
    );

void main() {
  testWidgets(
    'company search and collection preserve active category at 393px',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = FurnitureStore(
        products: [
          item('sofa', 'one', 'Тест урлан', FurnitureCategory.sofa),
          item('chair', 'one', 'Тест урлан', FurnitureCategory.chair),
          item('other', 'two', 'Бусад', FurnitureCategory.sofa),
        ],
      );
      addTearDown(store.dispose);
      store.applyFilters(
        const FurnitureFilters(category: FurnitureCategory.sofa),
      );
      await tester.pumpWidget(
        MaterialApp(home: FurnitureCompaniesScreen(store: store)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '  ТЕСТ  ');
      await tester.pumpAndSettle();
      expect(find.text('Тест урлан'), findsOneWidget);
      expect(find.text('Бусад'), findsNothing);
      final button = find.text('Тавилгуудыг үзэх · 2');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(FurnitureListingScreen), findsOneWidget);
      expect(store.filters.companyId, 'one');
      expect(store.filters.category, FurnitureCategory.sofa);
      expect(store.visibleProducts.single.id, 'sofa');
      expect(tester.takeException(), isNull);
    },
  );
}
