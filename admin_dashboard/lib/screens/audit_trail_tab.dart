import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/cyber_telemetry_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class AuditTrailTab extends StatefulWidget {
  const AuditTrailTab({super.key});

  @override
  State<AuditTrailTab> createState() => _AuditTrailTabState();
}

class _AuditTrailTabState extends State<AuditTrailTab> {
  String _filter = 'all';
  String _search = '';
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    CyberTelemetryService.instance.start();
    _syncLogs();
  }

  Future<void> _syncLogs({bool showToast = false}) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await CyberTelemetryService.instance.refreshUsersFromServerNow();
      await CyberTelemetryService.instance.refreshAuditLogsFromServerNow();
      if (mounted && showToast) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تمت مزامنة سجل التدقيق الجنائي مباشرة من السيرفر'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  static String _formatTimestamp(dynamic ts) {
    if (ts == null) return 'الآن';
    DateTime dt;
    if (ts is Timestamp) {
      dt = ts.toDate();
    } else if (ts is int) {
      dt = DateTime.fromMillisecondsSinceEpoch(ts);
    } else {
      return ts.toString();
    }
    return '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}  ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
  }

  static IconData _actionIcon(String action) {
    switch (action) {
      case 'ban_user':
        return Icons.block_rounded;
      case 'unban_user':
        return Icons.lock_open_rounded;
      case 'panic_mode_enabled':
      case 'panic_mode_disabled':
        return Icons.gpp_maybe_outlined;
      case 'update_remote_config':
        return Icons.tune_rounded;
      case 'force_key_rotation':
        return Icons.vpn_key_outlined;
      case 'purge_relay_storage':
        return Icons.cleaning_services_outlined;
      case 'revoke_device_session':
        return Icons.phonelink_erase_rounded;
      case 'remote_wipe_device':
        return Icons.delete_forever_rounded;
      case 'delete_device_record':
        return Icons.phonelink_off_rounded;
      case 'broadcast_push':
      case 'direct_push':
        return Icons.cell_tower_rounded;
      case 'delete_group':
      case 'update_group':
      case 'remove_group_member':
        return Icons.workspaces_outlined;
      case 'resolve_threats':
      case 'clear_security_logs':
        return Icons.shield_outlined;
      default:
        return Icons.admin_panel_settings_outlined;
    }
  }

  static Color _actionColor(String action) {
    switch (action) {
      case 'ban_user':
      case 'remote_wipe_device':
      case 'panic_mode_enabled':
      case 'delete_group':
        return AdminColors.crimson;
      case 'unban_user':
      case 'panic_mode_disabled':
      case 'resolve_threats':
        return AdminColors.emerald;
      case 'force_key_rotation':
      case 'revoke_device_session':
        return AdminColors.amber;
      case 'broadcast_push':
      case 'direct_push':
      case 'update_remote_config':
        return AdminColors.primaryBright;
      case 'update_group':
      case 'remove_group_member':
        return AdminColors.violet;
      default:
        return AdminColors.cyan;
    }
  }

  static String _arabicAction(String action) {
    switch (action) {
      case 'ban_user':
        return 'تعليق وحظر حساب مستخدم';
      case 'unban_user':
        return 'رفع الحظر وتفعيل حساب';
      case 'panic_mode_enabled':
        return 'تفعيل الإغلاق الأمني الشامل';
      case 'panic_mode_disabled':
        return 'إنهاء وضع الطوارئ واستعادة التشغيل';
      case 'update_remote_config':
        return 'تحديث سياسات التحكم عن بُعد';
      case 'force_key_rotation':
        return 'أمر تدوير مفاتيح التشفير RSA-2048';
      case 'purge_relay_storage':
        return 'تفريغ طابور الترحيل العابر';
      case 'revoke_device_session':
        return 'إنهاء جلسة جهاز عن بُعد';
      case 'remote_wipe_device':
        return 'مسح بيانات جهاز عن بُعد';
      case 'delete_device_record':
        return 'حذف سجل جهاز';
      case 'broadcast_push':
        return 'إرسال بث إشعارات مشفر جماعي';
      case 'direct_push':
        return 'إرسال إشعار مشفر خاص لمستخدم';
      case 'delete_group':
        return 'حذف غرفة مجموعة';
      case 'update_group':
        return 'تحديث إعدادات وخصوصية مجموعة';
      case 'remove_group_member':
        return 'إخراج عضو من مجموعة';
      case 'resolve_threats':
        return 'أرشفة ومعالجة تنبيهات أمنية';
      case 'clear_security_logs':
        return 'مسح أرشيف التنبيهات الأمنية';
      default:
        return action;
    }
  }

  bool _matchesCategory(String action) {
    switch (_filter) {
      case 'all':
        return true;
      case 'ban':
        return action.contains('ban');
      case 'device':
        return action.contains('device');
      case 'key':
        return action.contains('key');
      case 'policy':
        return action.contains('panic') ||
            action.contains('config') ||
            action.contains('threat') ||
            action.contains('security');
      case 'group':
        return action.contains('group');
      case 'ops':
        return action.contains('push') || action.contains('purge');
      default:
        return true;
    }
  }

  void _exportCsv(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final buf = StringBuffer();
    buf.writeln('timestamp,action,adminEmail,targetUid,details');
    for (final doc in docs) {
      final d = doc.data();
      final ts = _formatTimestamp(d['timestamp']).replaceAll(',', ' ');
      final act = (d['action'] ?? '').toString().replaceAll(',', ' ');
      final adm = (d['adminEmail'] ?? '').toString().replaceAll(',', ' ');
      final tgt = (d['targetUid'] ?? '').toString().replaceAll(',', ' ');
      final det = (d['details'] ?? '')
          .toString()
          .replaceAll('"', '""')
          .replaceAll('\n', ' ');
      buf.writeln('$ts,$act,$adm,$tgt,"$det"');
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم نسخ ${docs.length} سجل تدقيق بصيغة CSV إلى الحافظة'),
      ),
    );
  }

  void _exportJson(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final items = docs.map((doc) {
      final map = Map<String, dynamic>.from(doc.data());
      map['id'] = doc.id;
      map['timestamp'] = _formatTimestamp(map['timestamp']);
      return map;
    }).toList();
    Clipboard.setData(
      ClipboardData(text: const JsonEncoder.withIndent('  ').convert(items)),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم نسخ ${docs.length} سجل تدقيق بصيغة JSON إلى الحافظة'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<
      List<QueryDocumentSnapshot<Map<String, dynamic>>>
    >(
      valueListenable: CyberTelemetryService.instance.liveAuditLogsNotifier,
      builder: (context, rawDocs, _) {
        final docs = rawDocs.where((doc) {
          final d = doc.data();
          final action = (d['action'] ?? '').toString();
          if (!_matchesCategory(action)) return false;
          if (_search.isNotEmpty) {
            final hay =
                '${_arabicAction(action)} $action ${d['details']} ${d['targetUid']} ${d['adminEmail']}'
                    .toLowerCase();
            if (!hay.contains(_search)) return false;
          }
          return true;
        }).toList();

        return Padding(
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AdminPageHeader(
                eyebrow: 'IMMUTABLE COMPLIANCE & GOVERNANCE LEDGER',
                title: 'سجل التدقيق الجنائي لعمليات الإدارة',
                subtitle:
                    'توثيق زمني غير قابل للتلاعب لكافة الإجراءات الإدارية والسياسات الأمنية المنفذة عبر لوحة القيادة.',
                actions: [
                  OutlinedButton.icon(
                    onPressed: docs.isEmpty ? null : () => _exportCsv(docs),
                    icon: const Icon(Icons.table_chart_outlined, size: 17),
                    label: const Text('تصدير CSV'),
                  ),
                  OutlinedButton.icon(
                    onPressed: docs.isEmpty ? null : () => _exportJson(docs),
                    icon: const Icon(Icons.data_object_rounded, size: 17),
                    label: const Text('نسخ JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        _refreshing ? null : () => _syncLogs(showToast: true),
                    icon: _refreshing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 17),
                    label: const Text('مزامنة السجل'),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  SegmentedFilterBar(
                    selectedId: _filter,
                    onSelected: (v) => setState(() => _filter = v),
                    options: [
                      FilterPillOption(
                        id: 'all',
                        label: 'كافة العمليات',
                        count: rawDocs.length,
                      ),
                      const FilterPillOption(id: 'ban', label: 'الحظر'),
                      const FilterPillOption(
                        id: 'device',
                        label: 'الأجهزة والجلسات',
                      ),
                      const FilterPillOption(id: 'key', label: 'المفاتيح'),
                      const FilterPillOption(
                        id: 'policy',
                        label: 'السياسات والطوارئ',
                      ),
                      const FilterPillOption(id: 'group', label: 'المجموعات'),
                      const FilterPillOption(
                        id: 'ops',
                        label: 'البث والتخزين',
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 290,
                    child: AdminSearchField(
                      hintText: 'ابحث بالعملية أو التفاصيل أو المعرف...',
                      onChanged: (v) =>
                          setState(() => _search = v.trim().toLowerCase()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Expanded(
                child: docs.isEmpty
                    ? const ObsidianCard(
                        child: EmptyStatePanel(
                          icon: Icons.receipt_long_outlined,
                          title: 'لا توجد سجلات تدقيق مطابقة',
                          subtitle:
                              'لم يتم تسجيل عمليات إدارية تطابق الفلتر أو عبارة البحث الحالية.',
                        ),
                      )
                    : ObsidianCard(
                        padding: EdgeInsets.zero,
                        child: ListView.separated(
                          itemCount: docs.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final data = docs[index].data();
                            final action = (data['action'] ?? '').toString();
                            final details = (data['details'] ?? '').toString();
                            final adminEmail =
                                (data['adminEmail'] ?? 'المشرف').toString();
                            final targetUid =
                                (data['targetUid'] ?? '').toString();
                            final color = _actionColor(action);
                            final icon = _actionIcon(action);

                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.13),
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(icon, color: color, size: 18),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Flexible(
                                              child: Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      _arabicAction(action),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: AdminTheme.sans(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        fontSize: 13.8,
                                                        color: AdminColors
                                                            .textPrimary,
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
                                                      color: AdminColors
                                                          .surfaceInput,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            5,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      action,
                                                      style: AdminTheme.mono(
                                                        fontSize: 10,
                                                        color: color,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Text(
                                              _formatTimestamp(
                                                data['timestamp'],
                                              ),
                                              style: AdminTheme.mono(
                                                color: AdminColors.textMuted,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          details,
                                          style: AdminTheme.sans(
                                            fontSize: 12.5,
                                            color: AdminColors.textSecondary,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 10,
                                          runSpacing: 6,
                                          children: [
                                            CopyableMonoBadge(
                                              label: 'المشرف: $adminEmail',
                                              copyValue: adminEmail,
                                              icon: Icons.verified_user_outlined,
                                            ),
                                            if (targetUid.isNotEmpty)
                                              CopyableMonoBadge(
                                                label:
                                                    'المستهدف: ${CyberTelemetryService.instance.resolveUserName(targetUid)} ($targetUid)',
                                                copyValue: targetUid,
                                                icon: Icons.tag_rounded,
                                                color: AdminColors.primaryBright,
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
