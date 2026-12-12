import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/widgets/furniture_card.dart';

void main() {
  testWidgets('hover cycles one card, then resets when the pointer leaves', (
    tester,
  ) async {
    var favoriteTaps = 0;
    var productTaps = 0;
    const first = 'assets/images/woo_coast_l_1.jpeg';
    const second = 'assets/images/woo_coast_l_3.jpg';
    const other = 'assets/images/woo_balance_chair.jpeg';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 220,
                child: FurnitureCard(
                  key: const ValueKey('first'),
                  images: const [first, second],
                  name: 'Coast',
                  price: '1',
                  favorite: false,
                  onFavorite: () => favoriteTaps++,
                  onTap: () => productTaps++,
                ),
              ),
              SizedBox(
                width: 220,
                child: FurnitureCard(
                  key: const ValueKey('other'),
                  images: const [other],
                  name: 'Balance',
                  price: '2',
                  favorite: false,
                  onFavorite: () {},
                  onTap: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    await tester.pump();
    await mouse.moveTo(
      tester.getTopLeft(find.byKey(const ValueKey('first'))) +
          const Offset(70, 70),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey(second)), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey(first)), findsNothing);
    expect(find.byKey(const ValueKey(second)), findsOneWidget);
    expect(find.byKey(const ValueKey(other)), findsOneWidget);
    await tester.tap(find.byTooltip('Хадгалах').first);
    await tester.pump();
    expect(favoriteTaps, 1);
    await tester.tap(find.byKey(const ValueKey(second)));
    await tester.pump();
    expect(productTaps, 1);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey(first)), findsOneWidget);
    await mouse.moveTo(const Offset(700, 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey(first)), findsOneWidget);
    expect(find.byKey(const ValueKey(second)), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing the images while hovering resets the slideshow', (
    tester,
  ) async {
    const first = 'assets/images/woo_coast_l_1.jpeg';
    const second = 'assets/images/woo_coast_l_3.jpg';
    const replacement = 'assets/images/woo_balance_chair.jpeg';
    Widget card(List<String> images) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 220,
            child: FurnitureCard(
              images: images,
              name: 'Item',
              price: '1',
              favorite: false,
              onFavorite: () {},
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(card([first, second]));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    await mouse.moveTo(const Offset(70, 70));
    await tester.pump();
    expect(find.byKey(const ValueKey(second)), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey(second)), findsOneWidget);
    await tester.pumpWidget(card([replacement]));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey(replacement)), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const ValueKey(replacement)), findsOneWidget);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
