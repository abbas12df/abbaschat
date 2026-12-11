import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/admin_api_service.dart';
import '../services/cyber_telemetry_service.dart';
import '../theme/admin_theme.dart';
import '../widgets/admin_ui_kit.dart';

class GroupsTab extends StatefulWidget {
  const GroupsTab({super.key});

  @override
  State<GroupsTab> createState() => _GroupsTabState();
}

class _GroupsTabState extends State<GroupsTab> {
  String _search = '';
  String _filter = 'all'; // all | public | private
  String? _selectedGroupId;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    CyberTelemetryService.instance.start();
    _syncGroups();
  }

  Future<void> _syncGroups({bool showToast = false}) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await CyberTelemetryService.instance.refreshUsersFromServerNow();
      await CyberTelemetryService.instance.refreshGroupsFromServerNow();
      if (mounted && showToast) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم تحديث قائمة المجموعات والأعضاء من السيرفر'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _confirmDeleteGroup(String groupId, String groupName) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف المجموعة: $groupName'),
        content: const Text(
          'سيتم حذف غرفة المجموعة نهائياً وإزالتها من دليل المجموعات العامة وتوثيق الإجراء في سجل التدقيق. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AdminColors.crimson),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الحذف النهائي'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await AdminApiService.instance.deleteGroup(
        groupId: groupId,
        groupName: groupName,
      );
      if (_selectedGroupId == groupId) {
        _selectedGroupId = null;
      }
      await _syncGroups();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حذف المجموعة "$groupName" بنجاح')),
        );
      }
    }
  }

  Future<void> _showEditGroupDialog(
    String groupId,
    Map<String, dynamic> data,
  ) async {
    final nameCtrl = TextEditingController(
      text: (data['name'] ?? '').toString(),
    );
    final descCtrl = TextEditingController(
      text: (data['description'] ?? '').toString(),
    );
    final isPublic = data['isPublic'] == true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل بيانات المجموعة'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'اسم المجموعة'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'وصف المجموعة'),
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
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ التغييرات'),
          ),
        ],
      ),
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      await AdminApiService.instance.updateGroupMetadata(
        groupId: groupId,
        newName: nameCtrl.text.trim(),
        newDescription: descCtrl.text.trim(),
        isPublic: isPublic,
      );
      await _syncGroups();
    }
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<
      List<QueryDocumentSnapshot<Map<String, dynamic>>>
    >(
      valueListenable: CyberTelemetryService.instance.liveGroupsNotifier,
      builder: (context, rawDocs, _) {
        final totalCount = rawDocs.length;
        final publicCount = rawDocs
            .where((d) => d.data()['isPublic'] == true)
            .length;
        final privateCount = totalCount - publicCount;

        final filtered = rawDocs.where((doc) {
          final d = doc.data();
          final isPublic = d['isPublic'] == true;
          if (_filter == 'public' && !isPublic) return false;
          if (_filter == 'private' && isPublic) return false;
          if (_search.isNotEmpty) {
            final hay =
                '${d['name']} ${d['description']} ${doc.id}'.toLowerCase();
            if (!hay.contains(_search)) return false;
          }
          return true;
        }).toList();

        QueryDocumentSnapshot<Map<String, dynamic>>? selectedDoc;
        if (_selectedGroupId != null) {
          for (final d in rawDocs) {
            if (d.id == _selectedGroupId) {
              selectedDoc = d;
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
                eyebrow: 'ENCRYPTED COMMUNITIES & ROOM GOVERNANCE',
                title: 'إدارة المجموعات والغرف المشفرة',
                subtitle:
                    'مراقبة الغرف الجماعية العامة والخاصة، فحص قوائم الأعضاء والمشرفين، وضبط خصوصية الظهور.',
                actions: [
                  OutlinedButton.icon(
                    onPressed:
                        _refreshing ? null : () => _syncGroups(showToast: true),
                    icon: _refreshing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 17),
                    label: const Text('تحديث من السيرفر'),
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
                    onSelected: (id) => setState(() => _filter = id),
                    options: [
                      FilterPillOption(
                        id: 'all',
                        label: 'كافة المجموعات',
                        count: totalCount,
                      ),
                      FilterPillOption(
                        id: 'public',
                        label: 'عامة',
                        count: publicCount,
                        dotColor: AdminColors.emerald,
                      ),
                      FilterPillOption(
                        id: 'private',
                        label: 'خاصة',
                        count: privateCount,
                        dotColor: AdminColors.violet,
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 300,
                    child: AdminSearchField(
                      hintText: 'ابحث باسم المجموعة أو المعرف...',
                      onChanged: (v) =>
                          setState(() => _search = v.trim().toLowerCase()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 940;
                    final listCard = _buildGroupsTable(filtered);

                    if (selectedDoc == null) return listCard;

                    final inspector = _buildGroupInspector(selectedDoc);
                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 6, child: listCard),
                          const SizedBox(width: 16),
                          SizedBox(width: 390, child: inspector),
                        ],
                      );
                    }
                    return inspector;
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGroupsTable(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    if (docs.isEmpty) {
      return const ObsidianCard(
        child: EmptyStatePanel(
          icon: Icons.workspaces_outlined,
          title: 'لا توجد مجموعات مطابقة',
          subtitle: 'لم يتم إنشاء مجموعات مطابقة لفلتر البحث المحدد حالياً.',
        ),
      );
    }

    return ObsidianCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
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
                    'المجموعة والوصف',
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
                    'الأعضاء',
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
                    'الخصوصية',
                    style: AdminTheme.sans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AdminColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 32),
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
                final name = (d['name'] ?? 'مجموعة بدون اسم').toString();
                final desc = (d['description'] ?? '').toString();
                final participants =
                    (d['participants'] as List?)?.length ?? 0;
                final isPublic = d['isPublic'] == true;
                final selected = _selectedGroupId == doc.id;

                return InkWell(
                  onTap: () => setState(() => _selectedGroupId = doc.id),
                  child: Container(
                    color: selected
                        ? AdminColors.primary.withValues(alpha: 0.10)
                        : Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: (isPublic
                                          ? AdminColors.emerald
                                          : AdminColors.violet)
                                      .withValues(alpha: 0.13),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  isPublic
                                      ? Icons.public_rounded
                                      : Icons.lock_outline_rounded,
                                  size: 18,
                                  color: isPublic
                                      ? AdminColors.emerald
                                      : AdminColors.violet,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AdminTheme.sans(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      desc.isNotEmpty ? desc : 'ID: ${doc.id}',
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
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '$participants عضو',
                            style: AdminTheme.mono(
                              fontSize: 12,
                              color: AdminColors.textPrimary,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: StatusBadge(
                              label: isPublic ? 'عامة' : 'خاصة',
                              color: isPublic
                                  ? AdminColors.emerald
                                  : AdminColors.violet,
                              compact: true,
                              pulsingDot: false,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_left_rounded,
                          size: 18,
                          color: selected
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

  Widget _buildGroupInspector(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data();
    final groupId = doc.id;
    final name = (d['name'] ?? 'مجموعة بدون اسم').toString();
    final desc = (d['description'] ?? '').toString();
    final isPublic = d['isPublic'] == true;
    final participants =
        ((d['participants'] as List?) ?? const []).map((e) => '$e').toList();
    final admins =
        ((d['admins'] as List?) ?? const []).map((e) => '$e').toSet();

    return ObsidianCard(
      padding: EdgeInsets.zero,
      borderColor: AdminColors.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                  Icons.workspaces_outlined,
                  size: 18,
                  color: AdminColors.primaryBright,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'تفاصيل وأعضاء المجموعة',
                    style: AdminTheme.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _selectedGroupId = null),
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Text(
                  name,
                  style: AdminTheme.sans(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    desc,
                    style: AdminTheme.sans(
                      fontSize: 12.5,
                      color: AdminColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                CopyableMonoBadge(
                  label: 'Room ID: $groupId',
                  copyValue: groupId,
                  icon: Icons.tag_rounded,
                ),
                const SizedBox(height: 14),

                // Actions
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _showEditGroupDialog(groupId, d),
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: const Text('تعديل الاسم'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await AdminApiService.instance.toggleGroupVisibility(
                            groupId: groupId,
                            groupName: name,
                            makePublic: !isPublic,
                            groupData: d,
                          );
                          await _syncGroups();
                        },
                        icon: Icon(
                          isPublic
                              ? Icons.lock_outline_rounded
                              : Icons.public_rounded,
                          size: 15,
                        ),
                        label: Text(isPublic ? 'تحويل لخاصة' : 'تحويل لعامة'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AdminColors.crimson,
                  ),
                  onPressed: () => _confirmDeleteGroup(groupId, name),
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('حذف المجموعة نهائياً'),
                ),

                const SizedBox(height: 20),
                const Divider(),
                const SizedBox(height: 14),

                Text(
                  'قائمة الأعضاء (${participants.length})',
                  style: AdminTheme.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                if (participants.isEmpty)
                  Text(
                    'لا يوجد أعضاء مسجلون في هذه المجموعة.',
                    style: AdminTheme.sans(
                      fontSize: 12,
                      color: AdminColors.textMuted,
                    ),
                  )
                else
                  for (final mUid in participants)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: AdminColors.surfaceInput,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: AdminColors.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        CyberTelemetryService.instance
                                            .resolveUserName(mUid),
                                        overflow: TextOverflow.ellipsis,
                                        style: AdminTheme.sans(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (admins.contains(mUid)) ...[
                                      const SizedBox(width: 6),
                                      const StatusBadge(
                                        label: 'مشرف الغرفة',
                                        color: AdminColors.primaryBright,
                                        compact: true,
                                        pulsingDot: false,
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  mUid,
                                  style: AdminTheme.mono(
                                    fontSize: 10,
                                    color: AdminColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'إخراج العضو من المجموعة',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.person_remove_outlined,
                              size: 16,
                              color: AdminColors.crimson,
                            ),
                            onPressed: () async {
                              final label = CyberTelemetryService.instance
                                  .resolveUserName(mUid);
                              await AdminApiService.instance.removeGroupMember(
                                groupId: groupId,
                                groupName: name,
                                memberUid: mUid,
                                memberLabel: label,
                              );
                              await _syncGroups();
                            },
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
