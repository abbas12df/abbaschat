import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../core/theme/nisaba_theme.dart';
import '../../../core/widgets/nisaba_card.dart';
import '../services/settings_service.dart';
import '../../../../main.dart';

class AppearanceSettingsScreen extends ConsumerStatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  ConsumerState<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState
    extends ConsumerState<AppearanceSettingsScreen> {
  String _selectedMode = 'system';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = ref.read(settingsServiceProvider);
    await settings.init();

    if (mounted) {
      setState(() {
        _selectedMode = settings.themeMode;
        _isLoading = false;
      });
    }
  }

  Future<void> _updateTheme(String mode) async {
    HapticFeedback.selectionClick();
    setState(() => _selectedMode = mode);
    await ref.read(settingsServiceProvider).setThemeMode(mode);

    final themeMode = mode == 'light'
        ? ThemeMode.light
        : mode == 'dark'
            ? ThemeMode.dark
            : ThemeMode.system;

    ref.read(themeModeProvider.notifier).state = themeMode;
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('المظهر والسمة')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF0EA5E9).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF0EA5E9).withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0EA5E9).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.palette_rounded,
                    color: Color(0xFF0EA5E9),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'تصميم مريح وأنيق',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'اختر النمط البصري المناسب لعينيك وظروف الإضاءة المحيطة.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section Title
          _buildSectionTitle(context, 'الوضع البصري'),
          const SizedBox(height: 12),

          // Visual Mockup Cards Row
          Row(
            children: [
              Expanded(
                child: _buildVisualThemeCard(
                  title: 'تلقائي',
                  subtitle: 'النظام',
                  mode: 'system',
                  icon: Icons.brightness_auto_rounded,
                  isSplit: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildVisualThemeCard(
                  title: 'فاتح',
                  subtitle: 'نهاري',
                  mode: 'light',
                  icon: Icons.light_mode_rounded,
                  cardColor: const Color(0xFFF8FAFC),
                  textColor: const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildVisualThemeCard(
                  title: 'داكن',
                  subtitle: 'ليلي',
                  mode: 'dark',
                  icon: Icons.dark_mode_rounded,
                  cardColor: const Color(0xFF0F172A),
                  textColor: const Color(0xFFF8FAFC),
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          // Detailed List Cards
          _buildSectionTitle(context, 'خيارات السمة'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildThemeListTile(
                  title: 'تلقائي (حسب إعدادات النظام)',
                  subtitle: 'يتبع توفير الطاقة والوضع الليلي لنظام التشغيل',
                  value: 'system',
                  icon: Icons.brightness_auto_rounded,
                  iconColor: const Color(0xFF8B5CF6),
                  showDivider: true,
                ),
                _buildThemeListTile(
                  title: 'الوضع الفاتح',
                  subtitle: 'إضاءة ساطعة ووضوح عالي في ضوء النهار',
                  value: 'light',
                  icon: Icons.wb_sunny_rounded,
                  iconColor: const Color(0xFFF59E0B),
                  showDivider: true,
                ),
                _buildThemeListTile(
                  title: 'الوضع الداكن',
                  subtitle: 'مريح للعينين وموفر لاستهلاك بطارية شاشات OLED',
                  value: 'dark',
                  icon: Icons.nightlight_round,
                  iconColor: const Color(0xFF6366F1),
                  showDivider: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // OLED tip card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.4,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.battery_charging_full_rounded,
                  color: NisabaTheme.success,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'نصيحة: يساعد الوضع الداكن في توفير ما يصل إلى 30% من طاقة البطارية على شاشات AMOLED و OLED.',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ).animate().fadeIn(duration: 250.ms),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisualThemeCard({
    required String title,
    required String subtitle,
    required String mode,
    required IconData icon,
    Color? cardColor,
    Color? textColor,
    bool isSplit = false,
  }) {
    final isSelected = _selectedMode == mode;
    final theme = Theme.of(context);

    return InkWell(
      onTap: () => _updateTheme(mode),
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 130,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: isSelected ? 2.0 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: theme.colorScheme.primary.withValues(alpha: 0.2),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: Stack(
            children: [
              // Mockup Background
              if (isSplit)
                Row(
                  children: [
                    Expanded(
                      child: Container(color: const Color(0xFFF8FAFC)),
                    ),
                    Expanded(
                      child: Container(color: const Color(0xFF0F172A)),
                    ),
                  ],
                )
              else
                Container(color: cardColor ?? theme.colorScheme.surface),

              // Mockup UI Bars
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Icon(
                          icon,
                          size: 20,
                          color: isSplit
                              ? const Color(0xFF6366F1)
                              : (mode == 'light'
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF818CF8)),
                        ),
                        if (isSelected)
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: isSplit
                            ? (theme.brightness == Brightness.dark
                                ? Colors.white
                                : Colors.black)
                            : textColor,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: isSplit
                            ? (theme.brightness == Brightness.dark
                                ? Colors.white70
                                : Colors.black54)
                            : (textColor?.withValues(alpha: 0.7) ??
                                theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThemeListTile({
    required String title,
    required String subtitle,
    required String value,
    required IconData icon,
    required Color iconColor,
    required bool showDivider,
  }) {
    final isSelected = _selectedMode == value;
    final theme = Theme.of(context);

    return Column(
      children: [
        InkWell(
          onTap: () => _updateTheme(value),
          borderRadius: BorderRadius.circular(NisabaTheme.radiusL),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 22, color: iconColor),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight:
                              isSelected ? FontWeight.bold : FontWeight.w600,
                          color: isSelected ? theme.colorScheme.primary : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  isSelected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: isSelected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outlineVariant,
                  size: 22,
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
