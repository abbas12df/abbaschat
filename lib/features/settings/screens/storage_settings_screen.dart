import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../../core/local/local_storage_service.dart';
import '../../../../core/theme/nisaba_theme.dart';
import '../../../../core/widgets/nisaba_card.dart';
import '../services/settings_service.dart';

class StorageSettingsScreen extends ConsumerStatefulWidget {
  const StorageSettingsScreen({super.key});

  @override
  ConsumerState<StorageSettingsScreen> createState() =>
      _StorageSettingsScreenState();
}

class _StorageSettingsScreenState extends ConsumerState<StorageSettingsScreen> {
  bool _isLoading = true;
  String _storageUsed = "0 B";
  String _mediaUsed = "0 B";
  String _textUsed = "0 B";
  double _progressValue = 0.0;

  @override
  void initState() {
    super.initState();
    _calculateStorage();
  }

  Future<void> _calculateStorage() async {
    setState(() => _isLoading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() {
          _isLoading = false;
          _storageUsed = "0 B";
          _mediaUsed = "0 B";
          _textUsed = "0 B";
        });
        return;
      }

      final settings = ref.read(settingsServiceProvider);
      await settings.init();

      final usage = await settings.calculateStorageUsage(user.uid);

      final totalBytes = usage['total'] ?? 0;
      final mediaBytes = usage['media'] ?? 0;
      final textBytes = usage['text'] ?? 0;

