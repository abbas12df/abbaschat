import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../services/admin_api_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class RemoteControlTab extends StatefulWidget {
  const RemoteControlTab({super.key});

  @override
  State<RemoteControlTab> createState() => _RemoteControlTabState();
}

class _RemoteControlTabState extends State<RemoteControlTab> {
  final _msgController = TextEditingController(
    text: 'التطبيق قيد الصيانة حالياً، يرجى المحاولة لاحقاً.',
  );
  final _versionController = TextEditingController(text: '1.0.0');

  bool _maintenanceMode = false;
  bool _registrationEnabled = true;
  bool _messagingEnabled = true;
  bool _autoBanEnabled = true;
  int _autoBanThreshold = 3;
  bool _panicMode = false;
  String _lastUpdatedBy = '';
  DateTime? _lastUpdatedAt;

  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _loadFromServer();
  }

  Future<void> _loadFromServer({bool showToast = false}) async {
    setState(() => _loading = true);
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('global')
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 8));
      final data = doc.data();
      if (data != null && mounted) {
        setState(() {
          _maintenanceMode = data['maintenanceMode'] == true;
          _registrationEnabled = data['registrationEnabled'] != false;
          _messagingEnabled = data['messagingEnabled'] != false;
          _autoBanEnabled = data['autoBanEnabled'] != false;
          _autoBanThreshold =
              (data['autoBanThreshold'] as num?)?.toInt() ?? 3;
          _panicMode = data['panicMode'] == true;
          _msgController.text =
              (data['maintenanceMessage'] as String?) ?? _msgController.text;
          _versionController.text =
              (data['minAppVersion'] as String?) ?? _versionController.text;
          _lastUpdatedBy = (data['updatedBy'] ?? '').toString();
          final ts = data['updatedAt'];
          if (ts is Timestamp) _lastUpdatedAt = ts.toDate();
          _dirty = false;
        });
      }
      if (mounted && showToast) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم جلب أحدث سياسات التشغيل مباشرة من السيرفر'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveConfig() async {
    setState(() => _saving = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      final actor = user?.email ?? AdminApiService.adminEmail;

      // IMPORTANT: SetOptions(merge: true) preserves panicMode & all other fields!
      await FirebaseFirestore.instance.collection('app_config').doc('global').set({
        'maintenanceMode': _maintenanceMode,
        'maintenanceMessage': _msgController.text.trim(),
        'registrationEnabled': _registrationEnabled,
        'messagingEnabled': _messagingEnabled,
        'autoBanEnabled': _autoBanEnabled,
        'autoBanThreshold': _autoBanThreshold,
        'minAppVersion': _versionController.text.trim(),
        if (!_maintenanceMode && _panicMode) 'panicMode': false,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': actor,
      }, SetOptions(merge: true));

      await AdminApiService.instance.logAdminAction(
        action: 'update_remote_config',
        details:
            'تحديث سياسات التحكم عن بُعد (الصيانة: ${_maintenanceMode ? "مفعل" : "متوقف"} • التسجيل: ${_registrationEnabled ? "متاح" : "مغلق"} • التراسل: ${_messagingEnabled ? "متاح" : "موقوف"} • الحظر التلقائي: $_autoBanThreshold مخالفات)',
        metadata: {
          'maintenanceMode': _maintenanceMode,
          'registrationEnabled': _registrationEnabled,
          'messagingEnabled': _messagingEnabled,
          'autoBanEnabled': _autoBanEnabled,
          'autoBanThreshold': _autoBanThreshold,
          'minAppVersion': _versionController.text.trim(),
        },
      );

      if (mounted) {
        setState(() {
          _dirty = false;
          _lastUpdatedBy = actor;
          _lastUpdatedAt = DateTime.now();
          if (!_maintenanceMode) _panicMode = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تم حفظ وتعميم السياسات فوراً على جميع هواتف المستخدمين المتصلة',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ السياسات: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _markDirty(VoidCallback fn) {
    setState(() {
      fn();
      _dirty = true;
    });
  }

  @override
  void dispose() {
    _msgController.dispose();
    _versionController.dispose();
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
            eyebrow: 'LIVE POLICY ENGINE & CLIENT FEATURE GATES',
            title: 'سياسات التحكم عن بُعد والحماية التلقائية',
            subtitle:
                'ضبط فوري لبوابات التشغيل والصيانة ومحرك الردع التلقائي؛ تنعكس كافة التعديلات لحظياً على تطبيق الهاتف.',
            actions: [
              if (_dirty)
                const StatusBadge(
                  label: 'تعديلات غير محفوظة',
                  color: AdminColors.amber,
                ),
              OutlinedButton.icon(
                onPressed:
                    _loading ? null : () => _loadFromServer(showToast: true),
                icon: const Icon(Icons.sync_rounded, size: 17),
                label: const Text('مزامنة من السيرفر'),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _saveConfig,
                icon: _saving
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: Text(_saving ? 'جاري الحفظ...' : 'حفظ وتطبيق السياسات'),
              ),
            ],
          ),
          const SizedBox(height: 20),

          if (_loading)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 920;
                final controlsCol = _buildControlsColumn();
                final previewCol = _buildPhonePreviewColumn();

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: controlsCol),
                      const SizedBox(width: 20),
                      SizedBox(width: 360, child: previewCol),
                    ],
                  );
                }
                return Column(
                  children: [
                    controlsCol,
                    const SizedBox(height: 20),
                    previewCol,
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildControlsColumn() {
    return Column(
      children: [
        // 1. Operational Gates Card
        ObsidianCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'بوابات التشغيل والوصول للتطبيق',
                style: AdminTheme.sans(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'تحكّم بإتاحة التطبيق وتدفق الرسائل وإنشاء الحسابات الجديدة دون الحاجة لإصدار تحديث للمتجر.',
                style: AdminTheme.sans(
                  fontSize: 12,
                  color: AdminColors.textMuted,
                ),
              ),
              const SizedBox(height: 16),

              _PolicySwitchTile(
                icon: Icons.construction_rounded,
                accent: AdminColors.amber,
                title: 'وضع الصيانة الشامل (Maintenance Screen)',
                subtitle:
                    'يحوّل جميع الأجهزة المتصلة فوراً إلى شاشة الصيانة مع عرض الرسالة المخصصة أدناه.',
                value: _maintenanceMode,
                onChanged: (v) => _markDirty(() => _maintenanceMode = v),
              ),
              const Divider(height: 20),

              _PolicySwitchTile(
                icon: Icons.person_add_alt_1_outlined,
                accent: AdminColors.emerald,
                title: 'السماح بتسجيل الحسابات الجديدة',
                subtitle:
                    'عند إيقافه، يبقى المستخدمون الحاليون قادرين على الدخول بينما يُغلق التسجيل الجديد مؤقتاً.',
                value: _registrationEnabled,
                onChanged: (v) => _markDirty(() => _registrationEnabled = v),
              ),
              const Divider(height: 20),

              _PolicySwitchTile(
                icon: Icons.forum_outlined,
                accent: AdminColors.primaryBright,
                title: 'تفعيل محرك إرسال الرسائل الفورية',
                subtitle:
                    'يتحكم بإمكانية إرسال رسائل جديدة عبر قنوات الترحيل المشفرة.',
                value: _messagingEnabled,
                onChanged: (v) => _markDirty(() => _messagingEnabled = v),
              ),

              const SizedBox(height: 18),
              Text(
                'رسالة شاشة الصيانة المعروضة للمستخدمين',
                style: AdminTheme.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AdminColors.textSecondary,
                ),
              ),
              const SizedBox(height: 7),
              TextField(
                controller: _msgController,
                maxLines: 2,
                onChanged: (_) => _markDirty(() {}),
                decoration: const InputDecoration(
                  hintText: 'اكتب الرسالة التوضيحية للمستخدمين...',
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'الحد الأدنى لإصدار التطبيق المسموح (minAppVersion)',
                style: AdminTheme.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AdminColors.textSecondary,
                ),
              ),
              const SizedBox(height: 7),
              TextField(
                controller: _versionController,
                onChanged: (_) => _markDirty(() {}),
                style: AdminTheme.mono(
                  fontSize: 13,
                  color: AdminColors.textPrimary,
                ),
                decoration: const InputDecoration(
                  hintText: '1.0.0',
                  prefixIcon: Icon(Icons.tag_rounded, size: 17),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. Active Defense IPS Configuration Card
        ObsidianCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'سياسة محرك الردع التلقائي (IPS Auto-Ban)',
                    style: AdminTheme.sans(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  StatusBadge(
                    label: _autoBanEnabled ? 'مفعل' : 'معطل',
                    color: _autoBanEnabled
                        ? AdminColors.emerald
                        : AdminColors.textMuted,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _PolicySwitchTile(
                icon: Icons.gpp_good_outlined,
                accent: AdminColors.emerald,
                title: 'حظر الحسابات المخترِقة تلقائياً',
                subtitle:
                    'يقوم بتعليق أي حساب يتجاوز عتبة المخالفات الحرجة (تزوير توقيع RSA أو عبث بنص مشفر).',
                value: _autoBanEnabled,
                onChanged: (v) => _markDirty(() => _autoBanEnabled = v),
              ),
              const SizedBox(height: 16),
              Text(
                'عتبة المخالفات الحرجة قبل الحظر التلقائي:',
                style: AdminTheme.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AdminColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [2, 3, 5, 10].map((val) {
                  final selected = _autoBanThreshold == val;
                  return ChoiceChip(
                    label: Text('$val مخالفات'),
                    selected: selected,
                    onSelected: _autoBanEnabled
                        ? (_) => _markDirty(() => _autoBanThreshold = val)
                        : null,
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPhonePreviewColumn() {
    return ObsidianCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'معاينة حية لهاتف المستخدم',
                style: AdminTheme.sans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const StatusBadge(
                label: 'Live Preview',
                color: AdminColors.primaryBright,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Simulated Phone Viewport
          Center(
            child: Container(
              width: 265,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF05080F),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: AdminColors.borderStrong, width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 5,
                    decoration: BoxDecoration(
                      color: AdminColors.borderStrong,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_maintenanceMode) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AdminColors.amber.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.build_circle_outlined,
                        size: 40,
                        color: AdminColors.amber,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'وضع الصيانة',
                      style: AdminTheme.sans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _msgController.text.trim().isEmpty
                          ? 'التطبيق قيد الصيانة حالياً.'
                          : _msgController.text.trim(),
                      textAlign: TextAlign.center,
                      style: AdminTheme.sans(
                        fontSize: 12,
                        color: AdminColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AdminColors.emerald.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.verified_user_outlined,
                        size: 36,
                        color: AdminColors.emerald,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'تطبيق Nisaba يعمل بشكل طبيعي',
                      textAlign: TextAlign.center,
                      style: AdminTheme.sans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _previewGateRow(
                      'تسجيل حسابات جديدة',
                      _registrationEnabled ? 'متاح' : 'مغلق',
                      _registrationEnabled,
                    ),
                    _previewGateRow(
                      'التراسل الفوري E2EE',
                      _messagingEnabled ? 'نشط' : 'موقوف',
                      _messagingEnabled,
                    ),
                    _previewGateRow(
                      'أدنى إصدار مسموح',
                      'v${_versionController.text.trim()}',
                      true,
                    ),
                    _previewGateRow(
                      'ردع IPS التلقائي',
                      _autoBanEnabled ? '$_autoBanThreshold مخالفات' : 'معطل',
                      _autoBanEnabled,
                    ),
                  ],
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),

          if (_lastUpdatedBy.isNotEmpty || _lastUpdatedAt != null) ...[
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 10),
            Text(
              'آخر حفظ: ${_lastUpdatedBy.isNotEmpty ? _lastUpdatedBy : "المشرف"}'
              '${_lastUpdatedAt != null ? " • ${_lastUpdatedAt!.hour.toString().padLeft(2, '0')}:${_lastUpdatedAt!.minute.toString().padLeft(2, '0')}" : ""}',
              style: AdminTheme.mono(
                fontSize: 10.5,
                color: AdminColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _previewGateRow(String label, String status, bool ok) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AdminColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AdminColors.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: AdminTheme.sans(
                fontSize: 11,
                color: AdminColors.textSecondary,
              ),
            ),
            Text(
              status,
              style: AdminTheme.mono(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: ok ? AdminColors.emerald : AdminColors.crimson,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PolicySwitchTile extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _PolicySwitchTile({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AdminTheme.sans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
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
        const SizedBox(width: 8),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}
