import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../repositories/chat_repository.dart';
import 'chat_screen.dart';

class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  final _searchController = TextEditingController();
  File? _imageFile;
  final Map<String, Map<String, dynamic>> _selectedUsers = {};

  List<Map<String, dynamic>> _searchResults = [];
  bool _isCreating = false;

  bool _isPublic = false;
  bool _onlyAdminsCanPost = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _loadInitialSuggestions();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      _loadInitialSuggestions();
      return;
    }
    _performSearch(query);
  }

  Future<void> _loadInitialSuggestions() async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .limit(20)
          .get();

      if (mounted) {
        setState(() {
          _searchResults = snapshot.docs
              .map((doc) => doc.data())
              .where((data) => data['uid'] != currentUid)
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _performSearch(String query) async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .where('displayName', isGreaterThanOrEqualTo: query)
          .where('displayName', isLessThan: '$query\uf8ff')
          .limit(20)
          .get();

      if (mounted) {
        setState(() {
          _searchResults = snapshot.docs
              .map((doc) => doc.data())
              .where((data) => data['uid'] != currentUid)
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      imageQuality: 70,
    );
    if (picked != null) {
      setState(() => _imageFile = File(picked.path));
    }
  }

  Future<void> _createGroup() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الرجاء إدخال اسم المجموعة')),
      );
      return;
    }
    if (_selectedUsers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الرجاء اختيار عضو واحد على الأقل')),
      );
      return;
    }

    setState(() => _isCreating = true);

    try {
      final roomId = await ref
          .read(chatRepositoryProvider)
          .createGroup(
            name,
            _selectedUsers.keys.toList(),
            _imageFile,
            description: _descController.text.trim(),
            isPublic: _isPublic,
            onlyAdminsCanPost: _onlyAdminsCanPost,
          );

      if (mounted) {
        Navigator.pop(context);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ChatScreen(userName: name, otherUserId: roomId, isGroup: true),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
      setState(() => _isCreating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primaryColor = theme.colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('مجموعة جديدة'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton.tonal(
              onPressed: _isCreating ? null : _createGroup,
              child: _isCreating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('إنشاء'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. Group Info Header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
              border: Border(
                bottom: BorderSide(
                  color: theme.dividerColor.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: _pickImage,
                      child: Stack(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [
                                  primaryColor,
                                  theme.colorScheme.secondary,
                                ],
                              ),
                            ),
                            child: CircleAvatar(
                              radius: 32,
                              backgroundColor: theme.colorScheme.surfaceContainerHighest,
                              backgroundImage: _imageFile != null
                                  ? FileImage(_imageFile!)
                                  : null,
                              child: _imageFile == null
                                  ? Icon(
                                      Icons.camera_alt_rounded,
                                      color: theme.colorScheme.onSurfaceVariant,
                                      size: 26,
                                    )
                                  : null,
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: primaryColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: theme.scaffoldBackgroundColor,
                                  width: 2,
                                ),
                              ),
                              child: Icon(
                                Icons.edit_rounded,
                                color: theme.colorScheme.onPrimary,
                                size: 10,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _nameController,
                            decoration: const InputDecoration(
                              hintText: 'اسم المجموعة',
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _descController,
                            decoration: InputDecoration(
                              hintText: 'وصف المجموعة (اختياري)',
                              hintStyle: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                            style: theme.textTheme.bodySmall,
                            maxLines: 2,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Group Settings expansion row
                Row(
                  children: [
                    FilterChip(
                      selected: _isPublic,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isPublic ? Icons.public_rounded : Icons.lock_outline_rounded,
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Text(_isPublic ? 'مجموعة عامة' : 'مجموعة خاصة'),
                        ],
                      ),
                      onSelected: (val) => setState(() => _isPublic = val),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      selected: _onlyAdminsCanPost,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.admin_panel_settings_outlined, size: 14),
                          const SizedBox(width: 4),
                          Text(_onlyAdminsCanPost ? 'للمشرفين فقط' : 'الجميع يرسل'),
                        ],
                      ),
                      onSelected: (val) => setState(() => _onlyAdminsCanPost = val),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 2. Selected Members Horizontal Row
          if (_selectedUsers.isNotEmpty)
            Container(
              height: 76,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(alpha: 0.15),
                border: Border(
                  bottom: BorderSide(
                    color: theme.dividerColor.withValues(alpha: 0.2),
                  ),
                ),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _selectedUsers.length,
                separatorBuilder: (context, index) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final entry = _selectedUsers.entries.elementAt(index);
                  final uid = entry.key;
                  final user = entry.value;
                  final displayName = (user['displayName'] as String?)?.trim() ?? 'مستخدم';
                  final photoURL = user['photoURL'] as String?;

                  return Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: theme.colorScheme.primaryContainer,
                              backgroundImage: (photoURL != null && photoURL.isNotEmpty)
                                  ? NetworkImage(photoURL)
                                  : null,
                              onBackgroundImageError: (photoURL != null && photoURL.isNotEmpty)
                                  ? (exception, stackTrace) {}
                                  : null,
                              child: Text(
                                displayName.isNotEmpty ? displayName[0].toUpperCase() : 'م',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            SizedBox(
                              width: 48,
                              child: Text(
                                displayName,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(fontSize: 10),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedUsers.remove(uid)),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.error,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              size: 10,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),

          // 3. Search Field
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => _searchController.clear(),
                      )
                    : null,
                hintText: 'ابحث عن أعضاء لإضافتهم...',
                isDense: true,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // 4. User Results List
          Expanded(
            child: _searchResults.isEmpty
                ? Center(
                    child: Text(
                      'لا توجد نتائج مطابقة',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: _searchResults.length,
                    itemBuilder: (context, index) {
                      final user = _searchResults[index];
                      final uid = user['uid'] as String? ?? '';
                      final isSelected = _selectedUsers.containsKey(uid);
                      final displayName = (user['displayName'] as String?)?.trim() ?? 'مستخدم';
                      final username = user['username'] as String?;
                      final photoURL = user['photoURL'] as String?;

                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.primaryContainer,
                          backgroundImage: (photoURL != null && photoURL.isNotEmpty)
                              ? NetworkImage(photoURL)
                              : null,
                          onBackgroundImageError: (photoURL != null && photoURL.isNotEmpty)
                              ? (exception, stackTrace) {}
                              : null,
                          child: Text(
                            displayName.isNotEmpty ? displayName[0].toUpperCase() : 'م',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        title: Text(
                          displayName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          username != null && username.isNotEmpty
                              ? '@$username'
                              : 'مستخدم نيسابا',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: Checkbox(
                          value: isSelected,
                          shape: const CircleBorder(),
                          onChanged: (checked) {
                            setState(() {
                              if (checked == true) {
                                _selectedUsers[uid] = user;
                              } else {
                                _selectedUsers.remove(uid);
                              }
                            });
                          },
                        ),
                        onTap: () {
                          setState(() {
                            if (isSelected) {
                              _selectedUsers.remove(uid);
                            } else {
                              _selectedUsers[uid] = user;
                            }
                          });
                        },
                      );
                    },
                  ),
          ),

          // 5. Bottom Summary Indicator
          if (_selectedUsers.isNotEmpty)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
                  border: Border(
                    top: BorderSide(
                      color: theme.dividerColor.withValues(alpha: 0.25),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.people_alt_rounded,
                      size: 18,
                      color: primaryColor,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'تم اختيار ${_selectedUsers.length} أعضاء',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: primaryColor,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'تشفير جماعي E2EE',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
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