      if (mounted) {
        setState(() {
          _storageUsed = _formatBytes(totalBytes);
          _mediaUsed = _formatBytes(mediaBytes);
          _textUsed = _formatBytes(textBytes);
          _progressValue = (totalBytes / (500 * 1024 * 1024)).clamp(0.01, 1.0);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _storageUsed = "خطأ في الحساب";
          _mediaUsed = "0 B";
          _textUsed = "0 B";
        });
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<void> _exportConversations(BuildContext context, WidgetRef ref) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('يجب تسجيل الدخول أولاً')),
        );
        return;
      }

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(child: CircularProgressIndicator()),
      );

      final localStorage = ref.read(localStorageServiceProvider);
      final conversations = await localStorage.getAllConversations(user.uid);

      final exportData = <String, dynamic>{
        'version': '1.0',
        'exportDate': DateTime.now().toIso8601String(),
        'userId': user.uid,
        'conversations': <Map<String, dynamic>>[],
      };

      for (final conv in conversations) {
        final chatId = conv['id'] as String? ?? '';
        if (chatId.isEmpty) continue;

        final messages = await localStorage.getMessages(user.uid, chatId);
        exportData['conversations']!.add({
          'id': chatId,
          'name': conv['name'] ?? conv['groupId'] ?? 'محادثة',
          'messages': messages,
        });
      }

      final jsonString = const JsonEncoder.withIndent('  ').convert(exportData);

      if (context.mounted) {
        Navigator.pop(context);

        await Share.share(
          jsonString,
          subject: 'نسخة احتياطية من محادثات نيسابا',
        );

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم تصدير المحادثات بنجاح ✅'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('خطأ أثناء التصدير: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('التخزين والبيانات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Storage Overview Card
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF8B5CF6).withValues(alpha: 0.15),
                  const Color(0xFF6366F1).withValues(alpha: 0.1),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: const Color(0xFF8B5CF6).withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'المساحة المستخدمة محلياً',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      tooltip: 'تحديث المساحة',
                      onPressed: _calculateStorage,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _isLoading
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: CircularProgressIndicator(),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            _storageUsed,
                            style: theme.textTheme.headlineLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'بيانات مشفرة',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: _progressValue,
                    minHeight: 8,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF8B5CF6),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _buildStorageBadge(
                        label: 'الوسائط',
                        value: _mediaUsed,
                        color: const Color(0xFF14B8A6), // Teal
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildStorageBadge(
                        label: 'نصوص المحادثات',
                        value: _textUsed,
                        color: const Color(0xFF6366F1), // Indigo
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section 1: Backup & Clean
          _buildSectionTitle(context, 'النسخ الاحتياطي والصيانة'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildActionRow(
                  context: context,
                  icon: Icons.cloud_download_rounded,
                  iconColor: const Color(0xFF6366F1),
                  title: 'تصدير المحادثات المشفرة',
                  subtitle: 'حفظ نسخة احتياطية من رسائلك بأمان',
                  onTap: () => _exportConversations(context, ref),
                  showDivider: true,
                ),
                _buildActionRow(
                  context: context,
                  icon: Icons.cleaning_services_rounded,
                  iconColor: const Color(0xFF10B981),
                  title: 'مسح الملفات المؤقتة (الكاش)',
                  subtitle: 'تحرير المساحة من الملفات والوسائط المؤقتة',
                  onTap: _clearCache,
                  showDivider: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Section 2: Danger Zone
          _buildSectionTitle(context, 'إدارة سجل الرسائل'),
          const SizedBox(height: 6),

          NisabaCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _buildActionRow(
                  context: context,
                  icon: Icons.history_toggle_off_rounded,
                  iconColor: const Color(0xFFF59E0B),
                  title: 'حذف المحادثات القديمة',
                  subtitle: 'حذف المحادثات التي مر عليها أكثر من 30 يوماً',
                  onTap: _deleteOldConversations,
                  showDivider: true,
                ),
                _buildActionRow(
                  context: context,
                  icon: Icons.delete_sweep_rounded,
                  iconColor: theme.colorScheme.error,
                  title: 'مسح جميع الرسائل المحلية',
                  subtitle: 'حذف السجل المحلي بالكامل من جهازك',
                  textColor: theme.colorScheme.error,
                  onTap: _clearAllMessages,
                  showDivider: false,
                ),
              ],
            ),
          ),
        ],
      ).animate().fadeIn(duration: 250.ms),
    );
  }

  Widget _buildStorageBadge({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.bold),
                ),
                Text(
                  value,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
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

  Widget _buildActionRow({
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

  Future<void> _clearCache() async {
    try {
      int totalFreed = 0;
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        final entities = tempDir.listSync(recursive: true);
        for (final entity in entities) {
          if (entity is File) {
            try {
              final len = await entity.length();
              await entity.delete();
              totalFreed += len;
            } catch (_) {}
          }
        }
      }

      if (mounted) {
        final freedText = _formatBytes(totalFreed);
        final msg = totalFreed > 0
            ? 'تم تفريغ $freedText من الملفات المؤقتة بنجاح ✅'
            : 'ذاكرة التخزين المؤقتة فارغة بالفعل ✅';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
        _calculateStorage();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('خطأ أثناء مسح الكاش: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _deleteOldConversations() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المحادثات القديمة؟'),
        content: const Text(
          'سيتم حذف المحادثات التي مر عليها أكثر من 30 يوماً من الذاكرة المحلية.\n\nهل ترغب في المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
            ),
            child: const Text('حذف المحادثات'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) return;

        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => const Center(child: CircularProgressIndicator()),
        );

        final localStorage = ref.read(localStorageServiceProvider);
        final conversations = await localStorage.getAllConversations(user.uid);

        final now = DateTime.now();
        int deletedCount = 0;

        for (final conv in conversations) {
          final lastMessageTime = conv['lastMessageTime'] as int?;
          if (lastMessageTime != null) {
            final lastMessageDate =
                DateTime.fromMillisecondsSinceEpoch(lastMessageTime);
            final daysDiff = now.difference(lastMessageDate).inDays;

            if (daysDiff > 30) {
              await localStorage.deleteConversation(
                user.uid,
                conv['id'] as String,
              );
              deletedCount++;
            }
          }
        }

        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                deletedCount > 0
                    ? 'تم حذف $deletedCount محادثة قديمة بنجاح ✅'
                    : 'لا توجد محادثات أقدم من 30 يوماً',
              ),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );
          _calculateStorage();
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('خطأ أثناء الحذف: $e'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _clearAllMessages() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب تسجيل الدخول أولاً')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد مسح كافة الرسائل'),
        content: const Text(
          'هل أنت متأكد من رغبتك في حذف جميع الرسائل وسجل المحادثات المحلية؟\n\nتحذير: لا يمكن استرجاع هذه البيانات بعد الحذف.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('تأكيد الحذف'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        final localStorage = ref.read(localStorageServiceProvider);
        await localStorage.clearAllMessages(user.uid);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم تفريغ وحذف جميع الرسائل المحلية بنجاح ✅'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );
          _calculateStorage();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('خطأ في الحذف: $e'),
              backgroundColor: Theme.of(context).colorScheme.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }
}
