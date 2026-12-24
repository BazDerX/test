import 'dart:async';

import 'package:flutter/material.dart';

import '../models/design_preferences.dart';
import '../models/room_design_project.dart';
import '../services/ai_api_service.dart';
import '../services/design_draft_store.dart';
import '../theme/app_theme.dart';
import '../widgets/design_screen_layout.dart';
import '../widgets/primary_button.dart';
import '../widgets/room_image_preview.dart';
import '../widgets/room_progress_indicator.dart';
import 'ai_processing_screen.dart';

class AiInteriorScreen extends StatefulWidget {
  const AiInteriorScreen({super.key, required this.draft, this.api});

  final RoomDesignProject draft;
  final AiApiService? api;

  @override
  State<AiInteriorScreen> createState() => _AiInteriorScreenState();
}

class _AiInteriorScreenState extends State<AiInteriorScreen> {
  late final _draft = widget.draft.workflow == DesignWorkflow.generation
      ? widget.draft
      : widget.draft.fromSource(DesignWorkflow.generation);
  late final _prompt = TextEditingController(
    text:
        _draft.preferences.roomType == 'bedroom' &&
            _draft.preferences.prompt == const DesignPreferences().prompt
        ? 'Модон ор, цагаан хөнжил, зөөлөн гэрэлтэй тухтай унтлагын өрөө.'
        : _draft.preferences.prompt,
  );
  Timer? _saveDelay;
  String? _error;
  bool _opening = false;

  void _updatePrompt(String value) {
    _draft.preferences = _draft.preferences.copyWith(prompt: value);
    _saveDelay?.cancel();
    _saveDelay = Timer(const Duration(milliseconds: 600), _persist);
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _persist() async {
    try {
      await DesignDraftStore.save(_draft);
    } catch (_) {
      // The current session can still generate and save a project.
    }
  }

  @override
  void dispose() {
    if (_saveDelay?.isActive == true) {
      _saveDelay!.cancel();
      unawaited(_persist());
    }
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_opening) return;
    final prompt = _prompt.text.trim();
    if (prompt.length < 5) {
      setState(
        () => _error = 'Хүссэн интерьерээ 5-аас доошгүй тэмдэгтээр бичнэ үү.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    _saveDelay?.cancel();
    final preferences = _draft.preferences;
    _draft.preferences = preferences.copyWith(
      prompt: prompt,
      seed: _draft.previousJobIds.isEmpty
          ? preferences.seed
          : (preferences.seed + 1) % 0x100000000,
    );
    unawaited(_persist());
    setState(() => _opening = true);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AiProcessingScreen(draft: _draft, api: widget.api),
      ),
    );
    if (mounted) setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) => DesignScreenLayout(
    title: 'AI-аар интерьер үүсгэх',
    children: [
      const RoomProgressIndicator(workflow: DesignWorkflow.generation, step: 3),
      const SizedBox(height: 20),
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: RoomImagePreview(image: _draft.sourceImage, fit: BoxFit.cover),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        _draft.preferences.summary,
        style: const TextStyle(
          color: AppTheme.green,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _prompt,
        minLines: 4,
        maxLines: 8,
        maxLength: 2000,
        onChanged: _updatePrompt,
        decoration: InputDecoration(
          labelText: 'Хүссэн интерьерээ бичээрэй',
          alignLabelWithHint: true,
          errorText: _error,
        ),
      ),
      const SizedBox(height: 16),
      PrimaryButton(
        label: 'Шинэ интерьер үүсгэх',
        onPressed: _opening ? null : _generate,
      ),
    ],
  );
}
