import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/catalog_model_3d.dart';
import '../services/furniture_store.dart';
import '../theme/app_theme.dart';

class FurnishOptions extends StatefulWidget {
  const FurnishOptions({super.key});

  @override
  State<FurnishOptions> createState() => _FurnishOptionsState();
}

class _FurnishOptionsState extends State<FurnishOptions> {
  static const _ar = MethodChannel('sanaa/furniture_ar');
  bool _opening = false;

  Future<void> _openAr() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      _show('AR ашиглахад ARCore дэмждэг Android утас шаардлагатай.');
      return;
    }
    final models = bundledArCatalog(FurnitureStore.instance.products);
    if (models.isEmpty) {
      _show('AR-д ашиглах 3D загвар одоогоор байхгүй байна.');
      return;
    }
    setState(() => _opening = true);
    try {
      await _ar.invokeMethod<void>('open', {
        'models': [
          for (final model in models)
            {
              'name': model.name,
              'assetPath': model.assetPath,
              'productId': model.productId,
              'thumbnailPath': model.thumbnailPath,
              'category': model.category,
              'dimensionsVerified': model.dimensionsVerified,
              'dimensionsEstimated': model.dimensionsEstimated,
              'modelIsRepresentative': model.modelIsRepresentative,
              if (model.widthCm != null) 'widthM': model.widthCm! / 100,
              if (model.depthCm != null) 'depthM': model.depthCm! / 100,
              if (model.heightCm != null) 'heightM': model.heightCm! / 100,
            },
        ],
      });
    } on PlatformException {
      _show('AR дэлгэцийг нээж чадсангүй. Дахин оролдоно уу.');
    } on MissingPluginException {
      _show('Энэ хувилбарт Android AR холболт байхгүй байна.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _show(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  ButtonStyle _buttonStyle({bool secondary = false}) => FilledButton.styleFrom(
    minimumSize: const Size(double.infinity, 76),
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
    backgroundColor: secondary ? Colors.white : AppTheme.green,
    foregroundColor: secondary ? AppTheme.green : Colors.white,
    disabledBackgroundColor: AppTheme.green,
    textStyle: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: secondary
          ? const BorderSide(color: AppTheme.green)
          : BorderSide.none,
    ),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
      child: Column(
        children: [
          const Text(
            'Тохижуулах',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        style: _buttonStyle(),
                        onPressed: _opening ? null : _openAr,
                        child: _opening
                            ? const SizedBox.square(
                                dimension: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                  semanticsLabel: 'AR',
                                ),
                              )
                            : const Text('AR'),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        style: _buttonStyle(secondary: true),
                        onPressed: () =>
                            Navigator.pushNamed(context, '/room-design'),
                        child: const Text('Зургаар тохижуулах'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
