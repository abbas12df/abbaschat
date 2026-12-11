import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../core/widgets/nisaba_card.dart';
import '../services/settings_service.dart';

class NotificationsSettingsScreen extends ConsumerStatefulWidget {
  const NotificationsSettingsScreen({super.key});

  @override
  ConsumerState<NotificationsSettingsScreen> createState() =>
      _NotificationsSettingsScreenState();
}

class _NotificationsSettingsScreenState
    extends ConsumerState<NotificationsSettingsScreen> {
  bool _notificationsEnabled = true;
  bool _soundEnabled = true;
  bool _vibrateEnabled = true;
  bool _showPreview = true;
  bool _dndEnabled = false;
  String _dndStart = '22:00';
  String _dndEnd = '08:00';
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
        _notificationsEnabled = settings.notificationsEnabled;
        _soundEnabled = settings.notificationSound;
        _vibrateEnabled = settings.notificationVibrate;
        _showPreview = settings.notificationPreview;
        _dndEnabled = settings.doNotDisturbEnabled;
        _dndStart = settings.doNotDisturbStart;
        _dndEnd = settings.doNotDisturbEnd;
        _isLoading = false;
      });
    }
  }

  Future<void> _updateNotifications(bool val) async {
    setState(() => _notificationsEnabled = val);
    await ref.read(settingsServiceProvider).setNotificationsEnabled(val);
  }

  Future<void> _updateSound(bool val) async {
    setState(() => _soundEnabled = val);
    await ref.read(settingsServiceProvider).setNotificationSound(val);

    if (val) {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.lightImpact();
    }
  }

  Future<void> _updateVibrate(bool val) async {
    setState(() => _vibrateEnabled = val);
    await ref.read(settingsServiceProvider).setNotificationVibrate(val);

    if (val) {
      HapticFeedback.mediumImpact();
    }
  }

  Future<void> _updatePreview(bool val) async {
    setState(() => _showPreview = val);
    await ref.read(settingsServiceProvider).setNotificationPreview(val);
  }

  Future<void> _updateDND(bool val) async {
    setState(() => _dndEnabled = val);
    await ref.read(settingsServiceProvider).setDoNotDisturbEnabled(val);
  }

  Future<void> _selectDNDTime(bool isStart) async {
    final time = isStart ? _dndStart : _dndEnd;
    final parts = time.split(':');
    final initialTime = TimeOfDay(
      hour: int.parse(parts[0]),
      minute: int.parse(parts[1]),
    );

    final selectedTime = await showTimePicker(
      context: context,
      initialTime: initialTime,
    );

    if (selectedTime != null) {
      final timeString =
          '${selectedTime.hour.toString().padLeft(2, '0')}:${selectedTime.minute.toString().padLeft(2, '0')}';

      setState(() {
        if (isStart) {
          _dndStart = timeString;
        } else {
          _dndEnd = timeString;
        }
      });

      final settings = ref.read(settingsServiceProvider);
      if (isStart) {
        await settings.setDoNotDisturbStart(timeString);
      } else {
        await settings.setDoNotDisturbEnd(timeString);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('الإشعارات والتنبيهات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Info banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFEC4899).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFFEC4899).withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEC4899).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.notifications_active_rounded,
                    color: Color(0xFFEC4899),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'إشعارات فورية موثوقة',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'تصلك الرسائل الجديدة فورياً مع حماية خصوصية المحتوى على شاشة القفل.',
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

          // Master Switch
          NisabaCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _notificationsEnabled
                        ? Icons.notifications_rounded
                        : Icons.notifications_off_rounded,
                    color: theme.colorScheme.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تفعيل الإشعارات',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'استلام تنبيهات الرسائل الواردة',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _notificationsEnabled,
                  onChanged: _updateNotifications,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Sub-options
          _buildSectionTitle(context, 'نغمة التنبيه والسلوك'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildToggleRow(
                  icon: Icons.music_note_rounded,
                  iconColor: const Color(0xFF6366F1),
                  title: 'أصوات التنبيه',
                  subtitle: 'تشغيل نغمة صوتية عند استلام رسالة جديدة',
                  value: _soundEnabled,
                  enabled: _notificationsEnabled,
                  onChanged: _updateSound,
                  showDivider: true,
                ),
                _buildToggleRow(
                  icon: Icons.vibration_rounded,
                  iconColor: const Color(0xFF10B981),
                  title: 'الاهتزاز (Haptics)',
                  subtitle: 'الاهتزاز اللمسي الخفيف عند وصول رسالة',
                  value: _vibrateEnabled,
                  enabled: _notificationsEnabled,
                  onChanged: _updateVibrate,
                  showDivider: true,
                ),
                _buildToggleRow(
                  icon: Icons.visibility_rounded,
                  iconColor: const Color(0xFF0EA5E9),
                  title: 'معاينة نص الرسالة',
                  subtitle: 'إظهار نص ومحتوى الرسالة في نافذة التنبيه',
                  value: _showPreview,
                  enabled: _notificationsEnabled,
                  onChanged: _updatePreview,
                  showDivider: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // DND
          _buildSectionTitle(context, 'وضع عدم الإزعاج (الهدوء)'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildToggleRow(
                  icon: Icons.bedtime_rounded,
                  iconColor: const Color(0xFF8B5CF6),
                  title: 'تفعيل وضع عدم الإزعاج',
                  subtitle: 'كتم كافة التنبيهات والأصوات خلال ساعات محددة',
                  value: _dndEnabled,
                  enabled: _notificationsEnabled,
                  onChanged: _updateDND,
                  showDivider: _dndEnabled && _notificationsEnabled,
                ),
                if (_dndEnabled && _notificationsEnabled)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _selectDNDTime(true),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.nightlight_round,
                                        size: 16,
                                        color: Color(0xFF8B5CF6),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'يبدأ من',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _dndStart,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: InkWell(
                            onTap: () => _selectDNDTime(false),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.wb_sunny_rounded,
                                        size: 16,
                                        color: Color(0xFFF59E0B),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'ينتهي عند',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _dndEnd,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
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

  Widget _buildToggleRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required bool enabled,
    required ValueChanged<bool> onChanged,
    required bool showDivider,
  }) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: (enabled ? iconColor : Colors.grey)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: enabled ? iconColor : Colors.grey,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: enabled
                            ? null
                            : theme.colorScheme.onSurface.withValues(alpha: 0.4),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant.withValues(
                          alpha: enabled ? 1.0 : 0.5,
                        ),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                onChanged: enabled ? onChanged : null,
              ),
            ],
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
