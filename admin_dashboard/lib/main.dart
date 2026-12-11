import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'firebase_options.dart';
import 'screens/admin_login_screen.dart';
import 'screens/audit_trail_tab.dart';
import 'screens/groups_tab.dart';
import 'screens/overview_tab.dart';
import 'screens/remote_control_tab.dart';
import 'screens/security_monitor_tab.dart';
import 'screens/services_tab.dart';
import 'screens/system_diagnostics_tab.dart';
import 'screens/users_tab.dart';
import 'services/admin_api_service.dart';
import 'services/cyber_telemetry_service.dart';
import 'services/system_diagnostics_service.dart';
import 'theme/admin_theme.dart';
import 'widgets/admin_ui_kit.dart';
import 'widgets/command_palette_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const AdminDashboardApp());
}

class AdminDashboardApp extends StatelessWidget {
  const AdminDashboardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nisaba Command & SOC',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: AdminTheme.darkTheme(),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              backgroundColor: AdminColors.canvas,
              body: Center(
                child: CircularProgressIndicator(
                  color: AdminColors.primaryBright,
                ),
              ),
            );
          }
          final user = snapshot.data;
          if (!AdminApiService.instance.isAuthorizedAdmin(user)) {
            return const AdminLoginScreen();
          }
          return const AdminShell();
        },
      ),
    );
  }
}

class _OpenCommandPaletteIntent extends Intent {
  const _OpenCommandPaletteIntent();
}

class _NavItemMeta {
  final int index;
  final String group;
  final String label;
  final String breadcrumb;
  final IconData icon;
  final IconData activeIcon;

  const _NavItemMeta({
    required this.index,
    required this.group,
    required this.label,
    required this.breadcrumb,
    required this.icon,
    required this.activeIcon,
  });
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _selectedIndex = 0;
  bool? _manualSidebarExpanded;
  final ValueNotifier<String?> _inspectUserUidNotifier = ValueNotifier(null);

