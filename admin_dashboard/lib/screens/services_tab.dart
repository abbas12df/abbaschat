import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/admin_api_service.dart';
import '../services/cyber_telemetry_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class ServicesTab extends StatefulWidget {
  const ServicesTab({super.key});

  @override
  State<ServicesTab> createState() => _ServicesTabState();
}

class _ServicesTabState extends State<ServicesTab> {
  final _relayController = TextEditingController(
    text: AdminApiService.instance.relayBaseUrl,
  );
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();

  String _audienceMode = 'all'; // all | single
  String? _selectedTargetUid;
  bool _sending = false;
  bool _probingAuth = false;
  bool _purging = false;

  int? _totalAuthUsers;
  int? _disabledAuthUsers;
  int? _authProbeLatencyMs;
  String? _authProbeError;
  int _eligibleEncryptedRecipients = 0;

  @override
  void initState() {
    super.initState();
    CyberTelemetryService.instance.start();
    _refreshReadiness();
    _loadAuthStats();
  }

  Future<void> _refreshReadiness() async {
    await CyberTelemetryService.instance.refreshUsersFromServerNow();
    final keys = await AdminApiService.instance.fetchAllPublicKeysMap();
    final users = CyberTelemetryService.instance.liveUsersNotifier.value;
    int eligible = 0;
    for (final doc in users) {
      final d = doc.data();
      final token = (d['fcmToken'] ?? '').toString();
      final banned = d['isBanned'] == true;
      if (!banned && token.isNotEmpty && keys.containsKey(doc.id)) {
        eligible++;
      }
    }
    if (mounted) {
      setState(() => _eligibleEncryptedRecipients = eligible);
    }
  }

