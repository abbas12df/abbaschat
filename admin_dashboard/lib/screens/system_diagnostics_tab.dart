import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/system_diagnostics_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class SystemDiagnosticsTab extends StatefulWidget {
  const SystemDiagnosticsTab({super.key});

  @override
  State<SystemDiagnosticsTab> createState() => _SystemDiagnosticsTabState();
}

class _SystemDiagnosticsTabState extends State<SystemDiagnosticsTab> {
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    if (SystemDiagnosticsService.instance.resultsNotifier.value.isEmpty) {
      SystemDiagnosticsService.instance.runFullDiagnosticSuite();
    }
  }

  Color _statusColor(DiagnosticStatus status) {
    switch (status) {
      case DiagnosticStatus.healthy:
        return AdminColors.emerald;
      case DiagnosticStatus.warning:
        return AdminColors.amber;
      case DiagnosticStatus.critical:
        return AdminColors.crimson;
      case DiagnosticStatus.running:
        return AdminColors.primaryBright;
      case DiagnosticStatus.idle:
        return AdminColors.textMuted;
    }
  }

  IconData _statusIcon(DiagnosticStatus status) {
    switch (status) {
      case DiagnosticStatus.healthy:
        return Icons.check_circle_outline_rounded;
      case DiagnosticStatus.warning:
        return Icons.warning_amber_rounded;
      case DiagnosticStatus.critical:
        return Icons.error_outline_rounded;
      case DiagnosticStatus.running:
        return Icons.sync_rounded;
      case DiagnosticStatus.idle:
        return Icons.help_outline_rounded;
    }
  }

  String _statusLabel(DiagnosticStatus status) {
    switch (status) {
      case DiagnosticStatus.healthy:
        return 'سليم';
      case DiagnosticStatus.warning:
        return 'تنبيه';
      case DiagnosticStatus.critical:
        return 'حرج';
      case DiagnosticStatus.running:
        return 'قيد الفحص';
      case DiagnosticStatus.idle:
        return 'بالانتظار';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 22, 26, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdminPageHeader(
            eyebrow: 'AUTOMATED SUBSYSTEM INTEGRITY SUITE • 8 PROBES',
            title: 'فحص سلامة المنظومة والاتصال السحابي',
            subtitle:
                'اختبار حي مباشر لخوادم المصادقة، قواعد البيانات، وسطاء الترحيل، وتطابق مفاتيح RSA-2048 العامة.',
            actions: [
              OutlinedButton.icon(
                onPressed: () {
                  final text = SystemDiagnosticsService.instance
                      .exportReportAsText();
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'تم نسخ التقرير التشخيصي الكامل إلى الحافظة',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.assignment_outlined, size: 17),
                label: const Text('نسخ التقرير الفني'),
              ),
              ValueListenableBuilder<bool>(
                valueListenable:
                    SystemDiagnosticsService.instance.isRunningNotifier,
                builder: (context, isRunning, _) {
                  return FilledButton.icon(
                    onPressed: isRunning
                        ? null
                        : () => SystemDiagnosticsService.instance
                              .runFullDiagnosticSuite(),
                    icon: isRunning
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.play_arrow_rounded, size: 19),
                    label: Text(
                      isRunning ? 'جاري الفحص الشامل...' : 'تشغيل الفحص الشامل',
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Score Banner + Filter Bar
          ValueListenableBuilder<List<DiagnosticCheckResult>>(
            valueListenable: SystemDiagnosticsService.instance.resultsNotifier,
            builder: (context, results, _) {
              if (results.isEmpty) {
                return const ObsidianCard(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: Text('جاري تهيئة وبدء الفحص الآلي للأنظمة الفرعية...'),
                  ),
                );
              }

              final healthyCount = results
                  .where((r) => r.status == DiagnosticStatus.healthy)
                  .length;
              final warningCount = results
                  .where((r) => r.status == DiagnosticStatus.warning)
                  .length;
              final criticalCount = results
                  .where((r) => r.status == DiagnosticStatus.critical)
                  .length;
              final total = results.length;
              final scorePercent = total == 0
                  ? 0
                  : ((healthyCount / total) * 100).round();
              final avgLatency = total == 0
                  ? 0
                  : (results.fold<int>(0, (s, e) => s + e.latencyMs) / total)
                        .round();

              final bannerColor = criticalCount > 0
                  ? AdminColors.crimson
                  : warningCount > 0
                      ? AdminColors.amber
                      : AdminColors.emerald;

              return ObsidianCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 16,
                ),
                borderColor: bannerColor.withValues(alpha: 0.35),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  runSpacing: 14,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 56,
                          height: 56,
                          child: CustomPaint(
                            painter: _RadialScorePainter(
                              percent: scorePercent / 100.0,
                              color: bannerColor,
                            ),
                            child: Center(
                              child: Text(
                                '$scorePercent%',
                                style: AdminTheme.mono(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: bannerColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                criticalCount == 0 && warningCount == 0
                                    ? 'جميع الأنظمة الفرعية تعمل بكفاءة مثالية'
                                    : criticalCount > 0
                                        ? 'يوجد $criticalCount نظام فرعي يتطلب معالجة فورية'
                                        : 'المنظومة مستقرة مع $warningCount ملاحظة تشغيلية',
                                style: AdminTheme.sans(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: AdminColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'اجتاز $healthyCount من $total اختبار  •  متوسط زمن الاستجابة: $avgLatency ms',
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
                    SegmentedFilterBar(
                      selectedId: _filter,
                      onSelected: (v) => setState(() => _filter = v),
                      options: [
                        FilterPillOption(
                          id: 'all',
                          label: 'الكل',
                          count: total,
                        ),
                        FilterPillOption(
                          id: 'healthy',
                          label: 'سليم',
                          count: healthyCount,
                          dotColor: AdminColors.emerald,
                        ),
                        FilterPillOption(
                          id: 'warning',
                          label: 'تنبيه',
                          count: warningCount,
                          dotColor: AdminColors.amber,
                        ),
                        FilterPillOption(
                          id: 'critical',
                          label: 'حرج',
                          count: criticalCount,
                          dotColor: AdminColors.crimson,
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),

          // Subsystem Check Cards
          Expanded(
            child: ValueListenableBuilder<List<DiagnosticCheckResult>>(
              valueListenable:
                  SystemDiagnosticsService.instance.resultsNotifier,
              builder: (context, results, _) {
                final filtered = results.where((r) {
                  if (_filter == 'all') return true;
                  if (_filter == 'healthy') {
                    return r.status == DiagnosticStatus.healthy;
                  }
                  if (_filter == 'warning') {
                    return r.status == DiagnosticStatus.warning;
                  }
                  if (_filter == 'critical') {
                    return r.status == DiagnosticStatus.critical;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return const ObsidianCard(
                    child: EmptyStatePanel(
                      icon: Icons.fact_check_outlined,
                      title: 'لا توجد عناصر مطابقة لهذا الفلتر',
                      subtitle: 'اختر "الكل" لعرض كافة اختبارات المنظومة.',
                    ),
                  );
                }

                return ValueListenableBuilder<String?>(
                  valueListenable:
                      SystemDiagnosticsService.instance.runningSingleIdNotifier,
                  builder: (context, runningId, _) {
                    return ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final color = _statusColor(item.status);
                        final icon = _statusIcon(item.status);
                        final isReTesting = runningId == item.id;

                        return ObsidianCard(
                          padding: const EdgeInsets.all(18),
                          borderColor: item.status == DiagnosticStatus.healthy
                              ? AdminColors.border
                              : color.withValues(alpha: 0.4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.13),
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(icon, color: color, size: 19),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              item.title,
                                              style: AdminTheme.sans(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14.5,
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AdminColors.surfaceInput,
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                                border: Border.all(
                                                  color: AdminColors.border,
                                                ),
                                              ),
                                              child: Text(
                                                item.category,
                                                style: AdminTheme.sans(
                                                  fontSize: 10.5,
                                                  color: AdminColors.textMuted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.summary,
                                          style: AdminTheme.sans(
                                            color: color,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (item.latencyMs > 0) ...[
                                    Text(
                                      '${item.latencyMs} ms',
                                      style: AdminTheme.mono(
                                        fontSize: 11.5,
                                        color: AdminColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                  ],
                                  StatusBadge(
                                    label: _statusLabel(item.status),
                                    color: color,
                                    compact: true,
                                    pulsingDot: false,
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: 'إعادة فحص هذا النظام الفرعي فقط',
                                    visualDensity: VisualDensity.compact,
                                    icon: isReTesting
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.refresh_rounded,
                                            size: 17,
                                            color: AdminColors.textSecondary,
                                          ),
                                    onPressed: isReTesting
                                        ? null
                                        : () => SystemDiagnosticsService
                                              .instance
                                              .runSingleCheck(item.id),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              const Divider(height: 1),
                              const SizedBox(height: 10),
                              Text(
                                item.details,
                                style: AdminTheme.sans(
                                  fontSize: 12.5,
                                  color: AdminColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: AdminColors.surfaceInput,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: AdminColors.border),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.info_outline_rounded,
                                      size: 15,
                                      color: AdminColors.primaryBright,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'التوصية: ${item.recommendation}',
                                        style: AdminTheme.sans(
                                          fontSize: 12,
                                          color: AdminColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RadialScorePainter extends CustomPainter {
  final double percent;
  final Color color;

  _RadialScorePainter({required this.percent, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 4;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = AdminColors.border
        ..strokeWidth = 4.5
        ..style = PaintingStyle.stroke,
    );

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * percent.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = color
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _RadialScorePainter oldDelegate) =>
      oldDelegate.percent != percent || oldDelegate.color != color;
}
