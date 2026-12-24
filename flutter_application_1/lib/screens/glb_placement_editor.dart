import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/furniture_catalog.dart';
import '../models/furniture.dart';
import '../models/photo_geometry.dart';
import '../models/room_design_project.dart';
import '../services/placement_image_storage.dart'
    if (dart.library.js_interop) '../services/placement_image_storage_web.dart';
import '../services/project_store.dart';
import '../services/room_image_service.dart';
import '../widgets/photo_catalog.dart';
import '../widgets/project_image.dart';
import '../widgets/photo_placement_surface.dart'
    if (dart.library.js_interop) '../widgets/photo_placement_surface_web.dart';
import '../widgets/photo_placement_scene.dart';
import 'photo_calibration_screen.dart';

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

  // The four old IDs pointed at these exact assets. New saves use catalog IDs.
  static const legacy = {
    'glb:chair': '3d:woo_balance_chair',
    'glb:bed': '3d:woo_lake_s_160',
    'glb:sofa': '3d:sofa4_terra',
    'glb:table': '3d:woo_cover_round',
  };
  final products = {
    for (final p in furnitureCatalog)
      if (p.modelAvailable) p.id: p,
  };
  late final _placements = [
    for (final item in _project?.placements ?? const <PlacedFurniture>[])
      PlacedFurniture.fromJson({
        ...item.toJson(),
        'furniture_id': legacy[item.furnitureId] ?? item.furnitureId,
      }),
  ];
  late PhotoSettings settings = (
    width: _project?.roomWidthMeters,
    length: _project?.roomLengthMeters,
    // Preserve the perspective of previously placed furniture.
    calibration: _placements.isEmpty
        ? const PhotoCalibration()
        : _project?.photoCalibration ?? const PhotoCalibration(tilt: 0),
  );
  late PhotoCamera camera;
  final bounds = <String, ModelSize>{};
  final pointers = <int, Offset>{};
  RoomImage? _photo;
  double _aspectRatio = 1;
  PhotoPlacementScene? _scene;
  Size _size = Size.zero;
  PlacedFurniture? _selected, _beforeGesture;
  String? _photoError, _sceneError;
  bool _saving = false, loading = false, _needsRoom = false;
  int _nextInstance = 0;
  int _canvasVersion = 0, gesture = 0;
  bool picking = false, mouseTurn = false;
  Offset start = Offset.zero, origin = Offset.zero;
  Offset? lastDrag;
  double? angle;
  double pinchSpan = 0;
  double pinchScale = 1;
  bool get calibrated => settings.calibration.points.isNotEmpty;
  double get span => (pointers.values.last - pointers.values.first).distance;

  PhotoCamera pose(PhotoSettings s) => PhotoCamera(
    _aspectRatio,
    s.calibration,
    roomWidth: s.width,
    roomDepth: s.length,
  );
  bool get busy => _saving || loading;
  Offset center(PlacedFurniture p) => Offset(p.worldX!, p.worldZ!);
  ModelSize sizeOf(PlacedFurniture p) =>
      bounds[p.furnitureId]!.scaled(p.scale * p.modelScale!);
  void message(String s) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(s)));
  }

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
        try {
          camera = pose(settings);
        } on FormatException {
          settings = (
            width: null,
            length: null,
            calibration: const PhotoCalibration(),
          );
          camera = pose(settings);
        }
      });
    } catch (error) {
      debugPrint('Placement background: $error');
      if (mounted) {
        setState(() => _photoError = 'Хоосон өрөөний зураг олдсонгүй.');
      }
    }
  }

  Future<void> _sceneReady(PhotoPlacementScene scene) async {
    if (!mounted) {
      scene.dispose();
      return;
    }
    setState(() {
      _scene = scene;
      _needsRoom = false;
      loading = true;
    });
    try {
      for (final p in _placements) {
        final product = products[p.furnitureId];
        if (product == null) continue;
        if (!bounds.containsKey(product.id)) await _load(product);
        if (!mounted) return;
        _measure(p, product);
        if (p.worldX == null || p.worldZ == null) {
          final target = camera.floor(Offset(p.x, p.y));
          final pos = target == null
              ? null
              : camera.constrain(target, sizeOf(p), p.rotation);
          final fallback = pos ?? _spawn(p, camera);
          if (fallback == null) {
            // Older projects allowed arbitrary screen scales and room sizes.
            // Let the owner correct the dimensions without losing any items.
            _needsRoom = true;
            continue;
          }
          _position(p, fallback);
        }
      }
      if (mounted) setState(() => loading = false);
    } catch (e) {
      if (mounted) _sceneFailed(e);
    }
  }

  Future<void> _load(Furniture product) async {
    final data = jsonDecode(await _scene!.load(product.model3DPath!)) as List;
    final v = data.cast<num>().map((n) => n.toDouble()).toList();
    if (v.length != 3 || v.any((d) => !d.isFinite || d <= 0)) {
      throw StateError('Invalid GLB bounds');
    }
    bounds[product.id] = ModelSize(v[0], v[1], v[2]);
  }

  void _measure(PlacedFurniture p, Furniture product) {
    final raw = bounds[product.id]!;
    p.modelScale ??= raw.scaleFor(product);
    p.dimensionStatus = p.scale != 1 ? 'override' : sizeOf(p).quality(product);
  }

  void _sceneFailed(Object error) {
    debugPrint('GLB placement: $error');
    _scene?.dispose();
    _cancelGesture();
    _selected = null;
    bounds.clear();
    setState(() {
      loading = false;
      _scene = null;
      _sceneError =
          '3D загварыг ачаалж чадсангүй. WebGL 2 дэмжлэгийг шалгана уу.';
    });
  }

  void _draw() {
    if (_size.isEmpty || loading || _needsRoom || _scene == null) return;
    _scene!.draw(
      jsonEncode({
        'camera': camera.toJson(),
        'placements': [
          for (final p in _placements)
            if (products.containsKey(p.furnitureId))
              {...p.toJson(), 'path': products[p.furnitureId]!.model3DPath},
        ],
      }),
      math.max(1, _size.width.round()),
      math.max(1, _size.height.round()),
    );
  }

  void _position(PlacedFurniture p, Offset pos, {double shift = 0}) {
    final uv = camera.project(pos)!;
    p
      ..worldX = pos.dx
      ..photoOffsetY = shift
      ..worldZ = pos.dy
      ..x = uv.dx
      ..y = uv.dy + shift;
  }

  Offset? _spawn(PlacedFurniture p, PhotoCamera cam) {
    final size = sizeOf(p);
    Offset? best;
    var bestScore = -1;
    final candidates = [
      // Start at the same optical depth across orientations. A fixed image
      // fraction puts portrait objects much closer than landscape ones.
      if (cam == camera && settings.width == null && !calibrated)
        Offset(0, cam.eye.z - (3.6 - cam.eye.y * cam.back.y) / cam.back.z),
      for (final y in [.73, .62, .86, .5, .95, .4])
        for (final x in [.5, .25, .75, .1, .9]) cam.floor(Offset(x, y)),
      Offset.zero,
      for (final z in [-.4, -.25, 0.0, .25])
        for (final x in [0.0, -.25, .25]) Offset(x * cam.width, z * cam.depth),
    ];
    for (final point in candidates) {
      if (point == null) continue;
      final pos = cam.constrain(point, size, p.rotation);
      if (pos == null) continue;
      final half = size.halfFootprint(p.rotation);
      final overlap = _placements.any((other) {
        if (other == p ||
            other.worldX == null ||
            !bounds.containsKey(other.furnitureId) ||
            other.modelScale == null) {
          return false;
        }
        final limit = half + sizeOf(other).halfFootprint(other.rotation);
        final delta = pos - center(other);
        return delta.dx.abs() < limit.dx && delta.dy.abs() < limit.dy;
      });
      final score =
          (overlap ? 0 : 2) + (cam.fitsPhoto(pos, size, p.rotation) ? 1 : 0);
      if (score == 3) return pos;
      if (score > bestScore) {
        best = pos;
        bestScore = score;
      }
    }
    return best;
  }

  Future<void> _add(Furniture product) async {
    if (busy || _scene == null) return;
    _cancelGesture();
    setState(() => loading = true);
    try {
      await _load(product);
      if (!mounted) return;
      final p = PlacedFurniture(
        instanceId:
            '${DateTime.now().microsecondsSinceEpoch}-${_nextInstance++}',
        furnitureId: product.id,
        layerOrder: _placements.length,
      );
      _measure(p, product);
      final pos = _spawn(p, camera);
      if (pos == null) {
        message('Өрөөний хэмжээ, камерын өнцгийг шалгана уу.');
        return;
      }
      _position(p, pos);
      _placements.add(p);
      _selected = p;
    } catch (e) {
      debugPrint('GLB load: $e');
      if (mounted) message('Тавилгын загварыг ачаалж чадсангүй.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _cancelGesture() {
    gesture++;
    picking = false;
    _beforeGesture = null;
    pointers.clear();
    angle = null;
  }

  Offset unit(Offset px) => Offset(px.dx / _size.width, px.dy / _size.height);
  double get twist => (pointers.values.last - pointers.values.first).direction;
  Future<void> down(PointerDownEvent e) async {
    if (busy || _needsRoom || _scene == null || pointers.length >= 2) return;
    final point = photoPoint(e.localPosition, Offset.zero & _size);
    if (point == null) return;
    pointers[e.pointer] = e.localPosition;
    if (pointers.length > 1) {
      if (!picking && _selected == null && _beforeGesture != null) {
        setState(() => _selected = _beforeGesture);
      }
      mouseTurn = false;
      angle = twist;
      pinchSpan = span;
      pinchScale = _selected?.scale ?? 1;
      lastDrag = null;
      return;
    }
    _beforeGesture = _selected;
    final ticket = ++gesture;
    picking = true;
    lastDrag = null;
    mouseTurn = e.buttons == kSecondaryMouseButton;
    start = point;
    try {
      final selected = _selected;
      final onHandle =
          selected != null &&
          (e.localPosition -
                      Offset(
                        selected.x * _size.width,
                        selected.y * _size.height,
                      ))
                  .distance <=
              12;
      final id = onHandle
          ? selected.instanceId
          : await _scene!.pick(start.dx, start.dy);
      if (!mounted || ticket != gesture) return;
      final picked = _placements
          .where((item) => item.instanceId == id)
          .firstOrNull;
      final p = picked ?? (pointers.length == 2 ? _beforeGesture : null);
      setState(() {
        _selected = p;
        picking = false;
        if (p != null) {
          origin = Offset(p.x, p.y);
          if (pointers.length == 2 && angle != null) {
            pinchScale = p.scale;
            _transform(p);
          } else if (lastDrag case final point?) {
            _drag(p, point);
          }
        }
      });
    } catch (e) {
      if (mounted && ticket == gesture) _sceneFailed(e);
    }
  }

  void _drag(PlacedFurniture p, Offset now) {
    if (mouseTurn) {
      turn(p, (now.dx - start.dx) * 2 * math.pi);
      start = now;
      return;
    }
    final target = origin + (now - start);
    if (!calibrated) {
      final (:point, :shift) = camera.visualPlacement(target);
      _position(p, Offset(point.x, point.z), shift: shift);
      return;
    }
    final hit = camera.floor(target);
    if (hit == null) return;
    final pos = camera.constrain(hit, sizeOf(p), p.rotation);
    if (pos != null) _position(p, pos);
  }

  void _transform(PlacedFurniture p) {
    if (span < 8 || pinchSpan < 8) {
      pinchSpan = span;
      pinchScale = p.scale;
      angle = twist;
      return;
    }
    turn(p, -rotationStep(angle!, twist));
    angle = twist;
    _scale(p, (pinchScale * span / pinchSpan).clamp(.25, 3.0));
  }

  void _scale(PlacedFurniture p, double scale) {
    final size = bounds[p.furnitureId]!.scaled(p.modelScale! * scale);
    if (calibrated && !_fitsAtCenter(p, size, p.rotation)) return;
    p.scale = scale;
    _measure(p, products[p.furnitureId]!);
  }

  bool _fitsAtCenter(PlacedFurniture p, ModelSize size, double yaw) {
    final pos = camera.constrain(center(p), size, yaw);
    return pos != null && (pos - center(p)).distance < 1e-6;
  }

  void turn(PlacedFurniture p, double delta) {
    final yaw = rotationStep(0, p.rotation + delta);
    if (calibrated && !_fitsAtCenter(p, sizeOf(p), yaw)) return;
    p.rotation = yaw;
  }

  void move(PointerMoveEvent e) {
    if (!pointers.containsKey(e.pointer)) return;
    pointers[e.pointer] = e.localPosition;
    final p = _selected;
    if (picking) {
      if (pointers.length == 1) lastDrag = unit(e.localPosition);
      return;
    }
    if (p == null || busy) return;
    setState(() {
      if (pointers.length == 2) {
        _transform(p);
      } else if (pointers.length == 1) {
        _drag(p, unit(e.localPosition));
      }
    });
  }

  void up(PointerEvent e) {
    if (pointers.remove(e.pointer) == null) return;
    angle = pointers.length == 2 ? twist : null;
    if (pointers.length == 1) {
      start = unit(pointers.values.first);
      lastDrag = null;
      if (_selected case final p?) origin = Offset(p.x, p.y);
    }
  }

  Future<void> configure() async {
    _cancelGesture();
    final next = await Navigator.push<PhotoSettings>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoCalibrationScreen(
          photo: _photo!.bytes,
          aspect: _aspectRatio,
          settings: settings,
        ),
      ),
    );
    if (!mounted || next == null) return;
    final cam = pose(next);
    if (next.calibration.points.isEmpty && next.width == null) {
      setState(() {
        camera = cam;
        settings = next;
        _needsRoom = false;
        for (final p in _placements.where(
          (p) => bounds.containsKey(p.furnitureId),
        )) {
          final (:point, :shift) = cam.visualPlacement(Offset(p.x, p.y));
          _position(p, Offset(point.x, point.z), shift: shift);
        }
      });
      return;
    }
    final positions = <PlacedFurniture, Offset>{};
    for (final p in _placements.where(
      (p) => bounds.containsKey(p.furnitureId),
    )) {
      final target = p.worldX == null || p.worldZ == null
          ? cam.floor(Offset(p.x, p.y))
          : center(p);
      final pos =
          (target == null
              ? null
              : cam.constrain(target, sizeOf(p), p.rotation)) ??
          _spawn(p, cam);
      if (pos == null) {
        message('Тавилга багтахгүй байна. Хэмжилтээ шалгана уу.');
        return;
      }
      positions[p] = pos;
    }
    setState(() {
      camera = cam;
      _needsRoom = false;
      settings = next;
      positions.forEach(_position);
    });
  }

  Future<void> _save() async {
    final project = _project;
    final photo = _photo;
    final scene = _scene;
    if (_saving || project == null || photo == null || scene == null) {
      return;
    }
    _cancelGesture();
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
          photoCalibration: settings.calibration,
          roomDimensions: (width: settings.width, length: settings.length),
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
    super.dispose();
  }

  Widget canvas(RoomImage photo) => LayoutBuilder(
    builder: (context, constraints) {
      final rect = photoViewport(constraints.biggest, _aspectRatio);
      _size = rect.size;
      _draw();
      final selected = _selected;
      final point = selected == null ? null : Offset(selected.x, selected.y);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: rect,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.memory(photo.bytes, fit: BoxFit.contain),
                IgnorePointer(
                  child: PhotoPlacementSurface(
                    key: ValueKey(_canvasVersion),
                    photo: photo.bytes,
                    onReady: _sceneReady,
                    onError: _sceneFailed,
                  ),
                ),
                if (point != null)
                  Positioned(
                    left: point.dx * rect.width - 7,
                    top: point.dy * rect.height - 7,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: const Color(0xff205443),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
                Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: down,
                  onPointerMove: move,
                  onPointerUp: up,
                  onPointerCancel: (_) => _cancelGesture(),
                  onPointerSignal: (e) {
                    if (e is PointerScrollEvent && _selected != null && !busy) {
                      setState(() => turn(_selected!, e.scrollDelta.dy * .004));
                    }
                  },
                ),
              ],
            ),
          ),
          if (_needsRoom && !loading && _scene != null)
            Center(
              child: Card(
                child: TextButton.icon(
                  onPressed: configure,
                  icon: const Icon(Icons.straighten),
                  label: const Text(
                    'Хадгалсан тавилга багтахгүй байна. Өрөөний хэмжээг засах',
                  ),
                ),
              ),
            )
          else if (_sceneError case final error?)
            Center(
              child: Card(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error),
                    TextButton(
                      onPressed: () => setState(() {
                        _sceneError = null;
                        _canvasVersion++;
                      }),
                      child: const Text('Дахин ачаалах'),
                    ),
                  ],
                ),
              ),
            )
          else if (_scene == null || busy)
            const Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(),
            ),
        ],
      );
    },
  );

  Widget controls(PlacedFurniture p) {
    final product = products[p.furnitureId]!;
    final size = sizeOf(p);
    final status = switch (p.dimensionStatus) {
      'verified' => 'Баталгаатай хэмжээ',
      'representative' => 'Төстэй загвар',
      'override' => 'Гар хэмжээ ≈',
      _ => 'Ойролцоо хэмжээ',
    };
    final dims = [
      size.width,
      size.depth,
      size.height,
    ].map((v) => (100 * v).toStringAsFixed(0)).join(' × ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '$status · $dims см',
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
          if (p.scale != 1)
            IconButton(
              tooltip: 'Бодит хэмжээнд буцаах',
              onPressed: () => setState(() {
                _scale(p, 1);
                if (p.scale != 1) message('Тавилга багтахгүй байна.');
              }),
              icon: const Icon(Icons.straighten),
            ),
          IconButton(
            tooltip: '15° эргүүлэх',
            onPressed: () => setState(() => turn(p, math.pi / 12)),
            icon: const Icon(Icons.rotate_right),
          ),
          IconButton(
            tooltip: 'Тавилгыг хасах',
            onPressed: () => setState(() {
              _cancelGesture();
              _placements.remove(p);
              _selected = null;
            }),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _scene != null && !busy && !_needsRoom;
    final photo = _photo;
    return Scaffold(
      backgroundColor: const Color(0xfffaf8f2),
      appBar: AppBar(
        backgroundColor: const Color(0xfffaf8f2),
        title: const Text('Тавилга байрлуулах', style: TextStyle(fontSize: 17)),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Нэмэлт тохиргоо',
            enabled: ready,
            onSelected: (_) => configure(),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'camera',
                child: Text('Өрөө ба камерын тохиргоо'),
              ),
            ],
          ),
          IconButton.filled(
            tooltip: 'Төслийг хадгалах',
            onPressed: ready ? _save : null,
            icon: const Icon(Icons.check),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: photo == null
                  ? Center(
                      child: _photoError == null
                          ? const CircularProgressIndicator()
                          : Text(_photoError!),
                    )
                  : canvas(photo),
            ),
            if (photo != null) ...[
              // Keep the viewport fixed while selecting and dragging.
              if (_selected case final p?)
                AbsorbPointer(absorbing: busy, child: controls(p))
              else
                const SizedBox(height: 48),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  '${calibrated ? 'Шалны тохируулгатай' : 'Ойролцоо байрлал'} · 2 хуруугаар томруулж, эргүүлнэ',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xff476556),
                  ),
                ),
              ),
              AbsorbPointer(
                absorbing: !ready,
                child: PhotoCatalog(onPick: _add),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