  Future<void> _sendNotification() async {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();
    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تعبئة عنوان الإشعار ونص الرسالة.')),
      );
      return;
    }
    if (_audienceMode == 'single' &&
        (_selectedTargetUid == null || _selectedTargetUid!.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى اختيار المستخدم المستهدف أولاً.')),
      );
      return;
    }

    setState(() => _sending = true);
    try {
      AdminApiService.instance.relayBaseUrl = _relayController.text.trim();
      Map<String, dynamic> res;
      if (_audienceMode == 'single') {
        final targetLabel = CyberTelemetryService.instance.resolveUserName(
          _selectedTargetUid,
        );
        res = await AdminApiService.instance.sendDirectUserEncryptedPush(
          uid: _selectedTargetUid!,
          displayName: targetLabel,
          title: title,
          body: body,
        );
      } else {
        res = await AdminApiService.instance.sendBroadcastPush(
          title: title,
          body: body,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'اكتمل التشفير والإرسال بنجاح — استلم: ${res['sent']} (فشل: ${res['failed'] ?? 0})',
            ),
          ),
        );
        _titleController.clear();
        _bodyController.clear();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر الإرسال: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _loadAuthStats() async {
    setState(() {
      _probingAuth = true;
      _authProbeError = null;
    });
    final sw = Stopwatch()..start();
    try {
      AdminApiService.instance.relayBaseUrl = _relayController.text.trim();
      final res = await AdminApiService.instance.getAuthStats();
      sw.stop();
      if (mounted) {
        setState(() {
          _totalAuthUsers = (res['totalUsers'] as num?)?.toInt() ?? 0;
          _disabledAuthUsers = (res['disabledUsers'] as num?)?.toInt() ?? 0;
          _authProbeLatencyMs = sw.elapsedMilliseconds;
        });
      }
    } catch (e) {
      sw.stop();
      if (mounted) {
        setState(() => _authProbeError = '$e');
      }
    } finally {
      if (mounted) setState(() => _probingAuth = false);
    }
  }

  Future<void> _handleQueuePurge() async {
    setState(() => _purging = true);
    try {
      final res = await AdminApiService.instance.purgeStaleRelayMessages();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم تفريغ الطابور العابر: Supabase (${res['supabase']}) • Firebase RTDB (${res['firebase']})',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _purging = false);
    }
  }

  void _applyTemplate(String title, String body) {
    setState(() {
      _titleController.text = title;
      _bodyController.text = body;
    });
  }

  @override
  void dispose() {
    _relayController.dispose();
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 22, 26, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdminPageHeader(
            eyebrow: 'ZERO-KNOWLEDGE PUSH BROADCAST & CLOUD RELAY',
            title: 'البث المشفر وخدمات الخادم السحابي',
            subtitle:
                'إرسال إشعارات مشفرة طرفياً لكل مستخدم بمفتاحه العام دون اطلاع خادم Vercel أو FCM على النص الأصلي.',
            actions: [
              StatusBadge(
                label: '$_eligibleEncryptedRecipients جهاز مؤهل للتشفير',
                color: AdminColors.emerald,
              ),
              OutlinedButton.icon(
                onPressed: () {
                  _refreshReadiness();
                  _loadAuthStats();
                },
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('فحص الجاهزية'),
              ),
            ],
          ),
          const SizedBox(height: 20),

          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 960;
              final composer = _buildBroadcastComposerCard();
              final infra = _buildCloudInfraColumn();

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: composer),
                    const SizedBox(width: 20),
                    Expanded(flex: 5, child: infra),
                  ],
                );
              }
              return Column(
                children: [
                  composer,
                  const SizedBox(height: 18),
                  infra,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBroadcastComposerCard() {
    return ObsidianCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'منصة تحرير وتشفير الإشعارات (RSA-OAEP + AES-GCM)',
                style: AdminTheme.sans(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SegmentedFilterBar(
                selectedId: _audienceMode,
                onSelected: (v) => setState(() => _audienceMode = v),
                options: const [
                  FilterPillOption(id: 'all', label: 'بث جماعي للكل'),
                  FilterPillOption(id: 'single', label: 'مستخدم محدد'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (_audienceMode == 'single') ...[
            ValueListenableBuilder<
              List<QueryDocumentSnapshot<Map<String, dynamic>>>
            >(
              valueListenable: CyberTelemetryService.instance.liveUsersNotifier,
              builder: (context, userDocs, _) {
                return DropdownButtonFormField<String>(
                  initialValue: _selectedTargetUid,
                  decoration: const InputDecoration(
                    labelText: 'اختر المستخدم المستهدف',
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                  ),
                  dropdownColor: AdminColors.surfaceElevated,
                  items: userDocs.map((doc) {
                    final d = doc.data();
                    final name = (d['displayName'] ?? doc.id).toString();
                    final username = (d['username'] ?? '-').toString();
                    return DropdownMenuItem<String>(
                      value: doc.id,
                      child: Text(
                        '$name (@$username)',
                        overflow: TextOverflow.ellipsis,
                        style: AdminTheme.sans(fontSize: 13),
                      ),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _selectedTargetUid = val),
                );
              },
            ),
            const SizedBox(height: 14),
          ],

          // Quick Templates
          Text(
            'قوالب سريعة جاهزة:',
            style: AdminTheme.sans(
              fontSize: 11.5,
              color: AdminColors.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ActionChip(
                label: const Text('تحديث أمني جديد'),
                onPressed: () => _applyTemplate(
                  'تحديث أمني جديد متاح',
                  'يرجى تحديث تطبيق Nisaba إلى أحدث إصدار للاستفادة من تحسينات الأداء والتشفير.',
                ),
              ),
              ActionChip(
                label: const Text('صيانة مجدولة'),
                onPressed: () => _applyTemplate(
                  'تنبيه صيانة دورية قصيرة',
                  'ستُجرى عملية تحسين مجدولة للخوادم خلال دقائق دون أي تأثير على محادثاتك المشفرة.',
                ),
              ),
              ActionChip(
                label: const Text('تنبيه حماية الحساب'),
                onPressed: () => _applyTemplate(
                  'توصية أمنية لحسابك',
                  'تذكير أمني: لا تشارك رمز التحقق أو بيانات دخولك مع أي طرف نهائياً.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          TextField(
            controller: _titleController,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'عنوان الإشعار',
              prefixIcon: Icon(Icons.title_rounded, size: 18),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bodyController,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'نص الإشعار المشفر',
              hintText: 'يتم تشفير هذا النص محلياً لكل جهاز على حدة قبل الإرسال...',
            ),
          ),
          const SizedBox(height: 16),

          // Live Push Banner Preview
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AdminColors.surfaceInput,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: AdminColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AdminColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Image.asset(
                    'assets/images/app_logo_transparent.png',
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.notifications_outlined,
                      size: 18,
                      color: AdminColors.primaryBright,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _titleController.text.trim().isEmpty
                            ? 'معاينة عنوان الإشعار على الهاتف'
                            : _titleController.text.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AdminTheme.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _bodyController.text.trim().isEmpty
                            ? 'سيظهر محتوى الإشعار بعد فك تشفيره محلياً داخل جهاز المستخدم...'
                            : _bodyController.text.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AdminTheme.sans(
                          fontSize: 11.5,
                          color: AdminColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.icon(
              onPressed: _sending ? null : _sendNotification,
              icon: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 17),
              label: Text(
                _sending
                    ? 'جاري التشفير والإرسال...'
                    : _audienceMode == 'single'
                        ? 'تشفير وإرسال للمستخدم المحدد'
                        : 'تشفير وإرسال البث الجماعي الآن',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCloudInfraColumn() {
    final activeAuth = (_totalAuthUsers ?? 0) - (_disabledAuthUsers ?? 0);

    return Column(
      children: [
        // 1. Vercel Admin Relay & Firebase Auth Stats
        ObsidianCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'بوابة Vercel Admin & Auth SDK',
                    style: AdminTheme.sans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (_authProbeLatencyMs != null)
                    StatusBadge(
                      label: '${_authProbeLatencyMs}ms',
                      color: AdminColors.emerald,
                      compact: true,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _relayController,
                onChanged: (v) =>
                    AdminApiService.instance.relayBaseUrl = v.trim(),
                style: AdminTheme.mono(
                  fontSize: 12,
                  color: AdminColors.textPrimary,
                ),
                decoration: const InputDecoration(
                  labelText: 'عنوان خادم Vercel السحابي',
                  prefixIcon: Icon(Icons.link_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _probingAuth ? null : _loadAuthStats,
                  icon: _probingAuth
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.verified_outlined, size: 17),
                  label: const Text('فحص اتصال الخادم وإحصائيات Firebase Auth'),
                ),
              ),
              if (_authProbeError != null) ...[
                const SizedBox(height: 10),
                Text(
                  'تعذر الاستجواب: $_authProbeError',
                  style: AdminTheme.sans(
                    fontSize: 12,
                    color: AdminColors.crimson,
                  ),
                ),
              ] else if (_totalAuthUsers != null) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _miniStatBox(
                        'إجمالي Auth',
                        '$_totalAuthUsers',
                        AdminColors.primaryBright,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _miniStatBox(
                        'حسابات نشطة',
                        '$activeAuth',
                        AdminColors.emerald,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _miniStatBox(
                        'معطّلة',
                        '$_disabledAuthUsers',
                        AdminColors.crimson,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. Ephemeral Storage Maintenance Card
        ValueListenableBuilder<EngineMetricsSnapshot>(
          valueListenable: CyberTelemetryService.instance.metricsNotifier,
          builder: (context, m, _) {
            return ObsidianCard(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'صيانة طوابير الترحيل العابرة (0MB Buffer)',
                    style: AdminTheme.sans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'طابور Firebase الحالي: ${m.firebaseQueueCount} حزمة  •  طابور Supabase الحالي: ${m.supabaseQueueCount} حزمة',
                    style: AdminTheme.mono(
                      fontSize: 11.5,
                      color: AdminColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _purging ? null : _handleQueuePurge,
                      icon: const Icon(
                        Icons.cleaning_services_outlined,
                        size: 17,
                      ),
                      label: Text(
                        _purging
                            ? 'جاري التنظيف...'
                            : 'تنظيف شامل للطوابير العابرة الآن',
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _miniStatBox(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: AdminColors.surfaceInput,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AdminColors.border),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: AdminTheme.mono(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AdminTheme.sans(fontSize: 11, color: AdminColors.textMuted),
          ),
        ],
      ),
    );
  }
}
