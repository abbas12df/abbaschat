import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/repositories/key_repository.dart';
import '../../chat/repositories/chat_repository.dart';
import '../../chat/screens/chat_screen.dart';
import '../../chat/screens/full_screen_image_screen.dart';

class UserProfileDetailsScreen extends ConsumerWidget {
  final String userId;

  const UserProfileDetailsScreen({super.key, required this.userId});

  String _formatFingerprint(String? publicKey) {
    if (publicKey == null || publicKey.trim().isEmpty) return 'غير متوفر';
    final canonicalKey = publicKey.replaceAll(RegExp(r'\s+'), '');
    final bytes = utf8.encode(canonicalKey);
    final digest = sha256.convert(bytes);
    final hex = digest.toString().toUpperCase().substring(0, 16);
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}';
  }

  ImageProvider? _getImageProvider(String? photoURL) {
    if (photoURL == null || photoURL.isEmpty) return null;
    if (photoURL.startsWith('http')) return NetworkImage(photoURL);
    try {
      return MemoryImage(base64Decode(photoURL));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final myId = FirebaseAuth.instance.currentUser?.uid;
    final userAsync = ref.watch(userProfileProvider(userId));

    return userAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        appBar: AppBar(title: const Text('معلومات المستخدم')),
        body: Center(child: Text('تعذر تحميل بيانات المستخدم: $err')),
      ),
      data: (user) {
        if (user == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('معلومات المستخدم')),
            body: const Center(child: Text('المستخدم غير موجود')),
          );
        }

        final isMe = user.uid == myId;
        final avatarProvider = _getImageProvider(user.photoURL);

        return StreamBuilder<DocumentSnapshot>(
          stream: myId != null
              ? FirebaseFirestore.instance
                    .collection('users')
                    .doc(myId)
                    .snapshots()
              : null,
          builder: (ctx, mySnapshot) {
            final myData = mySnapshot.data?.data() as Map<String, dynamic>?;
            final contacts = List<String>.from(myData?['contacts'] ?? []);
            final blockedUsers = List<String>.from(
              myData?['blockedUsers'] ?? [],
            );

            final isContact = contacts.contains(userId);
            final isBlocked = blockedUsers.contains(userId);

            return Scaffold(
              appBar: AppBar(
                title: const Text('الملف التعريفي'),
                centerTitle: true,
              ),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
                children: [
                  Center(
                    child: GestureDetector(
                      onTap: user.photoURL != null && user.photoURL!.isNotEmpty
                          ? () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => FullScreenImageScreen(
                                    imageUrl: user.photoURL!,
                                    heroTag: 'details_avatar_${user.uid}',
                                  ),
                                ),
                              );
                            }
                          : null,
                      child: Hero(
                        tag: 'details_avatar_${user.uid}',
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.45,
                              ),
                              width: 2.2,
                            ),
                          ),
                          child: CircleAvatar(
                            radius: 56,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                            backgroundImage: avatarProvider,
                            child: avatarProvider == null
                                ? Text(
                                    user.displayName.isNotEmpty
                                        ? user.displayName[0].toUpperCase()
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
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    user.displayName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (user.username != null && user.username!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Center(
                      child: InkWell(
                        onTap: () {
                          Clipboard.setData(
                            ClipboardData(text: '@${user.username}'),
                          );
                          HapticFeedback.lightImpact();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('تم نسخ اسم المستخدم'),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          child: Text(
                            '@${user.username}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (!isMe) ...[
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ChatScreen(
                                    otherUserId: user.uid,
                                    userName: user.displayName,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.chat_bubble_outline_rounded),
                            label: const Text('مراسلة آمنة'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () async {
                              HapticFeedback.lightImpact();
                              if (isContact) {
                                await ref
                                    .read(chatRepositoryProvider)
                                    .removeContact(userId);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'تمت الإزالة من جهات الاتصال',
                                      ),
                                    ),
                                  );
                                }
                              } else {
                                await ref
                                    .read(chatRepositoryProvider)
                                    .addContact(userId);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'تمت الإضافة إلى جهات الاتصال',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                            icon: Icon(
                              isContact
                                  ? Icons.person_remove_outlined
                                  : Icons.person_add_alt_1_rounded,
                            ),
                            label: Text(
                              isContact ? 'إزالة جهة' : 'إضافة لجهاتك',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.notes_rounded,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'النبذة التعريفية',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          user.bio?.trim().isNotEmpty == true
                              ? user.bio!
                              : 'لا توجد نبذة تعريفية مضافة بعد.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FutureBuilder<String?>(
                    future: ref
                        .read(keyRepositoryProvider)
                        .getUserPublicKey(user.uid),
                    builder: (context, keySnap) {
                      final fingerprint = _formatFingerprint(keySnap.data);
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant.withValues(
                              alpha: 0.35,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.fingerprint_rounded,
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
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    fingerprint,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontFamily: 'Courier',
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: fingerprint),
                                );
                                HapticFeedback.lightImpact();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('تم نسخ بصمة المفتاح العام'),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (!isMe) ...[
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        side: BorderSide(
                          color: isBlocked
                              ? const Color(0xFF10B981)
                              : theme.colorScheme.error,
                        ),
                        foregroundColor: isBlocked
                            ? const Color(0xFF10B981)
                            : theme.colorScheme.error,
                      ),
                      onPressed: () async {
                        if (isBlocked) {
                          await ref
                              .read(chatRepositoryProvider)
                              .unblockUser(userId);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('تم إلغاء الحظر')),
                            );
                          }
                        } else {
                          await ref
                              .read(chatRepositoryProvider)
                              .blockUser(userId);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('تم حظر المستخدم')),
                            );
                            Navigator.pop(context);
                          }
                        }
                      },
                      icon: Icon(
                        isBlocked ? Icons.lock_open_rounded : Icons.block,
                      ),
                      label: Text(
                        isBlocked ? 'إلغاء حظر المستخدم' : 'حظر هذا المستخدم',
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}
