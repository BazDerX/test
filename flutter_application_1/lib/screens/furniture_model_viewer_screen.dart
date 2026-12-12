import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

import '../services/furniture_store.dart';
import '../theme/app_theme.dart';

class FurnitureModelCatalogScreen extends StatelessWidget {
  const FurnitureModelCatalogScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('3D загварууд')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text('Загварыг сонгож 3D болон AR-аар үзээрэй.'),
        const SizedBox(height: 16),
        for (final model in FurnitureStore.instance.products.where(
          (item) => item.modelAvailable,
        ))
          Card(
            child: ListTile(
              leading: const Icon(Icons.view_in_ar_outlined),
              title: Text(model.name),
              subtitle: const Text('3D / AR'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => FurnitureModelViewerScreen(
                    name: model.name,
                    modelPath: model.model3DPath!,
                    imagePath: model.imagePaths.isEmpty
                        ? null
                        : model.imagePaths.first,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class FurnitureModelViewerScreen extends StatefulWidget {
  const FurnitureModelViewerScreen({
    super.key,
    required this.name,
    required this.modelPath,
    this.imagePath,
  });

  final String name;
  final String modelPath;
  final String? imagePath;

  @override
  State<FurnitureModelViewerScreen> createState() =>
      _FurnitureModelViewerScreenState();
}

class _FurnitureModelViewerScreenState
    extends State<FurnitureModelViewerScreen> {
  late final Future<void> _assetCheck = _checkAsset();

  Future<void> _checkAsset() async {
    final uri = Uri.tryParse(widget.modelPath);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) return;
    await rootBundle.load(widget.modelPath);
  }

  @override
  Widget build(BuildContext context) {
    final supported = kIsWeb || defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      body: SafeArea(
        child: !supported
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.imagePath != null)
                      Expanded(
                        child: Image.asset(
                          widget.imagePath!,
                          fit: BoxFit.contain,
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Энэ төхөөрөмжид 3D харагдац дэмжигдэхгүй.'),
                    ),
                  ],
                ),
              )
            : FutureBuilder<void>(
                future: _assetCheck,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          '3D загвар олдсонгүй. Дараа дахин оролдоно уу.',
                        ),
                      ),
                    );
                  }
                  return Column(
                    children: [
                      Expanded(
                        child: ModelViewer(
                          key: ValueKey(widget.modelPath),
                          src: kIsWeb && !widget.modelPath.startsWith('http')
                              ? Uri.base
                                    .resolve('assets/${widget.modelPath}')
                                    .toString()
                              : widget.modelPath,
                          alt: '${widget.name} 3D загвар',
                          ar: !kIsWeb,
                          arModes: const ['scene-viewer'],
                          arPlacement: ArPlacement.floor,
                          // Android's plugin handoff currently drops this setting; see AR_RENDERING.md.
                          arScale: ArScale.fixed,
                          cameraControls: true,
                          backgroundColor: const Color(0xFFF4F2EC),
                          environmentImage: 'neutral',
                          exposure: 1.0,
                          shadowIntensity: 1.0,
                          shadowSoftness: 0.8,
                          debugLogging: false,
                          innerModelViewerHtml: kIsWeb
                              ? null
                              : '''
                            <button slot="ar-button" id="ar-button">AR-аар үзэх</button>
                          ''',
                          relatedCss: '''
                            #ar-button { position: absolute; bottom: 18px; left: 50%;
                              transform: translateX(-50%); border: 0; border-radius: 24px;
                              padding: 12px 24px; color: white; background: #2b5343;
                              font-size: 15px; font-weight: 600; }
                          ''',
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                        child: Text(
                          kIsWeb
                              ? 'Загварыг хулганаар чирж эргүүлж, дугуйгаар нь томруулж үзнэ. AR-г Android төхөөрөмж дээр ашиглана.'
                              : 'Загварыг хуруугаараа эргүүлж үзнэ. AR товч харагдахгүй бол Google апп болон Google Play Services for AR-ыг шалгана уу. Хэмжээг бүтээгдэхүүний мэдээллээр баталгаажуулна уу.',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
