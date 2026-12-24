import 'dart:ui' as ui;
import 'dart:async';

import 'package:flutter/material.dart';

import '../models/room_design_project.dart';
import '../services/ai_api_service.dart';
import '../services/design_draft_store.dart';
import '../theme/app_theme.dart';
import '../widgets/design_screen_layout.dart';
import '../widgets/object_mask_editor.dart';
import '../widgets/primary_button.dart';
import '../widgets/room_progress_indicator.dart';
import '../widgets/room_image_preview.dart';
import 'room_removal_result_screen.dart';

class FurnitureRemovalScreen extends StatefulWidget {
  const FurnitureRemovalScreen({super.key, required this.draft, this.api});
  final RoomDesignProject draft;
  final AiApiService? api;
  @override
  State<FurnitureRemovalScreen> createState() => _FurnitureRemovalScreenState();
}

class _FurnitureRemovalScreenState extends State<FurnitureRemovalScreen> {
  AiApiService get _api => widget.api ?? AiApiService.instance;
  final _editor = ObjectMaskEditorController();
  // Only stroke additions, undo and clear change the available actions.
  final _strokeCount = ValueNotifier<int>(0);
  MaskTool _tool = MaskTool.brush;
  String? _editingMaskId;
  bool _editingExpanded = false;
  double _brushWidth = 22;
  bool get _editingExisting => _editingExpanded || _editingMaskId != null;
  bool _busy = false, _segmentation = false, _selecting = false;
  bool _ready = false, _removalAvailable = false, _removing = false;
  bool _detection = false;
  var _detections =
      <({String category, double confidence, List<double> box})>[];
  static const _furnitureNames = {
    'sofa': 'Буйдан',
    'table': 'Ширээ',
    'chair': 'Сандал',
    'bed': 'Ор',
  };
  String? _removalError;
  String? _status;
  RoomDesignProject get _draft => widget.draft;
  @override
  void initState() {
    super.initState();
    _editor.addListener(() => _strokeCount.value = _editor.strokes.length);
    if (!_draft.cleaned && _draft.masks.isNotEmpty) _initialize();
  }

  Future<void> _persist() async {
    try {
      await DesignDraftStore.save(_draft);
    } catch (_) {
      if (mounted) {
        setState(
          () => _status =
              'Ноорог хадгалж чадсангүй. Төхөөрөмжийн зайг шалгана уу.',
        );
      }
    }
  }

