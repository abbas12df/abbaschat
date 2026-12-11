import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/security/crypto_service.dart';
import '../../../core/widgets/shimmer_loaders.dart';
import '../../auth/services/auth_service.dart';
import '../../chat/models/user_model.dart';
import '../../chat/repositories/chat_repository.dart';
import '../../chat/screens/full_screen_image_screen.dart';
import '../../contacts/screens/contacts_screen.dart';
import '../../settings/screens/settings_screen.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  UserModel? _currentUser;
  bool _isLoading = false;

  Future<void> _updateName(String newName) async {
    if (newName.trim().isEmpty || _currentUser == null) return;
    setState(() => _isLoading = true);
    try {
      await ref
          .read(chatRepositoryProvider)
          .updateUserProfile(
            uid: _currentUser!.uid,
            displayName: newName.trim(),
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تم تحديث الاسم بنجاح')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _updateUsername(String newUsername) async {
    final cleaned = newUsername.trim().replaceAll('@', '');
    if (cleaned.isEmpty || _currentUser == null) return;
    setState(() => _isLoading = true);
    try {
      await ref
          .read(chatRepositoryProvider)
          .updateUserProfile(
            uid: _currentUser!.uid,
            username: cleaned,
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تم تحديث اسم المستخدم')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _updateBio(String newBio) async {
    if (_currentUser == null) return;
    setState(() => _isLoading = true);
    try {
      await ref
          .read(chatRepositoryProvider)
          .updateUserProfile(uid: _currentUser!.uid, bio: newBio.trim());
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تم تحديث النبذة')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickAndUploadProfileImage(ImageSource source) async {
    final ImagePicker picker = ImagePicker();
    try {
      final XFile? image = await picker.pickImage(
        source: source,
        maxWidth: 800,
        imageQuality: 75,
      );
      if (image != null && _currentUser != null) {
        setState(() => _isLoading = true);
        await ref
            .read(chatRepositoryProvider)
            .updateProfilePicture(_currentUser!.uid, File(image.path));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم تحديث الصورة الشخصية')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('خطأ في تحديث الصورة: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showAvatarOptions() {
    final theme = Theme.of(context);
    final hasPhoto =
        _currentUser?.photoURL != null && _currentUser!.photoURL!.isNotEmpty;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.3,
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'الصورة الشخصية',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              if (hasPhoto)
                ListTile(
                  leading: Icon(
                    Icons.fullscreen_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  title: const Text('عرض الصورة بحجم كامل'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FullScreenImageScreen(
                          imageUrl: _currentUser!.photoURL!,
                          heroTag: 'profile_pic_${_currentUser!.uid}',
                        ),
                      ),
                    );
                  },
                ),
              ListTile(
                leading: Icon(
                  Icons.photo_library_outlined,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('اختيار من المعرض'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndUploadProfileImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.camera_alt_outlined,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('التقاط صورة بالكاميرا'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndUploadProfileImage(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getIdentityFingerprint(String? publicKey) {
    if (publicKey == null || publicKey.trim().isEmpty) return 'غير متاح';
    final canonicalKey = publicKey.replaceAll(RegExp(r'\s+'), '');
    final bytes = utf8.encode(canonicalKey);
    final digest = sha256.convert(bytes);
    final hex = digest.toString().toUpperCase().substring(0, 16);
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}';
  }

  ImageProvider? _getProfileImageProvider(String? photoURL) {
    if (photoURL == null || photoURL.isEmpty) return null;
    try {
      if (photoURL.startsWith('http')) return NetworkImage(photoURL);
      return MemoryImage(base64Decode(photoURL));
    } catch (e) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) {
      return const ShimmerLoadingScreen(message: 'جاري تحميل الملف الشخصي...');
    }

    final asyncUser = ref.watch(userProfileProvider(uid));

    if (asyncUser.isLoading && _currentUser == null) {
      return const ShimmerLoadingScreen(message: 'جاري تحميل الملف الشخصي...');
    }

    if (asyncUser.hasValue) {
      _currentUser = asyncUser.value;
    }

    if (_currentUser == null) {
      return const Scaffold(body: Center(child: Text('خطأ في تحميل البيانات')));
    }

    final email = FirebaseAuth.instance.currentUser?.email ?? '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('الملف الشخصي'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'الإعدادات',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
            children: [
              // Avatar & Hero Header Card
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.35,
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: _showAvatarOptions,
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          Hero(
                            tag: 'profile_pic_${_currentUser!.uid}',
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: 0.5,
                                  ),
                                  width: 2.2,
                                ),
                              ),
                              child: CircleAvatar(
                                radius: 50,
                                backgroundColor:
                                    theme.colorScheme.surfaceContainerHighest,
                                backgroundImage: _getProfileImageProvider(
                                  _currentUser!.photoURL,
                                ),
                                child: _currentUser!.photoURL == null
                                    ? Text(
                                        _currentUser!.displayName.isNotEmpty
                                            ? _currentUser!.displayName[0]
                                                  .toUpperCase()
                                            : '?',
                                        style: theme.textTheme.headlineLarge
                                            ?.copyWith(
                                              color: theme.colorScheme.primary,
                                              fontWeight: FontWeight.bold,
                                            ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: theme.colorScheme.surfaceContainerLow,
                                width: 2.5,
                              ),
                            ),
                            child: Icon(
                              Icons.camera_alt_rounded,
                              size: 15,
                              color: theme.colorScheme.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: () => _showEditDialog(
                        'الاسم المعروض',
                        _currentUser!.displayName,
                        _updateName,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _currentUser!.displayName,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (email.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        email,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 24),

              _buildSectionHeader('البيانات التعريفية', theme),
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.35,
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    _buildListRow(
                      icon: Icons.badge_outlined,
                      title: 'الاسم الكامل',
                      subtitle: _currentUser!.displayName,
                      onTap: () => _showEditDialog(
                        'الاسم الكامل',
                        _currentUser!.displayName,
                        _updateName,
                      ),
                      showEditIcon: true,
                      theme: theme,
                    ),
                    _buildListRow(
                      icon: Icons.alternate_email_rounded,
                      title: 'اسم المستخدم',
                      subtitle: '@${_currentUser!.username ?? "غير محدد"}',
                      onTap: () => _showEditDialog(
                        'اسم المستخدم',
                        _currentUser!.username ?? '',
                        _updateUsername,
                      ),
                      showEditIcon: true,
                      theme: theme,
                    ),
                    _buildListRow(
                      icon: Icons.notes_rounded,
                      title: 'النبذة التعريفية',
                      subtitle: _currentUser!.bio?.isNotEmpty == true
                          ? _currentUser!.bio!
                          : 'رقمي، حسابي، هويتي.',
                      onTap: () => _showEditDialog(
                        'النبذة التعريفية',
                        _currentUser!.bio ?? '',
                        _updateBio,
                        maxLines: 3,
                      ),
                      showEditIcon: true,
                      theme: theme,
                      showDivider: false,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              _buildSectionHeader('الوصول السريع', theme),
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.35,
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    _buildListRow(
                      icon: Icons.contacts_outlined,
                      title: 'جهات الاتصال',
                      subtitle: 'إدارة جهات الاتصال وبدء محادثات جديدة',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ContactsScreen(),
                        ),
                      ),
                      theme: theme,
                    ),
                    _buildListRow(
                      icon: Icons.tune_rounded,
                      title: 'الإعدادات والخصوصية',
                      subtitle: 'المظهر، الأمان، القفل الحيوي، والتخزين',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SettingsScreen(),
                        ),
                      ),
                      theme: theme,
                      showDivider: false,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              _buildSectionHeader('الهوية الرقمية والتشفير', theme),
              _buildIdentityCard(theme),

              const SizedBox(height: 28),

              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  foregroundColor: theme.colorScheme.error,
                  side: BorderSide(
                    color: theme.colorScheme.error.withValues(alpha: 0.4),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _confirmLogout,
                icon: const Icon(Icons.logout_rounded),
                label: const Text(
                  'تسجيل الخروج من الحساب',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (_isLoading)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, right: 4, left: 4),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildListRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    required ThemeData theme,
    bool showEditIcon = false,
    bool showDivider = true,
  }) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 19, color: theme.colorScheme.primary),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (showEditIcon)
                  Icon(
                    Icons.edit_outlined,
                    size: 17,
                    color: theme.colorScheme.primary,
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: theme.colorScheme.outline,
                  ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            indent: 64,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
      ],
    );
  }

  Widget _buildIdentityCard(ThemeData theme) {
    return FutureBuilder<String?>(
      future: CryptoService().getPrivateKeyPem().then(
        (_) => CryptoService().getPublicKeyPem(),
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final publicKey = snapshot.data;
        final fingerprint = _getIdentityFingerprint(publicKey);

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.fingerprint_rounded,
                      size: 20,
                      color: Color(0xFF10B981),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'بصمة المفتاح العام (E2EE)',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'معرّف التشفير الخاص بجهازك الحالي',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: fingerprint));
                      HapticFeedback.lightImpact();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم نسخ البصمة التعريفية'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    tooltip: 'نسخ البصمة',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 12,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(
                  fingerprint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontFamily: 'Courier',
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.3,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showEditDialog(
    String label,
    String initialValue,
    Function(String) onSave, {
    int maxLines = 1,
  }) async {
    final controller = TextEditingController(text: initialValue);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل $label'),
        content: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              onSave(controller.text);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: const Text('هل أنت متأكد من رغبتك في تسجيل الخروج؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('خروج'),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
      await ref.read(authServiceProvider).signOut();
      if (mounted) Navigator.of(context).pop();
    }
  }
}
