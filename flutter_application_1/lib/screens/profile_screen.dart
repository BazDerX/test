import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/project_store.dart';
import '../services/order_request_service.dart';
import '../services/furniture_store.dart';
import '../models/design_preferences.dart';
import '../theme/app_theme.dart';
import '../widgets/sanaa_panels.dart';
import '../widgets/profile_navigation.dart';
import '../widgets/placeholder_page.dart';
import 'order_history_screen.dart';
import 'order_status_screen.dart';
import 'furniture_companies_screen.dart';
import 'profile_tools_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<ProfileScreen> createState() => _ProfileState();
}

class _ProfileState extends State<ProfileScreen> {
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await Future.wait([
        AuthService.instance.loadProfile(),
        ProjectStore.instance.load(),
        OrderHistoryStore.instance.load(),
      ]);
    } catch (_) {
      if (mounted) setState(() => error = 'Мэдээллийг уншиж чадсангүй.');
    }
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Гарах уу?'),
        content: const Text('Та бүртгэлээсээ гарахдаа итгэлтэй байна уу?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Болих'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Гарах'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    AuthService.instance.logout();
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil('/', (_) => false);
  }

  void open(Widget screen) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => screen));
  Widget menu(
    IconData icon,
    String title,
    VoidCallback action, {
    String? subtitle,
  }) => InkWell(
    onTap: action,
    child: Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFFEAF2ED),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: AppTheme.green),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: SanaaPanel.secondary,
                    ),
                  ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: SanaaPanel.secondary,
          ),
        ],
      ),
    ),
  );

  Widget _group(List<Widget> items) => SanaaPanel(
    child: Column(
      children: [
        for (final (index, item) in items.indexed) ...[
          if (index > 0)
            const Divider(
              height: 1,
              indent: 14,
              endIndent: 14,
              color: AppTheme.border,
            ),
          item,
        ],
      ],
    ),
  );

  Widget _stat(int count, String label) => Expanded(
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$count',
            style: const TextStyle(
              fontSize: 30,
              height: 1.08,
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(
            text: '\n$label',
            semanticsLabel: ' $label',
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Color(0xFFE0EEE5),
            ),
          ),
        ],
      ),
      style: const TextStyle(color: Colors.white),
    ),
  );

  Widget _summary(AuthService user) {
    final avatar = Container(
      width: 54,
      height: 54,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppTheme.green,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Text(
        user.displayName.isEmpty ? '?' : user.displayName.characters.first,
        style: const TextStyle(
          fontSize: 25,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          user.displayName,
          style: const TextStyle(
            fontSize: 20,
            height: 1.25,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          user.email.isEmpty ? 'Имэйл бүртгээгүй' : user.email,
          style: _info,
        ),
        Text(user.phone.isEmpty ? 'Утас бүртгээгүй' : user.phone, style: _info),
      ],
    );
    final edit = IconButton(
      tooltip: 'Профайл засах',
      onPressed: () => open(const EditProfileScreen()),
      style: _iconStyle(SanaaPanel.background),
      icon: const Icon(Icons.edit_outlined, size: 18, color: AppTheme.green),
    );
    return SanaaPanel(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth < MediaQuery.textScalerOf(context).scale(240)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [avatar, edit],
                  ),
                  const SizedBox(height: 10),
                  details,
                ],
              );
            }
            return Row(
              children: [
                avatar,
                const SizedBox(width: 12),
                Expanded(child: details),
                const SizedBox(width: 6),
                edit,
              ],
            );
          },
        ),
      ),
    );
  }

  static const _info = TextStyle(
    fontSize: 12,
    height: 1.45,
    color: SanaaPanel.secondary,
  );

  ButtonStyle _iconStyle(Color color) => IconButton.styleFrom(
    backgroundColor: color,
    minimumSize: const Size.square(44),
    side: const BorderSide(color: SanaaPanel.outline),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      AuthService.instance,
      ProjectStore.instance,
      OrderHistoryStore.instance,
      FurnitureStore.instance,
    ]),
    builder: (context, _) {
      final user = AuthService.instance;
      final orders = OrderHistoryStore.instance;
      final recent = orders.items.firstOrNull;
      return Scaffold(
        backgroundColor: SanaaPanel.background,
        bottomNavigationBar: widget.embedded ? null : const ProfileNavigation(),
        body: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Буцах',
                          icon: const Icon(Icons.arrow_back_rounded, size: 21),
                          color: AppTheme.green,
                          alignment: Alignment.centerLeft,
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        const Expanded(
                          child: Text(
                            'Профайл',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (error != null) Text(error!),
                    if (orders.error != null) Text(orders.error!),
                    _summary(user),
                    SanaaPanel(
                      accent: true,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                _stat(
                                  ProjectStore.instance.items
                                      .where((p) => p.saved)
                                      .length,
                                  'хадгалсан төсөл',
                                ),
                                Container(
                                  width: 1,
                                  height: 38,
                                  color: Colors.white24,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                ),
                                _stat(orders.items.length, 'захиалгын хүсэлт'),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 9),
                              child: Divider(height: 1, color: Colors.white24),
                            ),
                            if (recent == null)
                              const Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 6,
                                    color: Color(0xFFACDAB8),
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Захиалгын хүсэлт одоогоор алга.',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                textColor: Colors.white,
                                title: Text(recent.orderId),
                                subtitle: Text(
                                  '${recent.statusLabel}\n${orderCompanyName(recent.companyId)} · ${formatMoney(recent.subtotal)} ₮\nХүсэлтийн төлөв харах →',
                                ),
                                onTap: () => open(
                                  OrderStatusScreen(orderId: recent.orderId),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    _group([
                      menu(
                        Icons.assignment_outlined,
                        'Миний захиалгууд',
                        () => open(const OrderHistoryScreen()),
                      ),
                      menu(
                        Icons.favorite_border,
                        'Таалагдсан тавилга',
                        () => open(const FavoriteFurnitureScreen()),
                        subtitle:
                            'Хадгалсан тавилга: ${FurnitureStore.instance.favoriteCount}',
                      ),
                      menu(
                        Icons.storefront_outlined,
                        'Тавилгын компаниуд',
                        () => open(const FurnitureCompaniesScreen()),
                      ),
                    ]),
                    _group([
                      menu(
                        Icons.notifications_none,
                        'Мэдэгдэл',
                        () => open(
                          const PlaceholderPage(
                            title: 'Мэдэгдэл',
                            description: 'Мэдэгдэл одоогоор алга. Түлхэх мэдэгдлийн үйлчилгээ холбогдоогүй.',
                          ),
                        ),
                      ),
                      menu(
                        Icons.settings_outlined,
                        'Тохиргоо, нууцлал',
                        () => open(const ProfileSettingsScreen()),
                      ),
                      menu(
                        Icons.help_outline,
                        'Тусламж, холбоо барих',
                        () => open(
                          const PlaceholderPage(
                            title: 'Тусламж, холбоо барих',
                            description: 'Өрөөний зураг оруулж тохижуулаад төслөө хадгална уу. Тавилгыг сагсанд нэмж хүсэлтээ төхөөрөмждөө түр хадгалж болно.\nТусламжийн утас, имэйл тохируулаагүй байна.',
                          ),
                        ),
                      ),
                    ]),
                    FilledButton.icon(
                      onPressed: _confirmLogout,
                      icon: const Icon(Icons.logout_rounded, size: 17),
                      label: const Text('Гарах'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        backgroundColor: const Color(0xFFFFF8F6),
                        foregroundColor: const Color(0xFFB6362D),
                        side: const BorderSide(color: Color(0xFFF2D4CC)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Center(
                        child: Text('Sanaa · Хувилбар 1.0', style: _info),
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
