import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/admin_api_service.dart';
import '../services/cyber_telemetry_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class SecurityMonitorTab extends StatefulWidget {
  const SecurityMonitorTab({super.key});

  @override
  State<SecurityMonitorTab> createState() => _SecurityMonitorTabState();
}

class _SecurityMonitorTabState extends State<SecurityMonitorTab> {
  String _severityFilter = 'all';
  String _outcomeFilter = 'all';
  String _search = '';
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    CyberTelemetryService.instance.start();
    _syncEvents();
  }

  Future<void> _syncEvents({bool showToast = false}) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await CyberTelemetryService.instance.refreshSecurityFromServerNow();
      if (mounted && showToast) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تمت مزامنة الوقائع الأمنية مباشرة من السيرفر'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  static String _arabicTitle(String type) {
    switch (type) {
      case 'admin_unauth_probe':
        return 'محاولة وصول غير مصادق عليها لواجهة الإدارة';
      case 'admin_invalid_token':
        return 'محاولة استخدام شهادة مصادقة JWT مزورة أو منتهية';
      case 'admin_privilege_escalation':
        return 'محاولة رفع صلاحيات من حساب غير إداري';
      case 'relay_invalid_secret':
        return 'استهداف وسيط الإشعارات بمفتاح سري غير صالح';
      case 'relay_missing_auth':
        return 'طلب غير مصادق عليه لخادم ترحيل الإشعارات';
      case 'relay_invalid_token':
        return 'رمز مصادقة غير صالح على خادم ترحيل الإشعارات';
      case 'relay_rate_limit':
      case 'rate_limit_exceeded':
        return 'تجاوز حد الطلبات المسموح به (Rate Limit)';
      case 'invalid_signature':
        return 'تزوير توقيع رقمي RSA أو عبث بمحتوى الرسالة';
      case 'missing_signature':
        return 'استلام حزمة تفتقر إلى التوقيع الرقمي الإلزامي';
      case 'decryption_tamper':
        return 'فشل التحقق التشفيري لوسم AES-GCM (احتمال تلاعب)';
      case 'invalid_deep_link':
        return 'محاولة تمرير رابط عميق غير موثوق';
      case 'device_integrity_risk':
        return 'رصد بيئة تشغيل مكسورة الحماية (Root / Tamper)';
      default:
        return type;
    }
  }

  static String _defaultArabicMitigation(String type) {
    switch (type) {
      case 'admin_unauth_probe':
      case 'admin_invalid_token':
        return 'رُفض الطلب برمز HTTP 401 بعد فحص شهادة التوقيع عبر Firebase Admin SDK.';
      case 'admin_privilege_escalation':
        return 'أُحبطت المحاولة برمز HTTP 403 لعدم تطابق البريد الإداري الجذري.';
      case 'relay_invalid_secret':
      case 'relay_missing_auth':
      case 'relay_invalid_token':
        return 'صُدّ الطلب برمز HTTP 401 على طبقة Vercel Edge قبل الوصول إلى FCM.';
      case 'relay_rate_limit':
      case 'rate_limit_exceeded':
        return 'تم تفعيل التقييد الآلي للطلبات وإسقاط الحزم الزائدة فوراً.';
      case 'invalid_signature':
      case 'missing_signature':
        return 'أُسقطت الرسالة محلياً بعد فشل مطابقة التوقيع الرقمي RSA.';
      case 'decryption_tamper':
        return 'رفض محرك AES-256-GCM فك التشفير لعدم تطابق وسم المصادقة.';
      case 'invalid_deep_link':
        return 'تم عزل الرابط ومنع التنقل الداخلي للحفاظ على سلامة الجلسة.';
      case 'device_integrity_risk':
        return 'تم تسجيل تحذير سلامة الجهاز وإشعار مركز المراقبة.';
      default:
        return 'تم رصد الواقعة وتطبيق إجراءات الحماية التلقائية.';
    }
  }

  static String _arabicSeverity(String severity) {
    switch (severity) {
      case 'critical':
        return 'حرج';
      case 'high':
        return 'عالي';
      case 'medium':
        return 'متوسط';
      default:
        return severity;
    }
  }

  Future<void> _banTarget(String uid) async {
    try {
      await AdminApiService.instance.setUserBanned(
        uid: uid,
        banned: true,
        reason: 'تعليق فوري من مركز مراقبة التهديدات الأمنية',
      );
      await CyberTelemetryService.instance.refreshUsersFromServerNow();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم تعليق الحساب $uid وتوثيق الإجراء')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تنفيذ الحظر: $e')),
        );
      }
    }
  }

  void _exportSecurityJson(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final items = docs.map((d) {
      final data = Map<String, dynamic>.from(d.data());
      data['id'] = d.id;
      data.updateAll((key, val) {
        if (val is Timestamp) return val.toDate().toIso8601String();
        return val;
      });
      return data;
    }).toList();
    final jsonStr = const JsonEncoder.withIndent('  ').convert(items);
    Clipboard.setData(ClipboardData(text: jsonStr));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم نسخ تقرير الحوادث (${items.length} سجل) بصيغة JSON'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EngineMetricsSnapshot>(
      valueListenable: CyberTelemetryService.instance.metricsNotifier,
      builder: (context, metrics, _) {
        return ValueListenableBuilder<
          List<QueryDocumentSnapshot<Map<String, dynamic>>>
        >(
          valueListenable:
              CyberTelemetryService.instance.liveSecurityEventsNotifier,
          builder: (context, allDocs, _) {
            final blockedCount = allDocs
                .where(
                  (doc) => (doc.data()['outcome'] ?? 'blocked') != 'breached',
                )
                .length;
            final breachedCount = allDocs
                .where((doc) => doc.data()['outcome'] == 'breached')
                .length;
            final openCount = allDocs
                .where((doc) => doc.data()['resolved'] != true)
                .length;

            final docs = allDocs.where((doc) {
              final d = doc.data();
              final sevOk =
                  _severityFilter == 'all' || d['severity'] == _severityFilter;
              final outcome = (d['outcome'] ?? 'blocked').toString();
              final outOk = _outcomeFilter == 'all' ||
                  (_outcomeFilter == 'breached'
                      ? outcome == 'breached'
                      : outcome != 'breached');
              if (!sevOk || !outOk) return false;
              if (_search.isNotEmpty) {
                final hay =
                    '${d['type']} ${d['details']} ${d['reporterUid']} ${d['targetUid']} ${_arabicTitle((d['type'] ?? '').toString())}'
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
                    eyebrow: 'THREAT INTELLIGENCE & ACTIVE IPS ENGINE',
                    title: 'مراقبة التهديدات والردع السيبراني',
                    subtitle:
                        'تحليل جنائي فوري لمحاولات الاختراق والتواقيع التالفة مع أتمتة الحظر التلقائي للمهاجمين المتكررين.',
                    actions: [
                      OutlinedButton.icon(
                        onPressed: docs.isEmpty
                            ? null
                            : () => _exportSecurityJson(docs),
                        icon: const Icon(Icons.download_outlined, size: 17),
                        label: const Text('نسخ التقرير JSON'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _refreshing
                            ? null
                            : () => _syncEvents(showToast: true),
                        icon: _refreshing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 17),
                        label: const Text('تحديث السجل'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Active IPS Banner Card
                  ObsidianCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    borderColor: metrics.isUnderAttack
                        ? AdminColors.crimson.withValues(alpha: 0.5)
                        : AdminColors.border,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: (metrics.isAutoBanActive
                                        ? AdminColors.emerald
                                        : AdminColors.amber)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.gpp_good_outlined,
                                size: 20,
                                color: metrics.isAutoBanActive
                                    ? AdminColors.emerald
                                    : AdminColors.amber,
                              ),
                            ),
                            const SizedBox(width: 12),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 620),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        'محرك الردع والحظر التلقائي (Active IPS Auto-Ban)',
                                        style: AdminTheme.sans(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      StatusBadge(
                                        label: metrics.isAutoBanActive
                                            ? 'نشط تلقائياً'
                                            : 'متوقف يدوياً',
                                        color: metrics.isAutoBanActive
                                            ? AdminColors.emerald
                                            : AdminColors.amber,
                                        compact: true,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'تم التصدي لـ $blockedCount محاولة  •  اختراقات مسجلة: $breachedCount  •  محظورون تلقائياً عبر IPS: ${metrics.autoBannedCount}',
                                    style: AdminTheme.sans(
                                      fontSize: 12,
                                      color: AdminColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (openCount > 0)
                              FilledButton.icon(
                                onPressed: () async {
                                  await CyberTelemetryService.instance
                                      .resolveAllActiveThreats();
                                  await AdminApiService.instance.logAdminAction(
                                    action: 'resolve_threats',
                                    details:
                                        'أرشفة وتأكيد معالجة $openCount واقعة أمنية مفتوحة',
                                  );
                                  await _syncEvents();
                                },
                                icon: const Icon(
                                  Icons.done_all_rounded,
                                  size: 16,
                                ),
                                label: Text('معالجة الكل ($openCount)'),
                              ),
                            if (allDocs.isNotEmpty)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AdminColors.crimson,
                                  side: BorderSide(
                                    color: AdminColors.crimson.withValues(
                                      alpha: 0.4,
                                    ),
                                  ),
                                ),
                                onPressed: () async {
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('مسح أرشيف التنبيهات'),
                                      content: const Text(
                                        'هل تريد حذف كافة سجلات التنبيهات الأمنية السابقة من قاعدة البيانات؟',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, false),
                                          child: const Text('إلغاء'),
                                        ),
                                        FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                AdminColors.crimson,
                                          ),
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: const Text('مسح السجل'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    final db = FirebaseFirestore.instance;
                                    final snap = await db
                                        .collection('security_events')
                                        .get(
                                          const GetOptions(
                                            source: Source.server,
                                          ),
                                        );
                                    final batch = db.batch();
                                    for (final doc in snap.docs) {
                                      batch.delete(doc.reference);
                                    }
                                    await batch.commit();
                                    await AdminApiService.instance
                                        .logAdminAction(
                                          action: 'clear_security_logs',
                                          details:
                                              'مسح أرشيف التنبيهات الأمنية (${snap.docs.length} سجل)',
                                        );
                                    await CyberTelemetryService.instance
                                        .resolveAllActiveThreats();
                                    await _syncEvents();
                                  }
                                },
                                icon: const Icon(
                                  Icons.delete_sweep_outlined,
                                  size: 16,
                                ),
                                label: const Text('تفريغ السجل'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Filters + Search
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          SegmentedFilterBar(
                            selectedId: _outcomeFilter,
                            onSelected: (v) =>
                                setState(() => _outcomeFilter = v),
                            options: [
                              FilterPillOption(
                                id: 'all',
                                label: 'النتيجة: الكل',
                                count: allDocs.length,
                              ),
                              FilterPillOption(
                                id: 'blocked',
                                label: 'تم التصدي',
                                count: blockedCount,
                                dotColor: AdminColors.emerald,
                              ),
                              FilterPillOption(
                                id: 'breached',
                                label: 'اختراق',
                                count: breachedCount,
                                dotColor: AdminColors.crimson,
                              ),
                            ],
                          ),
                          SegmentedFilterBar(
                            selectedId: _severityFilter,
                            onSelected: (v) =>
                                setState(() => _severityFilter = v),
                            options: const [
                              FilterPillOption(id: 'all', label: 'الخطورة: الكل'),
                              FilterPillOption(
                                id: 'critical',
                                label: 'حرج',
                                dotColor: AdminColors.crimson,
                              ),
                              FilterPillOption(
                                id: 'high',
                                label: 'عالي',
                                dotColor: AdminColors.amber,
                              ),
                              FilterPillOption(
                                id: 'medium',
                                label: 'متوسط',
                                dotColor: AdminColors.primaryBright,
                              ),
                            ],
                          ),
                        ],
                      ),
                      SizedBox(
                        width: 280,
                        child: AdminSearchField(
                          hintText: 'ابحث بنوع الهجوم أو IP أو المعرف...',
                          onChanged: (v) =>
                              setState(() => _search = v.trim().toLowerCase()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Incident Feed List
                  Expanded(
                    child: docs.isEmpty
                        ? const ObsidianCard(
                            child: EmptyStatePanel(
                              icon: Icons.shield_outlined,
                              title: 'لا توجد وقائع أمنية مطابقة',
                              subtitle:
                                  'المنظومة مستقرة ولا توجد حوادث تطابق معايير التصفية المحددة.',
                            ),
                          )
                        : ListView.separated(
                            itemCount: docs.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final doc = docs[index];
                              final d = doc.data();
                              final type = (d['type'] ?? '').toString();
                              final severity =
                                  (d['severity'] ?? 'medium').toString();
                              final outcome =
                                  (d['outcome'] ?? 'blocked').toString();
                              final isBreached = outcome == 'breached';
                              final resolved = d['resolved'] == true;
                              final targetUid =
                                  (d['targetUid'] ?? '').toString();
                              final reporterUid =
                                  (d['reporterUid'] ?? '').toString();
                              final mitigation =
                                  (d['mitigation'] as String?)?.trim();
                              final effectiveMitigation =
                                  (mitigation != null && mitigation.isNotEmpty)
                                      ? mitigation
                                      : _defaultArabicMitigation(type);
                              final accent = isBreached
                                  ? AdminColors.crimson
                                  : severity == 'critical'
                                      ? AdminColors.rose
                                      : severity == 'high'
                                          ? AdminColors.amber
                                          : AdminColors.primaryBright;
                              final ts = d['timestamp'] is int
                                  ? DateTime.fromMillisecondsSinceEpoch(
                                      d['timestamp'],
                                    )
                                  : null;

                              return ObsidianCard(
                                padding: const EdgeInsets.all(16),
                                borderColor: resolved
                                    ? AdminColors.border
                                    : accent.withValues(alpha: 0.35),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: accent.withValues(
                                              alpha: 0.13,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              9,
                                            ),
                                          ),
                                          child: Icon(
                                            isBreached
                                                ? Icons.gpp_bad_outlined
                                                : Icons.shield_outlined,
                                            size: 18,
                                            color: accent,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 6,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Text(
                                                    _arabicTitle(type),
                                                    style: AdminTheme.sans(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: resolved
                                                          ? AdminColors
                                                              .textMuted
                                                          : AdminColors
                                                              .textPrimary,
                                                    ),
                                                  ),
                                                  StatusBadge(
                                                    label:
                                                        _arabicSeverity(severity),
                                                    color: accent,
                                                    compact: true,
                                                    pulsingDot: !resolved,
                                                  ),
                                                  StatusBadge(
                                                    label: isBreached
                                                        ? 'اختراق'
                                                        : 'تم الصدّ',
                                                    color: isBreached
                                                        ? AdminColors.crimson
                                                        : AdminColors.emerald,
                                                    compact: true,
                                                    pulsingDot: false,
                                                  ),
                                                ],
                                              ),
                                              if (d['details'] != null) ...[
                                                const SizedBox(height: 6),
                                                Text(
                                                  '${d['details']}',
                                                  style: AdminTheme.sans(
                                                    fontSize: 12.5,
                                                    color: AdminColors
                                                        .textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        if (ts != null)
                                          Text(
                                            '${ts.year}/${ts.month.toString().padLeft(2, '0')}/${ts.day.toString().padLeft(2, '0')} ${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}',
                                            style: AdminTheme.mono(
                                              fontSize: 11,
                                              color: AdminColors.textMuted,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AdminColors.surfaceInput,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: AdminColors.border,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.verified_outlined,
                                            size: 15,
                                            color: AdminColors.emerald,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'إجراء الحماية: $effectiveMitigation',
                                              style: AdminTheme.sans(
                                                fontSize: 12,
                                                color:
                                                    AdminColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 10,
                                      runSpacing: 8,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            if (reporterUid.isNotEmpty)
                                              CopyableMonoBadge(
                                                label: 'المصدر: $reporterUid',
                                                copyValue: reporterUid,
                                              ),
                                            if (targetUid.isNotEmpty)
                                              CopyableMonoBadge(
                                                label:
                                                    'الهدف: ${CyberTelemetryService.instance.resolveUserName(targetUid)} ($targetUid)',
                                                copyValue: targetUid,
                                                color: AdminColors.amber,
                                              ),
                                          ],
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (targetUid.isNotEmpty)
                                              OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor:
                                                      AdminColors.crimson,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 6,
                                                      ),
                                                  minimumSize: Size.zero,
                                                ),
                                                onPressed: () =>
                                                    _banTarget(targetUid),
                                                icon: const Icon(
                                                  Icons.block_rounded,
                                                  size: 14,
                                                ),
                                                label: const Text(
                                                  'حظر الهدف',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                  ),
                                                ),
                                              ),
                                            const SizedBox(width: 6),
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              tooltip: resolved
                                                  ? 'إعادة فتح الواقعة'
                                                  : 'تعليم كمُعالجة',
                                              icon: Icon(
                                                resolved
                                                    ? Icons.check_circle_rounded
                                                    : Icons
                                                          .check_circle_outline_rounded,
                                                size: 18,
                                                color: resolved
                                                    ? AdminColors.emerald
                                                    : AdminColors.textSecondary,
                                              ),
                                              onPressed: () async {
                                                await doc.reference.update({
                                                  'resolved': !resolved,
                                                });
                                                await _syncEvents();
                                              },
                                            ),
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              tooltip: 'حذف السجل',
                                              icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 18,
                                                color: AdminColors.textMuted,
                                              ),
                                              onPressed: () async {
                                                await doc.reference.delete();
                                                await _syncEvents();
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
