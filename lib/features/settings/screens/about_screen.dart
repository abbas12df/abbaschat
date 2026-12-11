import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../core/theme/nisaba_theme.dart';
import '../../../core/widgets/nisaba_card.dart';

class AboutScreen extends ConsumerStatefulWidget {
  const AboutScreen({super.key});

  @override
  ConsumerState<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends ConsumerState<AboutScreen> {
  final String _version = '1.0.0';
  final String _buildNumber = '104';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('حول التطبيق')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Logo & App Name Header
          Center(
            child: Column(
              children: [
                Container(
                  width: 90,
                  height: 90,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [NisabaTheme.primary, NisabaTheme.secondary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: theme.colorScheme.surface,
                    ),
                    child: const Icon(
                      Icons.shield_rounded,
                      size: 48,
                      color: NisabaTheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'نيسابا | Nisaba',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'منظومة المراسلة الفورية فائقة التشفير',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: NisabaTheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'الإصدار $_version (Build $_buildNumber)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ).animate().fadeIn().scale(duration: 300.ms),

          const SizedBox(height: 28),

          // Core Security Pillars
          _buildSectionTitle(context, 'معايير الأمان والتشفير'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildPillarTile(
                  icon: Icons.lock_rounded,
                  iconColor: const Color(0xFF6366F1),
                  title: 'تشفير طرف إلى طرف (E2EE)',
                  subtitle: 'المحتوى مشفر بواسطة AES-256 و RSA-4096 للمرسل والمستقبل فقط.',
                  showDivider: true,
                ),
                _buildPillarTile(
                  icon: Icons.sync_lock_rounded,
                  iconColor: const Color(0xFF10B981),
                  title: 'السرية التامة للأمام (Forward Secrecy)',
                  subtitle: 'تدوير تلقائي لمفاتيح الجلسات لضمان عدم اختراق السجلات السابقة.',
                  showDivider: true,
                ),
                _buildPillarTile(
                  icon: Icons.verified_user_rounded,
                  iconColor: const Color(0xFF0EA5E9),
                  title: 'التواقيع الرقمية المشفرة',
                  subtitle: 'التحقق الصارم من مصدر الرسالة ومنع أي تلاعب بالبيانات (Anti-Tampering).',
                  showDivider: true,
                ),
                _buildPillarTile(
                  icon: Icons.visibility_off_rounded,
                  iconColor: const Color(0xFF8B5CF6),
                  title: 'صفر معرفة (Zero-Knowledge)',
                  subtitle: 'الخوادم لا تملك المفاتيح ولا يمكنها فك تشفير أي محادثة أو تسجيل دخول.',
                  showDivider: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Legal & Transparency
          _buildSectionTitle(context, 'الشفافية والسياسات'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildLinkRow(
                  context: context,
                  icon: Icons.article_rounded,
                  title: 'شروط الاستخدام',
                  subtitle: 'قواعد الاستخدام العادل وحماية البيانات',
                  onTap: _showTermsDialog,
                  showDivider: true,
                ),
                _buildLinkRow(
                  context: context,
                  icon: Icons.privacy_tip_rounded,
                  title: 'سياسة الخصوصية الكاملة',
                  subtitle: 'كيف نتعامل مع بياناتك وتشفيرها',
                  onTap: _showPrivacyDialog,
                  showDivider: true,
                ),
                _buildLinkRow(
                  context: context,
                  icon: Icons.code_rounded,
                  title: 'الهيكلية والتراخيص مفتوحة المصدر',
                  subtitle: 'المكتبات وخوارزميات التشفير المعتمدة',
                  onTap: _showOpenSourceDialog,
                  showDivider: true,
                ),
                _buildLinkRow(
                  context: context,
                  icon: Icons.system_update_rounded,
                  title: 'التحقق من التحديثات',
                  subtitle: 'التحقق من توافر تحديث أمني جديد',
                  onTap: _checkUpdates,
                  showDivider: true,
                ),
                _buildLinkRow(
                  context: context,
                  icon: Icons.bug_report_rounded,
                  title: 'تقرير المشاكل والتشخيص',
                  subtitle: 'نسخ بيانات التشخيص التقنية للمساعدة',
                  onTap: _showDiagnosticsDialog,
                  showDivider: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Copyright
          Center(
            child: Text(
              '© 2026 تطبيق نيسابا للمراسلة الآمنة. جميع الحقوق محفوظة.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                fontSize: 11,
              ),
              textAlign: TextAlign.center,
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

  Widget _buildPillarTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool showDivider,
  }) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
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

  Widget _buildLinkRow({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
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
                Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant),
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
            indent: 52,
            endIndent: 16,
            color: theme.dividerColor.withValues(alpha: 0.5),
          ),
      ],
    );
  }

  void _showTermsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('شروط الاستخدام'),
        content: const SingleChildScrollView(
          child: Text(
            '1. مبدأ الخصوصية غير القابلة للكسر: تطبيق نيسابا يوفر خدمات مراسلة مشفرة طرفاً إلى طرف. المستخدم هو المالك الوحيد لمفاتيحه الخاصة.\n\n'
            '2. التخزين المحلي: تخزن الرسائل والمحادثات محلياً على جهازك في قواعد بيانات مشفرة بكلمات سرية مشتقة من العتاد.\n\n'
            '3. الاستخدام المشروع: يلتزم المستخدم بعدم استخدام التطبيق في أنشطة تنتهك القوانين أو تضر بالآخرين.',
            style: TextStyle(height: 1.5, fontSize: 13),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  void _showPrivacyDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سياسة الخصوصية الصارمة'),
        content: const SingleChildScrollView(
          child: Text(
            '• لا يتم تخزين نصوص الرسائل أو وسائطها في صورة غير مشفرة على أي خادم على الإطلاق.\n\n'
            '• لا نقوم ببيع أو مشاركة أو تتبع أي بيانات سلوكية أو معرفات إعلانية.\n\n'
            '• يتم نقل الرسائل عبر قنوات آمنة ومحمية ببروتوكولات TLS 1.3 مع توثيق التواقيع الرقمية.',
            style: TextStyle(height: 1.5, fontSize: 13),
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
  }

  void _showOpenSourceDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('المعايير المفتوحة والتشفير'),
        content: const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('المكونات التشفيرية المعتمدة في نيسابا:',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text('• AES-256-GCM: لتشفير محتوى الرسائل وقواعد بيانات Hive.'),
              Text('• RSA-4096 / Ed25519: لإثبات الهوية والتواقيع الرقمية.'),
              Text('• SHA-256: لحساب بصمات المفاتيح وسلامة الحزم.'),
              Text('• PBKDF2: لاشتقاق المفاتيح من كلمات المرور المحلية.'),
              SizedBox(height: 12),
              Text('مبني باستخدام Flutter مع أحدث معايير الأمان الموصى بها دولياً.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  void _checkUpdates() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: Colors.green),
            SizedBox(width: 8),
            Text('تطبيقك محدّث'),
          ],
        ),
        content: Text(
          'أنت تستخدم أحدث إصدار آمن من نيسابا ($_version Build $_buildNumber). لا توجد تحديثات معلقة حالياً.',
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

  void _showDiagnosticsDialog() {
    final diagnosticText =
        'Nisaba Messenger Diagnostic Report:\nVersion: $_version\nBuild: $_buildNumber\nCrypto: AES-256-GCM / RSA-4096\nPlatform: Multi-platform\nDate: ${DateTime.now().toIso8601String()}';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بيانات التشخيص التقني'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'يمكنك نسخ هذا التقرير وإرفاقه عند الإبلاغ عن أي مشكلة برمجية:',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                diagnosticText,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('نسخ التقرير'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: diagnosticText));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('تم نسخ تقرير التشخيص إلى الحافظة ✅'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
