import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/furniture_colors.dart';
import 'package:flutter_application_1/models/furniture.dart';
import 'package:flutter_application_1/services/furniture_store.dart';

void main() {
  test('similar shades and compound descriptions map to clear groups', () {
    expect(furnitureColorGroups('Хушган бор'), {'Бор / хүрэн'});
    expect(furnitureColorGroups('Хар хүрэн'), {'Бор / хүрэн'});
    expect(furnitureColorGroups('Саарал хүрэн'), {'Саарал', 'Бор / хүрэн'});
    expect(furnitureColorGroups('Хар саарал'), {'Хар', 'Саарал'});
    expect(furnitureColorGroups('Цайвар ягаан'), {'Ягаан'});
    expect(furnitureColorGroups('Дулаан беж (#C8B8A4)'), {'Цагаан / цөцгий'});
    expect(furnitureColorGroups('Матт хар, алтлаг (#242321)'), {
      'Хар',
      'Алтлаг',
    });
    expect(furnitureColorGroups('Тодорхойгүй'), isEmpty);
  });

  test('catalog filters include related shades, colors and variants', () {
    final store = FurnitureStore();
    addTearDown(store.dispose);
    final root = store.products.firstWhere(
      (item) => item.name.contains('Root'),
    );
    final ink = store.products.firstWhere((item) => item.name.contains('Ink'));
    final coast = store.products.firstWhere(
      (item) => item.name.contains('Coast'),
    );
    final brown = const FurnitureFilters(colors: {'Бор / хүрэн'});
    expect(brown.matches(root), isTrue);
    expect(brown.matches(coast), isTrue);
    expect(const FurnitureFilters(colors: {'Хүрэн'}).matches(root), isTrue);
    expect(
      const FurnitureFilters(colors: {'Цагаан / цөцгий'}).matches(ink),
      isTrue,
    );
    expect(const FurnitureFilters(colors: {'Хар'}).matches(ink), isTrue);
    expect(const FurnitureFilters(colors: {'Ногоон'}).matches(coast), isFalse);
  });
}