  static const List<_NavItemMeta> _navItems = [
    _NavItemMeta(
      index: 0,
      group: 'المراقبة والرصد الحي',
      label: 'نظرة عامة والفضاء السيبراني',
      breadcrumb: 'مركز القيادة الحي (SOC Overview)',
      icon: Icons.public_outlined,
      activeIcon: Icons.public_rounded,
    ),
    _NavItemMeta(
      index: 1,
      group: 'المراقبة والرصد الحي',
      label: 'فحص سلامة المنظومة',
      breadcrumb: 'فحص الأنظمة الفرعية الثمانية',
      icon: Icons.monitor_heart_outlined,
      activeIcon: Icons.monitor_heart_rounded,
    ),
    _NavItemMeta(
      index: 2,
      group: 'المراقبة والرصد الحي',
      label: 'مراقبة التهديدات والردع',
      breadcrumb: 'مركز رصد الهجمات والحظر التلقائي IPS',
      icon: Icons.shield_outlined,
      activeIcon: Icons.shield_rounded,
    ),
    _NavItemMeta(
      index: 3,
      group: 'الهويات والمجتمعات',
      label: 'دليل المستخدمين والجلسات',
      breadcrumb: 'إدارة الهويات والمفاتيح والأجهزة',
      icon: Icons.people_outline_rounded,
      activeIcon: Icons.people_rounded,
    ),
    _NavItemMeta(
      index: 4,
      group: 'الهويات والمجتمعات',
      label: 'المجموعات والغرف المشفرة',
      breadcrumb: 'إدارة المجموعات والأعضاء',
      icon: Icons.workspaces_outlined,
      activeIcon: Icons.workspaces_rounded,
    ),
    _NavItemMeta(
      index: 5,
      group: 'السياسات والعمليات السحابية',
      label: 'سياسات التحكم عن بُعد',
      breadcrumb: 'إعدادات التشغيل الحي والحماية التلقائية',
      icon: Icons.tune_outlined,
      activeIcon: Icons.tune_rounded,
    ),
    _NavItemMeta(
      index: 6,
      group: 'السياسات والعمليات السحابية',
      label: 'البث المشفر وخدمات السيرفر',
      breadcrumb: 'الإشعارات المشفرة E2EE وخادم Vercel',
      icon: Icons.cell_tower_outlined,
      activeIcon: Icons.cell_tower_rounded,
    ),
    _NavItemMeta(
      index: 7,
      group: 'السياسات والعمليات السحابية',
      label: 'سجل التدقيق الجنائي',
      breadcrumb: 'سجل العمليات الإدارية الموثق',
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    CyberTelemetryService.instance.start();
  }

  @override
  void dispose() {
    _inspectUserUidNotifier.dispose();
    super.dispose();
  }

  void _openCommandPalette() {
    showDialog(
      context: context,
      builder: (ctx) => CommandPaletteDialog(
        onNavigateTab: (idx) {
          if (mounted) setState(() => _selectedIndex = idx);
        },
        onInspectUserUid: (uid) {
          _inspectUserUidNotifier.value = uid;
        },
      ),
    );
  }

  Future<void> _confirmTogglePanic(BuildContext context, bool enable) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: (enable ? AdminColors.crimson : AdminColors.emerald)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                enable
                    ? Icons.gpp_maybe_rounded
                    : Icons.verified_user_outlined,
                color: enable ? AdminColors.crimson : AdminColors.emerald,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              enable
                  ? 'تفعيل الإغلاق الأمني الشامل (Lockdown)'
                  : 'إنهاء وضع الطوارئ واستعادة التشغيل',
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            enable
                ? 'سيؤدي تفعيل الإغلاق الأمني إلى فرض شاشة الحماية على جميع الأجهزة، إيقاف إنشاء الحسابات الجديدة، وتعليق التراسل مؤقتاً لحين انتهاء المراجعة الأمنية.'
                : 'سيتم رفع الحجب المؤقت وإعادة تفعيل التسجيل والتراسل الفوري لجميع المستخدمين المصرح لهم.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('تراجع'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  enable ? AdminColors.crimson : AdminColors.emerald,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(enable ? 'تأكيد الإغلاق الفوري' : 'استعادة الوضع الطبيعي'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await AdminApiService.instance.togglePanicLockdown(enable: enable);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              enable
                  ? 'تم تفعيل الإغلاق الأمني الشامل وتعميمه على كافة الأجهزة'
                  : 'تم إنهاء وضع الطوارئ واستعادة التشغيل الطبيعي للمنظومة',
            ),
          ),
        );
      }
    }
  }

  Widget _buildActivePage() {
    switch (_selectedIndex) {
      case 0:
        return OverviewTab(
          onNavigateTab: (idx) => setState(() => _selectedIndex = idx),
        );
      case 1:
        return const SystemDiagnosticsTab();
      case 2:
        return const SecurityMonitorTab();
      case 3:
        return UsersTab(selectedUidNotifier: _inspectUserUidNotifier);
      case 4:
        return const GroupsTab();
      case 5:
        return const RemoteControlTab();
      case 6:
        return const ServicesTab();
      case 7:
        return const AuditTrailTab();
      default:
        return OverviewTab(
          onNavigateTab: (idx) => setState(() => _selectedIndex = idx),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isExpanded = _manualSidebarExpanded ?? (screenWidth >= 1120);
    final currentNav = _navItems[_selectedIndex];

    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            const _OpenCommandPaletteIntent(),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            const _OpenCommandPaletteIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenCommandPaletteIntent: CallbackAction<_OpenCommandPaletteIntent>(
            onInvoke: (_) {
              _openCommandPalette();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: AdminColors.canvas,
            body: ValueListenableBuilder<EngineMetricsSnapshot>(
              valueListenable: CyberTelemetryService.instance.metricsNotifier,
              builder: (context, metrics, _) {
                return Row(
                  children: [
                    // Bespoke Architectural Sidebar
                    _buildSidebar(isExpanded, metrics),

                    // Main Content Workspace (Top Command Bar + Active View)
                    Expanded(
                      child: Column(
                        children: [
                          _buildTopCommandBar(currentNav, metrics),
                          if (metrics.isPanicMode)
                            _buildLockdownAlertStrip(context),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: KeyedSubtree(
                                key: ValueKey<int>(_selectedIndex),
                                child: _buildActivePage(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLockdownAlertStrip(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      decoration: BoxDecoration(
        color: AdminColors.crimson.withValues(alpha: 0.14),
        border: Border(
          bottom: BorderSide(
            color: AdminColors.crimson.withValues(alpha: 0.4),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.gpp_maybe_rounded,
            size: 17,
            color: AdminColors.crimson,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'وضع الإغلاق الأمني الشامل (Lockdown) مفعل حالياً — التراسل وتسجيل الحسابات الجديدة متوقفان مؤقتاً على جميع الهواتف.',
              style: AdminTheme.sans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFFECACA),
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: AdminColors.crimson,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _confirmTogglePanic(context, false),
            child: Text(
              'إنهاء الإغلاق الآن',
              style: AdminTheme.sans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopCommandBar(
    _NavItemMeta currentNav,
    EngineMetricsSnapshot metrics,
  ) {
    final bothUp =
        (metrics.firebaseRtdbOnline || metrics.firestoreOnline) &&
        (metrics.supabaseRestOnline || metrics.supabaseWsConnected);

    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: const BoxDecoration(
        color: AdminColors.header,
        border: Border(
          bottom: BorderSide(color: AdminColors.border, width: 1),
        ),
      ),
      child: Row(
        children: [
          // Breadcrumb
          Expanded(
            child: Row(
              children: [
                Text(
                  'مركز القيادة',
                  style: AdminTheme.sans(
                    fontSize: 12.5,
                    color: AdminColors.textMuted,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    Icons.chevron_left_rounded,
                    size: 16,
                    color: AdminColors.textMuted,
                  ),
                ),
                Flexible(
                  child: Text(
                    currentNav.breadcrumb,
                    overflow: TextOverflow.ellipsis,
                    style: AdminTheme.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AdminColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Spotlight Ctrl+K Trigger
          InkWell(
            onTap: _openCommandPalette,
            borderRadius: BorderRadius.circular(9),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 270),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: AdminColors.surfaceInput,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: AdminColors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.search_rounded,
                    size: 15,
                    color: AdminColors.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'بحث سريع وأوامر فورية...',
                      overflow: TextOverflow.ellipsis,
                      style: AdminTheme.sans(
                        fontSize: 12,
                        color: AdminColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AdminColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: AdminColors.borderStrong),
                    ),
                    child: Text(
                      'Ctrl K',
                      style: AdminTheme.mono(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AdminColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 14),

          // Live Engine Telemetry Micro-Badge
          if (MediaQuery.of(context).size.width >= 960) ...[
            StatusBadge(
              label: bothUp
                  ? 'المحركان متصلان • ${metrics.firebaseRtdbLatencyMs}ms'
                  : 'جاري فحص المحركات',
              color: bothUp ? AdminColors.emerald : AdminColors.amber,
              compact: true,
            ),
            const SizedBox(width: 10),
          ],

          // Emergency Lockdown Button
          InkWell(
            onTap: () => _confirmTogglePanic(context, !metrics.isPanicMode),
            borderRadius: BorderRadius.circular(9),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: metrics.isPanicMode
                    ? AdminColors.crimson.withValues(alpha: 0.18)
                    : AdminColors.surfaceElevated,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: metrics.isPanicMode
                      ? AdminColors.crimson
                      : AdminColors.borderStrong,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    metrics.isPanicMode
                        ? Icons.lock_open_rounded
                        : Icons.gpp_maybe_outlined,
                    size: 15,
                    color: metrics.isPanicMode
                        ? AdminColors.crimson
                        : AdminColors.amber,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    metrics.isPanicMode ? 'فك الإغلاق' : 'طوارئ المنظومة',
                    style: AdminTheme.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: metrics.isPanicMode
                          ? const Color(0xFFFCA5A5)
                          : AdminColors.textPrimary,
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

  Widget _buildSidebar(bool expanded, EngineMetricsSnapshot metrics) {
    final groups = <String>[
      'المراقبة والرصد الحي',
      'الهويات والمجتمعات',
      'السياسات والعمليات السحابية',
    ];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: expanded ? 256 : 74,
      decoration: const BoxDecoration(
        color: AdminColors.sidebar,
        border: Border(
          left: BorderSide(color: AdminColors.border, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Brand Header
          Container(
            height: 58,
            padding: EdgeInsets.symmetric(horizontal: expanded ? 16 : 12),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AdminColors.border, width: 1),
              ),
            ),
            child: Row(
              mainAxisAlignment: expanded
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: AdminColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: AdminColors.primaryBright.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Image.asset(
                    'assets/images/app_logo_transparent.png',
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.shield_outlined,
                      size: 18,
                      color: AdminColors.primaryBright,
                    ),
                  ),
                ),
                if (expanded) ...[
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'نيسابا • مركز القيادة',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AdminTheme.sans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AdminColors.textPrimary,
                          ),
                        ),
                        Text(
                          'E2EE SECURITY CONSOLE',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AdminTheme.mono(
                            fontSize: 9.5,
                            color: AdminColors.textMuted,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'طي القائمة الجانبية',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.keyboard_double_arrow_right_rounded,
                      size: 17,
                      color: AdminColors.textMuted,
                    ),
                    onPressed: () =>
                        setState(() => _manualSidebarExpanded = false),
                  ),
                ],
              ],
            ),
          ),

          if (!expanded)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Center(
                child: IconButton(
                  tooltip: 'توسيع القائمة الجانبية',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.keyboard_double_arrow_left_rounded,
                    size: 17,
                    color: AdminColors.textMuted,
                  ),
                  onPressed: () =>
                      setState(() => _manualSidebarExpanded = true),
                ),
              ),
            ),

          // Categorized Navigation Items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              children: [
                for (final group in groups) ...[
                  if (expanded)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                      child: Text(
                        group,
                        style: AdminTheme.sans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AdminColors.textMuted,
                        ),
                      ),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Divider(height: 1),
                    ),
                  for (final item
                      in _navItems.where((n) => n.group == group))
                    _buildNavTile(item, expanded, metrics),
                ],
              ],
            ),
          ),

          // Admin Identity Footer
          Container(
            padding: EdgeInsets.all(expanded ? 12 : 8),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: AdminColors.border, width: 1),
              ),
            ),
            child: expanded
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: AdminColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AdminColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: AdminColors.primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.verified_user_outlined,
                            size: 16,
                            color: AdminColors.primaryBright,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'المشرف الجذري',
                                style: AdminTheme.sans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AdminColors.textPrimary,
                                ),
                              ),
                              Text(
                                FirebaseAuth.instance.currentUser?.email ??
                                    AdminApiService.adminEmail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AdminTheme.mono(
                                  fontSize: 10,
                                  color: AdminColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'تسجيل الخروج الآمن',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.logout_rounded,
                            size: 16,
                            color: AdminColors.textSecondary,
                          ),
                          onPressed: () => FirebaseAuth.instance.signOut(),
                        ),
                      ],
                    ),
                  )
                : Center(
                    child: IconButton(
                      tooltip: 'تسجيل الخروج الآمن',
                      icon: const Icon(
                        Icons.logout_rounded,
                        size: 18,
                        color: AdminColors.textSecondary,
                      ),
                      onPressed: () => FirebaseAuth.instance.signOut(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavTile(
    _NavItemMeta item,
    bool expanded,
    EngineMetricsSnapshot metrics,
  ) {
    final selected = _selectedIndex == item.index;

    // Live contextual badge for Threats, Users, and Diagnostics
    String? badge;
    Color badgeColor = AdminColors.primaryBright;
    if (item.index == 2 && metrics.unresolvedThreatsCount > 0) {
      badge = '${metrics.unresolvedThreatsCount}';
      badgeColor = AdminColors.crimson;
    } else if (item.index == 3 && metrics.onlineUsersCount > 0) {
      badge = '${metrics.onlineUsersCount}';
      badgeColor = AdminColors.emerald;
    } else if (item.index == 1) {
      final diagResults = SystemDiagnosticsService.instance.resultsNotifier.value;
      if (diagResults.isNotEmpty) {
        final crit = diagResults
            .where((r) => r.status == DiagnosticStatus.critical)
            .length;
        if (crit > 0) {
          badge = '!$crit';
          badgeColor = AdminColors.crimson;
        }
      }
    }

    final tileContent = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.only(bottom: 3),
      padding: EdgeInsets.symmetric(
        horizontal: expanded ? 11 : 0,
        vertical: 9.5,
      ),
      decoration: BoxDecoration(
        color: selected
            ? AdminColors.primary.withValues(alpha: 0.13)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected
              ? AdminColors.primary.withValues(alpha: 0.32)
              : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisAlignment:
            expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          Icon(
            selected ? item.activeIcon : item.icon,
            size: 19,
            color: selected
                ? AdminColors.primaryBright
                : AdminColors.textSecondary,
          ),
          if (expanded) ...[
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AdminTheme.sans(
                  fontSize: 12.8,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? AdminColors.textPrimary
                      : AdminColors.textSecondary,
                ),
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6.5,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  badge,
                  style: AdminTheme.mono(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
          ],
        ],
      ),
    );

    return Tooltip(
      message: expanded ? '' : item.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _selectedIndex = item.index),
        child: tileContent,
      ),
    );
  }
}
