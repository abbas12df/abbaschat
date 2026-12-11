import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/layout/responsive_utils.dart';
import '../../../core/theme/nisaba_theme.dart';
import '../../../core/widgets/nisaba_card.dart';
import '../../../main.dart';
import 'about_screen.dart';
import 'account_settings_screen.dart';
import 'appearance_settings_screen.dart';
import 'language_settings_screen.dart';
import 'notifications_settings_screen.dart';
import 'privacy_settings_screen.dart';
import 'security_settings_screen.dart';
import 'storage_settings_screen.dart';

class SettingsScreen extends ConsumerWidget {
  final bool isEmbedded;
  const SettingsScreen({super.key, this.isEmbedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLargeScreen = ResponsiveUtils.isLargeScreen(context);
    final isTv = ResponsiveUtils.isTv(context);
    final themeMode = ref.watch(themeModeProvider);

    final appearanceSubtitle = switch (themeMode) {
      ThemeMode.light => 'الوضع الفاتح',
      ThemeMode.dark => 'الوضع الداكن',
      ThemeMode.system => 'تلقائي (حسب النظام)',
    };

    final sections = _buildSections(appearanceSubtitle);

    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعدادات'),
        centerTitle: false,
        automaticallyImplyLeading: !isEmbedded,
      ),
      body: isLargeScreen
          ? _buildLargeView(context, sections, isTv)
          : _buildMobileView(context, sections),
    );
  }

  List<_SettingsSection> _buildSections(String appearanceSubtitle) {
    return [
      _SettingsSection(
        title: 'الحساب',
        items: [
          _SettingItem(
            icon: Icons.person_rounded,
            iconColor: const Color(0xFF6366F1), // Indigo
            title: 'الحساب',
            subtitle: 'البريد، كلمة المرور وبيانات الهوية',
            destination: const AccountSettingsScreen(),
          ),
        ],
      ),
      _SettingsSection(
        title: 'الخصوصية والأمان',
        items: [
          _SettingItem(
            icon: Icons.lock_rounded,
            iconColor: const Color(0xFF10B981), // Emerald
            title: 'الخصوصية',
            subtitle: 'حالة الاتصال، مؤشر الكتابة وإيصالات القراءة',
            destination: const PrivacySettingsScreen(),
          ),
          _SettingItem(
            icon: Icons.shield_rounded,
            iconColor: const Color(0xFFF59E0B), // Amber
            title: 'الأمان',
            subtitle: 'قفل التطبيق، حماية الشاشة وتدوير المفاتيح',
            destination: const SecuritySettingsScreen(),
          ),
        ],
      ),
      _SettingsSection(
        title: 'البيانات والتخزين',
        items: [
          _SettingItem(
            icon: Icons.pie_chart_rounded,
            iconColor: const Color(0xFF8B5CF6), // Purple
            title: 'التخزين والبيانات',
            subtitle: 'إدارة الذاكرة، تفريغ الكاش وتصدير المحادثات',
            destination: const StorageSettingsScreen(),
          ),
        ],
      ),
      _SettingsSection(
        title: 'تفضيلات التطبيق',
        items: [
          _SettingItem(
            icon: Icons.notifications_active_rounded,
            iconColor: const Color(0xFFEC4899), // Pink / Rose
            title: 'الإشعارات',
            subtitle: 'التنبيهات، الأصوات وساعات عدم الإزعاج',
            destination: const NotificationsSettingsScreen(),
          ),
          _SettingItem(
            icon: Icons.palette_rounded,
            iconColor: const Color(0xFF0EA5E9), // Sky Blue
            title: 'المظهر',
            subtitle: appearanceSubtitle,
            destination: const AppearanceSettingsScreen(),
          ),
          _SettingItem(
            icon: Icons.language_rounded,
            iconColor: const Color(0xFF14B8A6), // Teal
            title: 'اللغة',
            subtitle: 'العربية (اللغة الافتراضية)',
            destination: const LanguageSettingsScreen(),
          ),
          _SettingItem(
            icon: Icons.info_rounded,
            iconColor: const Color(0xFF64748B), // Slate
            title: 'حول التطبيق',
            subtitle: 'إصدار التطبيق، التراخيص وضمان التشفير',
            destination: const AboutScreen(),
          ),
        ],
      ),
    ];
  }

  Widget _buildProfileHeader(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final initial = (user?.displayName?.trim().isNotEmpty == true
            ? user!.displayName!.trim()[0]
            : (user?.email?.trim().isNotEmpty == true
                ? user!.email!.trim()[0]
                : 'م'))
        .toUpperCase();

    return NisabaCard(
      onTap: () => _open(context, const AccountSettingsScreen()),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          // Avatar with subtle glow ring
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [NisabaTheme.primary, NisabaTheme.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: CircleAvatar(
              radius: 26,
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
              backgroundImage: user?.photoURL != null
                  ? NetworkImage(user!.photoURL!)
                  : null,
              onBackgroundImageError: user?.photoURL != null
                  ? (exception, stackTrace) {}
                  : null,
              child: Text(
                initial,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          // User Details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        user?.displayName?.isNotEmpty == true
                            ? user!.displayName!
                            : 'مستخدم نيسابا',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.verified_rounded,
                      size: 16,
                      color: NisabaTheme.secondary,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  user?.email ?? 'غير محدد',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                // Security status badge
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: NisabaTheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: NisabaTheme.success,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'حساب محمي بتشفير E2EE',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            isRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
            size: 22,
            color: theme.colorScheme.outline,
          ),
        ],
      ),
    );
  }

  Widget _buildMobileView(
    BuildContext context,
    List<_SettingsSection> sections,
  ) {
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _buildProfileHeader(context),
        const SizedBox(height: 20),
        ...sections.map((section) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Section Title with accent capsule
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 4,
                        height: 14,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        section.title,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                // Section Card
                NisabaCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: section.items.asMap().entries.map((entry) {
                      final index = entry.key;
                      final item = entry.value;
                      final isLast = index == section.items.length - 1;

                      return _SettingsRow(item: item, showDivider: !isLast);
                    }).toList(),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildLargeView(
    BuildContext context,
    List<_SettingsSection> sections,
    bool isTv,
  ) {
    final allItems = sections.expand((s) => s.items).toList();

    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
              child: _buildProfileHeader(context),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(24),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate((context, index) {
                final item = allItems[index];
                return _SettingsGridTile(
                  item: item,
                  autofocus: isTv && index == 0,
                );
              }, childCount: allItems.length),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: isTv ? 3 : 2,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                mainAxisExtent: 96,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Row for mobile settings ─────────────────────────────────────────────────

class _SettingsRow extends StatelessWidget {
  final _SettingItem item;
  final bool showDivider;

  const _SettingsRow({required this.item, this.showDivider = true});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return Column(
      children: [
        InkWell(
          onTap: () => _open(context, item.destination),
          borderRadius: BorderRadius.circular(NisabaTheme.radiusL),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                // Themed Squircle Icon Container
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: item.iconColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    item.icon,
                    size: 22,
                    color: item.iconColor,
                  ),
                ),
                const SizedBox(width: 14),
                // Text details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  isRtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  size: 20,
                  color: theme.colorScheme.outline.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            indent: 68,
            endIndent: 16,
            color: theme.dividerColor.withValues(alpha: 0.5),
          ),
      ],
    );
  }
}

// ─── Grid tile for large screens ─────────────────────────────────────────────

class _SettingsGridTile extends StatefulWidget {
  final _SettingItem item;
  final bool autofocus;

  const _SettingsGridTile({required this.item, this.autofocus = false});

  @override
  State<_SettingsGridTile> createState() => _SettingsGridTileState();
}

class _SettingsGridTileState extends State<_SettingsGridTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return FocusableActionDetector(
      autofocus: widget.autofocus,
      onFocusChange: (focused) => setState(() => _focused = focused),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _open(context, widget.item.destination);
            return null;
          },
        ),
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: _focused
              ? theme.colorScheme.primary.withValues(alpha: 0.08)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          border: Border.all(
            color: _focused
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            width: _focused ? 1.5 : 1.0,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _open(context, widget.item.destination),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: widget.item.iconColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    widget.item.icon,
                    size: 24,
                    color: widget.item.iconColor,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.item.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  isRtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  size: 20,
                  color: theme.colorScheme.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

void _open(BuildContext context, Widget destination) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => destination));
}

class _SettingsSection {
  final String title;
  final List<_SettingItem> items;

  const _SettingsSection({required this.title, required this.items});
}

class _SettingItem {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget destination;

  const _SettingItem({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.destination,
  });
}
