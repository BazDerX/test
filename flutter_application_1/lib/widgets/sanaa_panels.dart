import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Local surfaces used by the home, catalog and profile tabs.
class SanaaPanel extends StatelessWidget {
  const SanaaPanel({
    super.key,
    required this.child,
    this.accent = false,
    this.radius = 20,
  });

  static const background = Color(0xFFF5F6F2);
  static const secondary = Color(0xFF52665B);
  static const outline = Color(0xFFD7E3DA);
  static const mint = Color(0xFFDCEDE1);
  final Widget child;
  final bool accent;
  final double radius;

  @override
  Widget build(BuildContext context) => Material(
    color: accent ? AppTheme.green : Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: accent ? BorderSide.none : const BorderSide(color: outline),
    ),
    child: accent
        ? CustomPaint(painter: const _CornerLines(), child: child)
        : child,
  );
}

class _CornerLines extends CustomPainter {
  const _CornerLines();

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x22FFFFFF)
      ..strokeWidth = 1;
    final w = size.width;
    final h = size.height.clamp(110.0, 156.0);
    for (var i = 0; i < 6; i++) {
      final path = Path()
        ..moveTo(w - 130 + i * 13, 0)
        ..cubicTo(
          w - 124 + i * 13,
          h * .39,
          w - 18 + i * 3,
          h * .35,
          w + 2,
          h - i * 5,
        );
      canvas.drawPath(path, pen);
    }
  }

  @override
  bool shouldRepaint(_CornerLines oldDelegate) => false;
}