  @override
  void dispose() {
    _editor.dispose();
    _strokeCount.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    if (_busy) return;
    setState(() => _busy = _selecting = true);
    try {
      if (_draft.width <= 0 || _draft.height <= 0) {
        final codec = await ui.instantiateImageCodec(_draft.workingImage.bytes);
        try {
          final frame = await codec.getNextFrame();
          _draft.width = frame.image.width;
          _draft.height = frame.image.height;
          frame.image.dispose();
        } finally {
          codec.dispose();
        }
      }
      if (!mounted) return;
      setState(() {});
      final health = await _api.health();
      await _api.prepareSource(_draft);
      if (!mounted) return;
      final capabilities = health['capabilities'] as Map?;
      _ready = true;
      _segmentation = capabilities?['segmentation'] == true;
      _detection = capabilities?['detection'] == true;
      _removalAvailable = capabilities?['removal'] == true;
      if (_segmentation) _tool = MaskTool.point;
      _status = null;
      await _persist();
    } catch (error) {
      _status = error is AiApiException
          ? error.message
          : 'Зураг эсвэл серверийг нээж чадсангүй. Дахин оролдоно уу.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(Object error) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is AiApiException
                ? error.message
                : 'Үйлдэл амжилтгүй боллоо. Дахин оролдоно уу.',
          ),
        ),
      );
    }
  }

  Future<void> _findFurniture() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _detections.clear();
    });
    try {
      final detections = await _api.detectFurniture(_draft);
      if (!mounted) return;
      setState(() => _detections = detections);
      if (detections.isEmpty) {
        _show(
          const AiApiException(
            'Тавилга илэрсэнгүй. Зураг дээр гараар сонгоно уу.',
          ),
        );
      }
    } catch (error) {
      _show(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _select({Offset? point, Rect? box}) async {
    if (_busy || _editingExisting) return;
    setState(() => _busy = true);
    try {
      final mask = await _api.segment(
        _draft,
        point: point == null ? null : [point.dx, point.dy],
        box: box == null ? null : [box.left, box.top, box.right, box.bottom],
      );
      if (!mounted) return;
      setState(() => _addSelection(mask));
      _editor.box = null;
      _editor.changed();
      await _persist();
    } catch (error) {
      _show(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addSelection(SelectedObjectMask selection) {
    if (!_draft.masks.any((item) => item.id == selection.id)) {
      _draft.masks.add(selection);
    }
  }

  bool get _hasPaint => _editor.strokes.any((stroke) => !stroke.erase);

  // A stroke list can still be empty of selected pixels after erasing.
  // Match the upload service's binary threshold on the rendered grayscale image.
  Future<bool> _hasSelectedPixels(ui.Image mask) async {
    final pixels = await mask.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (pixels == null) {
      throw const AiApiException('Сонголтоо дахин шалгана уу.');
    }
    for (var i = 0; i < pixels.lengthInBytes; i += 4) {
      if (pixels.getUint8(i) > 127) return true;
    }
    return false;
  }

  // The caller owns the busy state through both upload and submission.
  Future<void> _commitManual({bool removing = false}) async {
    if (removing && _editor.strokes.isEmpty) return;
    if (!_editingExisting && !_hasPaint) return;
    final mask = await _editor.renderMask();
    try {
      if (_editor.strokes.any((stroke) => stroke.erase) &&
          !await _hasSelectedPixels(mask)) {
        if (removing && !_editingExisting && _draft.masks.isNotEmpty) return;
        throw const AiApiException('Арилгах хэсгээ будаж сонгоно уу.');
      }
      final data = await mask.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      final selection = await _api.uploadMask(
        _draft,
        data!.buffer.asUint8List(),
      );
      if (!mounted) return;
      setState(() {
        if (_editingExpanded) {
          _draft.masks.clear();
          _draft.removalMargin = 0;
        } else if (_editingMaskId != null) {
          _draft.masks.removeWhere((mask) => mask.id == _editingMaskId);
        }
        _addSelection(selection);
        _clearMaskEdit();
      });
      await _persist();
    } finally {
      mask.dispose();
    }
  }

  Future<void> _acceptManual() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _commitManual();
    } catch (error) {
      _show(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    if (_busy || _draft.cleaned || !_ready || !_removalAvailable) return;
    setState(() {
      _busy = _removing = true;
      _removalError = null;
    });
    try {
      await _commitManual(removing: true);
      if (!mounted || _draft.masks.isEmpty) return;
      await _api.removeFurniture(_draft);
      await _persist();
      if (!mounted) return;
      _clearMaskEdit();
      _detections.clear();
    } catch (error) {
      if (mounted) {
        setState(() {
          _removalError = error is AiApiException
              ? error.message
              : 'Боловсруулсан зургийг нээж чадсангүй. Дахин оролдоно уу.';
        });
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = _removing = false);
    }
    if (mounted) await _showRemovalResult();
  }

  Future<void> _showRemovalResult() async {
    final restart = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => RoomRemovalResultScreen(draft: _draft)),
    );
    if (mounted && restart == true && _draft.cleaned) _undoRemoval();
  }

  void _clearMaskEdit() {
    _editingMaskId = null;
    _editingExpanded = false;
    _editor.clear();
  }

  Future<void> _correct(SelectedObjectMask? selection) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (selection == null && _hasPaint) {
        await _commitManual();
        if (!mounted) return;
      }
      final bytes = selection == null
          ? await _api.previewRemovalMask(_draft)
          : await _api.imageBytes(selection.id);
      if (!mounted) return;
      await _editor.loadBase(bytes);
      if (mounted) {
        setState(() {
          _editingMaskId = selection?.id;
          _editingExpanded = selection == null;
          _tool = MaskTool.brush;
        });
      }
    } catch (error) {
      _show(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _undoRemoval() {
    setState(() {
      _draft.workingImage = _draft.sourceImage;
      _draft.workingImageId = _draft.sourceImageId;
      _draft.masks.clear();
      _draft.acceptedMaskIds.clear();
      _detections.clear();
      _removalError = null;
    });
    _clearMaskEdit();
    unawaited(_persist());
    if (!_ready) unawaited(_initialize());
  }

  Widget _toolButton(MaskTool tool, IconData icon, String label) {
    final active = _tool == tool;
    final automatic = tool == MaskTool.point || tool == MaskTool.box;
    final enabled =
        _ready &&
        !_busy &&
        (!automatic || (_segmentation && !_editingExisting));
    return Expanded(
      flex: switch (tool) {
        MaskTool.point => 14,
        MaskTool.box => 11,
        MaskTool.brush => 8,
        MaskTool.erase => 10,
      },
      child: Semantics(
        selected: active,
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: active ? Colors.white : AppTheme.ink,
            disabledForegroundColor: active ? Colors.white : AppTheme.muted,
            backgroundColor: active ? AppTheme.green : Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: active ? AppTheme.green : AppTheme.border,
              ),
            ),
          ),
          onPressed: enabled
              ? () => setState(() {
                  _tool = tool;
                  _editor.box = null;
                })
              : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 21),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectionActions() {
    final paint = _hasPaint;
    final pending = paint && !_editingExisting;
    final count = _draft.masks.length + (pending ? 1 : 0);
    final editing = _tool == MaskTool.brush || _tool == MaskTool.erase;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (editing || _editor.strokes.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _busy || !_ready || (!paint && !_editingExisting)
                    ? null
                    : _acceptManual,
                child: const Text('Сонголт нэмэх'),
              ),
              TextButton(
                onPressed: _busy || _editor.strokes.isEmpty
                    ? null
                    : _editor.undo,
                child: const Text('Буцаах'),
              ),
              TextButton(
                onPressed:
                    _busy || (!_editingExisting && _editor.strokes.isEmpty)
                    ? null
                    : () => setState(_clearMaskEdit),
                child: Text(_editingExisting ? 'Засварыг болих' : 'Цэвэрлэх'),
              ),
            ],
          ),
        if (_draft.masks.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final (index, mask) in _draft.masks.indexed)
                InputChip(
                  label: Text('Сонголт ${index + 1}'),
                  onPressed: _busy || _editingExisting || pending
                      ? null
                      : () => _correct(mask),
                  onDeleted: _busy || _editingExisting
                      ? null
                      : () {
                          setState(() => _draft.masks.remove(mask));
                          unawaited(_persist());
                        },
                ),
            ],
          ),
        if (count > 0)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text(
              'Нэмэлт тохиргоо',
              style: TextStyle(fontSize: 14),
            ),
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Сонголтын хүрээ'),
              Wrap(
                spacing: 6,
                children: [
                  for (final margin in [0, 8, 16, 24])
                    ChoiceChip(
                      label: Text('$margin px'),
                      selected: _draft.removalMargin == margin,
                      onSelected: _busy || _editingExisting
                          ? null
                          : (_) {
                              setState(() => _draft.removalMargin = margin);
                              unawaited(_persist());
                            },
                    ),
                ],
              ),
              if (_editingExpanded)
                const Text('Будаж нэмэх эсвэл баллуураар хасах боломжтой.')
              else
                TextButton.icon(
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  onPressed: _busy || _editingExisting
                      ? null
                      : () => _correct(null),
                  label: const Text('Сонголтоо шалгах'),
                ),
            ],
          ),
        const SizedBox(height: 12),
        PrimaryButton(
          label: 'Сонгосон тавилгыг арилгах${count > 0 ? ' · $count' : ''}',
          onPressed: _busy || !_ready || !_removalAvailable || count == 0
              ? null
              : _remove,
          loading: _removing,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => DesignScreenLayout(
    title: 'Тавилга арилгах',
    children: [
      const RoomProgressIndicator(workflow: DesignWorkflow.furniture, step: 2),
      const SizedBox(height: 24),
      if (!_selecting || _draft.cleaned) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: RoomImagePreview(
              image: _draft.workingImage,
              fit: BoxFit.cover,
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
      if (_draft.cleaned) ...[
        PrimaryButton(
          label: 'Боловсруулсан зургийг харах',
          onPressed: _showRemovalResult,
        ),
        TextButton.icon(
          onPressed: _undoRemoval,
          icon: const Icon(Icons.undo),
          label: const Text('Арилгалтыг буцаах'),
        ),
      ] else ...[
        if (!_selecting)
          PrimaryButton(
            label: 'Арилгах тавилга сонгох',
            onPressed: _initialize,
          ),
        if (!_busy)
          TextButton(
            onPressed: _showRemovalResult,
            child: const Text('Өрөө хоосон · Байрлуулах руу'),
          ),
        if (_selecting) ...[
          const Text(
            'Хуучин тавилгаа сонгох',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Text(switch (_tool) {
            MaskTool.point => 'Арилгах тавилга дээр дарна уу.',
            MaskTool.box => 'Арилгах тавилгаа хүрээлж сонгоно уу.',
            MaskTool.brush => 'Арилгах хэсгээ будаж сонгоно уу.',
            MaskTool.erase => 'Илүү будсан хэсгээ арилгана уу.',
          }, style: const TextStyle(fontSize: 13, color: AppTheme.ink)),
          const SizedBox(height: 12),
          if (_draft.width > 0 && _draft.height > 0)
            ObjectMaskEditor(
              image: _draft.workingImage,
              width: _draft.width,
              height: _draft.height,
              controller: _editor,
              tool: _tool,
              masks: _editingExpanded
                  ? const []
                  : _draft.masks
                        .where((mask) => mask.id != _editingMaskId)
                        .toList(),
              brushWidth: _brushWidth,
              enabled: !_busy && _ready,
              onPoint: (point) => _select(point: point),
              onBox: (box) => _select(box: box),
            ),
          const SizedBox(height: 8),
          Row(
            spacing: 6,
            children: [
              _toolButton(
                MaskTool.point,
                Icons.touch_app_outlined,
                'Дарж сонгох',
              ),
              _toolButton(MaskTool.box, Icons.crop_free_rounded, 'Хүрээлэх'),
              _toolButton(MaskTool.brush, Icons.brush_outlined, 'Будах'),
              _toolButton(
                MaskTool.erase,
                Icons.cleaning_services_outlined,
                'Баллуур',
              ),
            ],
          ),
          if (_tool == MaskTool.brush || _tool == MaskTool.erase)
            Row(
              children: [
                const Flexible(child: Text('Бийрийн хэмжээ')),
                Expanded(
                  child: Slider(
                    min: 6,
                    max: 42,
                    divisions: 18,
                    value: _brushWidth,
                    label: '${_brushWidth.round()}',
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _brushWidth = value),
                  ),
                ),
              ],
            ),
          if (_status != null)
            Text(
              _status!,
              style: const TextStyle(fontSize: 11, color: AppTheme.muted),
            ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  const LinearProgressIndicator(),
                  Text(
                    _removing
                        ? 'Сонгосон тавилгыг арилгаж байна…'
                        : !_ready
                        ? 'Өрөөний зургийг бэлдэж байна…'
                        : 'Сонгосон хэсгийг боловсруулж байна…',
                  ),
                ],
              ),
            ),
          if (!_busy && (!_ready || !_removalAvailable || !_segmentation))
            TextButton(
              onPressed: _initialize,
              child: const Text('Холболтыг дахин шалгах'),
            ),
          if (_ready && !_removalAvailable && !_busy)
            const Text('Тавилга арилгах боломж одоогоор алга.'),
          if (_ready && _segmentation && _detection && !_editingExisting)
            TextButton(
              onPressed: _busy ? null : _findFurniture,
              child: const Text('Тавилга санал болгох'),
            ),
          if (_segmentation &&
              _detection &&
              !_editingExisting &&
              _detections.isNotEmpty)
            Wrap(
              spacing: 6,
              children: [
                for (final (index, detection) in _detections.indexed)
                  ActionChip(
                    label: Text(
                      '${_furnitureNames[detection.category] ?? detection.category} ${index + 1}',
                    ),
                    onPressed: _busy || _editingExisting
                        ? null
                        : () {
                            final box = detection.box;
                            _select(
                              box: Rect.fromLTRB(
                                box[0],
                                box[1],
                                box[2],
                                box[3],
                              ),
                            );
                          },
                  ),
              ],
            ),
          ListenableBuilder(
            listenable: _strokeCount,
            builder: (context, _) => _selectionActions(),
          ),
          if (_removalError != null && !_removing)
            Text(
              _removalError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ],
    ],
  );
}
