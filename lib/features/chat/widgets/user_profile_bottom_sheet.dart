import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/local/local_storage_service.dart';
import '../../auth/repositories/key_repository.dart';
import '../models/chat_room.dart';
import '../models/message.dart';
import '../models/user_model.dart';
import '../repositories/chat_repository.dart';
import '../screens/full_screen_image_screen.dart';

class UserProfileBottomSheet extends ConsumerStatefulWidget {
  final String userId;
  final String userName;
  final String? photoContent;
  final String? roomId;
  final VoidCallback? onSearchRequested;

  const UserProfileBottomSheet({
    super.key,
    required this.userId,
    required this.userName,
    this.photoContent,
    this.roomId,
    this.onSearchRequested,
  });

  @override
  ConsumerState<UserProfileBottomSheet> createState() =>
      _UserProfileBottomSheetState();
}

class _UserProfileBottomSheetState extends ConsumerState<UserProfileBottomSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _mediaTabController;

  @override
  void initState() {
    super.initState();
    _mediaTabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _mediaTabController.dispose();
    super.dispose();
  }

  String _formatFingerprint(String? publicKey) {
    if (publicKey == null || publicKey.trim().isEmpty) return 'غير متوفر';
    final canonicalKey = publicKey.replaceAll(RegExp(r'\s+'), '');
    final bytes = utf8.encode(canonicalKey);
    final digest = sha256.convert(bytes);
    final hex = digest.toString().toUpperCase().substring(0, 32);
    final groups = <String>[];
    for (int i = 0; i < hex.length; i += 4) {
      groups.add(hex.substring(i, i + 4));
    }
    return groups.join(' ');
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final myId = FirebaseAuth.instance.currentUser?.uid;
    final userAsync = ref.watch(userProfileProvider(widget.userId));
    final currentUser =
        userAsync.value ??
        UserModel(
          uid: widget.userId,
          displayName: widget.userName,
          photoURL: widget.photoContent,
        );

    return DraggableScrollableSheet(
      initialChildSize: 0.84,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: theme.scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.22 : 0.4,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 24,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: StreamBuilder<DocumentSnapshot>(
            stream: myId != null
                ? FirebaseFirestore.instance
                      .collection('users')
                      .doc(myId)
                      .snapshots()
                : null,
            builder: (context, mySnap) {
              final myData = mySnap.data?.data() as Map<String, dynamic>?;
              final contacts = List<String>.from(myData?['contacts'] ?? []);
              final blockedUsers = List<String>.from(
                myData?['blockedUsers'] ?? [],
              );
              final isContact = contacts.contains(currentUser.uid);
              final isBlocked = blockedUsers.contains(currentUser.uid);

              return Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.3,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                      children: [
                        _buildProfileHeader(context, theme, currentUser),
                        const SizedBox(height: 20),
                        _buildQuickActionsRow(
                          context,
                          theme,
                          currentUser,
                          myId: myId,
                          isContact: isContact,
                        ),
                        const SizedBox(height: 22),
                        _buildInfoSection(context, theme, currentUser),
                        const SizedBox(height: 16),
                        _buildSecuritySection(
                          context,
                          theme,
                          currentUser,
                        ),
                        if (widget.roomId != null) ...[
                          const SizedBox(height: 20),
                          _buildSharedMediaSection(
                            context,
                            theme,
                            widget.roomId!,
                          ),
                          const SizedBox(height: 20),
                          _buildChatSettingsSection(
                            context,
                            theme,
                            myId: myId,
                          ),
                        ],
                        const SizedBox(height: 20),
                        _buildDangerSection(
                          context,
                          theme,
                          currentUser,
                          isBlocked: isBlocked,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildProfileHeader(
    BuildContext context,
    ThemeData theme,
    UserModel currentUser,
  ) {
    final photoUrl = currentUser.photoURL ?? widget.photoContent;
    final avatarProvider = _getImageProvider(photoUrl);

    return Column(
      children: [
        GestureDetector(
          onTap: photoUrl != null && photoUrl.isNotEmpty
              ? () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FullScreenImageScreen(
                        imageUrl: photoUrl,
                        heroTag: 'peer_avatar_${currentUser.uid}',
                        title: currentUser.displayName,
                      ),
                    ),
                  );
                }
              : null,
          child: Stack(
            alignment: Alignment.bottomRight,
            children: [
              Hero(
                tag: 'peer_avatar_${currentUser.uid}',
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.45),
                      width: 2,
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 48,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    backgroundImage: avatarProvider,
                    child: avatarProvider == null
                        ? Text(
                            currentUser.displayName.isNotEmpty
                                ? currentUser.displayName[0].toUpperCase()
                                : '?',
                            style: theme.textTheme.headlineLarge?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : null,
                  ),
                ),
              ),
              StreamBuilder<Map<String, dynamic>>(
                stream: ref
                    .read(chatRepositoryProvider)
                    .getUserPresence(currentUser.uid),
                builder: (context, snapshot) {
                  final isOnline = snapshot.data?['state'] == 'online';
                  if (!isOnline) return const SizedBox.shrink();
                  return Container(
                    width: 18,
                    height: 18,
                    margin: const EdgeInsets.only(right: 4, bottom: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.scaffoldBackgroundColor,
                        width: 2.5,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          currentUser.displayName,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 4),
        StreamBuilder<Map<String, dynamic>>(
          stream: ref
              .read(chatRepositoryProvider)
              .getUserPresence(currentUser.uid),
          builder: (context, snapshot) {
            final state = snapshot.data?['state'];
            final lastChanged = snapshot.data?['last_changed'];
            String statusText = 'مشفر طرفياً • P2P';
            Color statusColor = theme.colorScheme.onSurfaceVariant;

            if (state == 'online') {
              statusText = 'متصل الآن';
              statusColor = const Color(0xFF10B981);
            } else if (lastChanged is int) {
              final dt = DateTime.fromMillisecondsSinceEpoch(lastChanged);
              final timeStr = intl.DateFormat('hh:mm a').format(dt);
              statusText = 'آخر ظهور $timeStr';
            }

            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (currentUser.username != null &&
                    currentUser.username!.isNotEmpty) ...[
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(text: '@${currentUser.username}'),
                      );
                      HapticFeedback.lightImpact();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم نسخ اسم المستخدم'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    child: Text(
                      '@${currentUser.username}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '•',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                Text(
                  statusText,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildQuickActionsRow(
    BuildContext context,
    ThemeData theme,
    UserModel currentUser, {
    required String? myId,
    required bool isContact,
  }) {
    final roomId = widget.roomId;
    final isMuted = (roomId != null && myId != null)
        ? (ref
                  .watch(chatMuteProvider((userId: myId, roomId: roomId)))
                  .value ??
              ref.read(localStorageServiceProvider).isMuted(myId, roomId))
        : false;

    return Row(
      children: [
        if (roomId != null && myId != null) ...[
          Expanded(
            child: _buildActionPill(
              theme: theme,
              icon: isMuted
                  ? Icons.notifications_off_outlined
                  : Icons.notifications_none_rounded,
              label: isMuted ? 'مكتوم' : 'الإشعارات',
              isActive: isMuted,
              onTap: () async {
                HapticFeedback.lightImpact();
                await ref
                    .read(localStorageServiceProvider)
                    .setMuteStatus(myId, roomId, !isMuted);
              },
            ),
          ),
          const SizedBox(width: 10),
        ],
        if (widget.onSearchRequested != null) ...[
          Expanded(
            child: _buildActionPill(
              theme: theme,
              icon: Icons.search_rounded,
              label: 'بحث',
              onTap: () {
                Navigator.pop(context);
                widget.onSearchRequested!();
              },
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: _buildActionPill(
            theme: theme,
            icon: Icons.sync_rounded,
            label: 'مزامنة',
            onTap: () async {
              HapticFeedback.lightImpact();
              Navigator.pop(context);
              await ref
                  .read(chatRepositoryProvider)
                  .requestHistorySync(currentUser.uid, force: true);
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildActionPill(
            theme: theme,
            icon: isContact
                ? Icons.how_to_reg_rounded
                : Icons.person_add_alt_1_rounded,
            label: isContact ? 'في جهاتك' : 'إضافة جهة',
            isActive: isContact,
            onTap: () async {
              HapticFeedback.lightImpact();
              if (isContact) {
                await ref
                    .read(chatRepositoryProvider)
                    .removeContact(currentUser.uid);
              } else {
                await ref
                    .read(chatRepositoryProvider)
                    .addContact(currentUser.uid);
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _buildActionPill({
    required ThemeData theme,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isActive = false,
  }) {
    return Material(
      color: isActive
          ? theme.colorScheme.primary.withValues(alpha: 0.14)
          : theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isActive
                  ? theme.colorScheme.primary.withValues(alpha: 0.4)
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 21,
                color: isActive
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isActive
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoSection(
    BuildContext context,
    ThemeData theme,
    UserModel currentUser,
  ) {
    final hasBio = currentUser.bio != null && currentUser.bio!.trim().isNotEmpty;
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
              Icon(
                Icons.notes_rounded,
                size: 17,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'النبذة التعريفية',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hasBio ? currentUser.bio! : 'لا توجد نبذة تعريفية مضافة بعد.',
            style: theme.textTheme.bodyMedium?.copyWith(
              height: 1.45,
              color: hasBio
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecuritySection(
    BuildContext context,
    ThemeData theme,
    UserModel currentUser,
  ) {
    return FutureBuilder<String?>(
      future: ref
          .read(keyRepositoryProvider)
          .getUserPublicKey(currentUser.uid),
      builder: (context, snapshot) {
        final fullFingerprint = _formatFingerprint(snapshot.data);
        final shortFingerprint = fullFingerprint.length >= 19
            ? fullFingerprint.substring(0, 19).replaceAll(' ', '-')
            : fullFingerprint;

        return InkWell(
          onTap: () => _showVerificationModal(
            context,
            theme,
            currentUser,
            fullFingerprint,
          ),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.verified_user_outlined,
                    color: Color(0xFF10B981),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'التشفير التام (E2EE)',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'نشط',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF10B981),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'البصمة: $shortFingerprint',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'Courier',
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  tooltip: 'نسخ بصمة المفتاح',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: shortFingerprint));
                    HapticFeedback.lightImpact();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('تم نسخ البصمة الرقمية للمفتاح العام'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showVerificationModal(
    BuildContext context,
    ThemeData theme,
    UserModel peer,
    String fullFingerprint,
  ) {
    final blocks = fullFingerprint.split(' ');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            const Icon(Icons.shield_outlined, color: Color(0xFF10B981)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'التحقق من أمان المحادثة',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'جميع الرسائل والصور والملفات المتبادلة مع ${peer.displayName} مشفرة من الطرف إلى الطرف وموقعة رقمياً.',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.4,
                  ),
                ),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: blocks.map((b) {
                  return Text(
                    b,
                    style: TextStyle(
                      fontFamily: 'Courier',
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                      letterSpacing: 1.2,
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'قارن هذه الرموز مع الطرف الآخر للتأكد من تطابق مفتاح الهوية العام.',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: fullFingerprint));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('تم نسخ رمز الأمان الكامل')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('نسخ الرمز'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
  }

  Widget _buildSharedMediaSection(
    BuildContext context,
    ThemeData theme,
    String roomId,
  ) {
    final messagesAsync = ref.watch(chatMessagesProvider(roomId));
    final allMessages = messagesAsync.value ?? const <Message>[];

    final imageMessages = allMessages.where((m) {
      if (m.type != 'image') return false;
      final url = (m.imageUrl ?? m.fileUrl)?.trim() ?? '';
      return url.isNotEmpty;
    }).toList();

    final fileMessages = allMessages
        .where((m) => m.type == 'file' && (m.fileUrl?.isNotEmpty ?? false))
        .toList();

    final audioMessages = allMessages
        .where(
          (m) =>
              (m.type == 'audio' || m.type == 'voice') &&
              ((m.audioUrl ?? m.fileUrl)?.isNotEmpty ?? false),
        )
        .toList();

    final urlRegExp = RegExp(r'https?:\/\/[^\s]+', caseSensitive: false);
    final linkEntries = <({Message msg, String url})>[];
    for (final m in allMessages) {
      if (m.type == 'text' && m.text.isNotEmpty) {
        for (final match in urlRegExp.allMatches(m.text)) {
          final url = match.group(0);
          if (url != null && url.isNotEmpty) {
            linkEntries.add((msg: m, url: url));
          }
        }
      }
    }

    return Container(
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Icon(
                  Icons.perm_media_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'الوسائط والملفات المشتركة',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          TabBar(
            controller: _mediaTabController,
            labelColor: theme.colorScheme.primary,
            unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
            indicatorSize: TabBarIndicatorSize.label,
            dividerColor: theme.colorScheme.outlineVariant.withValues(
              alpha: 0.25,
            ),
            labelStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
            tabs: [
              Tab(text: 'الصور (${imageMessages.length})'),
              Tab(text: 'الملفات (${fileMessages.length})'),
              Tab(text: 'الصوتيات (${audioMessages.length})'),
              Tab(text: 'الروابط (${linkEntries.length})'),
            ],
          ),
          SizedBox(
            height: 190,
            child: TabBarView(
              controller: _mediaTabController,
              children: [
                _buildSharedImagesTab(context, theme, imageMessages),
                _buildSharedFilesTab(context, theme, fileMessages),
                _buildSharedAudioTab(context, theme, audioMessages),
                _buildSharedLinksTab(context, theme, linkEntries),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSharedImagesTab(
    BuildContext context,
    ThemeData theme,
    List<Message> images,
  ) {
    if (images.isEmpty) {
      return _buildEmptyMediaPlaceholder(
        theme,
        Icons.photo_library_outlined,
        'لا توجد صور مشتركة في هذه المحادثة',
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: images.length,
      itemBuilder: (context, index) {
        final msg = images[index];
        final rawUrl = (msg.imageUrl ?? msg.fileUrl ?? '').replaceFirst(
          'file://',
          '',
        );
        final file = File(rawUrl);
        final exists = file.existsSync();

        return GestureDetector(
          onTap: exists
              ? () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FullScreenImageScreen(
                        imageUrl: rawUrl,
                        heroTag: 'shared_img_${msg.id}',
                      ),
                    ),
                  );
                }
              : null,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              color: theme.colorScheme.surfaceContainerHighest,
              child: exists
                  ? Image.file(file, fit: BoxFit.cover)
                  : Icon(
                      Icons.image_not_supported_outlined,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSharedFilesTab(
    BuildContext context,
    ThemeData theme,
    List<Message> files,
  ) {
    if (files.isEmpty) {
      return _buildEmptyMediaPlaceholder(
        theme,
        Icons.folder_open_rounded,
        'لا توجد ملفات مشتركة بعد',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: files.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final msg = files[index];
        final cleanPath = (msg.fileUrl ?? '').replaceFirst('file://', '');
        final file = File(cleanPath);
        final exists = file.existsSync();

        return InkWell(
          onTap: exists ? () => OpenFilex.open(file.path) : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.45,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.insert_drive_file_outlined,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    msg.fileName ?? 'ملف مرفق',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  intl.DateFormat('MM/dd').format(msg.timestamp),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSharedAudioTab(
    BuildContext context,
    ThemeData theme,
    List<Message> audios,
  ) {
    if (audios.isEmpty) {
      return _buildEmptyMediaPlaceholder(
        theme,
        Icons.graphic_eq_rounded,
        'لا توجد مقاطع صوتية مشتركة',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: audios.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final msg = audios[index];
        final cleanPath = (msg.audioUrl ?? msg.fileUrl ?? '').replaceFirst(
          'file://',
          '',
        );
        final file = File(cleanPath);
        final exists = file.existsSync();
        final durSec = msg.audioDuration ?? 0;
        final durText = durSec > 0
            ? '${durSec ~/ 60}:${(durSec % 60).toString().padLeft(2, '0')}'
            : 'رسالة صوتية';

        return InkWell(
          onTap: exists ? () => OpenFilex.open(file.path) : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.45,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.mic_none_rounded,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'مقطع صوتي ($durText)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                Text(
                  intl.DateFormat('MM/dd hh:mm a').format(msg.timestamp),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSharedLinksTab(
    BuildContext context,
    ThemeData theme,
    List<({Message msg, String url})> links,
  ) {
    if (links.isEmpty) {
      return _buildEmptyMediaPlaceholder(
        theme,
        Icons.link_rounded,
        'لا توجد روابط مشتركة في هذه المحادثة',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: links.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = links[index];
        return InkWell(
          onTap: () async {
            final uri = Uri.tryParse(item.url);
            if (uri != null) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.45,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.public_rounded,
                  color: theme.colorScheme.primary,
                  size: 19,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: item.url));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تم نسخ الرابط')),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyMediaPlaceholder(
    ThemeData theme,
    IconData icon,
    String label,
  ) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 28,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatSettingsSection(
    BuildContext context,
    ThemeData theme, {
    required String? myId,
  }) {
    final roomId = widget.roomId!;
    final isMuted = myId != null
        ? (ref
                  .watch(chatMuteProvider((userId: myId, roomId: roomId)))
                  .value ??
              ref.read(localStorageServiceProvider).isMuted(myId, roomId))
        : false;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          if (myId != null)
            SwitchListTile(
              secondary: Icon(
                isMuted
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_active_outlined,
                color: theme.colorScheme.primary,
              ),
              title: const Text(
                'كتم إشعارات المحادثة',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                isMuted ? 'الإشعارات مكتومة حالياً' : 'الإشعارات مفعّلة',
                style: theme.textTheme.bodySmall,
              ),
              value: isMuted,
              onChanged: (val) async {
                await ref
                    .read(localStorageServiceProvider)
                    .setMuteStatus(myId, roomId, val);
              },
            ),
          Divider(
            height: 1,
            indent: 52,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
          StreamBuilder<ChatRoom?>(
            stream: ref.watch(chatRepositoryProvider).watchChatData(roomId),
            builder: (context, snapshot) {
              final room = snapshot.data;
              final isOutgoing = room?.isOutgoingProtectionEnabled ?? false;
              final isRemote = room?.isRemoteProtectionEnforced ?? false;
              final isActive = isOutgoing || isRemote;

              return SwitchListTile(
                secondary: Icon(
                  Icons.screenshot_monitor_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: const Text(
                  'منع تصوير الشاشة',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  isRemote && !isOutgoing
                      ? 'مفعّل بطلب من الطرف الآخر'
                      : 'حماية المحادثة من لقطات الشاشة لدى الطرفين',
                  style: theme.textTheme.bodySmall,
                ),
                value: isActive,
                onChanged: (val) async {
                  await ref
                      .read(chatRepositoryProvider)
                      .requestPeerProtection(roomId, val);
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDangerSection(
    BuildContext context,
    ThemeData theme,
    UserModel currentUser, {
    required bool isBlocked,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.colorScheme.error.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        children: [
          if (widget.roomId != null) ...[
            ListTile(
              leading: const Icon(
                Icons.cleaning_services_outlined,
                color: Colors.orange,
              ),
              title: const Text(
                'مسح سجل المحادثة محلياً',
                style: TextStyle(
                  color: Colors.orange,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              subtitle: Text(
                'حذف الرسائل من هذا الجهاز فقط دون إرجاعها عند المزامنة',
                style: theme.textTheme.bodySmall,
              ),
              onTap: () => _confirmClearChat(context),
            ),
            Divider(
              height: 1,
              indent: 52,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ],
          ListTile(
            leading: Icon(
              isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
              color: isBlocked
                  ? const Color(0xFF10B981)
                  : theme.colorScheme.error,
            ),
            title: Text(
              isBlocked ? 'إلغاء حظر المستخدم' : 'حظر المستخدم',
              style: TextStyle(
                color: isBlocked
                    ? const Color(0xFF10B981)
                    : theme.colorScheme.error,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            subtitle: Text(
              isBlocked
                  ? 'السماح باستلام الرسائل والمزامنة مجدداً'
                  : 'منع هذا المستخدم من مراسلتك أو الاتصال بك',
              style: theme.textTheme.bodySmall,
            ),
            onTap: () => _confirmToggleBlock(
              context,
              currentUser,
              isBlocked: isBlocked,
            ),
          ),
        ],
      ),
    );
  }

  void _confirmToggleBlock(
    BuildContext context,
    UserModel peer, {
    required bool isBlocked,
  }) {
    if (isBlocked) {
      ref.read(chatRepositoryProvider).unblockUser(peer.uid);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم إلغاء حظر ${peer.displayName}')),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حظر ${peer.displayName}؟'),
        content: const Text(
          'لن يتمكن هذا المستخدم من إرسال رسائل أو ملفات إليك حتى تقوم بإلغاء الحظر.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(chatRepositoryProvider).blockUser(peer.uid);
              if (context.mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('تم حظر ${peer.displayName}')),
                );
              }
            },
            child: const Text('حظر'),
          ),
        ],
      ),
    );
  }

  void _confirmClearChat(BuildContext context) {
    final roomId = widget.roomId;
    if (roomId == null) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح سجل المحادثة؟'),
        content: const Text(
          'سيتم مسح جميع الرسائل من جهازك فقط، ولن تعود الرسائل المحذوفة أثناء المزامنة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(chatRepositoryProvider).deleteChat(roomId);
              if (context.mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم مسح سجل المحادثة محلياً')),
                );
              }
            },
            child: const Text('مسح السجل'),
          ),
        ],
      ),
    );
  }
}
