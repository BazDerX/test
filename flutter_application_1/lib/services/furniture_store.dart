import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/order_request.dart';

import '../models/furniture.dart';
import '../data/furniture_catalog.dart';
import '../data/legacy_project_furniture.dart';

/// Local catalog and session state. Replace catalog loading with a repository
/// when the furniture backend is ready; UI does not depend on HTTP.
class FurnitureStore extends ChangeNotifier {
  FurnitureStore({List<Furniture>? products})
    : products = List.unmodifiable(products ?? furnitureCatalog) {
    final ids = <String>{};
    for (final product in this.products) {
      if (product.id.trim().isEmpty || !ids.add(product.id)) {
        throw ArgumentError(
          'Furniture IDs must be non-empty and unique: ${product.id}',
        );
      }
    }
  }
  static final instance = FurnitureStore();
  final List<Furniture> products;

  Furniture? projectProduct(String id) =>
      products.where((product) => product.id == id).firstOrNull ??
      legacyProjectFurniture.where((product) => product.id == id).firstOrNull;

  /// Only records with a stable identifier and name are company entries.
  Map<String, String> get catalogCompanies {
    final result = <String, String>{};
    for (final product in products) {
      if (product.companyId.trim().isNotEmpty &&
          product.company.trim().isNotEmpty) {
        result.putIfAbsent(product.companyId, () => product.company);
      }
    }
    return Map.unmodifiable(result);
  }

  List<String> get materials =>
      (products
          .expand((p) => p.material.split(','))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty && s != 'Тодорхойгүй')
          .toSet()
          .toList()
        ..sort());

  List<String> get colors =>
      (products.expand((p) => p.colorGroups).toSet().toList()..sort());
  final Set<String> _favorites = {};
  final Map<String, int> _cart = {};
  final Map<String, int> _prices = {};
  final Map<String, String> _companies = {};
  Future<void> _writes = Future.value();
  bool _disposed = false;
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  String? persistenceError;
  Future<void> loadCart() async {
    final raw = (await SharedPreferences.getInstance()).getString(
      'sanaa.cart.v1',
    );
    if (raw == null) return;
    final records = (jsonDecode(raw) as List)
        .map((j) => CartItem.fromJson(Map<String, dynamic>.from(j as Map)))
        .toList();
    _cart.clear();
    _prices.clear();
    _companies.clear();
    for (final item in records) {
      if (item.quantity > 0 && item.unitPrice >= 0) {
        _cart[item.furnitureId] = item.quantity;
        _prices[item.furnitureId] = item.unitPrice;
        _companies[item.furnitureId] = item.companyId;
      }
    }
    notifyListeners();
  }

  List<CartItem> get cartItems => _cart.entries
      .map(
        (e) => CartItem(
          furnitureId: e.key,
          companyId: _companies[e.key]!,
          quantity: e.value,
          unitPrice: _prices[e.key]!,
        ),
      )
      .toList();
  void _persist() {
    final raw = jsonEncode(cartItems.map((i) => i.toJson()).toList());
    _writes = _writes.then((_) async {
      try {
        if (!await (await SharedPreferences.getInstance()).setString(
          'sanaa.cart.v1',
          raw,
        )) {
          throw StateError('storage');
        }
        persistenceError = null;
      } catch (_) {
        persistenceError = 'Сагсыг төхөөрөмжид хадгалж чадсангүй.';
      }
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> flushCart() => _writes;
  FurnitureFilters _filters = const FurnitureFilters();
  FurnitureSort _sort = FurnitureSort.recommended;
  String _query = '';
  FurnitureFilters get filters => _filters;
  FurnitureSort get sort => _sort;
  String get query => _query;
  int get favoriteCount => _favorites.length;
  int get cartCount => _cart.values.fold(0, (sum, quantity) => sum + quantity);
  Map<String, int> get cart => Map.unmodifiable(_cart);
  int get cartTotal => cartItems.fold(0, (sum, item) => sum + item.total);
  bool isFavorite(String id) => _favorites.contains(id);
  void toggleFavorite(String id) {
    if (!_favorites.add(id)) {
      _favorites.remove(id);
    }
    notifyListeners();
  }

  void addToCart(String id) {
    if (!products.any((item) => item.id == id)) return;
    final item = products.firstWhere((p) => p.id == id);
    if (!item.canPurchase) return;
    _prices.putIfAbsent(id, () => item.price);
    _companies.putIfAbsent(id, () => item.orderCompanyId);
    _cart.update(id, (quantity) => quantity + 1, ifAbsent: () => 1);
    notifyListeners();
    _persist();
  }

  void removeFromCart(String id) {
    final quantity = _cart[id];
    if (quantity == null) return;
    if (quantity > 1) {
      _cart[id] = quantity - 1;
    }
    notifyListeners();
    _persist();
  }

  void deleteCartItem(String id) {
    _cart.remove(id);
    _prices.remove(id);
    _companies.remove(id);
    notifyListeners();
    _persist();
  }

  void setQuery(String value) {
    _query = value;
    notifyListeners();
  }

  void setSort(FurnitureSort value) {
    _sort = value;
    notifyListeners();
  }

  void applyFilters(FurnitureFilters value) {
    _filters = value;
    notifyListeners();
  }

  List<Furniture> matching(FurnitureFilters filters, {String? query}) {
    final search = (query ?? _query).trim().toLowerCase();
    return products
        .where(
          (item) =>
              filters.matches(item) &&
              [
                item.name,
                item.category,
                item.company,
                item.material,
                item.color,
              ].any((field) => field.toLowerCase().contains(search)),
        )
        .toList();
  }

  List<Furniture> get visibleProducts {
    final result = matching(filters);
    if (_sort != FurnitureSort.recommended) {
      result.sort(
        (a, b) => a.hasKnownPrice != b.hasKnownPrice
            ? (a.hasKnownPrice ? -1 : 1)
            : _sort == FurnitureSort.lowestPrice
            ? a.price.compareTo(b.price)
            : b.price.compareTo(a.price),
      );
    }
    return result;
  }
}
