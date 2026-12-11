import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/admin_api_service.dart';
import '../services/cyber_telemetry_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class UsersTab extends StatefulWidget {
  final ValueNotifier<String?>? selectedUidNotifier;

  const UsersTab({super.key, this.selectedUidNotifier});

  @override
  State<UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<UsersTab> {
  String _search = '';
  String _filter = 'all'; // all | online | has_key | banned
  String? _selectedUid;
  bool _isRefreshing = false;
  Map<String, String> _publicKeysMap = {};

  @override
  void initState() {
    super.initState();
    CyberTelemetryService.instance.start();
    _syncAll();
    widget.selectedUidNotifier?.addListener(_onExternalUidSelected);
    if (widget.selectedUidNotifier?.value != null) {
      _selectedUid = widget.selectedUidNotifier!.value;
    }
  }

  @override
  void dispose() {
    widget.selectedUidNotifier?.removeListener(_onExternalUidSelected);
    super.dispose();
  }

  void _onExternalUidSelected() {
    final uid = widget.selectedUidNotifier?.value;
    if (uid != null && mounted) {
      setState(() => _selectedUid = uid);
    }
  }

  Future<void> _syncAll({bool showToast = false}) async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await CyberTelemetryService.instance.refreshUsersFromServerNow();
      final keys = await AdminApiService.instance.fetchAllPublicKeysMap();
      if (mounted) {
        setState(() => _publicKeysMap = keys);
        if (showToast) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'تمت مزامنة دليل المستخدمين والمفاتيح العامة مباشرة من السيرفر',
              ),
              duration: Duration(seconds: 2),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _showBanReasonDialog(
    String uid,
    String displayName,
    bool currentlyBanned,
  ) async {
    if (currentlyBanned) {
      await AdminApiService.instance.setUserBanned(uid: uid, banned: false);
      await _syncAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم رفع الحظر وتفعيل حساب $displayName')),
        );
      }
      return;
    }

    final reasonCtrl = TextEditingController(
      text: 'مخالفة سياسات الاستخدام الآمن',
    );
    final presets = [
      'مخالفة سياسات الاستخدام الآمن',
      'رصد نشاط مشبوه أو محاولات إغراق',
      'انتحال هوية أو بلاغات متكررة',
      'مراجعة أمنية مؤقتة من الإدارة',
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حظر وتعليق حساب: $displayName'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'سيتم إيقاف الحساب فوراً في Firestore و Firebase Auth وعرض سبب التعليق التالي للمستخدم:',
                style: AdminTheme.sans(
                  fontSize: 12.5,
                  color: AdminColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: presets
                    .map(
                      (p) => ActionChip(
                        label: Text(p, style: const TextStyle(fontSize: 11.5)),
                        onPressed: () => reasonCtrl.text = p,
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'سبب الحظر المعروض للمستخدم',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AdminColors.crimson),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الحظر الفوري'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final reason = reasonCtrl.text.trim().isEmpty
          ? 'تم تعليق الحساب من الإدارة'
          : reasonCtrl.text.trim();
      await AdminApiService.instance.setUserBanned(
        uid: uid,
        banned: true,
        reason: reason,
      );
      await _syncAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حظر حساب $displayName بنجاح')),
        );
      }
    }
    reasonCtrl.dispose();
  }

  Future<void> _showDirectPushDialog(String uid, String displayName) async {
    final titleCtrl = TextEditingController(text: 'تنبيه من إدارة Nisaba');
    final bodyCtrl = TextEditingController();
    bool sending = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('إشعار مشفر خاص إلى: $displayName'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'يُشفّر هذا الإشعار محلياً بمفتاح RSA-2048 العام الخاص بالمستخدم قبل عبوره خادم Vercel.',
                  style: AdminTheme.sans(
                    fontSize: 12,
                    color: AdminColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'عنوان الإشعار'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'محتوى الرسالة الإدارية',
                    hintText: 'اكتب التنبيه المراد إيصاله للمستخدم...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: sending
                  ? null
                  : () async {
                      if (bodyCtrl.text.trim().isEmpty) return;
                      setDialogState(() => sending = true);
                      try {
                        await AdminApiService.instance
                            .sendDirectUserEncryptedPush(
                              uid: uid,
                              displayName: displayName,
                              title: titleCtrl.text.trim(),
                              body: bodyCtrl.text.trim(),
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'تم تشفير وإرسال الإشعار إلى $displayName بنجاح',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() => sending = false);
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(content: Text('تعذر الإرسال: $e')),
                          );
                        }
                      }
                    },
              icon: sending
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 16),
              label: const Text('تشفير وإرسال'),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    bodyCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EngineMetricsSnapshot>(
      valueListenable: CyberTelemetryService.instance.metricsNotifier,
      builder: (context, metrics, _) {
        return ValueListenableBuilder<
          List<QueryDocumentSnapshot<Map<String, dynamic>>>
        >(
          valueListenable: CyberTelemetryService.instance.liveUsersNotifier,
          builder: (context, rawDocs, _) {
            final endpoints = metrics.userEndpoints;

            // Compute counts for filter pills
            final totalCount = rawDocs.length;
            final onlineCount = rawDocs
                .where((d) => endpoints[d.id]?.isOnline == true)
                .length;
            final keyCount = rawDocs
                .where((d) => _publicKeysMap.containsKey(d.id))
                .length;
            final bannedCount = rawDocs
                .where((d) => d.data()['isBanned'] == true)
                .length;

            // Apply filter + search, and sort online users first
            final filteredDocs = rawDocs.where((doc) {
              final d = doc.data();
              final ep = endpoints[doc.id];
              final isOnline = ep?.isOnline == true;
              final hasKey = _publicKeysMap.containsKey(doc.id);
              final isBanned = d['isBanned'] == true;

              if (_filter == 'online' && !isOnline) return false;
              if (_filter == 'has_key' && !hasKey) return false;
              if (_filter == 'banned' && !isBanned) return false;

              if (_search.isNotEmpty) {
                final haystack =
                    '${d['displayName']} ${d['username']} ${d['email']} ${doc.id} ${ep?.ip ?? ''} ${ep?.city ?? ''}'
                        .toLowerCase();
                if (!haystack.contains(_search)) return false;
              }
              return true;
            }).toList()
              ..sort((a, b) {
                final aOnline = endpoints[a.id]?.isOnline == true;
                final bOnline = endpoints[b.id]?.isOnline == true;
                if (aOnline != bOnline) return aOnline ? -1 : 1;
                final aName = (a.data()['displayName'] ?? '').toString();
                final bName = (b.data()['displayName'] ?? '').toString();
                return aName.compareTo(bName);
              });

            QueryDocumentSnapshot<Map<String, dynamic>>? selectedDoc;
            if (_selectedUid != null) {
              for (final doc in rawDocs) {
                if (doc.id == _selectedUid) {
                  selectedDoc = doc;
                  break;
                }
              }
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(26, 22, 26, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AdminPageHeader(
                    eyebrow: 'IDENTITY, E2EE KEYS & SESSION GOVERNANCE',
                    title: 'دليل المستخدمين والجلسات المسجلة',
                    subtitle:
                        'مزامنة حية مباشرة مع السيرفر لإدارة الحسابات، فحص مفاتيح RSA-2048 العامة، والتحكم بالأجهزة عن بُعد.',
                    actions: [
                      OutlinedButton.icon(
                        onPressed: _isRefreshing
                            ? null
                            : () => _syncAll(showToast: true),
                        icon: _isRefreshing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 17),
                        label: const Text('مزامنة من السيرفر'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Toolbar: Filter Bar + Search Input
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      SegmentedFilterBar(
                        selectedId: _filter,
                        onSelected: (id) => setState(() => _filter = id),
                        options: [
                          FilterPillOption(
                            id: 'all',
                            label: 'الكل',
                            count: totalCount,
                          ),
                          FilterPillOption(
                            id: 'online',
                            label: 'متصل الآن',
                            count: onlineCount,
                            dotColor: AdminColors.emerald,
                          ),
                          FilterPillOption(
                            id: 'has_key',
                            label: 'مفتاح E2EE موثق',
                            count: keyCount,
                            dotColor: AdminColors.primaryBright,
                          ),
                          FilterPillOption(
                            id: 'banned',
                            label: 'محظور',
                            count: bannedCount,
                            dotColor: AdminColors.crimson,
                          ),
                        ],
                      ),
                      SizedBox(
                        width: 320,
                        child: AdminSearchField(
                          hintText: 'ابحث بالاسم، @المعرف، البريد، UID، أو IP...',
                          onChanged: (v) =>
                              setState(() => _search = v.trim().toLowerCase()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Master-Detail Workspace
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 960;
                        final directoryTable = _buildDirectoryCard(
                          filteredDocs,
                          endpoints,
                          isWide: isWide,
                        );

                        if (selectedDoc == null) {
                          return directoryTable;
                        }

                        final inspector = _UserForensicInspectorPanel(
                          key: ValueKey<String>(selectedDoc.id),
                          doc: selectedDoc,
                          endpoint: endpoints[selectedDoc.id],
                          publicKeyPem: _publicKeysMap[selectedDoc.id],
                          onClose: () => setState(() => _selectedUid = null),
                          onToggleBan: () => _showBanReasonDialog(
                            selectedDoc!.id,
                            (selectedDoc.data()['displayName'] ?? 'مستخدم')
                                .toString(),
                            selectedDoc.data()['isBanned'] == true,
                          ),
                          onSendDirectPush: () => _showDirectPushDialog(
                            selectedDoc!.id,
                            (selectedDoc.data()['displayName'] ?? 'مستخدم')
                                .toString(),
                          ),
                          onRefreshParent: _syncAll,
                        );

                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 6, child: directoryTable),
                              const SizedBox(width: 16),
                              SizedBox(width: 410, child: inspector),
                            ],
                          );
                        }

                        // Compact viewport: show inspector cleanly with back button
                        return inspector;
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

  Widget _buildDirectoryCard(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    Map<String, UserGeoEndpoint> endpoints, {
    required bool isWide,
  }) {
    if (docs.isEmpty) {
      return ObsidianCard(
        child: EmptyStatePanel(
          icon: Icons.person_off_outlined,
          title: 'لا توجد حسابات مطابقة',
          subtitle: 'جرّب تعديل عبارة البحث أو تغيير فلتر العرض الحالي.',
        ),
      );
    }

    return ObsidianCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          // Table Column Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            decoration: const BoxDecoration(
              color: AdminColors.surfaceInput,
              border: Border(
                bottom: BorderSide(color: AdminColors.border, width: 1),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    'الهوية والحساب',
                    style: AdminTheme.sans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AdminColors.textMuted,
                    ),
                  ),
                ),
                if (isWide)
                  Expanded(
                    flex: 3,
                    child: Text(
                      'الشبكة ومزود الاتصال (IP)',
                      style: AdminTheme.sans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AdminColors.textMuted,
                      ),
                    ),
                  ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'التشفير والحالة',
                    style: AdminTheme.sans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AdminColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 36),
              ],
            ),
          ),

          Expanded(
            child: ListView.separated(
              itemCount: docs.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final doc = docs[index];
                final d = doc.data();
                final uid = doc.id;
                final name = (d['displayName'] ?? 'بدون اسم').toString();
                final username = (d['username'] ?? '-').toString();
                final email = (d['email'] ?? '').toString();
                final photoUrl = (d['photoUrl'] ?? '').toString();
                final isBanned = d['isBanned'] == true;
                final isSelfAdmin =
                    email.toLowerCase() ==
                    AdminApiService.adminEmail.toLowerCase();
                final ep = endpoints[uid];
                final isOnline = ep?.isOnline == true;
                final hasKey = _publicKeysMap.containsKey(uid);
                final isSelected = _selectedUid == uid;

                return InkWell(
                  onTap: () => setState(() => _selectedUid = uid),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    color: isSelected
                        ? AdminColors.primary.withValues(alpha: 0.10)
                        : Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        // User Identity Column
                        Expanded(
                          flex: 4,
                          child: Row(
                            children: [
                              _UserAvatarBadge(
                                name: name,
                                photoUrl: photoUrl,
                                isOnline: isOnline,
                                isBanned: isBanned,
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
                                            name,
                                            overflow: TextOverflow.ellipsis,
                                            style: AdminTheme.sans(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                              color: isBanned
                                                  ? AdminColors.textMuted
                                                  : AdminColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '@$username',
                                          style: AdminTheme.mono(
                                            fontSize: 11,
                                            color: AdminColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      email.isNotEmpty ? email : 'UID: $uid',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AdminTheme.mono(
                                        fontSize: 11,
                                        color: AdminColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Network / ISP Column
                        if (isWide)
                          Expanded(
                            flex: 3,
                            child: ep != null && ep.isExactIpGeo
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        ep.city,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AdminTheme.sans(
                                          fontSize: 12,
                                          color: AdminColors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        ep.ip,
                                        style: AdminTheme.mono(
                                          fontSize: 11,
                                          color: AdminColors.primaryBright,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    isOnline
                                        ? 'متصل (قيد الجلب)'
                                        : 'غير متصل حالياً',
                                    style: AdminTheme.sans(
                                      fontSize: 11.5,
                                      color: AdminColors.textMuted,
                                    ),
                                  ),
                          ),

                        // Status & Key Badges Column
                        Expanded(
                          flex: 2,
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (isSelfAdmin)
                                const StatusBadge(
                                  label: 'مشرف جذري',
                                  color: AdminColors.primaryBright,
                                  compact: true,
                                  pulsingDot: false,
                                  icon: Icons.verified_user_outlined,
                                )
                              else if (isBanned)
                                const StatusBadge(
                                  label: 'محظور',
                                  color: AdminColors.crimson,
                                  compact: true,
                                )
                              else if (isOnline)
                                const StatusBadge(
                                  label: 'متصل',
                                  color: AdminColors.emerald,
                                  compact: true,
                                ),
                              if (hasKey)
                                const StatusBadge(
                                  label: 'RSA-2048',
                                  color: AdminColors.cyan,
                                  compact: true,
                                  pulsingDot: false,
                                  icon: Icons.vpn_key_outlined,
                                ),
                            ],
                          ),
                        ),

                        Icon(
                          Icons.chevron_left_rounded,
                          size: 18,
                          color: isSelected
                              ? AdminColors.primaryBright
                              : AdminColors.textMuted,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _UserAvatarBadge extends StatelessWidget {
  final String name;
  final String photoUrl;
  final bool isOnline;
  final bool isBanned;

  const _UserAvatarBadge({
    required this.name,
    required this.photoUrl,
    required this.isOnline,
    required this.isBanned,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty ? trimmed.characters.first : '؟';
    final hasValidPhoto = photoUrl.startsWith('http');

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: isBanned
                ? AdminColors.crimson.withValues(alpha: 0.14)
                : AdminColors.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isBanned
                  ? AdminColors.crimson.withValues(alpha: 0.4)
                  : AdminColors.borderStrong,
            ),
            image: hasValidPhoto
                ? DecorationImage(
                    image: NetworkImage(photoUrl),
                    fit: BoxFit.cover,
                  )
                : null,
          ),
          alignment: Alignment.center,
          child: hasValidPhoto
              ? null
              : Text(
                  initial.toUpperCase(),
                  style: AdminTheme.sans(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isBanned
                        ? AdminColors.crimson
                        : AdminColors.primaryBright,
                  ),
                ),
        ),
        if (isOnline && !isBanned)
          Positioned(
            bottom: -1,
            right: -1,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: AdminColors.emerald,
                shape: BoxShape.circle,
                border: Border.all(color: AdminColors.surface, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}

class _UserForensicInspectorPanel extends StatefulWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  final UserGeoEndpoint? endpoint;
  final String? publicKeyPem;
  final VoidCallback onClose;
  final VoidCallback onToggleBan;
  final VoidCallback onSendDirectPush;
  final Future<void> Function({bool showToast}) onRefreshParent;

  const _UserForensicInspectorPanel({
    super.key,
    required this.doc,
    required this.endpoint,
    required this.publicKeyPem,
    required this.onClose,
    required this.onToggleBan,
    required this.onSendDirectPush,
    required this.onRefreshParent,
  });

  @override
  State<_UserForensicInspectorPanel> createState() =>
      _UserForensicInspectorPanelState();
}

class _UserForensicInspectorPanelState
    extends State<_UserForensicInspectorPanel> {
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _devices = [];
  bool _loadingDevices = true;
  bool _rotatingKey = false;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    setState(() => _loadingDevices = true);
    try {
      final docs = await AdminApiService.instance.fetchUserDevicesFromServer(
        widget.doc.id,
      );
      if (mounted) setState(() => _devices = docs);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingDevices = false);
    }
  }

  Future<void> _triggerForceKeyRotation() async {
    setState(() => _rotatingKey = true);
    try {
      await AdminApiService.instance.forceUserKeyRotation(widget.doc.id);
      await widget.onRefreshParent();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تم إرسال أمر تدوير مفاتيح RSA-2048 الإجباري — سيتم توليد ورفع المفتاح الجديد تلقائياً من جهاز المستخدم',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _rotatingKey = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc.data();
    final uid = widget.doc.id;
    final name = (d['displayName'] ?? 'بدون اسم').toString();
    final username = (d['username'] ?? '-').toString();
    final email = (d['email'] ?? '').toString();
    final bio = (d['bio'] ?? '').toString();
    final isBanned = d['isBanned'] == true;
    final banReason = (d['banReason'] ?? '').toString();
    final mustRotateKeys = d['mustRotateKeys'] == true;
    final isSelfAdmin =
        email.toLowerCase() == AdminApiService.adminEmail.toLowerCase();
    final hasKey =
        widget.publicKeyPem != null && widget.publicKeyPem!.isNotEmpty;

    return ObsidianCard(
      padding: EdgeInsets.zero,
      borderColor: AdminColors.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Inspector Header
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
            decoration: const BoxDecoration(
              color: AdminColors.surfaceInput,
              border: Border(
                bottom: BorderSide(color: AdminColors.border, width: 1),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.manage_accounts_outlined,
                  size: 18,
                  color: AdminColors.primaryBright,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'مفتش الهوية والجلسات',
                    style: AdminTheme.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'إغلاق المفتش',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                // Identity Card
                Row(
                  children: [
                    _UserAvatarBadge(
                      name: name,
                      photoUrl: (d['photoUrl'] ?? '').toString(),
                      isOnline: widget.endpoint?.isOnline == true,
                      isBanned: isBanned,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: AdminTheme.sans(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '@$username  •  $email',
                            style: AdminTheme.mono(
                              fontSize: 11,
                              color: AdminColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    bio,
                    style: AdminTheme.sans(
                      fontSize: 12,
                      color: AdminColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                CopyableMonoBadge(
                  label: 'UID: $uid',
                  copyValue: uid,
                  icon: Icons.fingerprint_rounded,
                ),
                if (widget.endpoint != null) ...[
                  const SizedBox(height: 8),
                  CopyableMonoBadge(
                    label:
                        '${widget.endpoint!.city} • ${widget.endpoint!.ip}',
                    copyValue: widget.endpoint!.ip,
                    icon: Icons.router_outlined,
                    color: AdminColors.primaryBright,
                  ),
                ],

                if (isBanned && banReason.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AdminColors.crimson.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AdminColors.crimson.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      'سبب التعليق الحالي: $banReason',
                      style: AdminTheme.sans(
                        fontSize: 12,
                        color: const Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 16),

                // Quick Actions Row
                if (!isSelfAdmin)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.onSendDirectPush,
                          icon: const Icon(
                            Icons.notifications_active_outlined,
                            size: 16,
                          ),
                          label: const Text('إشعار مشفر'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: isBanned
                                ? AdminColors.emerald
                                : AdminColors.crimson,
                          ),
                          onPressed: widget.onToggleBan,
                          icon: Icon(
                            isBanned
                                ? Icons.lock_open_rounded
                                : Icons.block_rounded,
                            size: 16,
                          ),
                          label: Text(isBanned ? 'فك الحظر' : 'حظر الحساب'),
                        ),
                      ),
                    ],
                  ),

                const SizedBox(height: 20),
                const Divider(),
                const SizedBox(height: 16),

                // E2EE Public Key Section
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'مفتاح التشفير الطرفي (E2EE Key)',
                      style: AdminTheme.sans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    StatusBadge(
                      label: hasKey ? 'RSA-2048 موثق' : 'غير مسجل',
                      color: hasKey ? AdminColors.emerald : AdminColors.amber,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: AdminColors.surfaceInput,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AdminColors.border),
                  ),
                  child: SelectableText(
                    hasKey
                        ? '${widget.publicKeyPem!.substring(0, widget.publicKeyPem!.length.clamp(0, 120))}...'
                        : 'لم يقم هذا الحساب برفع مفتاح عام إلى عقدة RTDB بعد.',
                    style: AdminTheme.mono(
                      fontSize: 10.5,
                      color: AdminColors.textSecondary,
                    ),
                  ),
                ),
                if (mustRotateKeys) ...[
                  const SizedBox(height: 8),
                  Text(
                    'أمر تدوير المفاتيح قيد الانتظار — سيُنفذ تلقائياً فور اتصال هاتف المستخدم.',
                    style: AdminTheme.sans(
                      fontSize: 11.5,
                      color: AdminColors.amber,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _rotatingKey ? null : _triggerForceKeyRotation,
                  icon: const Icon(Icons.lock_reset_rounded, size: 16),
                  label: Text(
                    _rotatingKey
                        ? 'جاري إرسال الأمر...'
                        : 'أمر إجباري بتدوير مفاتيح التشفير',
                  ),
                ),

                const SizedBox(height: 20),
                const Divider(),
                const SizedBox(height: 16),

                // Registered Devices & Remote Wipe Section
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'الأجهزة والجلسات المسجلة (${_devices.length})',
                      style: AdminTheme.sans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      tooltip: 'تحديث الأجهزة من السيرفر',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      onPressed: _loadDevices,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_loadingDevices)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (_devices.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AdminColors.surfaceInput,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: AdminColors.border),
                    ),
                    child: Text(
                      'لا توجد جلسات أجهزة مسجلة لهذا الحساب بعد.',
                      style: AdminTheme.sans(
                        fontSize: 12,
                        color: AdminColors.textMuted,
                      ),
                    ),
                  )
                else
                  for (final devDoc in _devices) _buildDeviceCard(uid, devDoc),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceCard(
    String uid,
    QueryDocumentSnapshot<Map<String, dynamic>> devDoc,
  ) {
    final d = devDoc.data();
    final deviceId = devDoc.id;
    final deviceName = (d['deviceName'] ?? 'جهاز غير معروف').toString();
    final osVersion = (d['osVersion'] ?? '').toString();
    final isRevoked = d['isRevoked'] == true;
    final wipeRequested = d['wipeRequested'] == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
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
            children: [
              const Icon(
                Icons.smartphone_rounded,
                size: 16,
                color: AdminColors.primaryBright,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$deviceName ($osVersion)',
                  style: AdminTheme.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              StatusBadge(
                label: wipeRequested
                    ? 'مسح عن بُعد'
                    : isRevoked
                        ? 'جلسة ملغاة'
                        : 'نشط',
                color: wipeRequested
                    ? AdminColors.crimson
                    : isRevoked
                        ? AdminColors.amber
                        : AdminColors.emerald,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            deviceId,
            style: AdminTheme.mono(fontSize: 10.5, color: AdminColors.textMuted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (!isRevoked && !wipeRequested)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 14),
                  label: const Text('إنهاء الجلسة', style: TextStyle(fontSize: 11.5)),
                  onPressed: () async {
                    await AdminApiService.instance.revokeDeviceSession(
                      uid: uid,
                      deviceId: deviceId,
                      deviceName: deviceName,
                    );
                    await _loadDevices();
                  },
                ),
              if (!wipeRequested)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AdminColors.crimson,
                    side: BorderSide(
                      color: AdminColors.crimson.withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                  ),
                  icon: const Icon(Icons.delete_forever_rounded, size: 14),
                  label: const Text('مسح البيانات', style: TextStyle(fontSize: 11.5)),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('تأكيد المسح الشامل عن بُعد'),
                        content: Text(
                          'سيتم حذف كافة المحادثات المحلية والمفاتيح التشفيرية من الجهاز "$deviceName" نهائياً بمجرد اتصاله.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('إلغاء'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AdminColors.crimson,
                            ),
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('تأكيد المسح'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await AdminApiService.instance.requestRemoteWipe(
                        uid: uid,
                        deviceId: deviceId,
                        deviceName: deviceName,
                      );
                      await _loadDevices();
                    }
                  },
                ),
              IconButton(
                tooltip: 'حذف سجل الجهاز',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 16,
                  color: AdminColors.textMuted,
                ),
                onPressed: () async {
                  await AdminApiService.instance.deleteDeviceRecord(
                    uid: uid,
                    deviceId: deviceId,
                    deviceName: deviceName,
                  );
                  await _loadDevices();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
