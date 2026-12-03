import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/room_design_project.dart';
import '../services/design_draft_store.dart';
import '../services/placement_image_storage.dart'
    if (dart.library.js_interop) '../services/placement_image_storage_web.dart';
import '../services/project_store.dart';
import '../widgets/before_after_slider.dart';
import '../widgets/design_screen_layout.dart';
import '../widgets/primary_button.dart';
import '../widgets/room_progress_indicator.dart';
import 'glb_placement_editor.dart';
import 'placement_editor_screen.dart';

class RoomRemovalResultScreen extends StatefulWidget {
  const RoomRemovalResultScreen({super.key, required this.draft});

  final RoomDesignProject draft;

  @override
  State<RoomRemovalResultScreen> createState() =>
      _RoomRemovalResultScreenState();
}

class _RoomRemovalResultScreenState extends State<RoomRemovalResultScreen> {
  bool _busy = false, _saved = false;
  String? _error;

  Future<void> _save({bool edit = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final newPaths = <String>[];
    try {
      final draft = widget.draft;
      final outputId = draft.workingImageId!;
      final store = ProjectStore.instance;
      await store.load();
      final projectId = draft.projectId ?? 'local-removal-$outputId';
      final existing = store.find(projectId);
      if (existing?.backgroundImageId != outputId) {
        final now = DateTime.now().millisecondsSinceEpoch / 1000;
        var originalPath = draft.sourceImage.path;
        var emptyPath = draft.workingImage.path;
        if (kIsWeb) {
          originalPath = await storePlacementImage(draft.sourceImage.bytes);
          newPaths.add(originalPath);
          emptyPath = await storePlacementImage(draft.workingImage.bytes);
          newPaths.add(emptyPath);
        }
        await store.put(
          SavedDesignProject(
            id: projectId,
            name: existing?.name ?? 'Миний өрөө',
            jobId: existing?.jobId ?? '',
            sourceImageId: draft.sourceImageId!,
            outputImageId: outputId,
            preferences: draft.preferences,
            created: existing?.created ?? now,
            updated: existing == null ? null : now,
            placements: existing?.placements ?? const [],
            roomId: draft.roomId,
            backgroundImageId: outputId,
            originalPath: originalPath,
            emptyPath: emptyPath,
            previewPath: emptyPath,
            roomWidthMeters: existing?.roomWidthMeters,
            roomLengthMeters: existing?.roomLengthMeters,
          ),
        );
        newPaths.clear();
      }
      draft.projectId = projectId;
      if (!kIsWeb) await DesignDraftStore.save(draft);
      if (!mounted) return;
      setState(() => _saved = true);
      if (edit) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => supportsGlbPhotoEditor
                ? GlbPlacementEditor(
                    projectId: projectId,
                    background: draft.workingImage,
                  )
                : PlacementEditorScreen(projectId: projectId),
          ),
        );
      }
    } catch (_) {
      for (final path in newPaths) {
        try {
          await deletePlacementImage(path);
        } catch (_) {
          // Keep the original save error.
        }
      }
      if (mounted) {
        setState(() => _error = 'Өрөөг хадгалж чадсангүй. Дахин оролдоно уу.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DesignScreenLayout(
    title: 'Тавилга арилгасан өрөө',
    children: [
      const RoomProgressIndicator(step: 4),
      const SizedBox(height: 24),
      BeforeAfterSlider(
        before: widget.draft.sourceImage.bytes,
        after: widget.draft.workingImage.bytes,
        fit: BoxFit.contain,
      ),
      const SizedBox(height: 16),
      if (_error != null)
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      PrimaryButton(
        label: 'Дахин боловсруулах',
        secondary: true,
        onPressed: _busy ? null : () => Navigator.pop(context, true),
      ),
      const SizedBox(height: 12),
      PrimaryButton(
        label: _saved ? 'Өрөө хадгалагдсан' : 'Өрөөг хадгалах',
        onPressed: _busy || _saved ? null : _save,
      ),
      const SizedBox(height: 12),
      PrimaryButton(
        label: 'Тавилга байрлуулах',
        secondary: true,
        onPressed: _busy ? null : () => _save(edit: true),
      ),
      if (_busy) const LinearProgressIndicator(),
    ],
  );
}
