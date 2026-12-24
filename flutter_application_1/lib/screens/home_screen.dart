import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/sanaa_panels.dart';
import '../widgets/bottom_navigation.dart';
import '../widgets/furniture_card.dart';
import '../widgets/placeholder_page.dart';
import '../services/design_draft_store.dart';
import 'style_selection_screen.dart';
import 'projects_screen.dart';
import 'project_details_screen.dart';
import '../services/project_store.dart';
import '../widgets/project_image.dart';
import '../services/furniture_store.dart';
import '../models/design_preferences.dart';
import '../models/room_design_project.dart';
import '../widgets/furniture_cart_button.dart';
import 'furniture_listing_screen.dart';
import 'furniture_details_screen.dart';
import 'profile_screen.dart';
import 'furnish_options.dart';
import 'furniture_removal_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late int _selected = widget.initialTab;
  final _furniture = FurnitureStore.instance;
  Future<void> _resumeDesign() async {
    final draft = await DesignDraftStore.load();
    if (!mounted) return;
    if (draft == null) {
      Navigator.pushNamed(context, '/room-design');
    } else {
      if (draft.workflow == null) {
        final hasRemoval =
            draft.cleaned ||
            draft.masks.isNotEmpty ||
            draft.acceptedMaskIds.isNotEmpty;
        draft.workflow = hasRemoval
            ? DesignWorkflow.furniture
            : DesignWorkflow.generation;
        if (hasRemoval) draft.previousJobIds.clear();
      }
      Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => draft.workflow == DesignWorkflow.furniture
              ? FurnitureRemovalScreen(draft: draft)
              : StyleSelectionScreen(draft: draft),
        ),
      );
    }
  }

  void _detail(String title, String description) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PlaceholderPage(title: title, description: description),
    ),
  );
  Widget _section(String title, String action, VoidCallback onTap) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            height: 1.25,
          ),
        ),
      ),
      TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          alignment: Alignment.centerRight,
        ),
        child: Text(
          action,
          style: const TextStyle(
            fontFamily: 'Roboto',
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
  Widget _photo(String asset, double ratio) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: AspectRatio(
      aspectRatio: ratio,
      child: Image.asset('assets/images/$asset.png', fit: BoxFit.cover),
    ),
  );
  Widget _products() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: List.generate(
      2,
      (i) => Expanded(
        child: Padding(
          padding: EdgeInsets.only(left: i == 1 ? 7 : 0, right: i == 0 ? 7 : 0),
          child: FurnitureCard(
            key: ValueKey(_furniture.products[i].id),
            images: _furniture.products[i].imagePaths,
            name: _furniture.products[i].name,
            price: _furniture.products[i].hasKnownPrice
                ? '${formatMoney(_furniture.products[i].price)} ₮'
                : 'Үнэ тодорхойгүй',
            company: _furniture.products[i].company,
            has3DModel: _furniture.products[i].modelAvailable,
            favorite: _furniture.isFavorite(_furniture.products[i].id),
            onFavorite: () =>
                _furniture.toggleFavorite(_furniture.products[i].id),
            onTap: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    FurnitureDetailsScreen(product: _furniture.products[i]),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  late final _projectsReady = ProjectStore.instance.load();

  Widget _project() => FutureBuilder<void>(
    future: _projectsReady,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Text('Төслүүдийг уншиж чадсангүй.');
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final store = ProjectStore.instance;
      return ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          SavedDesignProject? latest;
          for (final item in store.items) {
            if (item.saved &&
                (latest == null ||
                    (item.updated ?? item.created) >
                        (latest.updated ?? latest.created))) {
              latest = item;
            }
          }
          if (latest == null) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Хадгалсан төсөл алга.',
                style: TextStyle(
                  color: SanaaPanel.secondary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
            );
          }
          return _projectCard(latest);
        },
      );
    },
  );

  Widget _projectCard(SavedDesignProject project) {
    final style = project.preferences.style;
    final date = DateTime.fromMillisecondsSinceEpoch(
      ((project.updated ?? project.created) * 1000).round(),
    );
    return SanaaPanel(
      child: InkWell(
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => ProjectDetailsScreen(projectId: project.id),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 353 / 212,
                child: ProjectImage(
                  key: ValueKey(project.id),
                  path:
                      project.previewPath ??
                      project.emptyPath ??
                      project.originalPath,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 12, 15, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          project.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        date.toString().substring(0, 10),
                        style: const TextStyle(
                          fontSize: 11,
                          color: SanaaPanel.secondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${DesignPreferences.styles[style] ?? style} · ${project.placements.length} тавилга · Хадгалсан',
                    style: const TextStyle(fontSize: 12, color: AppTheme.green),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _home() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Keep the cart row height while compensating for the PNG's clear margins.
          SizedBox(
            width: 44,
            height: 48,
            child: OverflowBox(
              minWidth: 84,
              maxWidth: 84,
              minHeight: 84,
              maxHeight: 84,
              alignment: const Alignment(0.11, -0.12),
              child: Image.asset(
                'assets/images/sanaa_logo_s.png',
                fit: BoxFit.contain,
                semanticLabel: 'Sanaa',
              ),
            ),
          ),
          Flexible(child: FurnitureCartButton(store: _furniture, pill: true)),
        ],
      ),
      const SizedBox(height: 18),
      Text(
        'Сайн уу, ${AuthService.instance.displayName} 👋',
        style: const TextStyle(
          fontSize: 28,
          fontFamilyFallback: ['Noto Color Emoji', 'Segoe UI Emoji'],
          height: 1.25,
          fontWeight: FontWeight.w600,
          letterSpacing: -.6,
        ),
      ),
      const SizedBox(height: 4),
      const Text(
        'Өнөөдөр гэртээ шинэ өнгө нэмье.',
        style: TextStyle(color: SanaaPanel.secondary, fontSize: 14),
      ),
      const SizedBox(height: 18),
      SanaaPanel(
        accent: true,
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Таны өрөөний шинэ боломж.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  height: 1.25,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Камераар скан хийх эсвэл өрөөний зургаа оруулаарай.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: Color(0xFFE0EEE5),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pushNamed(context, '/room-design'),
                  icon: const Icon(Icons.crop_free, size: 18),
                  label: const Text('Өрөөгөө тохижуулах'),
                  style: FilledButton.styleFrom(
                    backgroundColor: SanaaPanel.mint,
                    foregroundColor: AppTheme.green,
                    minimumSize: const Size.fromHeight(46),
                    textStyle: const TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      _section(
        'Үргэлжлүүлэх',
        'Бүх төсөл',
        () => setState(() => _selected = 3),
      ),
      const SizedBox(height: 4),
      _project(),
      const SizedBox(height: 12),
      _section(
        'Танд зориулсан санаа',
        'Бүгд',
        () => _detail(
          'Танд зориулсан санаа',
          'Санааны цуглуулга удахгүй нэмэгдэнэ.',
        ),
      ),
      const SizedBox(height: 4),
      SanaaPanel(
        child: InkWell(
          onTap: () => _detail(
            'Амрах орон зайн дулаан мэдрэмж',
            'Дулаан өнгө, байгалийн материал — өдөр тутмын тайван орон зай.',
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _photo('bedroom', 342 / 191),
              const Padding(
                padding: EdgeInsets.fromLTRB(15, 12, 15, 4),
                child: Text(
                  'Амрах орон зайн дулаан мэдрэмж',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(15, 0, 15, 14),
                child: Text(
                  'Дулаан өнгө, байгалийн материал — өдөр тутмын тайван орон зай.',
                  style: TextStyle(fontSize: 13, color: SanaaPanel.secondary),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      _section(
        'Онцлох тавилга',
        'Дэлгэрэнгүй',
        () => setState(() => _selected = 1),
      ),
      const SizedBox(height: 4),
      _products(),
    ],
  );
  Widget _destination() {
    if (_selected == 0) return _home();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          SanaaBottomNavigation.labels[_selected],
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 24),
        if (_selected == 1) _products(),
        if (_selected == 3) ...[
          FilledButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const ProjectsScreen()),
            ),
            child: const Text('Хадгалсан AI төслүүд'),
          ),
          TextButton(
            onPressed: _resumeDesign,
            child: const Text('Тохижуулалтын ноорог үргэлжлүүлэх'),
          ),
          const SizedBox(height: 16),
          _project(),
        ],
        if (_selected == 4) ...[
          Text(
            AuthService.instance.displayName,
            style: const TextStyle(fontSize: 22),
          ),
          const SizedBox(height: 12),
          const Text('Туршилтын горим · мэдээлэл зөвхөн түр хадгалагдана.'),
          const SizedBox(height: 16),
          Text('Хадгалсан тавилга: ${_furniture.favoriteCount}'),
          TextButton(
            onPressed: () =>
                Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false),
            child: const Text('Гарах'),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _furniture,
    builder: (context, _) => Scaffold(
      backgroundColor: _selected == 0 ? SanaaPanel.background : null,
      body: _selected == 4
          ? const ProfileScreen(embedded: true)
          : _selected == 3
          ? const ProjectsScreen(embedded: true)
          : _selected == 1
          ? FurnitureListingScreen(store: _furniture, embedded: true)
          : _selected == 2
          ? const FurnishOptions()
          : SafeArea(
              bottom: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: SingleChildScrollView(
                    key: ValueKey(_selected),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: _destination(),
                  ),
                ),
              ),
            ),
      bottomNavigationBar: SanaaBottomNavigation(
        selected: _selected,
        highlightSelection: true,
        onSelected: (i) => setState(() => _selected = i),
      ),
    ),
  );
}
