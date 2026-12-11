import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/admin_api_service.dart';
import '../services/cyber_telemetry_service.dart';
import '../services/system_diagnostics_service.dart';
import '../theme/admin_theme.dart';

class CommandPaletteItem {
  final String category;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onSelect;

  const CommandPaletteItem({
    required this.category,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onSelect,
  });
}

/// Spotlight-style Command Palette (Ctrl + K) for instant navigation,
/// user lookup, and one-keystroke operational actions.
class CommandPaletteDialog extends StatefulWidget {
  final ValueChanged<int> onNavigateTab;
  final ValueChanged<String>? onInspectUserUid;

  const CommandPaletteDialog({
    super.key,
    required this.onNavigateTab,
    this.onInspectUserUid,
  });

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _query = '';
  int _highlightedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<CommandPaletteItem> _buildItems(BuildContext context) {
    final navItems = <CommandPaletteItem>[
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'نظرة عامة والفضاء السيبراني',
        subtitle: 'الكرة التكتيكية الحية، مؤشرات الضغط، وطوابير الترحيل',
        icon: Icons.public_rounded,
        accent: AdminColors.primaryBright,
        onSelect: () => widget.onNavigateTab(0),
      ),
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'فحص سلامة المنظومة',
        subtitle: 'تشغيل الفحص الآلي لـ 8 أنظمة فرعية ومفاتيح التشفير',
        icon: Icons.monitor_heart_outlined,
        accent: AdminColors.emerald,
        onSelect: () => widget.onNavigateTab(1),
      ),
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'مراقبة التهديدات والردع',
        subtitle: 'تحليل محاولات الاختراق، التواقيع المزورة، والحظر الآلي IPS',
        icon: Icons.shield_outlined,
        accent: AdminColors.amber,
        onSelect: () => widget.onNavigateTab(2),
      ),
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'دليل المستخدمين والجلسات',
        subtitle: 'مفتش الهويات، المفاتيح التشفيرية، ومسح الأجهزة عن بُعد',
        icon: Icons.people_outline_rounded,
        accent: AdminColors.primaryBright,
        onSelect: () => widget.onNavigateTab(3),
      ),
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'المجموعات والغرف المشفرة',
        subtitle: 'إدارة المجموعات العامة والخاصة والأعضاء',
        icon: Icons.workspaces_outlined,
        accent: AdminColors.violet,
        onSelect: () => widget.onNavigateTab(4),
      ),
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'سياسات التحكم عن بُعد',
        subtitle: 'وضع الصيانة، بوابة التسجيل، وقواعد الحظر التلقائي',
        icon: Icons.tune_rounded,
        accent: AdminColors.cyan,
        onSelect: () => widget.onNavigateTab(5),
      ),
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'البث المشفر وخدمات السيرفر',
        subtitle: 'إرسال إشعارات E2EE جماعية أو فردية وفحص Vercel Auth',
        icon: Icons.cell_tower_rounded,
        accent: AdminColors.primary,
        onSelect: () => widget.onNavigateTab(6),
      ),
      CommandPaletteItem(
        category: 'التنقل السريع',
        title: 'سجل التدقيق الجنائي',
        subtitle: 'مراجعة وتصدير كافة العمليات الإدارية الموثقة',
        icon: Icons.receipt_long_outlined,
        accent: AdminColors.textSecondary,
        onSelect: () => widget.onNavigateTab(7),
      ),
    ];

    final actionItems = <CommandPaletteItem>[
      CommandPaletteItem(
        category: 'أوامر فورية',
        title: 'تشغيل الفحص الشامل لكافة الأنظمة الآن',
        subtitle: 'يفحص Firebase و Supabase و Vercel ومفاتيح RSA-2048',
        icon: Icons.play_circle_outline_rounded,
        accent: AdminColors.emerald,
        onSelect: () {
          widget.onNavigateTab(1);
          SystemDiagnosticsService.instance.runFullDiagnosticSuite();
        },
      ),
      CommandPaletteItem(
        category: 'أوامر فورية',
        title: 'مزامنة كافة البيانات والأسماء من السيرفر فوراً',
        subtitle: 'تحديث قسري عبر Source.server للمستخدمين والمجموعات والسجلات',
        icon: Icons.sync_rounded,
        accent: AdminColors.primaryBright,
        onSelect: () {
          CyberTelemetryService.instance.refreshUsersFromServerNow();
          CyberTelemetryService.instance.refreshGroupsFromServerNow();
          CyberTelemetryService.instance.refreshSecurityFromServerNow();
          CyberTelemetryService.instance.refreshAuditLogsFromServerNow();
        },
      ),
      CommandPaletteItem(
        category: 'أوامر فورية',
        title: 'تفريغ الطابور العابر (0MB Ephemeral Purge)',
        subtitle: 'حذف الحزم المؤقتة من Supabase و Firebase RTDB',
        icon: Icons.cleaning_services_outlined,
        accent: AdminColors.cyan,
        onSelect: () {
          AdminApiService.instance.purgeStaleRelayMessages();
        },
      ),
      CommandPaletteItem(
        category: 'أوامر فورية',
        title: 'إرسال نبضة فحص مشفرة حية على الكرة الأرضية',
        subtitle: 'اختبار مسار الترحيل المزدوج ومشاهدة المحاكاة الحية',
        icon: Icons.bolt_rounded,
        accent: AdminColors.amber,
        onSelect: () {
          widget.onNavigateTab(0);
          CyberTelemetryService.instance.sendRealDiagnosticPulse();
        },
      ),
    ];

    final userDocs = CyberTelemetryService.instance.liveUsersNotifier.value;
    final userItems = <CommandPaletteItem>[];
    for (final doc in userDocs) {
      final d = doc.data();
      final name = (d['displayName'] ?? 'بدون اسم').toString();
      final username = (d['username'] ?? '-').toString();
      final email = (d['email'] ?? '').toString();
      final ep = CyberTelemetryService
          .instance.metricsNotifier.value.userEndpoints[doc.id];
      final ipLabel = ep != null ? ' • ${ep.city} (${ep.ip})' : '';
      userItems.add(
        CommandPaletteItem(
          category: 'المستخدمون',
          title: '$name (@$username)',
          subtitle: 'UID: ${doc.id} • $email$ipLabel',
          icon: Icons.person_search_rounded,
          accent: ep?.isOnline == true
              ? AdminColors.emerald
              : AdminColors.textSecondary,
          onSelect: () {
            widget.onNavigateTab(3);
            widget.onInspectUserUid?.call(doc.id);
          },
        ),
      );
    }

    final all = [...navItems, ...actionItems, ...userItems];
    if (_query.isEmpty) {
      return [...navItems, ...actionItems, ...userItems.take(5)];
    }

    final q = _query.toLowerCase();
    return all.where((item) {
      return item.title.toLowerCase().contains(q) ||
          item.subtitle.toLowerCase().contains(q) ||
          item.category.toLowerCase().contains(q);
    }).toList();
  }

  void _executeItem(CommandPaletteItem item) {
    Navigator.of(context).pop();
    item.onSelect();
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems(context);
    if (_highlightedIndex >= items.length) {
      _highlightedIndex = items.isEmpty ? 0 : items.length - 1;
    }

    return Dialog(
      alignment: const Alignment(0, -0.55),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      backgroundColor: AdminColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AdminColors.borderStrong, width: 1.2),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 500),
        child: Focus(
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent && items.isNotEmpty) {
              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                setState(() {
                  _highlightedIndex = (_highlightedIndex + 1) % items.length;
                });
                return KeyEventResult.handled;
              } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                setState(() {
                  _highlightedIndex =
                      (_highlightedIndex - 1 + items.length) % items.length;
                });
                return KeyEventResult.handled;
              } else if (event.logicalKey == LogicalKeyboardKey.enter) {
                _executeItem(items[_highlightedIndex]);
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Search Input Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.manage_search_rounded,
                      color: AdminColors.primaryBright,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _queryController,
                        focusNode: _focusNode,
                        onChanged: (v) {
                          setState(() {
                            _query = v.trim();
                            _highlightedIndex = 0;
                          });
                        },
                        onSubmitted: (_) {
                          if (items.isNotEmpty) {
                            _executeItem(items[_highlightedIndex]);
                          }
                        },
                        style: AdminTheme.sans(
                          fontSize: 14.5,
                          color: AdminColors.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          hintText:
                              'ابحث عن قسم، مستخدم، عنوان IP، أو أمر فوري...',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AdminColors.surfaceInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AdminColors.border),
                      ),
                      child: Text(
                        'ESC',
                        style: AdminTheme.mono(
                          fontSize: 10,
                          color: AdminColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              // Results List
              Flexible(
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          'لا توجد نتائج مطابقة لـ "$_query"',
                          style: AdminTheme.sans(
                            color: AdminColors.textMuted,
                            fontSize: 13,
                          ),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.all(8),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final isSelected = index == _highlightedIndex;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _executeItem(item),
                            onHover: (hovering) {
                              if (hovering && _highlightedIndex != index) {
                                setState(() => _highlightedIndex = index);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AdminColors.surfaceElevated
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSelected
                                      ? AdminColors.borderStrong
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color:
                                          item.accent.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      item.icon,
                                      size: 17,
                                      color: item.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                item.title,
                                                overflow: TextOverflow.ellipsis,
                                                style: AdminTheme.sans(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      AdminColors.textPrimary,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 1.5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AdminColors.surfaceInput,
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                item.category,
                                                style: AdminTheme.sans(
                                                  fontSize: 10,
                                                  color: AdminColors.textMuted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AdminTheme.sans(
                                            fontSize: 11.5,
                                            color: AdminColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isSelected)
                                    const Icon(
                                      Icons.keyboard_return_rounded,
                                      size: 15,
                                      color: AdminColors.textSecondary,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),

              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'استخدم الأسهم للتنقل و Enter للتنفيذ الفوري',
                        overflow: TextOverflow.ellipsis,
                        style: AdminTheme.sans(
                          fontSize: 11,
                          color: AdminColors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Nisaba Spotlight',
                      style: AdminTheme.mono(
                        fontSize: 10.5,
                        color: AdminColors.textMuted,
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
}
