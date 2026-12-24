import 'package:flutter/material.dart';

import '../services/furniture_ar_service.dart';
import '../theme/app_theme.dart';
import '../widgets/sanaa_panels.dart';

class FurnishOptions extends StatefulWidget {
  const FurnishOptions({super.key});

  @override
  State<FurnishOptions> createState() => _FurnishOptionsState();
}

class _FurnishOptionsState extends State<FurnishOptions> {
  bool _opening = false;

  Future<void> _openAr() async {
    setState(() => _opening = true);
    try {
      await FurnitureArService.open(context);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: SanaaPanel.background,
    child: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Тохижуулах',
                    style: TextStyle(
                      color: AppTheme.ink,
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.4,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Өрөөгөө тохижуулах аргаа сонгоорой.',
                  style: TextStyle(
                    color: SanaaPanel.secondary,
                    fontSize: 14,
                    letterSpacing: .2,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 22),
                _FurnishCard(
                  image: 'assets/images/furnish_ar.png',
                  badge: 'AR',
                  title: 'AR-аар тохижуулах',
                  description:
                      'Тавилгыг бодит хэмжээгээр өрөөндөө байрлуулж үзээрэй.',
                  onPressed: _opening ? null : _openAr,
                  loading: _opening,
                ),
                const SizedBox(height: 22),
                _FurnishCard(
                  image: 'assets/images/furnish_ai.png',
                  badge: 'AI',
                  title: 'Зургаар тохижуулах',
                  description:
                      'Өрөөний зургаа оруулаад AI-аар шинэ загвар гаргаарай.',
                  secondary: true,
                  onPressed: () => Navigator.pushNamed(context, '/room-design'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _FurnishCard extends StatelessWidget {
  const _FurnishCard({
    required this.image,
    required this.badge,
    required this.title,
    required this.description,
    required this.onPressed,
    this.secondary = false,
    this.loading = false,
  });

  final String image, badge, title, description;
  final VoidCallback? onPressed;
  final bool secondary, loading;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    clipBehavior: Clip.antiAlias,
    style: FilledButton.styleFrom(
      backgroundColor: Colors.white,
      disabledBackgroundColor: Colors.white,
      foregroundColor: AppTheme.green,
      padding: const EdgeInsets.all(1),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: SanaaPanel.outline),
      ),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 2,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // The badge follows the photo crop at every screen width.
              final scale = constraints.maxWidth / 340;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    image,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  ),
                  Positioned(
                    left: 9 * scale,
                    top: 9 * scale,
                    child: Container(
                      constraints: BoxConstraints(
                        minWidth: 47 * scale,
                        minHeight: 33 * scale,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      alignment: Alignment.center,
                      decoration: const ShapeDecoration(
                        color: Colors.white,
                        shape: StadiumBorder(),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: AppTheme.green,
                          fontSize: 12,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 15, 15, 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 19,
                        letterSpacing: -.2,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: const TextStyle(
                        color: SanaaPanel.secondary,
                        fontSize: 13,
                        letterSpacing: .18,
                        height: 1.46,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              CircleAvatar(
                radius: 22,
                backgroundColor: secondary ? SanaaPanel.mint : AppTheme.green,
                foregroundColor: secondary ? AppTheme.green : Colors.white,
                child: loading
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                          semanticsLabel: 'AR',
                        ),
                      )
                    : const Icon(Icons.arrow_forward_rounded, size: 18),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
