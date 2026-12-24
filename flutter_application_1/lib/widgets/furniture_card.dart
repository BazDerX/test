import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'sanaa_panels.dart';

class FurnitureCard extends StatefulWidget {
  const FurnitureCard({
    super.key,
    required this.images,
    required this.name,
    required this.price,
    required this.favorite,
    required this.onFavorite,
    required this.onTap,
    this.company = 'Гэр студи',
    this.has3DModel = false,
  });
  final List<String> images;
  final String name, price;
  final String company;
  final bool has3DModel;
  final bool favorite;
  final VoidCallback onFavorite, onTap;

  @override
  State<FurnitureCard> createState() => _FurnitureCardState();
}

class _FurnitureCardState extends State<FurnitureCard> {
  Timer? _imageTimer;
  int _imageIndex = 0;
  bool _hovering = false;

  void _startSlideshow() {
    _imageTimer?.cancel();
    if (widget.images.length < 2) return;
    _imageTimer = Timer.periodic(const Duration(milliseconds: 800), (_) {
      if (mounted) {
        setState(() => _imageIndex = (_imageIndex + 1) % widget.images.length);
      }
    });
  }

  void _onEnter(PointerEnterEvent _) {
    _hovering = true;
    if (widget.images.length > 1) {
      setState(() => _imageIndex = (_imageIndex + 1) % widget.images.length);
    }
    _startSlideshow();
  }

  void _onExit(PointerExitEvent _) {
    _hovering = false;
    _imageTimer?.cancel();
    _imageTimer = null;
    if (_imageIndex != 0) setState(() => _imageIndex = 0);
  }

  @override
  void didUpdateWidget(covariant FurnitureCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.images, widget.images)) {
      _imageIndex = 0;
      _imageTimer?.cancel();
      _imageTimer = null;
      if (_hovering) _startSlideshow();
    }
  }

  @override
  void dispose() {
    _imageTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: _onEnter,
    onExit: _onExit,
    child: SanaaPanel(
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              InkWell(
                onTap: widget.onTap,
                borderRadius: BorderRadius.circular(14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: 1.03,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: widget.images.isEmpty
                          ? const SizedBox.expand()
                          : Image.asset(
                              widget.images[_imageIndex],
                              key: ValueKey(widget.images[_imageIndex]),
                              fit: BoxFit.cover,
                              width: double.infinity,
                              height: double.infinity,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.expand(),
                            ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: IconButton.filled(
                    tooltip: widget.favorite ? 'Хадгалснаас хасах' : 'Хадгалах',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppTheme.green,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: widget.onFavorite,
                    icon: Icon(
                      widget.favorite ? Icons.favorite : Icons.favorite_border,
                      size: 17,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: widget.onTap,
                  child: Text(
                    widget.name,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.price,
                  style: const TextStyle(
                    color: AppTheme.green,
                    fontSize: 16,
                    fontFamilyFallback: [
                      'Noto Sans Symbols',
                      'Segoe UI Symbol',
                      'Arial',
                    ],
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${widget.company.isEmpty ? '' : '${widget.company} · '}${widget.has3DModel ? '3D / AR' : '3D загваргүй'}',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.45,
                    color: SanaaPanel.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
