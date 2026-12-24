import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../services/furniture_store.dart';
import '../screens/shopping_cart_screen.dart';
import 'sanaa_panels.dart';

class FurnitureCartButton extends StatelessWidget {
  const FurnitureCartButton({
    super.key,
    required this.store,
    this.pill = false,
  });
  final bool pill;
  final FurnitureStore store;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final label = Text('Сагс · ${store.cartCount}');
      return TextButton.icon(
        style: pill
            ? TextButton.styleFrom(
                foregroundColor: AppTheme.green,
                backgroundColor: Colors.white,
                minimumSize: const Size(104, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                shape: RoundedRectangleBorder(
                  side: const BorderSide(color: SanaaPanel.outline),
                  borderRadius: BorderRadius.circular(14),
                ),
              )
            : null,
        icon: const Icon(Icons.shopping_bag_outlined, size: 18),
        label: pill ? FittedBox(fit: BoxFit.scaleDown, child: label) : label,
        onPressed: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => ShoppingCartScreen(store: store)),
        ),
      );
    },
  );
}
