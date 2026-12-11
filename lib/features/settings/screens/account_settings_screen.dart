import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/theme/nisaba_theme.dart';
import '../../../core/widgets/nisaba_card.dart';
import '../../auth/services/auth_service.dart';

class AccountSettingsScreen extends ConsumerWidget {
  const AccountSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

    return Scaffold(
      appBar: AppBar(title: const Text('الحساب')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Profile Info Card
          NisabaCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                // Avatar with gradient halo
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [NisabaTheme.primary, NisabaTheme.secondary],
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFE2E8F0),
                    backgroundImage: user?.photoURL != null
                        ? NetworkImage(user!.photoURL!)
                        : null,
                    onBackgroundImageError: user?.photoURL != null
                        ? (exception, stackTrace) {}
                        : null,
                    child: Text(
                      initial,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  user?.displayName?.isNotEmpty == true
                      ? user!.displayName!
                      : 'مستخدم نيسابا',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  user?.email ?? '',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),

                // Providers & UID Row
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (user?.providerData.any(
                          (p) => p.providerId == 'google.com',
                        ) ??
                        false)
                      _buildChip(
                        icon: Icons.g_mobiledata_rounded,
                        label: 'Google',
                        color: Colors.redAccent,
                      ),
                    if (user?.providerData.any(
                          (p) => p.providerId == 'password',
                        ) ??
                        false)
                      _buildChip(
                        icon: Icons.lock_rounded,
                        label: 'كلمة مرور',
                        color: NisabaTheme.success,
                      ),
                    if (user?.providerData.any(
                          (p) => p.providerId == 'apple.com',
                        ) ??
                        false)
                      _buildChip(
                        icon: Icons.apple_rounded,
                        label: 'Apple',
                        color: isDark ? Colors.white : Colors.black,
                      ),
                  ],
                ),

                const SizedBox(height: 12),
                // Copy User ID Button
                InkWell(
                  onTap: () {
                    if (user?.uid != null) {
                      Clipboard.setData(ClipboardData(text: user!.uid));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم نسخ معرّف الحساب (UID) بنجاح ✅'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color:
                          theme.colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.fingerprint_rounded,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'معرف: ${user?.uid.substring(0, 10) ?? ''}...',
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.copy_rounded,
                          size: 13,
                          color: theme.colorScheme.outline,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Security & Auth Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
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
                  'الأمان وتسجيل الدخول',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildActionRow(
                  context: context,
                  icon: Icons.key_rounded,
                  iconColor: const Color(0xFF6366F1),
                  title: 'إدارة كلمة المرور',
                  subtitle: 'تغيير أو إنشاء كلمة مرور للحساب',
                  onTap: () => _handlePasswordReset(context),
                  showDivider: true,
                ),
                _buildActionRow(
                  context: context,
                  icon: Icons.alternate_email_rounded,
                  iconColor: const Color(0xFF10B981),
                  title: 'تحديث البريد الإلكتروني',
                  subtitle: user?.emailVerified == true
                      ? 'البريد الإلكتروني مُتحقق منه'
                      : 'البريد الإلكتروني غير مُتحقق',
                  subtitleColor: user?.emailVerified == true
                      ? NisabaTheme.success
                      : const Color(0xFFFFB74D),
                  trailingWidget: user?.emailVerified == false
                      ? TextButton(
                          onPressed: () =>
                              _resendVerificationEmail(context, ref),
                          child: const Text('إعادة الإرسال'),
                        )
                      : null,
                  onTap: () => _updateEmail(context, ref),
                  showDivider: false,
                ),
              ],
            ),
          ),

          // Warning Card if unverified
          if (user?.emailVerified == false) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7).withValues(alpha: isDark ? 0.15 : 0.8),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFF59E0B),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تأكيد البريد الإلكتروني مطلوب',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: isDark ? Colors.white : const Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'يرجى النقر على الرابط المرسل لبريدك لتأمين الحساب',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _resendVerificationEmail(context, ref),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFF59E0B),
                    ),
                    child: const Text(
                      'إرسال الآن',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 28),

          // Danger Zone
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 14,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.error,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'المنطقة الخطرة',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),

          Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer.withValues(
                alpha: isDark ? 0.12 : 0.4,
              ),
              borderRadius: BorderRadius.circular(NisabaTheme.radiusL),
              border: Border.all(
                color: theme.colorScheme.error.withValues(alpha: 0.3),
              ),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(NisabaTheme.radiusL),
              child: InkWell(
                onTap: () => _showDeleteConfirmDialog(context, ref),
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
                          color:
                              theme.colorScheme.error.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.delete_forever_rounded,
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
                              'حذف الحساب نهائياً',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: theme.colorScheme.error,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'حذف سجل المحادثات والمفاتيح المشفرة',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error.withValues(
                                  alpha: 0.8,
                                ),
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
                        color: theme.colorScheme.error,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionRow({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    Color? subtitleColor,
    Widget? trailingWidget,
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
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: subtitleColor ??
                              theme.colorScheme.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: subtitleColor != null
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailingWidget != null)
                  trailingWidget
                else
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

  Future<void> _handlePasswordReset(BuildContext context) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user?.email == null) return;

    final isPasswordProvider = user!.providerData.any(
      (p) => p.providerId == 'password',
    );
    if (!isPasswordProvider) {
      final addPassword = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إنشاء كلمة مرور'),
          content: const Text(
            'حسابك مسجل عبر Google/Apple ولا يملك كلمة مرور مستقلة.\n\nهل تريد إنشاء كلمة مرور لهذا الحساب لتتمكن من تسجيل الدخول بها أيضاً؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('نعم، إنشاء'),
            ),
          ],
        ),
      );

      if (addPassword == true && context.mounted) {
        _showCreatePasswordDialog(context);
      }
      return;
    }

    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(child: CircularProgressIndicator()),
      );

      await FirebaseAuth.instance.sendPasswordResetEmail(email: user.email!);

      if (context.mounted) {
        Navigator.pop(context);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('✅ تم الإرسال'),
            content: Text(
              'تم إرسال رابط إعادة التعيين إلى:\n\n${user.email}\n\nيرجى التحقق من البريد الوارد ورسائل السبام (spam).',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('حسناً'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('خطأ'),
            content: Text('فشل الإرسال: $e'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        );
      }
    }
  }

  Future<void> _showCreatePasswordDialog(BuildContext context) async {
    final controller = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعيين كلمة مرور جديدة'),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'كلمة المرور الجديدة',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          Consumer(
            builder: (context, ref, _) {
              return ElevatedButton(
                onPressed: () async {
                  try {
                    if (controller.text.length < 6) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('كلمة المرور قصيرة جداً')),
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    await ref
                        .read(authServiceProvider)
                        .linkPassword(controller.text);
                    if (context.mounted) {
                      showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('نجاح'),
                          content: const Text(
                            'تم إنشاء كلمة المرور بنجاح ✅\nيمكنك الآن تسجيل الدخول باستخدام البريد وكلمة المرور.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('ممتاز'),
                            ),
                          ],
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('فشل الإنشاء: $e')),
                      );
                    }
                  }
                },
                child: const Text('حفظ'),
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _resendVerificationEmail(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) return;

    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(child: CircularProgressIndicator()),
      );

      await ref.read(authServiceProvider).sendEmailVerification();

      if (context.mounted) {
        Navigator.pop(context);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('✅ تم الإرسال'),
            content: Text(
              'تم إرسال رابط التحقق إلى:\n\n${user.email}\n\nيرجى التحقق من البريد الوارد ورسائل السبام (spam).',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('حسناً'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('خطأ'),
            content: Text('فشل الإرسال: $e'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        );
      }
    }
  }

  Future<void> _updateEmail(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final confirmed = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تحديث البريد الإلكتروني'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('ستصلك رسالة تحقق على البريد الجديد قبل اعتماده.'),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'البريد الجديد',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('تحديث'),
          ),
        ],
      ),
    );

    if (confirmed != null && confirmed.isNotEmpty) {
      if (!confirmed.contains('@') || !confirmed.contains('.')) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('يرجى إدخال بريد إلكتروني صحيح')),
          );
        }
        return;
      }

      if (!context.mounted) return;

      try {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => const Center(child: CircularProgressIndicator()),
        );

        await ref.read(authServiceProvider).updateEmail(confirmed);

        if (context.mounted) {
          Navigator.pop(context);
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('✅ تم الإرسال'),
              content: Text(
                'تم إرسال رابط التحقق إلى:\n$confirmed\n\nيجب النقر على الرابط لتفعيل البريد الجديد.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('حسناً'),
                ),
              ],
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          Navigator.pop(context);
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('خطأ'),
              content: Text('فشل التحديث: $e'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق'),
                ),
              ],
            ),
          );
        }
      }
    }
  }

  void _showDeleteConfirmDialog(BuildContext context, WidgetRef ref) {
    bool loading = false;
    final passController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('حذف الحساب نهائياً؟'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'تحذير: هذا الإجراء لا يمكن التراجع عنه! سيتم حذف كل بياناتك ومفاتيح التشفير.\n\nللإستمرار، أدخل كلمة المرور:',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: passController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور',
                  border: OutlineInputBorder(),
                ),
              ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: CircularProgressIndicator(),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: loading
                  ? null
                  : () async {
                      setState(() => loading = true);
                      try {
                        await ref
                            .read(authServiceProvider)
                            .reauthenticateUser(passController.text);
                        await ref.read(authServiceProvider).deleteAccount();
                        if (context.mounted) {
                          Navigator.pop(ctx);
                          Navigator.of(context).pushNamedAndRemoveUntil(
                            '/login',
                            (route) => false,
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('فشل الحذف: $e')),
                          );
                          Navigator.pop(ctx);
                        }
                      }
                    },
              child: const Text(
                'تأكيد الحذف',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
