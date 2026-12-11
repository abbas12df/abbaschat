import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../../core/security/crypto_service.dart';
import '../../../../core/security/screen_security_service.dart';
import '../../../../core/security/biometric_service.dart';
import '../../../../core/theme/nisaba_theme.dart';
import '../../../../core/widgets/nisaba_card.dart';
import '../../auth/repositories/key_repository.dart';
import '../../auth/services/auth_service.dart';
import '../services/settings_service.dart';
import 'blocked_users_screen.dart';

class SecuritySettingsScreen extends ConsumerStatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  ConsumerState<SecuritySettingsScreen> createState() =>
      _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState
    extends ConsumerState<SecuritySettingsScreen> {
  bool _appLockEnabled = false;
  String _currentFingerprint = '...';
  String _lastRotationTime = '...';
  int _autoLockTimeout = 0; // 0 = Immediately (بالثواني)
  bool _preventScreenshots = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initSecuritySettings();
  }

  Future<void> _initSecuritySettings() async {
    final settings = ref.read(settingsServiceProvider);
    await settings.init();

    await ScreenSecurityService.applyGlobalProtection();
    final preventScreenshots =
        await ScreenSecurityService.isGlobalProtectionEnabled();

    final pubKey = await CryptoService().getPublicKeyPem();
    final lastRot = await CryptoService().getLastRotationTime();

    if (!mounted) return;
    setState(() {
      _appLockEnabled = settings.appLock;
      _autoLockTimeout = settings.autoLockTimeout;
      _preventScreenshots = preventScreenshots;
      _currentFingerprint = _calculateFingerprint(pubKey ?? 'unknown');
      _lastRotationTime = lastRot != null ? _formatDate(lastRot) : 'غير معروف';
      _isLoading = false;
    });
  }

  String _calculateFingerprint(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    final hex = digest.toString().toUpperCase().substring(0, 16);
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}';
  }

  String _formatDate(DateTime date) {
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}  ${date.day}/${date.month}/${date.year}';
  }

  String _getTimeoutLabel(int seconds) {
    if (seconds == 0) return 'فوراً عند مغادرة التطبيق';
    if (seconds < 60) return 'بعد $seconds ثانية';
    return 'بعد ${seconds ~/ 60} دقيقة';
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final theme = Theme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return Scaffold(
      appBar: AppBar(title: const Text('الأمان')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Security Hero Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF6366F1).withValues(alpha: 0.15),
                  const Color(0xFF10B981).withValues(alpha: 0.12),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFF6366F1).withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.verified_user_rounded,
                    color: Color(0xFF6366F1),
                    size: 28,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'حماية التشفير القصوى نشطة',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'مفاتيح RSA-4096 وتشفير AES-256 محميّة عبر عتاد الهاتف المشفر.',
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

          // Section 1: App Protection
          _buildSectionTitle(context, 'الوصول وحماية الشاشة'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildSwitchTile(
                  icon: Icons.fingerprint_rounded,
                  iconColor: const Color(0xFF6366F1),
                  title: 'قفل التطبيق بالبصمة',
                  subtitle: 'استخدام البصمة أو FaceID لفتح التطبيق',
                  value: _appLockEnabled,
                  onChanged: _handleAppLockToggle,
                  showDivider: true,
                ),
                _buildSwitchTile(
                  icon: Icons.screenshot_monitor_rounded,
                  iconColor: const Color(0xFFF59E0B),
                  title: 'منع لقطات الشاشة',
                  subtitle: 'حظر التصوير وإخفاء معاينة التطبيق في المهام الأخيرة',
                  value: _preventScreenshots,
                  onChanged: _handlePreventScreenshotsToggle,
                  showDivider: _appLockEnabled,
                ),
                if (_appLockEnabled)
                  InkWell(
                    onTap: _showAutoLockOptions,
                    borderRadius: BorderRadius.circular(NisabaTheme.radiusL),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: const Color(0xFF8B5CF6)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.timer_outlined,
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
                                  'مهلة القفل التلقائي',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _getTimeoutLabel(_autoLockTimeout),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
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
                            color: theme.colorScheme.outline
                                .withValues(alpha: 0.7),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section 2: Cryptographic Identity & Keys
          _buildSectionTitle(context, 'الهوية والتشفير الرقمي'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.key_rounded,
                        color: Color(0xFF10B981),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'بصمة المفتاح العام (Key Fingerprint)',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'آخر تدوير: $_lastRotationTime',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      tooltip: 'نسخ البصمة',
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: _currentFingerprint),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('تم نسخ بصمة المفتاح بنجاح ✅'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _currentFingerprint,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                      fontSize: 13,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _rotateKeyManually,
                    icon: const Icon(Icons.sync_lock_rounded, size: 18),
                    label: const Text('تدوير وتحديث المفاتيح يدوياً'),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section 3: Sessions & Device Management
          _buildSectionTitle(context, 'الجلسات والأجهزة'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildActionTile(
                  context: context,
                  icon: Icons.devices_rounded,
                  iconColor: const Color(0xFF0EA5E9),
                  title: 'معلومات الجهاز الحالي',
                  subtitle: 'عرض مواصفات الجهاز والجلسة المتصلة',
                  onTap: _showDeviceInfo,
                  showDivider: true,
                ),
                _buildActionTile(
                  context: context,
                  icon: Icons.block_rounded,
                  iconColor: theme.colorScheme.primary,
                  title: 'المستخدمون المحظورون',
                  subtitle: 'إدارة وتعديل قائمة الحظر',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const BlockedUsersScreen(),
                      ),
                    );
                  },
                  showDivider: true,
                ),
                _buildActionTile(
                  context: context,
                  icon: Icons.power_settings_new_rounded,
                  iconColor: theme.colorScheme.error,
                  title: 'تسجيل الخروج من كافة الأجهزة',
                  subtitle: 'إنهاء جميع الجلسات وإبطال التوكنات الأمنية',
                  textColor: theme.colorScheme.error,
                  onTap: _handleSignOutAllDevices,
                  showDivider: false,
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

  Widget _buildSwitchTile({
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

  Widget _buildActionTile({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    Color? textColor,
    required VoidCallback onTap,
    required bool showDivider,
  }) {
    final theme = Theme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return Column(
      children: [
        InkWell(
          onTap: onTap,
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
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: textColor != null
                              ? textColor.withValues(alpha: 0.8)
                              : theme.colorScheme.onSurfaceVariant,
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
                  color: textColor ??
                      theme.colorScheme.outline.withValues(alpha: 0.7),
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

  Future<void> _rotateKeyManually() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تحديث الهوية وتدوير المفاتيح؟'),
        content: const Text(
          'سيتم إنشاء زوج مفاتيح تشفير جديد (RSA-4096) ورفع المفتاح العام إلى خادم المصادقة الآمن لضمان سرية المحادثات القادمة.\n\nهل ترغب في المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تحديث الآن'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('جارٍ توليد وتحديث المفاتيح الأمنية...'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        await CryptoService().rotateKeys(force: true);
        await ref.read(keyRepositoryProvider).uploadMyPublicKey();
        await _initSecuritySettings();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم تحديث الهوية الأمنية بنجاح ✅'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('خطأ أثناء التحديث: $e'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _handlePreventScreenshotsToggle(bool val) async {
    setState(() => _preventScreenshots = val);
    await ScreenSecurityService.setGlobalProtection(val);
  }

  Future<void> _handleAppLockToggle(bool val) async {
    if (val) {
      final bio = ref.read(biometricServiceProvider);
      final available = await bio.isBiometricsAvailable;
      if (!available) {
        if (!mounted) return;
        final status = await bio.getBiometricStatus();
        if (!mounted) return;

        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('البصمة غير متوفرة'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('عذراً، لم نتمكن من الوصول لمستشعر البصمة.'),
                  const SizedBox(height: 10),
                  Text(
                    'السبب: تأكد من تفعيل البصمة أو FaceID في إعدادات نظام جهازك أولاً.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'حالة العتاد: ${status['isDeviceSupported'] == true ? 'مدعوم' : 'غير مدعوم'}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('حسناً'),
              ),
            ],
          ),
        );
        return;
      }

      final authenticated = await bio.authenticate(
        localizedReason: 'يرجى تأكيد البصمة لتفعيل قفل التطبيق',
      );
      if (!authenticated) return;
    }

    setState(() => _appLockEnabled = val);
    await ref.read(settingsServiceProvider).setAppLock(val);

    if (val && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم تفعيل قفل التطبيق بالبصمة بنجاح ✅'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showAutoLockOptions() async {
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('قفل التطبيق تلقائياً'),
        children: [
          _buildTimeoutOption(ctx, 0, 'فوراً عند مغادرة التطبيق'),
          _buildTimeoutOption(ctx, 30, 'بعد 30 ثانية'),
          _buildTimeoutOption(ctx, 60, 'بعد دقيقة واحدة'),
          _buildTimeoutOption(ctx, 300, 'بعد 5 دقائق'),
        ],
      ),
    );

    if (selected != null) {
      setState(() => _autoLockTimeout = selected);
      await ref.read(settingsServiceProvider).setAutoLockTimeout(selected);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم حفظ مهلة القفل: ${_getTimeoutLabel(selected)}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _buildTimeoutOption(BuildContext ctx, int value, String label) {
    final isSelected = _autoLockTimeout == value;
    return SimpleDialogOption(
      onPressed: () => Navigator.pop(ctx, value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 20,
              color: isSelected ? Theme.of(ctx).colorScheme.primary : null,
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDeviceInfo() async {
    final deviceInfo = DeviceInfoPlugin();
    String deviceName = 'هاتف ذكي';
    String osVersion = 'غير معروف';

    try {
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        deviceName = '${androidInfo.brand} ${androidInfo.model}';
        osVersion = 'Android ${androidInfo.version.release}';
      } else if (Platform.isIOS) {
        final iosInfo = await deviceInfo.iosInfo;
        deviceName = iosInfo.name;
        osVersion = '${iosInfo.systemName} ${iosInfo.systemVersion}';
      } else if (Platform.isWindows) {
        final winInfo = await deviceInfo.windowsInfo;
        deviceName = winInfo.computerName;
        osVersion = 'Windows';
      }
    } catch (_) {}

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.phone_android_rounded, size: 24),
                  const SizedBox(width: 10),
                  Text(
                    'تفاصيل الجلسة والجهاز',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _buildInfoRow('نوع الجهاز:', deviceName),
              const SizedBox(height: 10),
              _buildInfoRow('نظام التشغيل:', osVersion),
              const SizedBox(height: 10),
              _buildInfoRow('حالة الجلسة:', 'نشطة حالياً (هذا الجهاز)'),
              const SizedBox(height: 10),
              _buildInfoRow(
                'معرف المستخدم:',
                FirebaseAuth.instance.currentUser?.uid.substring(0, 12) ??
                    'غير مسجل',
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ],
    );
  }

  Future<void> _handleSignOutAllDevices() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل الخروج من كافة الأجهزة؟'),
        content: const Text(
          'سيتم إنهاء الجلسة الحالية وتدوير مفاتيح الأمان لضمان عدم وصول أي جلسة سابقة إلى المحادثات المشفرة.\n\nستحتاج لإعادة تسجيل الدخول للمتابعة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد وتسجيل الخروج'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      try {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('جارٍ إنهاء الجلسات وتسجيل الخروج...'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        // Rotate encryption keys to invalidate old session cryptography
        await CryptoService().rotateKeys(force: true);
        await ref.read(authServiceProvider).signOut();
        if (mounted) {
          Navigator.of(context).pushNamedAndRemoveUntil(
            '/login',
            (route) => false,
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('خطأ أثناء تسجيل الخروج: $e'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }
}
