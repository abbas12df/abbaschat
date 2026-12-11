import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/admin_api_service.dart';
import '../services/cyber_telemetry_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';
import '../widgets/cyber_globe_widget.dart';

class OverviewTab extends StatefulWidget {
  final ValueChanged<int>? onNavigateTab;

  const OverviewTab({super.key, this.onNavigateTab});

  @override
  State<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<OverviewTab> {
  @override
  void initState() {
    super.initState();
    CyberTelemetryService.instance.start();
    CyberTelemetryService.instance.refreshUsersFromServerNow();
    CyberTelemetryService.instance.refreshGroupsFromServerNow();
    CyberTelemetryService.instance.refreshSecurityFromServerNow();
  }

  Future<void> _handleSendRealPing() async {
    await CyberTelemetryService.instance.sendRealDiagnosticPulse();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تم إرسال حزمة فحص مشفرة حقيقية عبر مسار Firebase و Supabase — تابع مسار الترحيل على الكرة الأرضية',
          ),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _handleClearThreats() async {
    await CyberTelemetryService.instance.resolveAllActiveThreats();
    await CyberTelemetryService.instance.refreshSecurityFromServerNow();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تمت أرشفة التنبيهات المفتوحة واستعادة الحالة المستقرة للفضاء السيبراني',
          ),
        ),
      );
    }
  }

  void _openSocWallMode(BuildContext context) {
    showDialog(
      context: context,
      useSafeArea: false,
      builder: (ctx) {
        return Dialog.fullscreen(
          backgroundColor: AdminColors.canvas,
          child: ValueListenableBuilder<EngineMetricsSnapshot>(
            valueListenable: CyberTelemetryService.instance.metricsNotifier,
            builder: (context, metrics, _) {
              final isRed = metrics.isUnderAttack;
              final primaryAccent =
                  isRed ? AdminColors.crimson : AdminColors.primaryBright;
              return Scaffold(
                backgroundColor: AdminColors.canvas,
                appBar: AppBar(
                  backgroundColor: AdminColors.header,
                  leading: IconButton(
                    icon: const Icon(Icons.fullscreen_exit_rounded, size: 24),
                    tooltip: 'إغلاق شاشة المراقبة الكبرى (Esc)',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                  title: Row(
                    children: [
                      StatusBadge(
                        label: isRed ? 'ALERT' : 'NOMINAL',
                        color: primaryAccent,
                        compact: true,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'غرفة العمليات والمراقبة الكبرى',
                        style: AdminTheme.sans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        metrics.activeEngineMode,
                        style: AdminTheme.sans(
                          fontSize: 12,
                          color: AdminColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    OutlinedButton.icon(
                      onPressed: _handleSendRealPing,
                      icon: const Icon(Icons.bolt_rounded, size: 16),
                      label: const Text('إرسال نبضة فحص مشفرة'),
                    ),
                    const SizedBox(width: 10),
                    if (metrics.unresolvedThreatsCount > 0)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AdminColors.crimson,
                        ),
                        onPressed: _handleClearThreats,
                        icon: const Icon(Icons.done_all_rounded, size: 16),
                        label: const Text('تأكيد معالجة التنبيهات'),
                      ),
                    const SizedBox(width: 16),
                  ],
                ),
                body: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      Expanded(
                        child: CyberGlobeWidget(
                          metrics: metrics,
                          onSendRealPing: _handleSendRealPing,
                          onClearThreats: _handleClearThreats,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ObsidianCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        borderColor: primaryAccent.withValues(alpha: 0.35),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _wallStat(
                              'المتصلون الآن',
                              '${metrics.onlineUsersCount}',
                              Icons.people_alt_outlined,
                              AdminColors.primaryBright,
                            ),
                            _wallStat(
                              'معدل التدفق',
                              '${metrics.firebaseMessagesPerMin + metrics.supabaseMessagesPerMin} / دقيقة',
                              Icons.speed_rounded,
                              AdminColors.emerald,
                            ),
                            _wallStat(
                              'استجابة RTDB',
                              '${metrics.firebaseRtdbLatencyMs} ms',
                              Icons.timer_outlined,
                              AdminColors.amber,
                            ),
                            _wallStat(
                              'استجابة Supabase',
                              '${metrics.supabaseLatencyMs} ms',
                              Icons.hub_outlined,
                              AdminColors.cyan,
                            ),
                            _wallStat(
                              'حالة الرصد',
                              isRed
                                  ? 'تنبيه نشط (${metrics.unresolvedThreatsCount})'
                                  : 'مستقر (DEFCON 5)',
                              Icons.shield_outlined,
                              isRed
                                  ? AdminColors.crimson
                                  : AdminColors.emerald,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EngineMetricsSnapshot>(
      valueListenable: CyberTelemetryService.instance.metricsNotifier,
      builder: (context, metrics, _) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Bespoke Page Header
              AdminPageHeader(
                eyebrow: 'SOC LIVE COMMAND • DUAL-ACTIVE TELEMETRY',
                title: 'مركز القيادة والفضاء السيبراني الحي',
                subtitle:
                    'مراقبة لحظية لمسارات الرسائل المشفرة ثنائية القفزة، أحمال قواعد البيانات، وحالة الدرع الأمني في الزمن الحقيقي.',
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => _openSocWallMode(context),
                    icon: const Icon(Icons.fullscreen_rounded, size: 18),
                    label: const Text('شاشة العرض الكبرى (SOC Wall)'),
                  ),
                  StatusBadge(
                    label: metrics.isUnderAttack
                        ? 'تنبيه أمني نشط (${metrics.unresolvedThreatsCount})'
                        : 'الفضاء السيبراني مستقر',
                    color: metrics.isUnderAttack
                        ? AdminColors.crimson
                        : AdminColors.emerald,
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 2. Executive KPI Bento Strip (Server-Synced + Clickable Navigation)
              _buildExecutiveKpiStrip(metrics),
              const SizedBox(height: 20),

              // 3. 3D Cyber Globe Widget
              CyberGlobeWidget(
                metrics: metrics,
                onSendRealPing: _handleSendRealPing,
                onClearThreats: _handleClearThreats,
              ),
              const SizedBox(height: 24),

              // 4. Dual Engine Telemetry Section
              _SectionSubheader(
                title: 'حالة وضغط محركات الترحيل المزدوجة',
                trailing: Text(
                  metrics.activeEngineMode,
                  style: AdminTheme.sans(
                    fontSize: 12,
                    color: AdminColors.primaryBright,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 860;
                  final fbCard = _EngineLoadCard(
                    title: 'محرك Firebase الرئيسي',
                    codeTag: 'ASIA-SE1 • RTDB + FIRESTORE',
                    subtitle: 'المصادقة، الترحيل الفوري، وقواعد الأمان التشفيرية',
                    isOnline:
                        metrics.firebaseRtdbOnline || metrics.firestoreOnline,
                    secondaryBadge: metrics.firebaseRtdbOnline
                        ? 'RTDB متصل  •  Firestore حي'
                        : 'جاري التحقق من العقدة...',
                    loadPercent: metrics.firebaseLoadPercent,
                    accentColor: AdminColors.primaryBright,
                    metricsRows: [
                      _MetricItem(
                        'زمن استجابة RTDB / Firestore',
                        '${metrics.firebaseRtdbLatencyMs} ms  /  ${metrics.firestoreLatencyMs} ms',
                      ),
                      _MetricItem(
                        'الجلسات المتصلة حالياً',
                        '${metrics.onlineUsersCount} متصل  (إجمالي السجلات: ${metrics.totalStatusUsersCount})',
                      ),
                      _MetricItem(
                        'طابور الترحيل وغرف الكتابة',
                        '${metrics.firebaseQueueCount} حزمة  •  ${metrics.activeTypingRoomsCount} غرفة نشطة',
                      ),
                      _MetricItem(
                        'معدل تدفق الرسائل',
                        '${metrics.firebaseMessagesPerMin} د/رسالة  (الجلسة: ${metrics.firebaseMessagesSessionCount})',
                      ),
                    ],
                  );

                  final sbCard = _EngineLoadCard(
                    title: 'محرك Supabase المساند',
                    codeTag: 'EU-CENTRAL • POSTGRESQL RELAY',
                    subtitle:
                        'قناة الإسناد وتوسيع الاستيعاب مع التفريغ الفوري بعد التسليم',
                    isOnline:
                        metrics.supabaseRestOnline ||
                        metrics.supabaseWsConnected,
                    secondaryBadge: metrics.supabaseWsConnected
                        ? 'WebSocket الحي متصل  •  REST نشط'
                        : (metrics.supabaseRestOnline
                              ? 'REST نشط  •  جاري مزامنة WS'
                              : 'غير متصل'),
                    loadPercent: metrics.supabaseLoadPercent,
                    accentColor: AdminColors.emerald,
                    metricsRows: [
                      _MetricItem(
                        'زمن استجابة Supabase REST',
                        '${metrics.supabaseLatencyMs} ms',
                      ),
                      _MetricItem(
                        'قناة البث اللحظي (Realtime WS)',
                        metrics.supabaseWsConnected
                            ? 'متصلة ومشتركة في relay_messages'
                            : 'تعمل عبر الاستعلام الدوري REST',
                      ),
                      _MetricItem(
                        'طابور الحزم العابرة (Queue)',
                        '${metrics.supabaseQueueCount} حزمة بالانتظار',
                      ),
                      _MetricItem(
                        'معدل تدفق الرسائل',
                        '${metrics.supabaseMessagesPerMin} د/رسالة  (الجلسة: ${metrics.supabaseMessagesSessionCount})',
                      ),
                    ],
                  );

                  if (isWide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: fbCard),
                        const SizedBox(width: 16),
                        Expanded(child: sbCard),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      fbCard,
                      const SizedBox(height: 14),
                      sbCard,
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),

              // 5. Live Traffic Chart + 0MB Storage Optimizer
              _LiveTrafficChartCard(metrics: metrics),
              const SizedBox(height: 18),
              _QuotaOptimizerCard(metrics: metrics),
              const SizedBox(height: 24),

              // 6. Side-by-Side Live Encrypted Packet Stream & Recent Security Incidents
              LayoutBuilder(
                builder: (context, constraints) {
                  final sideBySide = constraints.maxWidth >= 1020;
                  final packetSection = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionSubheader(
                        title: 'سجل الحزم المشفرة المرصودة لحظياً',
                        trailing: Text(
                          'تحديث ${metrics.updatedAt.hour.toString().padLeft(2, '0')}:${metrics.updatedAt.minute.toString().padLeft(2, '0')}:${metrics.updatedAt.second.toString().padLeft(2, '0')}',
                          style: AdminTheme.mono(
                            fontSize: 11,
                            color: AdminColors.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _LiveMeteorFeedCard(
                        events: CyberTelemetryService.instance.recentEvents,
                      ),
                    ],
                  );

                  final alertsSection = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionSubheader(
                        title: 'أحدث الوقائع والتنبيهات الأمنية',
                        trailing: widget.onNavigateTab != null
                            ? InkWell(
                                onTap: () => widget.onNavigateTab!(2),
                                child: Text(
                                  'عرض السجل الكامل ←',
                                  style: AdminTheme.sans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AdminColors.primaryBright,
                                  ),
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(height: 10),
                      _RecentSecurityIncidentsCard(
                        onViewAll: widget.onNavigateTab != null
                            ? () => widget.onNavigateTab!(2)
                            : null,
                      ),
                    ],
                  );

                  if (sideBySide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: packetSection),
                        const SizedBox(width: 16),
                        Expanded(child: alertsSection),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      packetSection,
                      const SizedBox(height: 22),
                      alertsSection,
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildExecutiveKpiStrip(EngineMetricsSnapshot metrics) {
    return ValueListenableBuilder<
      List<QueryDocumentSnapshot<Map<String, dynamic>>>
    >(
      valueListenable: CyberTelemetryService.instance.liveUsersNotifier,
      builder: (context, userDocs, _) {
        return ValueListenableBuilder<
          List<QueryDocumentSnapshot<Map<String, dynamic>>>
        >(
          valueListenable: CyberTelemetryService.instance.liveGroupsNotifier,
          builder: (context, groupDocs, _) {
            final totalUsers = userDocs.length;
            final bannedUsers = userDocs
                .where((d) => d.data()['isBanned'] == true)
                .length;
            final totalGroups = groupDocs.length;
            final combinedRpm =
                metrics.firebaseMessagesPerMin + metrics.supabaseMessagesPerMin;

            final cards = [
              ExecutiveKpiCard(
                label: 'الهويات المسجلة والنشطة',
                value: totalUsers > 0 ? '$totalUsers' : '...',
                subtitle: '${metrics.onlineUsersCount} مستخدم متصل الآن بالشبكة',
                icon: Icons.people_outline_rounded,
                accent: AdminColors.primaryBright,
                badgeText: '${metrics.onlineUsersCount} حي',
                onTap: widget.onNavigateTab != null
                    ? () => widget.onNavigateTab!(3)
                    : null,
              ),
              ExecutiveKpiCard(
                label: 'معدل التراسل المشفر',
                value: '$combinedRpm/m',
                subtitle:
                    'إجمالي الجلسة: ${metrics.totalMessagesObserved} حزمة مشفرة',
                icon: Icons.bolt_rounded,
                accent: AdminColors.emerald,
                badgeText: '${metrics.firebaseRtdbLatencyMs}ms',
              ),
              ExecutiveKpiCard(
                label: 'المجموعات والغرف المشفرة',
                value: '$totalGroups',
                subtitle: 'غرف محادثة جماعية نشطة عبر Firestore',
                icon: Icons.workspaces_outlined,
                accent: AdminColors.violet,
                onTap: widget.onNavigateTab != null
                    ? () => widget.onNavigateTab!(4)
                    : null,
              ),
              ExecutiveKpiCard(
                label: 'الوقائع الأمنية والردع',
                value: '${metrics.unresolvedThreatsCount}',
                subtitle:
                    'حسابات مقيدة: $bannedUsers  •  حظر آلي IPS: ${metrics.autoBannedCount}',
                icon: Icons.shield_outlined,
                accent: metrics.unresolvedThreatsCount > 0
                    ? AdminColors.amber
                    : AdminColors.emerald,
                badgeText: metrics.unresolvedThreatsCount > 0
                    ? 'قيد المراجعة'
                    : 'نظيف',
                onTap: widget.onNavigateTab != null
                    ? () => widget.onNavigateTab!(2)
                    : null,
              ),
            ];

            return LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 980) {
                  return Row(
                    children: [
                      for (int i = 0; i < cards.length; i++) ...[
                        Expanded(child: cards[i]),
                        if (i < cards.length - 1) const SizedBox(width: 14),
                      ],
                    ],
                  );
                }
                final halfWidth = (constraints.maxWidth - 14) / 2;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: cards
                      .map(
                        (c) => SizedBox(
                          width: constraints.maxWidth < 520
                              ? constraints.maxWidth
                              : halfWidth,
                          child: c,
                        ),
                      )
                      .toList(),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _SectionSubheader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const _SectionSubheader({required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            title,
            style: AdminTheme.sans(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AdminColors.textPrimary,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _MetricItem {
  final String label;
  final String value;
  const _MetricItem(this.label, this.value);
}

class _EngineLoadCard extends StatelessWidget {
  final String title;
  final String codeTag;
  final String subtitle;
  final bool isOnline;
  final String secondaryBadge;
  final double loadPercent;
  final Color accentColor;
  final List<_MetricItem> metricsRows;

  const _EngineLoadCard({
    required this.title,
    required this.codeTag,
    required this.subtitle,
    required this.isOnline,
    required this.secondaryBadge,
    required this.loadPercent,
    required this.accentColor,
    required this.metricsRows,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = isOnline ? AdminColors.emerald : AdminColors.crimson;
    final loadColor = loadPercent > 80
        ? AdminColors.crimson
        : loadPercent > 50
            ? AdminColors.amber
            : accentColor;

    return ObsidianCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      codeTag,
                      style: AdminTheme.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: accentColor,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      title,
                      style: AdminTheme.sans(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AdminColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AdminTheme.sans(
                        fontSize: 12,
                        color: AdminColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              StatusBadge(
                label: isOnline ? 'متصل' : 'غير متصل',
                color: statusColor,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Precision Load Meter
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AdminColors.surfaceInput,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AdminColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'نسبة الإشغال اللحظي للمحرك',
                      style: AdminTheme.sans(
                        fontSize: 12,
                        color: AdminColors.textSecondary,
                      ),
                    ),
                    Text(
                      '${loadPercent.toStringAsFixed(1)}%',
                      style: AdminTheme.mono(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: loadColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (loadPercent / 100.0).clamp(0.02, 1.0),
                    minHeight: 6,
                    backgroundColor: AdminColors.border,
                    valueColor: AlwaysStoppedAnimation<Color>(loadColor),
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  secondaryBadge,
                  style: AdminTheme.sans(
                    fontSize: 11,
                    color: AdminColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          ...metricsRows.map(
            (item) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    item.label,
                    style: AdminTheme.sans(
                      color: AdminColors.textSecondary,
                      fontSize: 12.2,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      item.value,
                      textAlign: TextAlign.left,
                      style: AdminTheme.mono(
                        fontWeight: FontWeight.w600,
                        fontSize: 11.8,
                        color: AdminColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentSecurityIncidentsCard extends StatelessWidget {
  final VoidCallback? onViewAll;

  const _RecentSecurityIncidentsCard({this.onViewAll});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<
      List<QueryDocumentSnapshot<Map<String, dynamic>>>
    >(
      valueListenable: CyberTelemetryService.instance.liveSecurityEventsNotifier,
      builder: (context, serverDocs, _) {
        if (serverDocs.isEmpty) {
          return ObsidianCard(
            padding: const EdgeInsets.all(24),
            child: EmptyStatePanel(
              icon: Icons.verified_user_outlined,
              title: 'لا توجد وقائع أمنية مسجلة',
              subtitle: 'لم يتم رصد أي محاولات اختراق أو تواقيع تالفة مؤخراً.',
            ),
          );
        }

        final docs = serverDocs.take(6).toList();
        return ObsidianCard(
          padding: EdgeInsets.zero,
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: docs.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final doc = docs[index];
              final d = doc.data();
              final severity = (d['severity'] ?? 'medium').toString();
              final resolved = d['resolved'] == true;
              final color = severity == 'critical'
                  ? AdminColors.crimson
                  : severity == 'high'
                      ? AdminColors.amber
                      : AdminColors.primaryBright;
              final ts = d['timestamp'] is int
                  ? DateTime.fromMillisecondsSinceEpoch(d['timestamp'])
                  : null;

              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: (resolved ? AdminColors.emerald : color)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        resolved
                            ? Icons.check_rounded
                            : Icons.shield_outlined,
                        size: 16,
                        color: resolved ? AdminColors.emerald : color,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${d['type'] ?? 'security_event'}',
                            style: AdminTheme.mono(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: resolved
                                  ? AdminColors.textMuted
                                  : AdminColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            (d['details'] ?? 'بدون تفاصيل').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AdminTheme.sans(
                              fontSize: 11.5,
                              color: AdminColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (ts != null)
                      Text(
                        '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}',
                        style: AdminTheme.mono(
                          fontSize: 11,
                          color: AdminColors.textMuted,
                        ),
                      ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: resolved ? 'إعادة فتح' : 'تعليم كمُعالج',
                      icon: Icon(
                        resolved
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 17,
                        color: resolved
                            ? AdminColors.emerald
                            : AdminColors.textMuted,
                      ),
                      onPressed: () async {
                        await doc.reference.update({'resolved': !resolved});
                        await CyberTelemetryService.instance
                            .refreshSecurityFromServerNow();
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _LiveMeteorFeedCard extends StatelessWidget {
  final List<CyberMeteorEvent> events;

  const _LiveMeteorFeedCard({required this.events});

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return const ObsidianCard(
        padding: EdgeInsets.all(24),
        child: EmptyStatePanel(
          icon: Icons.radar_rounded,
          title: 'الرادار يستمع لحركة الحزم المشفرة',
          subtitle:
              'أرسل أي رسالة من الهاتف أو اضغط "إرسال نبضة فحص مشفرة" لمعاينة الحزم فوراً.',
        ),
      );
    }

    final displayEvents = events.take(6).toList();
    return ObsidianCard(
      padding: EdgeInsets.zero,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: displayEvents.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final ev = displayEvents[index];
          final isAttack = ev.type == MeteorType.securityAttack;
          final isSupa = ev.type == MeteorType.supabaseMessage;
          final color = _meteorSignatureColor(ev);

          final timeStr =
              '${ev.timestamp.hour.toString().padLeft(2, '0')}:${ev.timestamp.minute.toString().padLeft(2, '0')}:${ev.timestamp.second.toString().padLeft(2, '0')}';

          final senderLabel = ev.senderId != null
              ? CyberTelemetryService.instance.resolveUserName(ev.senderId)
              : null;
          final receiverLabel = ev.receiverId != null
              ? CyberTelemetryService.instance.resolveUserName(ev.receiverId)
              : null;

          return InkWell(
            onTap: () => _showPacketInspector(context, ev),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      isAttack
                          ? Icons.gpp_bad_outlined
                          : (isSupa ? Icons.bolt_rounded : Icons.send_rounded),
                      color: color,
                      size: 15,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                ev.sourceLabel,
                                overflow: TextOverflow.ellipsis,
                                style: AdminTheme.sans(
                                  fontWeight: FontWeight.w600,
                                  color: isAttack
                                      ? const Color(0xFFFCA5A5)
                                      : AdminColors.textPrimary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: AdminColors.surfaceInput,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: AdminColors.border),
                              ),
                              child: Text(
                                'فحص التشفير',
                                style: AdminTheme.sans(
                                  fontSize: 10,
                                  color: AdminColors.primaryBright,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          senderLabel != null && receiverLabel != null
                              ? '$senderLabel  ←  $receiverLabel  •  ID: ${ev.id}'
                              : 'ID: ${ev.id}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AdminTheme.mono(
                            fontSize: 11,
                            color: AdminColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    timeStr,
                    style: AdminTheme.mono(fontSize: 11, color: color),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static Color _meteorSignatureColor(CyberMeteorEvent ev) {
    final isAttack = ev.type == MeteorType.securityAttack;
    final isSupa = ev.type == MeteorType.supabaseMessage;
    final isDiag = ev.id.contains('diag_');
    if (isAttack) {
      return ev.outcome == 'breached'
          ? AdminColors.crimson
          : AdminColors.amber;
    }
    if (isDiag) {
      return isSupa ? AdminColors.amber : AdminColors.violet;
    }
    return isSupa ? AdminColors.emerald : AdminColors.primaryBright;
  }

  static void _showPacketInspector(BuildContext context, CyberMeteorEvent ev) {
    final isAttack = ev.type == MeteorType.securityAttack;
    final isSupa = ev.type == MeteorType.supabaseMessage;
    final accentColor = _meteorSignatureColor(ev);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                isAttack
                    ? Icons.gpp_bad_outlined
                    : (isSupa ? Icons.bolt_rounded : Icons.lock_clock_outlined),
                color: accentColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('مفتش الحزم التشفيرية'),
                  Text(
                    'ID: ${ev.id}',
                    style: AdminTheme.mono(
                      fontSize: 11,
                      color: AdminColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AdminColors.surfaceInput,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AdminColors.border),
                ),
                child: Column(
                  children: [
                    _inspectorRow('نوع الحزمة', ev.sourceLabel, accentColor),
                    _inspectorRow(
                      'عقدة الترحيل',
                      isSupa
                          ? 'Supabase Realtime EU Cluster'
                          : isAttack
                              ? 'WAF & IPS Defense Shield'
                              : 'Firebase RTDB Asia-SE1 Buffer',
                      AdminColors.textPrimary,
                    ),
                    _inspectorRow(
                      'توقيت الرصد',
                      ev.timestamp.toLocal().toString().split('.').first,
                      AdminColors.textSecondary,
                    ),
                    _inspectorRow(
                      'المرسل',
                      ev.senderId != null
                          ? '${CyberTelemetryService.instance.resolveUserName(ev.senderId)} (${ev.senderId})'
                          : 'نبضة فحص ذاتي',
                      AdminColors.textPrimary,
                    ),
                    _inspectorRow(
                      'المستلم',
                      ev.receiverId != null
                          ? '${CyberTelemetryService.instance.resolveUserName(ev.receiverId)} (${ev.receiverId})'
                          : 'بوابة المراقبة',
                      AdminColors.textPrimary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AdminColors.emerald.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AdminColors.emerald.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'بروتوكول التشفير الطرفي المطبق',
                      style: AdminTheme.sans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AdminColors.emerald,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '• تشفير المحتوى: AES-256-GCM مع وسم مصادقة 128-bit و IV عشوائي لكل رسالة.\n'
                      '• تغليف مفتاح الجلسة: RSA-2048-OAEP (SHA-256).\n'
                      '• المعرفة الصفرية: الخوادم تمرر النص المشفر فقط ولا تمتلك المفتاح الخاص أبداً.',
                      style: AdminTheme.sans(
                        fontSize: 12,
                        color: AdminColors.textSecondary,
                        height: 1.55,
                      ),
                    ),
                  ],
                ),
              ),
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

  static Widget _inspectorRow(String label, String value, Color valColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: AdminTheme.sans(color: AdminColors.textMuted, fontSize: 12),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.left,
              overflow: TextOverflow.ellipsis,
              style: AdminTheme.mono(
                color: valColor,
                fontWeight: FontWeight.w600,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _wallStat(String title, String value, IconData icon, Color color) {
  return Row(
    children: [
      Icon(icon, color: color, size: 20),
      const SizedBox(width: 8),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: AdminTheme.sans(color: AdminColors.textMuted, fontSize: 11),
          ),
          Text(
            value,
            style: AdminTheme.mono(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ],
      ),
    ],
  );
}

class _LiveTrafficChartCard extends StatelessWidget {
  final EngineMetricsSnapshot metrics;

  const _LiveTrafficChartCard({required this.metrics});

  @override
  Widget build(BuildContext context) {
    final history = metrics.trendHistory;

    return ObsidianCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'المخطط الزمني لتدفق الحزم المشفرة وزمن الاستجابة',
                    style: AdminTheme.sans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'قراءات حية متتابعة كل ثانيتين من قنوات الترحيل النشطة',
                    style: AdminTheme.sans(
                      fontSize: 11.5,
                      color: AdminColors.textMuted,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ChartLegendItem(
                    color: AdminColors.primaryBright,
                    label: 'Firebase (${metrics.firebaseMessagesPerMin}/m)',
                  ),
                  const SizedBox(width: 16),
                  _ChartLegendItem(
                    color: AdminColors.emerald,
                    label: 'Supabase (${metrics.supabaseMessagesPerMin}/m)',
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 145,
            width: double.infinity,
            child: CustomPaint(
              painter: _TrafficPainter(
                history: history,
                fbColor: AdminColors.primaryBright,
                sbColor: AdminColors.emerald,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(
                'RTDB: ${metrics.firebaseRtdbLatencyMs} ms  •  Firestore: ${metrics.firestoreLatencyMs} ms',
                style: AdminTheme.mono(
                  fontSize: 11.5,
                  color: AdminColors.textSecondary,
                ),
              ),
              Text(
                'Supabase REST: ${metrics.supabaseLatencyMs} ms  •  العينات: ${history.length}/30',
                style: AdminTheme.mono(
                  fontSize: 11.5,
                  color: AdminColors.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChartLegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _ChartLegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2.5),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AdminTheme.mono(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: AdminColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _TrafficPainter extends CustomPainter {
  final List<MetricTrendPoint> history;
  final Color fbColor;
  final Color sbColor;

  _TrafficPainter({
    required this.history,
    required this.fbColor,
    required this.sbColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = AdminColors.border.withValues(alpha: 0.7)
      ..strokeWidth = 1;

    for (int i = 0; i <= 3; i++) {
      final y = size.height * (i / 3.0);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (history.length < 2) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: 'جاري تجميع القراءات الزمنية الحية من المحركات...',
          style: AdminTheme.sans(color: AdminColors.textMuted, fontSize: 12),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      textPainter.paint(
        canvas,
        Offset(
          (size.width - textPainter.width) / 2,
          (size.height - textPainter.height) / 2,
        ),
      );
      return;
    }

    int maxRpm = 20;
    for (final p in history) {
      if (p.firebaseRpm > maxRpm) maxRpm = p.firebaseRpm;
      if (p.supabaseRpm > maxRpm) maxRpm = p.supabaseRpm;
    }

    final double stepX = size.width / (math.max(1, history.length - 1));
    final fbPath = Path();
    final sbPath = Path();

    for (int i = 0; i < history.length; i++) {
      final x = i * stepX;
      final fbY =
          size.height -
          (history[i].firebaseRpm / maxRpm) * (size.height - 16) -
          4;
      final sbY =
          size.height -
          (history[i].supabaseRpm / maxRpm) * (size.height - 16) -
          4;

      if (i == 0) {
        fbPath.moveTo(x, fbY);
        sbPath.moveTo(x, sbY);
      } else {
        fbPath.lineTo(x, fbY);
        sbPath.lineTo(x, sbY);
      }
    }

    final fbFillPath = Path.from(fbPath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fbFillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            fbColor.withValues(alpha: 0.22),
            fbColor.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    final sbFillPath = Path.from(sbPath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      sbFillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            sbColor.withValues(alpha: 0.18),
            sbColor.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      fbPath,
      Paint()
        ..color = fbColor
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    canvas.drawPath(
      sbPath,
      Paint()
        ..color = sbColor
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _TrafficPainter oldDelegate) => true;
}

class _QuotaOptimizerCard extends StatefulWidget {
  final EngineMetricsSnapshot metrics;

  const _QuotaOptimizerCard({required this.metrics});

  @override
  State<_QuotaOptimizerCard> createState() => _QuotaOptimizerCardState();
}

class _QuotaOptimizerCardState extends State<_QuotaOptimizerCard> {
  bool _purging = false;

  Future<void> _handlePurge({required bool onlyExpired}) async {
    setState(() => _purging = true);
    final sw = Stopwatch()..start();
    try {
      final res = await AdminApiService.instance.purgeStaleRelayMessages(
        onlyExpired: onlyExpired,
      );
      sw.stop();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AdminColors.surfaceElevated,
            content: Row(
              children: [
                const Icon(
                  Icons.check_circle_outline,
                  color: AdminColors.emerald,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'اكتمل التفريغ الفوري خلال ${sw.elapsedMilliseconds}ms: حُذف ${res['firebase']} حزمة من Firebase RTDB و ${res['supabase']} من Supabase.',
                    style: AdminTheme.sans(
                      color: AdminColors.textPrimary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AdminColors.surfaceElevated,
            content: Text(
              'تعذر إتمام التنظيف: $e',
              style: AdminTheme.sans(color: AdminColors.crimson, fontSize: 13),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _purging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;

    return ObsidianCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'موازن السعة والتخزين الصفري العابر (0MB Ephemeral Buffer)',
                    style: AdminTheme.sans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'تُحذف الرسائل المشفرة من السيرفر فور استلامها، ويمكنك تفريغ الحزم العالقة يدوياً هنا.',
                    style: AdminTheme.sans(
                      fontSize: 12,
                      color: AdminColors.textMuted,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed:
                        _purging ? null : () => _handlePurge(onlyExpired: true),
                    icon: const Icon(Icons.schedule_rounded, size: 16),
                    label: const Text('حذف المنتهي (+15د)'),
                  ),
                  FilledButton.icon(
                    onPressed: _purging
                        ? null
                        : () => _handlePurge(onlyExpired: false),
                    icon: _purging
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.cleaning_services_rounded, size: 16),
                    label: Text(
                      _purging ? 'جاري التفريغ...' : 'تصفير الطابور العابر (0MB)',
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 760;
              final rtdbMeter = _QuotaMeter(
                title: 'طابور الترحيل المؤقت (Firebase RTDB Queue)',
                valueText: m.firebaseQueueCount == 0
                    ? 'الطابور فارغ تماماً (0 KB) • سعة الحساب المجاني: 1,000 MB متاحة بالكامل'
                    : 'حزم قيد الترحيل: ${m.firebaseQueueCount} (~${(m.firebaseQueueCount * 1.2).toStringAsFixed(1)} KB) • استهلاك السعة: < 0.02% من سعة 1,000 MB',
                percent: (m.firebaseQueueCount / 1000.0).clamp(0.0, 1.0),
                percentLabel: m.firebaseQueueCount == 0
                    ? '0.0%'
                    : '${((m.firebaseQueueCount / 1000.0) * 100).toStringAsFixed(1)}% من حد الأمان',
                color: AdminColors.primaryBright,
              );
              final supaMeter = _QuotaMeter(
                title: 'طابور الترحيل وقنوات Realtime (Supabase)',
                valueText:
                    'حزم بالانتظار: ${m.supabaseQueueCount}  •  اتصالات WS نشطة: ${m.supabaseWsConnected ? 1 : 0} / 500',
                percent: ((m.supabaseQueueCount +
                            (m.supabaseWsConnected ? 1 : 0)) /
                        500.0)
                    .clamp(0.0, 1.0),
                percentLabel:
                    '${(((m.supabaseQueueCount + (m.supabaseWsConnected ? 1 : 0)) / 500.0) * 100).toStringAsFixed(1)}%',
                color: AdminColors.emerald,
              );

              if (isWide) {
                return Row(
                  children: [
                    Expanded(child: rtdbMeter),
                    const SizedBox(width: 16),
                    Expanded(child: supaMeter),
                  ],
                );
              }
              return Column(
                children: [
                  rtdbMeter,
                  const SizedBox(height: 12),
                  supaMeter,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _QuotaMeter extends StatelessWidget {
  final String title;
  final String valueText;
  final double percent;
  final String? percentLabel;
  final Color color;

  const _QuotaMeter({
    required this.title,
    required this.valueText,
    required this.percent,
    this.percentLabel,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AdminColors.surfaceInput,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AdminColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: AdminTheme.mono(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: AdminColors.textPrimary,
                ),
              ),
              Text(
                percentLabel ?? '${(percent * 100).toStringAsFixed(1)}%',
                style: AdminTheme.mono(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: percent.clamp(0.0, 1.0),
              backgroundColor: AdminColors.border,
              valueColor: AlwaysStoppedAnimation<Color>(color),
              minHeight: 5,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            valueText,
            style: AdminTheme.sans(fontSize: 11.5, color: AdminColors.textMuted),
          ),
        ],
      ),
    );
  }
}
