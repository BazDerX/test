import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../models/furniture_model_assets.dart';
import '../models/room_design_project.dart';
import '../services/placement_image_storage.dart'
    if (dart.library.js_interop) '../services/placement_image_storage_web.dart';
import '../services/project_store.dart';
import '../services/room_image_service.dart';
import '../widgets/design_screen_layout.dart';
import '../widgets/primary_button.dart';
import '../widgets/project_image.dart';
import '../widgets/photo_placement_surface.dart'
    if (dart.library.js_interop) '../widgets/photo_placement_surface_web.dart';
import '../widgets/photo_placement_scene.dart';

bool get supportsGlbPhotoEditor =>
    kIsWeb || defaultTargetPlatform == TargetPlatform.android;

class GlbPlacementEditor extends StatefulWidget {
  const GlbPlacementEditor({
    super.key,
    required this.projectId,
    this.background,
  });

  final String projectId;
  final RoomImage? background;

  @override
  State<GlbPlacementEditor> createState() => _GlbPlacementEditorState();
}

class _GlbPlacementEditorState extends State<GlbPlacementEditor> {
  late final _project = ProjectStore.instance.find(widget.projectId);
  late final _placements = [
    for (final item in _project?.placements ?? const <PlacedFurniture>[])
      PlacedFurniture.fromJson(item.toJson()),
  ];
  final _form = GlobalKey<FormState>();
  late final _width = TextEditingController(
    text: _project?.roomWidthMeters?.toString(),
  );
  late final _length = TextEditingController(
    text: _project?.roomLengthMeters?.toString(),
  );
  RoomImage? _photo;
  double _aspectRatio = 1;
  PhotoPlacementScene? _scene;
  Size _size = Size.zero;
  Map<String, dynamic> _dimensions = {};
  PlacedFurniture? _selected;
  PlacedFurniture? _dragging;
  int _gesture = 0;
  Offset _pendingDrag = Offset.zero;
  bool _panActive = false;
  String? _photoError, _sceneError;
  bool _saving = false;
  int _nextInstance = 0;
  int _canvasVersion = 0;

  @override
  void initState() {
    super.initState();
    _loadPhoto();
  }

