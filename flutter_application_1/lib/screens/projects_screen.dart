import 'package:flutter/material.dart';

import '../services/project_store.dart';
import '../services/ai_api_service.dart';
import '../models/room_design_project.dart';
import '../models/design_preferences.dart';
import '../widgets/design_screen_layout.dart';
import '../widgets/project_navigation.dart';
import '../widgets/project_image.dart';
import '../widgets/sanaa_panels.dart';
import '../theme/app_theme.dart';
import 'project_details_screen.dart';
import 'remote_projects_screen.dart';

Future<void> renameProject(BuildContext context, SavedDesignProject p) async {
  String name = p.name;
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Төслийн нэр'),
      content: TextFormField(
        initialValue: name,
        maxLength: 80,
        onChanged: (v) => name = v,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Болих'),
        ),
        TextButton(
          onPressed: () {
            if (name.trim().isNotEmpty) Navigator.pop(context, name.trim());
          },
          child: const Text('Хадгалах'),
        ),
      ],
    ),
  );
  if (result != null) await ProjectStore.instance.put(p.changed(name: result));
}

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, this.api, this.embedded = false});
  final AiApiService? api;
  final bool embedded;
  @override
  State<ProjectsScreen> createState() => _ProjectsState();
}

class _ProjectsState extends State<ProjectsScreen> {
  bool savedOnly = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await ProjectStore.instance.load();
    } catch (_) {
      if (mounted) setState(() => error = 'Төслүүдийг уншиж чадсангүй.');
    }
  }

  Widget _filter(String label, bool active, ValueChanged<bool> onSelected) =>
      ChoiceChip(
        label: Text(label),
        selected: active,
        onSelected: onSelected,
        showCheckmark: true,
        checkmarkColor: AppTheme.green,
        selectedColor: SanaaPanel.mint,
        backgroundColor: Colors.white,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        side: BorderSide(color: active ? SanaaPanel.mint : SanaaPanel.outline),
        labelStyle: TextStyle(
          color: active ? AppTheme.green : AppTheme.ink,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      );

  Widget _statusBadge(bool saved) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (saved) ...[
            const Icon(Icons.check_rounded, size: 16, color: AppTheme.green),
            const SizedBox(width: 8),
          ],
          Text(
            saved ? 'Хадгалсан' : 'Ноорог',
            style: const TextStyle(
              color: AppTheme.green,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _projectMenu(BuildContext context, SavedDesignProject p) =>
      PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert_rounded, size: 20),
        style: IconButton.styleFrom(
          foregroundColor: AppTheme.green,
          backgroundColor: const Color(0xFFEAF2ED),
          minimumSize: const Size.square(36),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onSelected: (v) async {
          try {
            if (v == 'rename') {
              await renameProject(context, p);
            } else {
              final yes = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Төслийг устгах уу?'),
                  content: Text(p.name),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Болих'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Устгах'),
                    ),
                  ],
                ),
              );
              if (yes == true) {
                await ProjectStore.instance.delete(p.id);
              }
            }
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Хадгалж чадсангүй.')),
              );
            }
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'rename', child: Text('Нэр өөрчлөх')),
          PopupMenuItem(value: 'delete', child: Text('Устгах')),
        ],
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ProjectStore.instance,
    builder: (context, _) {
      final items = ProjectStore.instance.items
          .where((p) => !savedOnly || p.saved)
          .toList();
      return DesignScreenLayout(
        title: 'Миний төсөл',
        bottomNavigationBar: widget.embedded ? null : const ProjectNavigation(),
        children: [
          _ProjectBanner(
            count: ProjectStore.instance.items.length,
            onCreate: () => Navigator.pushNamed(context, '/room-design'),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _filter(
                'Бүгд',
                !savedOnly,
                (_) => setState(() => savedOnly = false),
              ),
              _filter(
                'Хадгалсан',
                savedOnly,
                (_) => setState(() => savedOnly = true),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (error != null) Text(error!),
          if (!ProjectStore.instance.loaded && error == null)
            const CircularProgressIndicator(),
          if (ProjectStore.instance.loaded && items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Хадгалсан төсөл алга. Шинэ төсөл үүсгээрэй.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.ink, height: 1.5),
                ),
              ),
            ),
          for (final p in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SanaaPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ProjectDetailsScreen(
                            projectId: p.id,
                            api: widget.api,
                          ),
                        ),
                      ),

                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: AspectRatio(
                          aspectRatio: 353 / 214,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ProjectImage(path: p.previewPath),
                              Positioned(
                                top: 12,
                                left: 12,
                                child: _statusBadge(p.saved),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 3, 8, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.name,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                              _projectMenu(context, p),
                            ],
                          ),
                          Text(
                            '${DesignPreferences.styles[p.preferences.style]} · ${DateTime.fromMillisecondsSinceEpoch(((p.updated ?? p.created) * 1000).round()).toLocal().toString().substring(0, 16)} · ${p.placements.length} тавилга',
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: SanaaPanel.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => RemoteProjectsScreen(api: widget.api),
              ),
            ),
            child: const Text('Серверт хадгалсан төслүүд'),
          ),
        ],
      );
    },
  );
}

class _ProjectBanner extends StatelessWidget {
  const _ProjectBanner({required this.count, required this.onCreate});

  final int count;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 330;
      return ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            image: DecorationImage(
              image: AssetImage('assets/images/living_room.png'),
              fit: BoxFit.cover,
              alignment: Alignment(0, 0.45),
            ),
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment(1, -0.55),
                colors: [
                  Color(0x88FFFDF4),
                  Color(0x00FFFDF4),
                  Color(0x930E291F),
                ],
                stops: [0, .46, 1],
              ),
            ),
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(
                minHeight: (constraints.maxWidth * .75).clamp(240.0, 260.0),
              ),
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x000E291F),
                    Color(0x190E291F),
                    Color(0xAA0E291F),
                    Color(0xD90E291F),
                  ],
                  stops: [0, .28, .65, 1],
                ),
              ),

              child: DefaultTextStyle.merge(
                style: const TextStyle(color: Colors.white, height: 1.2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: compact ? 88 : 106,
                          height: compact ? 50 : 60,
                          child: Image.asset(
                            'assets/images/sanaa_logo.png',
                            fit: BoxFit.cover,
                            semanticLabel: 'SANAA',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '$count',
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Text(
                                'Нийт төсөл',
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Шинэ орон зайг төсөөл.',
                            style: TextStyle(
                              fontSize: compact ? 20 : 23,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Таны мөрөөдлийн интерьер эндээс эхэлнэ.',
                            style: TextStyle(fontSize: 13, height: 1.35),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: onCreate,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: AppTheme.green,
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.add, size: 20),
                            label: const Text('Шинэ төсөл үүсгэх'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
