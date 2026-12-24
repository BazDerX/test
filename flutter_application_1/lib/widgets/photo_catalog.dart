import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../data/furniture_catalog.dart';
import '../models/furniture.dart';

class PhotoCatalog extends StatefulWidget {
  const PhotoCatalog({super.key, required this.onPick});
  final ValueChanged<Furniture> onPick;
  @override
  State<PhotoCatalog> createState() => _PhotoCatalogState();
}

class _PhotoCatalogState extends State<PhotoCatalog> {
  String? category;
  static const green = Color(0xff234d40);
  Iterable<Furniture> get products =>
      furnitureCatalog.where((p) => category == null || p.category == category);

  Widget filters(VoidCallback refresh) => SizedBox(
    height: 34,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final name in <String?>[null, ...FurnitureCategory.values])
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextButton(
              style: TextButton.styleFrom(
                backgroundColor: category == name
                    ? green
                    : const Color(0xffebe9df),
                foregroundColor: category == name ? Colors.white : green,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                minimumSize: Size.zero,
              ),
              onPressed: () {
                setState(() => category = name);
                refresh();
              },
              child: Text(name ?? 'Бүгд'),
            ),
          ),
      ],
    ),
  );

  Widget card(Furniture p, ValueChanged<Furniture> select) => Material(
    clipBehavior: Clip.antiAlias,
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      onTap: p.modelAvailable ? () => select(p) : null,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Column(
          children: [
            Expanded(
              child: Image.asset(
                p.imagePaths.first,
                fit: BoxFit.contain,
                width: double.infinity,
                cacheWidth: 320,
                errorBuilder: (_, _, _) => const Icon(Icons.chair_outlined),
              ),
            ),
            Text(
              p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
            if (!p.modelAvailable)
              const Text('3D загваргүй', style: TextStyle(fontSize: 10)),
          ],
        ),
      ),
    ),
  );

  Future<void> expand() async {
    var query = '';
    final selected = await showModalBottomSheet<Furniture>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xfffaf8f2),
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) {
          final items = products
              .where(
                (p) => '${p.name} ${p.category} ${p.company}'
                    .toLowerCase()
                    .contains(query),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 10,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * .72,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Тавилга хайх',
                    ),
                    onChanged: (value) =>
                        refresh(() => query = value.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 10),
                  draggable(filters(() => refresh(() {}))),
                  const SizedBox(height: 12),
                  Expanded(
                    child: items.isEmpty
                        ? const Center(child: Text('Илэрц олдсонгүй'))
                        : GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 175,
                                  mainAxisExtent: 152,
                                  mainAxisSpacing: 10,
                                  crossAxisSpacing: 10,
                                ),
                            itemCount: items.length,
                            itemBuilder: (_, i) => card(
                              items[i],
                              (p) => Navigator.pop(context, p),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && selected != null) widget.onPick(selected);
  }

  Widget draggable(Widget child) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context)
        .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
    child: child,
  );
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: draggable(filters(() {}))),
            IconButton(
              tooltip: 'Каталог дэлгэх',
              icon: const Icon(Icons.manage_search),
              onPressed: expand,
            ),
            IconButton(
              tooltip: 'Бүх тавилга',
              icon: const Icon(Icons.keyboard_arrow_up),
              onPressed: expand,
            ),
          ],
        ),
        SizedBox(
          height: MediaQuery.sizeOf(context).height < 550 ? 74 : 108,
          child: draggable(
            ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final p in products)
                  Padding(
                    padding: const EdgeInsets.only(right: 9),
                    child: SizedBox(width: 122, child: card(p, widget.onPick)),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
