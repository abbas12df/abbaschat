import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:admin_dashboard/screens/admin_login_screen.dart';
import 'package:admin_dashboard/services/cyber_telemetry_service.dart';
import 'package:admin_dashboard/theme/admin_theme.dart';
import 'package:admin_dashboard/widgets/admin_ui_kit.dart';
import 'package:admin_dashboard/widgets/command_palette_dialog.dart';
import 'package:admin_dashboard/widgets/cyber_globe_widget.dart';

void main() {
  testWidgets('AdminLoginScreen renders bespoke Zero-Trust login console', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AdminTheme.darkTheme(),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: AdminLoginScreen(),
        ),
      ),
    );

    expect(find.text('لوحة تحكم Nisaba المستقلة'), findsOneWidget);
    expect(find.text('دخول إلى لوحة التحكم'), findsOneWidget);
    expect(find.text('Zero-Trust JWT'), findsOneWidget);
  });

  testWidgets('CommandPaletteDialog filters items and navigates to selected tab', (
    WidgetTester tester,
  ) async {
    int? navigatedTab;
    await tester.pumpWidget(
      MaterialApp(
        theme: AdminTheme.darkTheme(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => CommandPaletteDialog(
                      onNavigateTab: (idx) => navigatedTab = idx,
                    ),
                  );
                },
                child: const Text('فتح الأوامر'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('فتح الأوامر'));
    await tester.pumpAndSettle();

    expect(find.text('دليل المستخدمين والجلسات'), findsOneWidget);
    await tester.tap(find.text('دليل المستخدمين والجلسات'));
    await tester.pumpAndSettle();

    expect(navigatedTab, 3);
  });

  testWidgets('Admin UI Kit components render with crisp hierarchy', (
    WidgetTester tester,
  ) async {
    String activeFilter = 'all';
    await tester.pumpWidget(
      MaterialApp(
        theme: AdminTheme.darkTheme(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: Column(
                  children: [
                    const AdminPageHeader(
                      eyebrow: 'SOC OVERVIEW',
                      title: 'مركز القيادة',
                      subtitle: 'وصف تفصيلي للقسم',
                    ),
                    const ExecutiveKpiCard(
                      label: 'الهويات النشطة',
                      value: '18',
                      subtitle: 'متصلون الآن',
                      icon: Icons.people_outline,
                      accent: AdminColors.primaryBright,
                    ),
                    SegmentedFilterBar(
                      selectedId: activeFilter,
                      onSelected: (id) => setState(() => activeFilter = id),
                      options: const [
                        FilterPillOption(id: 'all', label: 'الكل', count: 18),
                        FilterPillOption(id: 'online', label: 'متصل', count: 2),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('مركز القيادة'), findsOneWidget);
    expect(find.text('18'), findsNWidgets(2));
    await tester.tap(find.text('متصل'));
    await tester.pump();
    expect(activeFilter, 'online');
  });

  testWidgets('CyberGlobeWidget renders blue state and switches to red under attack', (
    WidgetTester tester,
  ) async {
    final safeMetrics = EngineMetricsSnapshot(
      firebaseRtdbOnline: true,
      firestoreOnline: true,
      supabaseRestOnline: true,
      supabaseWsConnected: true,
      isUnderAttack: false,
      unresolvedThreatsCount: 0,
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CyberGlobeWidget(metrics: safeMetrics),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.textContaining('حالة الكرة الأرضية: آمنة ومستقرة'),
      findsOneWidget,
    );
    expect(
      find.textContaining('النظام المزدوج النشط'),
      findsOneWidget,
    );

    final attackMetrics = EngineMetricsSnapshot(
      firebaseRtdbOnline: true,
      firestoreOnline: true,
      supabaseRestOnline: true,
      supabaseWsConnected: true,
      isUnderAttack: true,
      unresolvedThreatsCount: 2,
      lastAttackTitle: 'تزوير توقيع رقمي RSA',
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CyberGlobeWidget(metrics: attackMetrics),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.textContaining('حالة الكرة الأرضية: خطر / هجوم مرصود'),
      findsOneWidget,
    );
    expect(find.text('تزوير توقيع رقمي RSA'), findsOneWidget);
  });

  testWidgets('MetricTrendPoint and EngineMetricsSnapshot carry trend history', (
    WidgetTester tester,
  ) async {
    final now = DateTime.now();
    final point1 = MetricTrendPoint(
      time: now,
      firebaseRpm: 45,
      supabaseRpm: 12,
      firebaseLatencyMs: 120,
      supabaseLatencyMs: 180,
    );

    final metrics = EngineMetricsSnapshot(
      firebaseRtdbOnline: true,
      firestoreOnline: true,
      trendHistory: [point1],
      isPanicMode: true,
      isAutoBanActive: true,
      autoBannedCount: 3,
      updatedAt: now,
    );

    expect(metrics.trendHistory.length, 1);
    expect(metrics.trendHistory.first.firebaseRpm, 45);
    expect(metrics.isPanicMode, isTrue);
    expect(metrics.autoBannedCount, 3);
  });

  testWidgets('CyberGlobeWidget wide tactical cockpit renders security matrix and node fly-to', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final metrics = EngineMetricsSnapshot(
      firebaseRtdbOnline: true,
      firestoreOnline: true,
      supabaseRestOnline: true,
      supabaseWsConnected: true,
      onlineUsersCount: 2,
      firebaseRtdbLatencyMs: 85,
      supabaseLatencyMs: 110,
      isAutoBanActive: true,
      autoBannedCount: 0,
      userEndpoints: const {
        'u1': UserGeoEndpoint(
          uid: 'u1',
          displayName: 'عباس',
          ip: '185.98.171.243',
          city: 'بغداد',
          country: 'IQ',
          latDeg: 33.3152,
          lonDeg: 44.3661,
          isOnline: true,
        ),
        'u2': UserGeoEndpoint(
          uid: 'u2',
          displayName: 'أحمد',
          ip: '169.224.120.27',
          city: 'البصرة',
          country: 'IQ',
          latDeg: 30.5085,
          lonDeg: 47.7804,
          isOnline: true,
        ),
      },
      updatedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: CyberGlobeWidget(
              metrics: metrics,
              onSendRealPing: () {},
              onClearThreats: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('تشفير E2EE المزدوج'), findsOneWidget);
    expect(find.text('الردع التلقائي (IPS Auto-Ban)'), findsOneWidget);
    expect(find.text('جدار التوكنات (WAF Shield)'), findsOneWidget);
    expect(find.text('العزل الصفري (Zero-Knowledge)'), findsOneWidget);
    expect(find.text('مركز بغداد الرئيسي (HQ)'), findsOneWidget);
    expect(find.text('محرك Firebase RTDB'), findsOneWidget);
    expect(find.textContaining('185.98.171.243'), findsOneWidget);

    await tester.tap(find.text('محرك Firebase RTDB'));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.textContaining('Asia-SE1 • سنغافورة'), findsOneWidget);

    await tester.tap(find.text('عباس'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('IP: 185.98.171.243'), findsOneWidget);

    await tester.tap(find.text('تقريب دقيق 5x'));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('500%'), findsOneWidget);
  });
}
