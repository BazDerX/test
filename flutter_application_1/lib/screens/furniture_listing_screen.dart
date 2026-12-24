import 'package:flutter/material.dart';

import '../models/furniture.dart';
import '../models/design_preferences.dart';
import '../services/furniture_store.dart';
import '../theme/app_theme.dart';
import '../widgets/sanaa_panels.dart';
import '../widgets/furniture_card.dart';
import '../widgets/furniture_cart_button.dart';
import '../widgets/furniture_navigation.dart';
import 'furniture_filter_screen.dart';
import 'furniture_details_screen.dart';
import 'furniture_companies_screen.dart';

class FurnitureListingScreen extends StatefulWidget {
  const FurnitureListingScreen({super.key, this.store, this.embedded = false});
  final FurnitureStore? store;
  final bool embedded;
  @override
  State<FurnitureListingScreen> createState() => _FurnitureListingScreenState();
}

class _FurnitureListingScreenState extends State<FurnitureListingScreen> {
  FurnitureStore get _store => widget.store ?? FurnitureStore.instance;
  late final _search = TextEditingController(text: _store.query);
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = ColoredBox(
      color: SanaaPanel.background,
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListenableBuilder(
              listenable: _store,
              builder: (context, _) {
                final products = _store.visibleProducts;
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Тавилга',
                                style: TextStyle(
                                  fontSize: 28,
                                  height: 1.2,
                                  letterSpacing: -.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: FurnitureCartButton(
                                store: _store,
                                pill: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 315),
                        child: const Text(
                          'Таны орон зайд яг тохирох тавилга.',
                          style: TextStyle(
                            fontSize: 28,
                            letterSpacing: -.5,
                            fontWeight: FontWeight.w600,
                            height: 1.22,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Тавилга хайх',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _search,
                        style: const TextStyle(fontSize: 14),
                        onChanged: _store.setQuery,
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 14,
                          ),
                          hintStyle: const TextStyle(
                            color: SanaaPanel.secondary,
                          ),
                          suffixIconColor: AppTheme.ink,
                          hintText: 'Буйдан, ширээ, сандал…',
                          suffixIcon: _store.query.isEmpty
                              ? const Icon(Icons.search, size: 20)
                              : IconButton(
                                  tooltip: 'Хайлтыг цэвэрлэх',
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    _search.clear();
                                    _store.setQuery('');
                                  },
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _CategoryRow(
                        selected: _store.filters.category,
                        onSelected: (category) => _store.applyFilters(
                          _store.filters.withCategory(category),
                        ),
                      ),
                      const SizedBox(height: 11),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white,
                              minimumSize: const Size(90, 38),
                              textStyle: const TextStyle(
                                fontFamily: 'Roboto',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              side: const BorderSide(color: SanaaPanel.outline),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                            onPressed: () async {
                              final filters =
                                  await Navigator.push<FurnitureFilters>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          FurnitureFilterScreen(store: _store),
                                    ),
                                  );
                              if (filters != null) _store.applyFilters(filters);
                            },
                            icon: const Icon(Icons.tune, size: 18),
                            label: Text(
                              'Шүүх${_store.filters.activeCount == 0 ? '' : ' · ${_store.filters.activeCount}'}',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Container(
                              alignment: Alignment.center,
                              constraints: const BoxConstraints(
                                maxWidth: 154,
                                minHeight: 38,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(color: SanaaPanel.outline),
                              ),
                              child: DropdownButton<FurnitureSort>(
                                isDense: true,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 17,
                                  color: SanaaPanel.secondary,
                                ),
                                value: _store.sort,
                                isExpanded: true,
                                underline: const SizedBox(),
                                style: const TextStyle(
                                  fontFamily: 'Roboto',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: SanaaPanel.secondary,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: FurnitureSort.recommended,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Санал болгох'),
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: FurnitureSort.lowestPrice,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Үнэ өсөхөөр'),
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: FurnitureSort.highestPrice,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Үнэ буурахаар'),
                                    ),
                                  ),
                                ],
                                onChanged: (sort) {
                                  if (sort != null) _store.setSort(sort);
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${products.length} тавилга',
                        style: const TextStyle(
                          fontSize: 12,
                          color: SanaaPanel.secondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (products.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.search_off,
                                size: 40,
                                color: AppTheme.muted,
                              ),
                              const Text('Тохирох тавилга олдсонгүй.'),
                              TextButton(
                                onPressed: () {
                                  _search.clear();
                                  _store.setQuery('');
                                  _store.applyFilters(const FurnitureFilters());
                                },
                                child: const Text(
                                  'Хайлт, шүүлтүүрийг цэвэрлэх',
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        LayoutBuilder(
                          builder: (context, constraints) => Wrap(
                            spacing: 12,
                            runSpacing: 14,
                            children: products
                                .map(
                                  (item) => SizedBox(
                                    width: (constraints.maxWidth - 12) / 2,
                                    child: FurnitureCard(
                                      key: ValueKey(item.id),
                                      images: item.imagePaths,
                                      name: item.name,
                                      price: item.hasKnownPrice
                                          ? '${formatMoney(item.price)} ₮'
                                          : 'Үнэ тодорхойгүй',
                                      company: item.company,
                                      has3DModel: item.modelAvailable,
                                      favorite: _store.isFavorite(item.id),
                                      onFavorite: () =>
                                          _store.toggleFavorite(item.id),
                                      onTap: () => Navigator.push<void>(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              FurnitureDetailsScreen(
                                                product: item,
                                                store: _store,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      const SizedBox(height: 24),
                      TextButton(
                        onPressed: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                FurnitureCompaniesScreen(store: _store),
                          ),
                        ),
                        child: const Text('Тавилгын компаниуд'),
                      ),
                      const Text(
                        'Жишиг бүтээгдэхүүний үнэ, мэдээллийг худалдаалагчтай баталгаажуулна уу.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: AppTheme.muted),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    return widget.embedded
        ? body
        : Scaffold(
            body: body,
            bottomNavigationBar: const FurnitureNavigation(),
          );
  }
}

class _CategoryRow extends StatefulWidget {
  const _CategoryRow({required this.selected, required this.onSelected});

  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  State<_CategoryRow> createState() => _CategoryRowState();
}

class _CategoryRowState extends State<_CategoryRow> {
  final _keys = {
    for (final category in [null, ...FurnitureCategory.values])
      category: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    _revealSelected();
  }

  @override
  void didUpdateWidget(_CategoryRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _revealSelected();
  }

  void _revealSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chip = _keys[widget.selected]?.currentContext;
      if (chip == null) return;
      final position = Scrollable.of(chip).position;
      final box = chip.findRenderObject()! as RenderBox;
      final viewport = position.context.notificationContext!.findRenderObject();
      final left = box.localToGlobal(Offset.zero, ancestor: viewport).dx;
      if (left < 0 || left + box.size.width > position.viewportDimension) {
        position.ensureVisible(
          box,
          alignment: 0.5,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final category in _keys.keys)
              ChoiceChip(
                key: _keys[category],
                label: Text(
                  category ?? 'Бүгд',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: widget.selected == category
                        ? Colors.white
                        : AppTheme.ink,
                  ),
                ),
                selected: widget.selected == category,
                showCheckmark: false,
                selectedColor: AppTheme.green,
                backgroundColor: Colors.white,
                shape: const StadiumBorder(),
                side: BorderSide(
                  color: widget.selected == category
                      ? AppTheme.green
                      : AppTheme.border,
                ),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                chipAnimationStyle: ChipAnimationStyle(
                  selectAnimation: const AnimationStyle(
                    duration: Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                  ),
                ),
                onSelected: (_) {
                  if (widget.selected == category) _revealSelected();
                  widget.onSelected(category);
                },
              ),
          ],
        ),
      ),
    );
  }
}