  Future<void> _loadPhoto() async {
    try {
      final photo =
          widget.background ?? await ProjectImage.read(_project?.emptyPath);
      if (photo == null || _project == null) throw StateError('Missing room');
      final codec = await ui.instantiateImageCodec(photo.bytes);
      final double ratio;
      try {
        final frame = await codec.getNextFrame();
        try {
          ratio = frame.image.width / frame.image.height;
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
      if (!mounted) return;
      setState(() {
        _photo = photo;
        _aspectRatio = ratio;
      });
    } catch (error) {
      debugPrint('Placement background: $error');
      if (mounted) {
        setState(() => _photoError = 'Хоосон өрөөний зураг олдсонгүй.');
      }
    }
  }

  void _sceneReady(PhotoPlacementScene scene, String dimensions) {
    if (!mounted) {
      scene.dispose();
      return;
    }
    setState(() {
      _scene = scene;
      _dimensions = jsonDecode(dimensions) as Map<String, dynamic>;
    });
  }

  void _sceneFailed(Object error) {
    debugPrint('GLB placement: $error');
    if (mounted) {
      _scene?.dispose();
      setState(() {
        _scene = null;
        _sceneError =
            '3D загварыг ачаалж чадсангүй. WebGL 2 дэмжлэгийг шалгана уу.';
      });
    }
  }

  void _draw() {
    if (_size.isEmpty) return;
    final ordered =
        _placements
            .where((p) => furnitureModelNames.containsKey(p.furnitureId))
            .toList()
          ..sort((a, b) => a.layerOrder.compareTo(b.layerOrder));
    _scene?.draw(
      jsonEncode(ordered.map((p) => p.toJson()).toList()),
      math.max(1, _size.width.round()),
      math.max(1, _size.height.round()),
    );
  }

  Future<void> _pick(Offset point, {required bool drag}) async {
    if (_size.isEmpty || _scene == null) return;
    final gesture = ++_gesture;
    _panActive = drag;
    _dragging = null;
    _pendingDrag = Offset.zero;
    try {
      final id = await _scene!.pick(
        point.dx / _size.width,
        point.dy / _size.height,
      );
      if (!mounted || gesture != _gesture || _saving) return;
      setState(() {
        _selected = _placements.where((p) => p.instanceId == id).firstOrNull;
        final place = _selected;
        if (drag && place != null) {
          _move(place, _pendingDrag);
          if (_panActive) _dragging = place;
        }
        _pendingDrag = Offset.zero;
      });
    } catch (error) {
      if (mounted && gesture == _gesture) _sceneFailed(error);
    }
  }

  void _move(PlacedFurniture place, Offset delta) {
    place.x = (place.x + delta.dx / _size.width).clamp(0, 1);
    place.y = (place.y + delta.dy / _size.height).clamp(0, 1);
  }

  void _endDrag({bool cancel = false}) {
    _panActive = false;
    _dragging = null;
    if (cancel) {
      _gesture++;
      _pendingDrag = Offset.zero;
    }
  }

  void _add(String id) {
    final place = PlacedFurniture(
      instanceId: '${DateTime.now().microsecondsSinceEpoch}-${_nextInstance++}',
      furnitureId: id,
      y: .75,
      layerOrder: _placements.fold(0, (n, p) => math.max(n, p.layerOrder)) + 1,
    );
    setState(() {
      _placements.add(place);
      _selected = place;
    });
  }

  double? _meters(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  String? _validateDimension(String? value) {
    if (_width.text.trim().isEmpty && _length.text.trim().isEmpty) return null;
    final meters = _meters(value ?? '');
    return meters == null || !meters.isFinite || meters <= 0
        ? 'Эерэг тоо оруулна уу'
        : null;
  }

  Future<void> _save() async {
    final project = _project;
    final photo = _photo;
    final scene = _scene;
    if (_saving ||
        project == null ||
        photo == null ||
        scene == null ||
        !_form.currentState!.validate()) {
      return;
    }
    setState(() => _saving = true);
    String? preview;
    try {
      _draw();
      final bytes = await scene.preview(photo.bytes);
      preview = await (kIsWeb
          ? storePlacementImage(bytes)
          : ProjectStore.storeImage(bytes));
      final store = ProjectStore.instance;
      final current = store.find(project.id);
      if (current == null ||
          current.backgroundImageId != project.backgroundImageId) {
        throw StateError('Room changed while editing');
      }
      await store.put(
        current.changed(
          previewPath: preview,
          placements: _placements,
          roomDimensions: (
            width: _meters(_width.text),
            length: _meters(_length.text),
          ),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (preview != null) {
        try {
          await (kIsWeb
              ? deletePlacementImage(preview)
              : ProjectStore.deletePreview(preview));
        } catch (_) {
          // Keep the original save error.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Хадгалж чадсангүй. Дахин оролдоно уу.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _scene?.dispose();
    _width.dispose();
    _length.dispose();
    super.dispose();
  }

  Widget _canvas(RoomImage photo) => AspectRatio(
    aspectRatio: _aspectRatio,
    child: LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        _draw();
        final selected = _selected;
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(photo.bytes, fit: BoxFit.fill),
            IgnorePointer(
              child: PhotoPlacementSurface(
                key: ValueKey(_canvasVersion),
                photo: photo.bytes,
                onReady: _sceneReady,
                onError: _sceneFailed,
              ),
            ),
            if (selected != null)
              Positioned(
                left: selected.x * _size.width - 6,
                top: selected.y * _size.height - 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const SizedBox(width: 12, height: 12),
                ),
              ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: _saving
                  ? null
                  : (details) => _pick(details.localPosition, drag: false),
              onPanStart: _saving
                  ? null
                  : (details) => _pick(details.localPosition, drag: true),
              onPanUpdate: _saving
                  ? null
                  : (details) {
                      final place = _dragging;
                      if (place == null) {
                        _pendingDrag += details.delta;
                        return;
                      }
                      setState(() => _move(place, details.delta));
                    },
              onPanEnd: (_) => _endDrag(),
              onPanCancel: () => _endDrag(cancel: true),
            ),
          ],
        );
      },
    ),
  );

  Widget _selectedControls(PlacedFurniture place) {
    final dimensions = _dimensions[place.furnitureId.substring(4)] as Map;
    final size = [
      'width',
      'length',
      'height',
    ].map((axis) => (dimensions[axis] as num).toStringAsFixed(2)).join(' × ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(furnitureModelNames[place.furnitureId]!),
        Text('GLB хэмжээ (өргөн × гүн × өндөр) · $size м'),
        Text('Эргэлт · ${(place.rotation * 180 / math.pi).round()}°'),
        Slider(
          value: place.rotation,
          min: -math.pi,
          max: math.pi,
          divisions: 360,
          onChanged: _saving
              ? null
              : (value) => setState(() => place.rotation = value),
        ),
        Text('Зураг дээрх хэмжээ · ${(place.scale * 100).round()}%'),
        Slider(
          value: place.scale,
          min: .3,
          max: 2,
          onChanged: _saving
              ? null
              : (value) => setState(() => place.scale = value),
        ),
        TextButton(
          onPressed: _saving
              ? null
              : () => setState(() {
                  _placements.remove(place);
                  _selected = null;
                }),
          child: const Text('Тавилгыг хасах'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final selected = _selected;
    return DesignScreenLayout(
      title: 'Тавилга байрлуулах',
      children: [
        const Text(
          'Зураг дээрх байрлал, эргэлт, харагдах хэмжээ нь ойролцоолол. '
          'Өрөөний өргөн, уртыг хэмжиж оруулна уу.',
        ),
        const SizedBox(height: 12),
        if (_photoError case final error?)
          Text(error)
        else if (photo != null)
          _canvas(photo),
        if (_photoError == null && _sceneError == null && _scene == null)
          const LinearProgressIndicator(),
        if (_sceneError case final error?) ...[
          Text(error),
          TextButton(
            onPressed: () => setState(() {
              _sceneError = null;
              _canvasVersion++;
            }),
            child: const Text('Дахин ачаалах'),
          ),
        ],
        if (_scene != null) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final entry in furnitureModelNames.entries)
                ActionChip(
                  label: Text('+ ${entry.value}'),
                  onPressed: _saving ? null : () => _add(entry.key),
                ),
            ],
          ),
          if (selected != null) _selectedControls(selected),
          const SizedBox(height: 16),
          Text(
            'Өрөөний хэмжилт',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'Энэ хэмжилтийг төсөлд хадгална. Зураг дээрх масштабыг гараар тохируулна.',
          ),
          const SizedBox(height: 8),
          Form(
            key: _form,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, controller) in [
                  ('Өргөн (м)', _width),
                  ('Урт (м)', _length),
                ]) ...[
                  if (controller == _length) const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: controller,
                      enabled: !_saving,
                      decoration: InputDecoration(labelText: label),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: _validateDimension,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Төслийг хадгалах',
            loading: _saving,
            onPressed: _save,
          ),
        ],
      ],
    );
  }
}
