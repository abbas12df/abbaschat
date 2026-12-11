import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../core/theme/nisaba_theme.dart';
import '../../../core/widgets/nisaba_card.dart';
import '../../chat/repositories/chat_repository.dart';
import '../services/settings_service.dart';
import 'blocked_users_screen.dart';

class PrivacySettingsScreen extends ConsumerStatefulWidget {
  const PrivacySettingsScreen({super.key});

  @override
  ConsumerState<PrivacySettingsScreen> createState() =>
      _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends ConsumerState<PrivacySettingsScreen> {
  bool _isOnlineVisible = true;
  bool _isTypingIndicatorEnabled = true;
  bool _isReadReceiptsEnabled = true;
  String _groupPermission = 'everyone';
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
        _isOnlineVisible = settings.onlineStatus;
        _isTypingIndicatorEnabled = settings.typingIndicator;
        _isReadReceiptsEnabled = settings.readReceipts;
        _groupPermission = settings.groupAddPermission;
        _isLoading = false;
      });
    }
  }

  Future<void> _updateOnline(bool val) async {
    setState(() => _isOnlineVisible = val);
    await ref.read(settingsServiceProvider).setOnlineStatus(val);
    await ref.read(chatRepositoryProvider).updateOnlinePrivacy(val);
  }

  Future<void> _updateTyping(bool val) async {
    setState(() => _isTypingIndicatorEnabled = val);
    await ref.read(settingsServiceProvider).setTypingIndicator(val);
  }

  Future<void> _updateReadReceipts(bool val) async {
    setState(() => _isReadReceiptsEnabled = val);
    await ref.read(settingsServiceProvider).setReadReceipts(val);
  }

  Future<void> _updateGroupPermission(String val) async {
    setState(() => _groupPermission = val);
    await ref.read(settingsServiceProvider).setGroupAddPermission(val);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تحديث إذن المجموعات إلى: ${_getGroupPermissionLabel(val)} ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _getGroupPermissionLabel(String val) {
    switch (val) {
      case 'contacts':
        return 'جهات الاتصال فقط';
      case 'nobody':
        return 'لا أحد';
      case 'everyone':
      default:
        return 'الجميع';
    }
  }

  void _showGroupPermissionSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'من يمكنه إضافتي للمجموعات؟',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                const SizedBox(height: 12),
                _buildRadioOption('everyone', 'الجميع', 'أي مستخدم يمكنه دعوتك للمجموعات'),
                _buildRadioOption('contacts', 'جهات الاتصال فقط', 'جهات اتصالك المحفوظة فقط'),
                _buildRadioOption('nobody', 'لا أحد', 'منع الإضافة المباشرة، يتطلب إرسال رابط دعوة'),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRadioOption(String val, String title, String subtitle) {
    final isSelected = _groupPermission == val;
    final theme = Theme.of(context);

    return ListTile(
      title: Text(
        title,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? theme.colorScheme.primary : null,
        ),
      ),
      subtitle: Text(subtitle, style: theme.textTheme.bodySmall),
      trailing: isSelected
          ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
          : null,
      onTap: () {
        Navigator.pop(context);
        _updateGroupPermission(val);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final theme = Theme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return Scaffold(
      appBar: AppBar(title: const Text('الخصوصية')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Privacy Info Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.security_rounded,
                    color: Color(0xFF10B981),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'خصوصية مشفرة بالكامل',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'بيانات ظهورك ونشاطك مشفرة ولا تتم مشاركتها مع أطراف خارجية أبداً.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section 1: Chat Privacy
          _buildSectionTitle(context, 'الدردشة والتفاعل'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildToggleRow(
                  icon: Icons.wifi_tethering_rounded,
                  iconColor: const Color(0xFF10B981),
                  title: 'حالة الاتصال',
                  subtitle: 'الظهور "متصل الآن" أونلاين لدى الآخرين',
                  value: _isOnlineVisible,
                  onChanged: _updateOnline,
                  showDivider: true,
                ),
                _buildToggleRow(
                  icon: Icons.edit_note_rounded,
                  iconColor: const Color(0xFF0EA5E9),
                  title: 'مؤشر الكتابة',
                  subtitle: 'إظهار "جاري الكتابة..." عند كتابة رسالة',
                  value: _isTypingIndicatorEnabled,
                  onChanged: _updateTyping,
                  showDivider: true,
                ),
                _buildToggleRow(
                  icon: Icons.done_all_rounded,
                  iconColor: const Color(0xFF6366F1),
                  title: 'إيصالات القراءة',
                  subtitle: 'إظهار علامتي الصح الزرقاء عند قراءة الرسائل',
                  value: _isReadReceiptsEnabled,
                  onChanged: _updateReadReceipts,
                  showDivider: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section 2: Groups & Contacts
          _buildSectionTitle(context, 'المجموعات وجهات الاتصال'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                InkWell(
                  onTap: _showGroupPermissionSheet,
                  borderRadius: BorderRadius.circular(NisabaTheme.radiusL),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.group_add_rounded,
                            color: Color(0xFF8B5CF6),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'دعوات المجموعات',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'من يمكنه إضافتي: ${_getGroupPermissionLabel(_groupPermission)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontSize: 12,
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
                          color: theme.colorScheme.outline.withValues(alpha: 0.7),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(
                  height: 1,
                  indent: 68,
                  endIndent: 16,
                  color: theme.dividerColor.withValues(alpha: 0.5),
                ),
                InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const BlockedUsersScreen(),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(NisabaTheme.radiusL),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.error.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.block_rounded,
                            color: theme.colorScheme.error,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'المستخدمون المحظورون',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'إدارة جهات الاتصال المحظورة وإلغاء الحظر',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontSize: 12,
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
                          color: theme.colorScheme.outline.withValues(alpha: 0.7),
                        ),
                      ],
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

  Widget _buildToggleRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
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
                        fontWeight: FontWeight.w600,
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
              Switch.adaptive(
                value: value,
                onChanged: onChanged,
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
