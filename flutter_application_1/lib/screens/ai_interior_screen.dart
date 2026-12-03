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
import 'ai_processing_screen.dart';
import 'room_removal_result_screen.dart';
import '../services/project_store.dart';
import 'placement_editor_screen.dart';
import 'glb_placement_editor.dart';

class AiInteriorScreen extends StatefulWidget {
  const AiInteriorScreen({super.key, required this.draft, this.api});
  final RoomDesignProject draft;
  final AiApiService? api;
  @override
  State<AiInteriorScreen> createState() => _AiInteriorScreenState();
}

class _AiInteriorScreenState extends State<AiInteriorScreen> {
  AiApiService get _api => widget.api ?? AiApiService.instance;
  final _editor = ObjectMaskEditorController();
  late final _prompt = TextEditingController(
    text: widget.draft.preferences.prompt,
  );
  MaskTool _tool = MaskTool.brush;
  String? _editingMaskId;
  bool _editingExpanded = false;
  double _brushWidth = 22;
  bool get _editingExisting => _editingExpanded || _editingMaskId != null;
  bool _busy = true, _segmentation = false;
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
  Timer? _saveDelay;
  RoomDesignProject get _draft => widget.draft;
  @override
  void initState() {
    super.initState();
    _prompt.addListener(() {
      _draft.preferences = _draft.preferences.copyWith(prompt: _prompt.text);
      _saveDelay?.cancel();
      _saveDelay = Timer(const Duration(milliseconds: 600), _persist);
    });
    _initialize();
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
    _saveDelay?.cancel();
    unawaited(_persist());
    _prompt.dispose();
    _editor.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    if (!_busy) setState(() => _busy = true);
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
      _status = _segmentation
          ? 'Объект дээр дарж эсвэл хүрээлж сонгоно уу.'
          : 'SAM 2 боломжгүй · Гараар маск зурах горим.';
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
      setState(() => _draft.masks.add(mask));
      _editor.box = null;
      _editor.changed();
      await _persist();
    } catch (error) {
      _show(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _acceptManual() async {
    if (_busy || (_editor.strokes.isEmpty && _editor.baseMask == null)) return;
    setState(() => _busy = true);
    try {
      final mask = await _editor.renderMask();
      try {
        final data = await mask.toByteData(format: ui.ImageByteFormat.png);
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
          _draft.masks.add(selection);
          _clearMaskEdit();
        });
        await _persist();
      } finally {
        mask.dispose();
      }
    } catch (error) {
      _show(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    if (_busy) return;
    if (_editor.strokes.isNotEmpty || _editor.baseMask != null) {
      _show(const AiApiException('Гараар зурсан маскаа эхлээд батална уу.'));
      return;
    }
    setState(() {
      _busy = _removing = true;
      _removalError = null;
    });
    try {
      await _api.removeFurniture(_draft);
      await _persist();
      if (!mounted) return;
      _editor.clear();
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
    if (mounted && restart == true) _undoRemoval();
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
    DesignDraftStore.save(_draft).catchError((Object error) => _show(error));
  }

  Future<void> _generate() async {
    if (_prompt.text.trim().length < 5) {
      _show(
        const AiApiException(
          'Хүссэн тохижуулалтаа 5-аас дээш тэмдэгтээр тайлбарлана уу.',
        ),
      );
      return;
    }
    if (_editor.strokes.isNotEmpty || _editor.baseMask != null) {
      _show(
        const AiApiException(
          'Гараар зурсан маскаа эхлээд батлах эсвэл арилгана уу.',
        ),
      );
      return;
    }
    _draft.preferences = _draft.preferences.copyWith(
      prompt: _prompt.text.trim(),
    );
    try {
      await DesignDraftStore.save(_draft);
    } catch (error) {
      _show(error);
      return;
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AiProcessingScreen(draft: _draft, api: _api),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => DesignScreenLayout(
    title: 'AI-аар тохижуулах',
    children: [
      const RoomProgressIndicator(step: 3),
      const SizedBox(height: 24),
      const Text(
        '1. Хуучин тавилгаа сонгох',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 10),
      const Text(
        'Том тавилгыг толгой, хүрээ, хөлтэй нь бүтнээр хүрээлж сонгоорой. '
        'Шалны сүүдрийг шалгаад, хана, цонх болон бусад тавилгыг маскнаас хасаарай.',
        style: TextStyle(fontSize: 12, color: AppTheme.muted),
      ),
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
                    ? 'AI сонгосон тавилгыг арилгаж байна…'
                    : !_ready
                    ? 'Өрөөний зургийг серверт бэлдэж байна…'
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
        const Text('Тавилга арилгах үйлчилгээ сервер дээр идэвхгүй байна.'),
      if (_ready && _segmentation && _detection)
        TextButton(
          onPressed: _busy || _editingExisting ? null : _findFurniture,
          child: const Text('Тавилга санал болгох'),
        ),
      if (_segmentation && _detection && _detections.isNotEmpty)
        Wrap(
          spacing: 6,
          children: [
            for (final (index, detection) in _detections.indexed)
              ActionChip(
                label: Text(
                  '${_furnitureNames[detection.category] ?? detection.category} ${index + 1} · ${(100 * detection.confidence).round()}%',
                ),
                onPressed: _busy || _editingExisting
                    ? null
                    : () {
                        final box = detection.box;
                        _select(
                          box: Rect.fromLTRB(box[0], box[1], box[2], box[3]),
                        );
                      },
              ),
          ],
        ),
      Wrap(
        spacing: 6,
        children: MaskTool.values
            .map(
              (tool) => ChoiceChip(
                label: Text(switch (tool) {
                  MaskTool.point => 'Объект',
                  MaskTool.box => 'SAM хүрээ',
                  MaskTool.brush => 'Гар маск',
                  MaskTool.erase => 'Баллуур',
                }, style: const TextStyle(fontSize: 11)),
                selected: _tool == tool,
                onSelected:
                    _busy ||
                        ((!_segmentation || _editingExisting) &&
                            (tool == MaskTool.point || tool == MaskTool.box))
                    ? null
                    : (_) => setState(() => _tool = tool),
              ),
            )
            .toList(),
      ),
      if (_tool == MaskTool.brush || _tool == MaskTool.erase) ...[
        Row(
          children: [
            const Text('Бийрийн өргөн'),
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
        Wrap(
          children: [
            TextButton(
              onPressed: _busy || !_ready ? null : _acceptManual,
              child: const Text('Маск батлах'),
            ),
            TextButton(
              onPressed: _busy ? null : _editor.undo,
              child: const Text('Буцаах'),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(_clearMaskEdit),
              child: Text(_editingExisting ? 'Засварыг болих' : 'Цэвэрлэх'),
            ),
          ],
        ),
      ],
      if (_draft.masks.isNotEmpty)
        Wrap(
          spacing: 6,
          children: _draft.masks
              .asMap()
              .entries
              .map(
                (entry) => InputChip(
                  label: Text(
                    '${entry.value.manual ? 'Гар маск' : 'Объект'} ${entry.key + 1}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: _busy || _editingExisting
                      ? null
                      : () => _correct(entry.value),
                  onDeleted: _busy || _editingExisting
                      ? null
                      : () => setState(() => _draft.masks.removeAt(entry.key)),
                ),
              )
              .toList(),
        ),
      if (_draft.masks.isNotEmpty) ...[
        const Text('Маскны тэлэлт · 1024 px өргөнд'),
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
          const Text(
            'Эцсийн маск дээр бийрээр нэмж, баллуураар хасна. Батлахад тэлэлтийг дахин хийхгүй.',
          )
        else
          TextButton(
            onPressed: _busy || _editingExisting || _editor.strokes.isNotEmpty
                ? null
                : () => _correct(null),
            child: const Text('Эцсийн маскыг харах, засах'),
          ),
      ],
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed:
              _busy || !_ready || !_removalAvailable || _draft.masks.isEmpty
              ? null
              : _remove,
          icon: const Icon(Icons.auto_fix_normal_outlined, size: 18),
          label: Text(
            _removalError == null
                ? 'Сонгосон тавилгыг батлаад арилгах · ${_draft.masks.length}'
                : 'Дахин оролдох',
          ),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            side: const BorderSide(color: AppTheme.border),
          ),
        ),
      ),
      if (_removalError != null && !_removing)
        Text(
          _removalError!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (_draft.cleaned)
        TextButton(
          onPressed: _busy ? null : _showRemovalResult,
          child: const Text('Боловсруулсан зургийг харах'),
        ),
      if (_draft.cleaned)
        TextButton.icon(
          onPressed: _busy ? null : _undoRemoval,
          icon: const Icon(Icons.undo),
          label: const Text('Арилгалтыг буцаах'),
        ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Divider(color: AppTheme.border),
      ),
      const Text(
        '2. Хүссэнээ тайлбарлаарай',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _prompt,
        minLines: 4,
        maxLines: 8,
        maxLength: 2000,
        onChanged: (_) {
          _draft.preferences = _draft.preferences.copyWith(
            prompt: _prompt.text,
          );
        },
        decoration: const InputDecoration(
          counterText: '',
          suffixIcon: Tooltip(
            message: 'Дуу таних үйлчилгээ холбогдоогүй байна.',
            child: IconButton(
              onPressed: null,
              icon: Icon(Icons.mic_none, size: 19),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: ['Илүү цэлгэр', 'Модон тавилга', 'Ургамал нэмэх']
            .map(
              (text) => ActionChip(
                label: Text(text, style: const TextStyle(fontSize: 11)),
                onPressed: () {
                  if (!_prompt.text.contains(text)) {
                    _prompt.text = '${_prompt.text} $text.';
                  }
                },
              ),
            )
            .toList(),
      ),
      const SizedBox(height: 16),
      Text(
        _draft.preferences.summary,
        style: const TextStyle(fontSize: 11, color: AppTheme.muted),
      ),
      const SizedBox(height: 10),
      const Text(
        'Зураг AI серверт боловсруулагдана. Бүтэц төгс хэвээр үлдэх баталгаа биш. Төсөв нь төлөвлөлтийн дүн.',
        style: TextStyle(fontSize: 10, color: AppTheme.muted),
      ),
      const SizedBox(height: 16),
      PrimaryButton(
        label: 'Шинэ тохижуулалт үүсгэх',
        onPressed: _busy ? null : _generate,
      ),
      const SizedBox(height: 12),
      PrimaryButton(
        label: 'Тавилгыг гараар байрлуулах',
        secondary: true,
        onPressed: _busy
            ? null
            : _draft.cleaned && supportsGlbPhotoEditor
            ? _showRemovalResult
            : () async {
                setState(() => _busy = true);
                try {
                  final preview = await ProjectStore.storeImage(
                    _draft.workingImage.bytes,
                  );
                  final id = 'local-${DateTime.now().microsecondsSinceEpoch}';
                  await ProjectStore.instance.put(
                    SavedDesignProject(
                      id: id,
                      name: 'Миний өрөө',
                      jobId: '',
                      sourceImageId: _draft.sourceImageId ?? '',
                      outputImageId: _draft.workingImageId ?? '',
                      preferences: _draft.preferences,
                      created: DateTime.now().millisecondsSinceEpoch / 1000,
                      roomId: _draft.roomId,
                      backgroundImageId: _draft.workingImageId,
                      originalPath: _draft.sourceImage.path,
                      emptyPath: _draft.workingImage.path,
                      previewPath: preview,
                    ),
                  );
                  if (context.mounted) {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PlacementEditorScreen(projectId: id),
                      ),
                    );
                  }
                } catch (error) {
                  _show(error);
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
      ),
    ],
  );
}
