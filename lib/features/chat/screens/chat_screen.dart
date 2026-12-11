import 'package:flutter/material.dart';
import 'dart:ui'; // Needed for FontFeature
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart'; // Added
import 'dart:convert';
import 'dart:async'; // Added for Timer
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'full_screen_image_screen.dart'; // Added import
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import '../repositories/chat_repository.dart';
import '../../auth/repositories/key_repository.dart';
import '../../../../core/security/crypto_service.dart';
import '../../../../core/security/screen_security_service.dart';
import '../models/message.dart';
import '../models/chat_room.dart';
import '../../../core/widgets/connection_status_bar.dart';
import '../../../core/layout/responsive_utils.dart';
import '../widgets/typing_bubble.dart';
import '../widgets/message_bubble.dart';
import '../widgets/message_context_menu.dart';
import 'package:gal/gal.dart';
import '../widgets/user_profile_bottom_sheet.dart';
import 'group_details_screen.dart';
import '../../../core/local/local_storage_service.dart';

// Sync Status Provider
final syncStatusProvider = StreamProvider.autoDispose<SyncStatus>((ref) {
  return ref.watch(chatRepositoryProvider).syncStatus;
});

class _SyncTopIndicator extends StatelessWidget {
  final SyncProgressInfo info;

  const _SyncTopIndicator({required this.info});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompleted = info.status == SyncStatus.completed;
    final isError = info.status == SyncStatus.error;

    final Color accentColor = isError
        ? theme.colorScheme.error
        : (isCompleted
              ? const Color(0xFF10B981)
              : theme.colorScheme.primary);

    final String label = info.message.isNotEmpty
        ? info.message
        : (isCompleted
              ? 'المحادثة محدّثة بالكامل ✓'
              : (isError
                    ? 'تعذر إكمال المزامنة'
                    : 'جاري الاتصال بالطرف الآخر ومطابقة السجل المشفر...'));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accentColor.withValues(alpha: 0.14),
            accentColor.withValues(alpha: 0.06),
          ],
        ),
        border: Border(
          bottom: BorderSide(
            color: accentColor.withValues(alpha: 0.25),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (isCompleted)
            Icon(
              Icons.verified_rounded,
              size: 18,
              color: accentColor,
            ).animate().scale(duration: 300.ms, curve: Curves.elasticOut)
          else if (isError)
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: accentColor,
            )
          else
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: accentColor,
              ),
            ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: accentColor,
              ),
            ),
          ),
        ],
      ),
    ).animate().slideY(
      begin: -1,
      end: 0,
      duration: 350.ms,
      curve: Curves.easeOutCubic,
    );
  }
}

class _SyncLoadingOverlay extends StatelessWidget {
  final SyncProgressInfo info;

  const _SyncLoadingOverlay({required this.info});

  String get _title {
    switch (info.status) {
      case SyncStatus.downloading:
        return 'جاري استلام الحزم المشفرة';
      case SyncStatus.restoring:
        return 'جاري استعادة المحادثة والوسائط';
      default:
        return 'مزامنة مشفرة P2P';
    }
  }

  String get _subtitle {
    if (info.message.isNotEmpty) return info.message;
    switch (info.status) {
      case SyncStatus.downloading:
        return 'فك تشفير وتحميل الصور والصوتيات والرسائل بأمان';
      case SyncStatus.restoring:
        return 'إعادة بناء الملفات والتحقق من التواقيع الرقمية';
      default:
        return 'يرجى الانتظار لحظات...';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasProgress = info.total > 0;
    final targetProgress = hasProgress ? info.progress : 0.0;

    return Positioned.fill(
      child: Container(
            color: theme.colorScheme.scrim.withValues(alpha: 0.65),
            alignment: Alignment.center,
            child: Material(
              color: Colors.transparent,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 310),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          theme.colorScheme.surface.withValues(alpha: 0.96),
                          theme.colorScheme.surfaceContainerHighest.withValues(
                            alpha: 0.92,
                          ),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.28,
                        ),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: theme.colorScheme.shadow.withValues(
                            alpha: 0.28,
                          ),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Animated Orbital Indicator
                        SizedBox(
                          width: 72,
                          height: 72,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: theme.colorScheme.primary
                                          .withValues(alpha: 0.08),
                                    ),
                                  )
                                  .animate(
                                    onPlay: (c) => c.repeat(reverse: true),
                                  )
                                  .scaleXY(
                                    begin: 0.92,
                                    end: 1.08,
                                    duration: 900.ms,
                                  ),
                              SizedBox(
                                width: 58,
                                height: 58,
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween<double>(
                                    begin: 0,
                                    end: targetProgress,
                                  ),
                                  duration: const Duration(milliseconds: 300),
                                  builder: (context, val, _) {
                                    return CircularProgressIndicator(
                                      value: hasProgress && val > 0
                                          ? val
                                          : null,
                                      strokeWidth: 4,
                                      backgroundColor: theme
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.16),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        theme.colorScheme.primary,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              Icon(
                                    info.status == SyncStatus.restoring
                                        ? Icons.collections_bookmark_rounded
                                        : Icons.cloud_sync_rounded,
                                    color: theme.colorScheme.primary,
                                    size: 26,
                                  )
                                  .animate(
                                    onPlay: (c) => c.repeat(reverse: true),
                                  )
                                  .scaleXY(
                                    begin: 0.9,
                                    end: 1.1,
                                    duration: 700.ms,
                                  ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          _title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: Text(
                            _subtitle,
                            key: ValueKey(_subtitle),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                        if (hasProgress) ...[
                          const SizedBox(height: 16),
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(
                              begin: 0,
                              end: targetProgress,
                            ),
                            duration: const Duration(milliseconds: 280),
                            builder: (context, val, _) {
                              return Column(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: val,
                                      minHeight: 6,
                                      backgroundColor: theme
                                          .colorScheme
                                          .primaryContainer
                                          .withValues(alpha: 0.4),
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${info.current} من ${info.total} عنصر',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                      Text(
                                        '${(val * 100).toInt()}%',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.08,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.verified_user_outlined,
                                size: 13,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'استعادة مشفرة مع احترام المحذوفات المحلية',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
          .animate()
          .fadeIn(duration: 250.ms)
          .scale(
            begin: const Offset(0.92, 0.92),
            duration: 280.ms,
            curve: Curves.easeOutBack,
          ),
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  final String userName;
  final String otherUserId;
  final bool isGroup;

  const ChatScreen({
    super.key,
    required this.userName,
    required this.otherUserId,
    this.isGroup = false,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  String? _roomId;
  late final AudioRecorder _audioRecorder;
  final AudioPlayer _audioPlayer = AudioPlayer();
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _showScrollToBottom = false; // For FAB visibility
  bool _isRecording = false;
  String? _playingAudioId; // Track currently playing audio

  // Recording Timer
  Timer? _recordingTimer;
  Duration _recordingDuration = Duration.zero;

  // Playback State
  Duration _totalDuration = Duration.zero;
  Duration _currentPosition = Duration.zero;

  // Search State
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isRotatingKeys = false; // حالة تدوير المفاتيح
  // متغير ثابت لتتبع آخر وقت تدوير عبر كل شاشات المحادثة في الجلسة الحالية
  static bool _sessionRotated = false;

  bool _canPullToSync = false; // Smart Sync State

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _audioRecorder = AudioRecorder();
    _resolveRoomId();

    // Check Smart Sync Availability
    _checkSyncAvailability();

    // Set active room ID to suppress notifications when in this chat
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _roomId != null) {
        ref.read(activeChatRoomIdProvider.notifier).state = _roomId;
      }
    });

    // Scroll listener for FAB
    _scrollController.addListener(() {
      if (_scrollController.hasClients) {
        final show = _scrollController.offset > 500;
        if (show != _showScrollToBottom) {
          setState(() => _showScrollToBottom = show);
        }
      }
    });

    // Listen to audio player streams
    _audioPlayer.onDurationChanged.listen((d) {
      if (mounted) setState(() => _totalDuration = d);
    });
    _audioPlayer.onPositionChanged.listen((p) {
      if (mounted) setState(() => _currentPosition = p);
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted)
        setState(() {
          _playingAudioId = null;
          _currentPosition = Duration.zero;
        });
    });

    // التدوير عند فتح التطبيق لأول مرة (Cold Start)
    if (!_sessionRotated) {
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) {
          _rotateKeysAutomatically();
          _sessionRotated = true;
        }
      });
    }
  }

  Future<void> _checkSyncAvailability() async {
    if (widget.isGroup) return; // Sync only for P2P
    if (mounted) {
      setState(() => _canPullToSync = true);
    }
  }

  Future<void> _resolveRoomId() async {
    final roomId = widget.isGroup
        ? widget.otherUserId
        : await ref
              .read(chatRepositoryProvider)
              .createOrGetChatRoom(widget.otherUserId, persist: false);
    if (mounted) {
      setState(() => _roomId = roomId);
      // Update active room ID to suppress notifications (delayed to avoid build-phase modifications)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(activeChatRoomIdProvider.notifier).state = roomId;
        }
      });
      _msgController.addListener(_onTypingChanged);

      // --- SECURITY CHECK (Groups Only) ---
      if (widget.isGroup) {
        try {
          // This will throw if we are removed or group deleted
          await ref.read(chatRepositoryProvider).validateGroupState(roomId);
        } catch (e) {
          if (!mounted) return;
          // Security Alert
          await showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              title: const Text('تنبيه أمني'),
              content: const Text('لم تعد عضواً في هذه المجموعة أو تم حذفها.'),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    if (mounted) {
                      Navigator.of(context).pop(); // Go back to Home
                    }
                  },
                  child: const Text('حسناً'),
                ),
              ],
            ),
          );
          return;
        }
      }
    }
  }

  void _onTypingChanged() {
    if (_roomId == null) return;
    ref
        .read(chatRepositoryProvider)
        .setTypingStatus(_roomId!, _msgController.text.isNotEmpty);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Clear active room ID when leaving chat
    // Wrap in try-catch to avoid StateError if ref is already invalid
    try {
      ref.read(activeChatRoomIdProvider.notifier).state = null;
    } catch (e) {
      // Widget already disposed or ref invalid, ignore silently
      // This is expected when widget is being disposed
    }
    ScreenSecurityService.applyGlobalProtection();
    _msgController.dispose();
    _searchController.dispose();
    _audioRecorder.dispose();
    _recordingTimer?.cancel(); // Cancel timer
    _audioPlayer.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // التدوير عند العودة للتطبيق من الخلفية
      _rotateKeysAutomatically();
    }
  }

  Future<void> _sendMessage() async {
    final text = _msgController.text.trim();
    if (text.isEmpty || _roomId == null) return;

    // Ensure room exists locally now that we are sending a message
    if (!widget.isGroup) {
      await ref
          .read(chatRepositoryProvider)
          .createOrGetChatRoom(widget.otherUserId, persist: true);
    }

    _msgController.clear();

    if (_editingMessageId != null) {
      ref
          .read(chatRepositoryProvider)
          .editMessage(_roomId!, _editingMessageId!, text);
      _cancelEdit();
    } else {
      await ref
          .read(chatRepositoryProvider)
          .sendMessage(
            _roomId!,
            text,
            replyToId: _replyToMessageId,
            replySnapshot: _replyMessage != null
                ? {
                    'senderId': _replyMessage!.senderId,
                    'text': _replyMessage!.text,
                    'type': _replyMessage!.type,
                    'timestamp':
                        _replyMessage!.timestamp.millisecondsSinceEpoch,
                  }
                : null,
          );
      if (mounted) _cancelReply();
    }
  }

  Future<void> _pickAndSendImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 72,
    );
    if (!mounted || file == null) return;
    await _sendImageFile(File(file.path));
  }

  Future<void> _pickAndSendFile({FileType fileType = FileType.any}) async {
    try {
      final result = await FilePicker.platform.pickFiles(type: fileType);
      if (result != null &&
          result.files.single.path != null &&
          _roomId != null) {
        final file = File(result.files.single.path!);
        final fileName = result.files.single.name;

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'جاري تشفير وإرسال: $fileName...',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            backgroundColor: Theme.of(context).colorScheme.primary,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            duration: const Duration(seconds: 2),
          ),
        );

        if (!widget.isGroup) {
          await ref
              .read(chatRepositoryProvider)
              .createOrGetChatRoom(widget.otherUserId, persist: true);
        }

        await ref
            .read(chatRepositoryProvider)
            .sendFileMessage(
              _roomId!,
              file,
              fileName,
              replyToId: _replyToMessageId,
              replySnapshot: _replyMessage != null
                  ? {
                      'senderId': _replyMessage!.senderId,
                      'text': _replyMessage!.text,
                      'type': _replyMessage!.type,
                      'timestamp':
                          _replyMessage!.timestamp.millisecondsSinceEpoch,
                    }
                  : null,
            );

        if (mounted) {
          _cancelReply();
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('فشل اختيار الملف: $e')));
      }
    }
  }

  void _showAttachmentMenu() {
    final theme = Theme.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.3,
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Text(
                'إرفاق محتوى مشفر',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildAttachmentOption(
                    icon: Icons.photo_library_outlined,
                    label: 'المعرض',
                    color: const Color(0xFF6366F1),
                    onTap: () {
                      Navigator.pop(context);
                      _pickAndSendImage();
                    },
                  ),
                  _buildAttachmentOption(
                    icon: Icons.camera_alt_outlined,
                    label: 'الكاميرا',
                    color: const Color(0xFFEC4899),
                    onTap: () async {
                      Navigator.pop(context);
                      final picker = ImagePicker();
                      final file = await picker.pickImage(
                        source: ImageSource.camera,
                        imageQuality: 72,
                      );
                      if (file != null) {
                        await _sendImageFile(File(file.path));
                      }
                    },
                  ),
                  _buildAttachmentOption(
                    icon: Icons.insert_drive_file_outlined,
                    label: 'مستند',
                    color: const Color(0xFF0EA5E9),
                    onTap: () {
                      Navigator.pop(context);
                      _pickAndSendFile(fileType: FileType.any);
                    },
                  ),
                  _buildAttachmentOption(
                    icon: Icons.headphones_outlined,
                    label: 'ملف صوتي',
                    color: const Color(0xFF10B981),
                    onTap: () {
                      Navigator.pop(context);
                      _pickAndSendFile(fileType: FileType.audio);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendImageFile(File file) async {
    if (!mounted || _roomId == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(
                  Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            const Text('جاري تشفير وإرسال الصورة...'),
          ],
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );

    if (!widget.isGroup) {
      await ref
          .read(chatRepositoryProvider)
          .createOrGetChatRoom(widget.otherUserId, persist: true);
    }

    await ref
        .read(chatRepositoryProvider)
        .sendImageMessage(
          _roomId!,
          file,
          replyToId: _replyToMessageId,
          replySnapshot: _replyMessage != null
              ? {
                  'senderId': _replyMessage!.senderId,
                  'text': _replyMessage!.text,
                  'type': _replyMessage!.type,
                  'timestamp': _replyMessage!.timestamp.millisecondsSinceEpoch,
                }
              : null,
        );

    if (mounted) {
      _cancelReply();
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
  }

  Widget _buildAttachmentOption({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: color.withValues(alpha: 0.25)),
              ),
              child: Icon(icon, color: color, size: 25),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startRecording() async {
    if (await _audioRecorder.hasPermission()) {
      print('DEBUG: Starting recording...');
      final temp = await getTemporaryDirectory();
      final path =
          '${temp.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      print('DEBUG: Recording path: $path');
      await _audioRecorder.start(const RecordConfig(), path: path);
      setState(() {
        _isRecording = true;
        _recordingDuration = Duration.zero;
      });

      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (mounted) {
          setState(() {
            _recordingDuration += const Duration(seconds: 1);
          });
        }
      });
    }
  }

  Future<void> _stopRecording({bool send = true}) async {
    final path = await _audioRecorder.stop();
    _recordingTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _recordingDuration = Duration.zero;
    });
    print(
      'DEBUG: _stopRecording called. send: $send, path: $path, roomId: $_roomId',
    );
    if (send && path != null && _roomId != null) {
      print('DEBUG: Calling sendAudioMessage with path: $path');

      // Show sending animation
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const Text('جاري إرسال الصوت...'),
            ],
          ),
          backgroundColor: Theme.of(context).colorScheme.primary,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          duration: const Duration(seconds: 2),
        ),
      );

      // Ensure room exists locally
      if (!widget.isGroup) {
        await ref
            .read(chatRepositoryProvider)
            .createOrGetChatRoom(widget.otherUserId, persist: true);
      }
      await ref
          .read(chatRepositoryProvider)
          .sendAudioMessage(
            _roomId!,
            File(path),
            replyToId: _replyToMessageId,
            replySnapshot: _replyMessage != null
                ? {
                    'senderId': _replyMessage!.senderId,
                    'text': _replyMessage!.text,
                    'type': _replyMessage!.type,
                    'timestamp':
                        _replyMessage!.timestamp.millisecondsSinceEpoch,
                  }
                : null,
          );
      if (mounted) {
        _cancelReply(); // Reset reply after sending

        // Success feedback
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(
                  Icons.check_circle,
                  color: Theme.of(context).colorScheme.onPrimary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Text('تم إرسال الصوت بنجاح'),
              ],
            ),
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } else {
      print(
        'DEBUG: Not sending audio. Conditions met: send=$send, path!=null=${path != null}, roomId!=null=${_roomId != null}',
      );
    }
  }

  Future<void> _rotateKeysAutomatically() async {
    if (!mounted) return;
    setState(() => _isRotatingKeys = true);

    try {
      await CryptoService().rotateKeys();
      // Check mounted before using ref in async operation
      if (!mounted) return;
      await ref.read(keyRepositoryProvider).uploadMyPublicKey();
      if (!mounted) return;
      await Future.delayed(
        const Duration(seconds: 1),
      ); // تأخير بسيط لرؤية الحركة
    } catch (e) {
      debugPrint('Auto-rotation error: $e');
    } finally {
      if (mounted) setState(() => _isRotatingKeys = false);
    }
  }

  // Phase 3: Reply & Reactions & Editing State
  String? _replyToMessageId;
  Message? _replyMessage; // content of the message being replied to
  String? _editingMessageId; // ID of message being edited

  void _onReply(Message msg) {
    setState(() {
      _replyToMessageId = msg.id;
      _replyMessage = msg;
      _cancelEdit(); // Mutual exclusive
    });
  }

  void _cancelReply() {
    setState(() {
      _replyToMessageId = null;
      _replyMessage = null;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingMessageId = null;
      _msgController.clear();
      // FocusScope.of(context).unfocus(); // Optional
    });
  }

  void _onEdit(Message msg) {
    setState(() {
      _editingMessageId = msg.id;
      _msgController.text = msg.text;
      _cancelReply(); // Mutual exclusive
    });
    // Request focus
    // FocusScope.of(context).requestFocus(_focusNode); // If focus node exists
  }

  @override
  Widget build(BuildContext context) {
    final chatStream = _roomId == null
        ? const AsyncValue<List<Message>>.loading()
        : ref.watch(chatMessagesProvider(_roomId!));
    final isLargeScreen = ResponsiveUtils.isLargeScreen(context);
    final maxChatWidth = ResponsiveUtils.maxChatContentWidth(context);
    final leftInset = isLargeScreen
        ? ((MediaQuery.sizeOf(context).width - maxChatWidth) / 2)
              .clamp(12.0, 2000.0)
              .toDouble()
        : 20.0;

    // Mark as read side-effect (Optimized)
    if (_roomId != null && chatStream.hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _roomId != null) {
          ref.read(chatRepositoryProvider).markMessagesAsRead(_roomId!);
        }
      });
    }

    return Scaffold(
      appBar: _buildAppBar(),
      body: Stack(
        children: [
          // --- SCREENSHOT PROTECTION SYNC LISTENER ---
          if (_roomId != null)
            StreamBuilder<ChatRoom?>(
              stream: ref.watch(chatRepositoryProvider).watchChatData(_roomId!),
              builder: (context, snapshot) {
                if (snapshot.hasData && snapshot.data != null) {
                  final room = snapshot.data!;
                  final isProtected =
                      room.isOutgoingProtectionEnabled ||
                      room.isRemoteProtectionEnforced;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    ScreenSecurityService.syncRoomProtection(
                      isRoomProtectionEnabled: isProtected,
                    );
                  });
                }
                return const SizedBox.shrink();
              },
            ),

          // --- AUTO-CLOSE LISTENER ---
          // Watches if the chat is deleted (e.g. kicked from group)
          StreamBuilder<List<ChatRoom>>(
            stream: ref.watch(chatRepositoryProvider).getUserChats(),
            builder: (context, snapshot) {
              if (snapshot.hasData && _roomId != null) {
                // Fix: Only enforce existence check for GROUPS.
                // For P2P, 'persist: false' means it won't be in the list yet, and that's fine.
                if (widget.isGroup) {
                  final exists = snapshot.data!.any((r) => r.id == _roomId);
                  if (!exists) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'تمت إزالة المحادثة أو أنك لم تعد عضواً فيها',
                            ),
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                          ),
                        );
                        if (Navigator.canPop(context)) {
                          Navigator.of(context).pop();
                        }
                      }
                    });
                  }
                }
              }
              return const SizedBox.shrink();
            },
          ),

          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxChatWidth),
              child: Column(
                children: [
                  const ConnectionStatusBar(),
                  // Sync Indicator
                  Consumer(
                    builder: (context, ref, _) {
                      final progressInfo =
                          ref.watch(syncProgressProvider).value ??
                          SyncProgressInfo(
                            status:
                                ref.watch(syncStatusProvider).value ??
                                SyncStatus.idle,
                          );
                      if (progressInfo.status == SyncStatus.requesting ||
                          progressInfo.status == SyncStatus.completed ||
                          progressInfo.status == SyncStatus.error) {
                        return _SyncTopIndicator(info: progressInfo);
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                  Expanded(
                    child: chatStream.when(
                      data: (messages) {
                        // Apply Search Filter
                        final displayMessages = _searchQuery.isEmpty
                            ? messages
                            : messages
                                  .where(
                                    (m) => m.text.toLowerCase().contains(
                                      _searchQuery.toLowerCase(),
                                    ),
                                  )
                                  .toList();

                        return RefreshIndicator(
                          onRefresh: () async {
                            if (widget.isGroup) return;
                            try {
                              await ref
                                  .read(chatRepositoryProvider)
                                  .requestHistorySync(
                                    widget.otherUserId,
                                    force: true,
                                  );
                            } catch (e) {
                              // Silent fail
                            }
                          },
                          child: displayMessages.isEmpty
                              ? LayoutBuilder(
                                  builder: (context, constraints) {
                                    return SingleChildScrollView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      child: Container(
                                        height: constraints.maxHeight,
                                        alignment: Alignment.center,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 32,
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(20),
                                              decoration: BoxDecoration(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primaryContainer
                                                    .withValues(alpha: 0.35),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                Icons.forum_outlined,
                                                size: 40,
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                              ),
                                            ),
                                            const SizedBox(height: 16),
                                            Text(
                                              'لا توجد رسائل على هذا الجهاز',
                                              style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.bold,
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.onSurface,
                                              ),
                                            ),
                                            if (!widget.isGroup) ...[
                                              const SizedBox(height: 8),
                                              Text(
                                                'يمكنك استعادة الرسائل والوسائط المشفرة غير المحذوفة من الطرف الآخر في حال كان متصلاً.',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  height: 1.4,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                              const SizedBox(height: 18),
                                              FilledButton.tonalIcon(
                                                onPressed: () {
                                                  ref
                                                      .read(
                                                        chatRepositoryProvider,
                                                      )
                                                      .requestHistorySync(
                                                        widget.otherUserId,
                                                        force: true,
                                                      );
                                                },
                                                icon: const Icon(
                                                  Icons.cloud_sync_rounded,
                                                  size: 20,
                                                ),
                                                label: const Text(
                                                  'مزامنة واستعادة الرسائل',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                )
                              : ListView.builder(
                                  controller: _scrollController,
                                  reverse: true,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isLargeScreen ? 24 : 16,
                                    vertical: 8,
                                  ),
                                  itemCount: displayMessages.length,
                                  itemBuilder: (context, index) {
                                    final msg = displayMessages[index];
                                    final isMe =
                                        msg.senderId ==
                                        FirebaseAuth.instance.currentUser?.uid;
                                    final bool isFirstInGroup =
                                        index == displayMessages.length - 1 ||
                                        displayMessages[index + 1].senderId !=
                                            msg.senderId;
                                    final bool isLastInGroup =
                                        index == 0 ||
                                        displayMessages[index - 1].senderId !=
                                            msg.senderId;

                                    // Date Header Logic
                                    bool showDateHeader = false;
                                    if (index == displayMessages.length - 1) {
                                      showDateHeader = true;
                                    } else {
                                      final nextMsgDate =
                                          displayMessages[index + 1].timestamp;
                                      final currMsgDate = msg.timestamp;
                                      if (!_isSameDay(
                                        nextMsgDate,
                                        currMsgDate,
                                      )) {
                                        showDateHeader = true;
                                      }
                                    }

                                    return Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (showDateHeader)
                                          _buildDateHeader(msg.timestamp),
                                        _buildMessageBubble(
                                          msg,
                                          isMe,
                                          isFirstInGroup,
                                          isLastInGroup,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                        );
                      },
                      error: (err, stack) =>
                          Center(child: Text('خطأ في الاتصال: $err')),
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                    ),
                  ),
                  if (_roomId != null) _buildTypingIndicator(),
                  _buildInputArea(),
                ],
              ),
            ),
          ),

          // Scroll to Bottom FAB
          if (_showScrollToBottom)
            Positioned(
              left: leftInset,
              bottom: 80, // Above input area
              child: FloatingActionButton(
                heroTag: 'chat_scroll_down_fab',
                mini: true,
                backgroundColor: Theme.of(context).colorScheme.primary,
                child: Icon(
                  Icons.arrow_downward,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
                onPressed: () {
                  _scrollController.animateTo(
                    0,
                    duration: 300.ms,
                    curve: Curves.easeOut,
                  );
                },
              ).animate().scale(duration: 200.ms),
            ),

          // Sync Loading Overlay (Centered) - Shows during downloading/restoring
          Consumer(
            builder: (context, ref, _) {
              final progressInfo =
                  ref.watch(syncProgressProvider).value ??
                  SyncProgressInfo(
                    status:
                        ref.watch(syncStatusProvider).value ?? SyncStatus.idle,
                  );
              if (progressInfo.status == SyncStatus.downloading ||
                  progressInfo.status == SyncStatus.restoring) {
                return _SyncLoadingOverlay(info: progressInfo);
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return StreamBuilder<List<String>>(
      stream: ref.watch(chatRepositoryProvider).getTypingUsers(_roomId!),
      builder: (context, snapshot) {
        final typingIds = snapshot.data ?? [];
        // Filter out me
        final othersTyping = typingIds
            .where((uid) => uid != FirebaseAuth.instance.currentUser?.uid)
            .toList();

        if (othersTyping.isEmpty) return const SizedBox.shrink();

        // If it's 1-on-1, we know who it is (widget.userName)
        if (!widget.isGroup) {
          return Padding(
            padding: const EdgeInsets.only(left: 20, bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  const TypingBubble(),
                  const SizedBox(width: 8),
                  Text(
                    '${widget.userName} يكتب الآن...',
                    style: TextStyle(
                      color: Theme.of(context).textTheme.bodySmall?.color,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ).animate().fadeIn().slideY(begin: 0.2, end: 0);
        }

        // Group: Resolve names
        return FutureBuilder<List<String>>(
          future: _resolveNames(othersTyping),
          builder: (context, nameSnapshot) {
            final names = nameSnapshot.data ?? [];
            if (names.isEmpty)
              return const SizedBox.shrink(); // Loading or empty

            final text = names.length > 2
                ? '${names[0]} و ${names.length - 1} آخرين يكتبون...'
                : '${names.join(" و ")} يكتبون...';

            return Padding(
              padding: const EdgeInsets.only(left: 20, bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    const TypingBubble(),
                    const SizedBox(width: 8),
                    Text(
                      text,
                      style: TextStyle(
                        color: Theme.of(context).textTheme.bodySmall?.color,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ).animate().fadeIn().slideY(begin: 0.2, end: 0);
          },
        );
      },
    );
  }

  Future<List<String>> _resolveNames(List<String> uids) async {
    final names = <String>[];
    for (final uid in uids) {
      final user = await ref.read(chatRepositoryProvider).getUserData(uid);
      if (user != null) {
        names.add(user.displayName.split(' ')[0]); // First name only
      }
    }
    return names;
  }

  PreferredSizeWidget _buildAppBar() {
    final theme = Theme.of(context);
    if (_isSearching) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            setState(() {
              _isSearching = false;
              _searchQuery = '';
              _searchController.clear();
            });
          },
        ),
        title: Container(
          height: 42,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: TextField(
            controller: _searchController,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'ابحث في الرسائل...',
              border: InputBorder.none,
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 19,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        setState(() {
                          _searchQuery = '';
                          _searchController.clear();
                        });
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(vertical: 9),
            ),
            style: TextStyle(
              color: theme.colorScheme.onSurface,
              fontSize: 14.5,
            ),
            onChanged: (val) {
              setState(() {
                _searchQuery = val.trim();
              });
            },
          ),
        ),
      );
    }

    return AppBar(
      titleSpacing: 0,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      actions: [
        if (_isRotatingKeys)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.enhanced_encryption_outlined,
              size: 19,
              color: theme.colorScheme.primary,
            ).animate(onPlay: (c) => c.repeat(reverse: true)).fadeIn(
                  duration: 300.ms,
                ),
          ),
        if (!widget.isGroup)
          Consumer(
            builder: (context, ref, _) {
              final status =
                  ref.watch(syncProgressProvider).value?.status ??
                  ref.watch(syncStatusProvider).value ??
                  SyncStatus.idle;
              final isSyncing =
                  status == SyncStatus.requesting ||
                  status == SyncStatus.downloading ||
                  status == SyncStatus.restoring;
              return IconButton(
                tooltip: 'مزامنة واستعادة الرسائل',
                onPressed: isSyncing
                    ? null
                    : () {
                        ref
                            .read(chatRepositoryProvider)
                            .requestHistorySync(
                              widget.otherUserId,
                              force: true,
                            );
                      },
                icon: Icon(
                  Icons.sync_rounded,
                  size: 21,
                  color: isSyncing ? theme.colorScheme.primary : null,
                )
                    .animate(target: isSyncing ? 1 : 0)
                    .rotate(duration: 1000.ms),
              );
            },
          ),
        IconButton(
          icon: const Icon(Icons.search_rounded, size: 22),
          tooltip: 'بحث في المحادثة',
          onPressed: () {
            setState(() {
              _isSearching = true;
            });
          },
        ),
        if (!widget.isGroup)
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, size: 21),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            onSelected: (value) async {
              if (value == 'profile') {
                final user = ref
                    .read(userProfileProvider(widget.otherUserId))
                    .value;
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => UserProfileBottomSheet(
                    userId: widget.otherUserId,
                    userName: user?.displayName ?? widget.userName,
                    photoContent: user?.photoURL,
                    roomId: _roomId,
                    onSearchRequested: () {
                      if (mounted) setState(() => _isSearching = true);
                    },
                  ),
                );
              } else if (value == 'sync') {
                await ref
                    .read(chatRepositoryProvider)
                    .requestHistorySync(widget.otherUserId, force: true);
              } else if (value == 'clear' && _roomId != null) {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('مسح سجل المحادثة؟'),
                    content: const Text(
                      'سيتم حذف الرسائل من جهازك فقط، ولن تعود الرسائل المحذوفة أثناء المزامنة.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('إلغاء'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.orange,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('مسح'),
                      ),
                    ],
                  ),
                );
                if (confirm == true && _roomId != null) {
                  await ref.read(chatRepositoryProvider).deleteChat(_roomId!);
                }
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'profile',
                child: Row(
                  children: [
                    Icon(Icons.person_outline_rounded, size: 19),
                    SizedBox(width: 10),
                    Text('الملف الشخصي والأمان'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'sync',
                child: Row(
                  children: [
                    Icon(Icons.sync_rounded, size: 19),
                    SizedBox(width: 10),
                    Text('مزامنة السجل المشفر'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    Icon(
                      Icons.cleaning_services_outlined,
                      size: 19,
                      color: Colors.orange,
                    ),
                    SizedBox(width: 10),
                    Text(
                      'مسح السجل المحلي',
                      style: TextStyle(color: Colors.orange),
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
      title: widget.isGroup
          ? _buildGroupTitle()
          : Builder(
              builder: (context) {
                final asyncUser = ref.watch(
                  userProfileProvider(widget.otherUserId),
                );

                final user = asyncUser.value;
                final String? photoURL = user?.photoURL;

                return _buildChatTitle(
                  name: user?.displayName ?? widget.userName,
                  photoURL: photoURL,
                  isOnlineStream: ref
                      .watch(chatRepositoryProvider)
                      .getUserPresence(widget.otherUserId),
                  onTap: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => UserProfileBottomSheet(
                        userId: widget.otherUserId,
                        userName: user?.displayName ?? widget.userName,
                        photoContent: photoURL,
                        roomId: _roomId,
                        onSearchRequested: () {
                          if (mounted) setState(() => _isSearching = true);
                        },
                      ),
                    );
                  },
                );
              },
            ),
    );
  }

  Widget _buildGroupTitle() {
    return StreamBuilder<ChatRoom?>(
      stream: _roomId == null
          ? const Stream.empty()
          : ref.watch(chatRepositoryProvider).watchChatData(_roomId!),
      builder: (context, snapshot) {
        final room = snapshot.data;

        if (room == null) {
          return _buildChatTitle(
            name: widget.userName,
            photoURL: null,
            isGroup: true,
            groupSubtitle: '...',
            onTap: () {},
          );
        }

        final memberCount = room.participants.length;
        final subtitle = '$memberCount عضو';

        return _buildChatTitle(
          name: room.groupName ?? widget.userName,
          photoURL: room.groupIcon,
          isGroup: true,
          groupSubtitle: subtitle,
          onTap: () {
            if (_roomId != null) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => GroupDetailsScreen(roomId: _roomId!),
                ),
              );
            }
          },
        );
      },
    );
  }

  Widget _buildChatTitle({
    required String name,
    String? photoURL,
    Stream<Map<String, dynamic>>? isOnlineStream,
    required VoidCallback onTap,
    bool isGroup = false,
    String? groupSubtitle,
  }) {
    final theme = Theme.of(context);
    ImageProvider? imageProvider;
    if (photoURL != null && photoURL.isNotEmpty) {
      if (photoURL.startsWith('http')) {
        imageProvider = NetworkImage(photoURL);
      } else {
        try {
          imageProvider = MemoryImage(base64Decode(photoURL));
        } catch (_) {}
      }
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Row(
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: theme.colorScheme.primary.withValues(
                    alpha: 0.12,
                  ),
                  backgroundImage: imageProvider,
                  onBackgroundImageError: imageProvider != null
                      ? (_, _) {}
                      : null,
                  child: imageProvider == null
                      ? (isGroup
                            ? Icon(
                                Icons.groups_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              )
                            : Text(
                                name.isNotEmpty ? name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ))
                      : null,
                ),
                if (!isGroup && isOnlineStream != null)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: StreamBuilder<Map<String, dynamic>>(
                      stream: isOnlineStream,
                      builder: (context, snapshot) {
                        final data = snapshot.data;
                        final isOnline = data?['state'] == 'online';
                        if (!isOnline) return const SizedBox.shrink();
                        return Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: theme.scaffoldBackgroundColor,
                              width: 2,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!isGroup) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 13,
                          color: const Color(0xFF10B981).withValues(
                            alpha: 0.85,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1),
                  StreamBuilder<List<String>>(
                    stream: ref
                        .watch(chatRepositoryProvider)
                        .getTypingUsers(_roomId ?? widget.otherUserId),
                    builder: (context, typingSnapshot) {
                      final typingUsers = typingSnapshot.data ?? [];
                      final isTyping = isGroup
                          ? typingUsers.isNotEmpty
                          : typingUsers.contains(widget.otherUserId);

                      if (isTyping) {
                        return Text(
                          isGroup && typingUsers.length > 1
                              ? '${typingUsers.length} يكتبون الآن...'
                              : 'يكتب الآن...',
                          style: TextStyle(
                            color: theme.colorScheme.primary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      }

                      if (!isGroup && isOnlineStream != null) {
                        return StreamBuilder<Map<String, dynamic>>(
                          stream: isOnlineStream,
                          builder: (context, snapshot) {
                            final data = snapshot.data;
                            final state = data?['state'];
                            final lastChanged = data?['last_changed'];

                            if (state == 'online') {
                              return const Text(
                                'متصل الآن',
                                style: TextStyle(
                                  color: Color(0xFF10B981),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              );
                            } else if (lastChanged is int) {
                              final date = DateTime.fromMillisecondsSinceEpoch(
                                lastChanged,
                              );
                              return Text(
                                'آخر ظهور ${_formatLastSeen(date)}',
                                style: TextStyle(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontSize: 11.5,
                                ),
                              );
                            }
                            return Text(
                              'مشفرة طرفياً • اضغط للتفاصيل',
                              style: TextStyle(
                                color: theme.colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.78),
                                fontSize: 11,
                              ),
                            );
                          },
                        );
                      }

                      if (isGroup) {
                        return Text(
                          groupSubtitle != null
                              ? '$groupSubtitle • انقر للتفاصيل'
                              : 'انقر للتفاصيل',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        );
                      }

                      return const SizedBox.shrink();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatLastSeen(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) {
      return 'الآن';
    } else if (diff.inMinutes < 60) {
      return 'منذ ${diff.inMinutes} د';
    } else if (diff.inHours < 24) {
      return 'منذ ${diff.inHours} س';
    } else if (diff.inDays < 7) {
      return 'منذ ${diff.inDays} يوم';
    } else if (diff.inDays < 30) {
      return 'منذ أسبوع';
    } else {
      return 'منذ وقت طويل';
    }
  }

  Widget _buildInputArea() {
    return StreamBuilder<List<ChatRoom>>(
      stream: ref.watch(chatRepositoryProvider).getUserChats(),
      builder: (context, snapshot) {
        bool canPost = true;

        if (widget.isGroup && _roomId != null && snapshot.hasData) {
          try {
            final room = snapshot.data!.firstWhere((r) => r.id == _roomId);
            final myId = FirebaseAuth.instance.currentUser?.uid;
            final bool isCreator = myId != null && room.id.endsWith('_$myId');
            final bool isAdmin =
                (room.admins?.contains(myId) ?? false) || isCreator;
            canPost = !room.onlyAdminsCanPost || isAdmin;
          } catch (_) {}
        }

        if (!canPost) {
          return Container(
            padding: const EdgeInsets.all(16),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Text(
              '🔒 الإرسال متاح للمشرفين فقط',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        }

        final myId = FirebaseAuth.instance.currentUser?.uid;
        final bool isMuted =
            _roomId != null &&
            myId != null &&
            (ref
                    .watch(chatMuteProvider((userId: myId, roomId: _roomId!)))
                    .value ??
                ref.read(localStorageServiceProvider).isMuted(myId, _roomId!));

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isMuted)
              Container(
                width: double.infinity,
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                padding: const EdgeInsets.symmetric(
                  vertical: 4,
                  horizontal: 16,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.notifications_off_outlined,
                      size: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'الإشعارات مكتومة لهذه المحادثة',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            _buildInputTextField(),
          ],
        );
      },
    );
  }

  Widget _buildInputTextField() {
    final maxChatWidth = ResponsiveUtils.maxChatContentWidth(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Align(
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxChatWidth),
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF161E29)
                : theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.3 : 0.55,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.05),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: _isRecording
                ? _buildVoiceRecordingBar(theme)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_replyMessage != null) _buildReplyPreview(),
                      if (_editingMessageId != null) _buildEditingPreview(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            onPressed: _showAttachmentMenu,
                            tooltip: 'إرفاق ملف أو صورة',
                            style: IconButton.styleFrom(
                              backgroundColor: theme
                                  .colorScheme
                                  .surfaceContainerHighest
                                  .withValues(alpha: 0.6),
                              minimumSize: const Size(42, 42),
                              padding: EdgeInsets.zero,
                            ),
                            icon: Icon(
                              Icons.add_rounded,
                              color: theme.colorScheme.primary,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 42),
                              child: Center(
                                child: TextField(
                                  controller: _msgController,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    height: 1.35,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'اكتب رسالة مشفرة...',
                                    hintStyle: TextStyle(
                                      color: theme.colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.75),
                                      fontSize: 14.5,
                                    ),
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 10,
                                    ),
                                    isDense: true,
                                  ),
                                  minLines: 1,
                                  maxLines: 5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _msgController,
                            builder: (context, value, child) {
                              final isTextEmpty = value.text.trim().isEmpty;
                              return GestureDetector(
                                onTap: isTextEmpty
                                    ? _startRecording
                                    : _sendMessage,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: isTextEmpty
                                        ? theme
                                              .colorScheme
                                              .surfaceContainerHighest
                                              .withValues(alpha: 0.7)
                                        : theme.colorScheme.primary,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isTextEmpty
                                        ? Icons.mic_none_rounded
                                        : (_editingMessageId != null
                                              ? Icons.check_rounded
                                              : Icons.send_rounded),
                                    color: isTextEmpty
                                        ? theme.colorScheme.onSurface
                                        : theme.colorScheme.onPrimary,
                                    size: 20,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildVoiceRecordingBar(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: theme.colorScheme.error,
              shape: BoxShape.circle,
            ),
          )
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .fade(begin: 0.3, end: 1.0, duration: 550.ms),
          const SizedBox(width: 10),
          Text(
            _formatDuration(_recordingDuration),
            style: TextStyle(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 15,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'جاري تسجيل رسالة صوتية...',
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: () => _stopRecording(send: false),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text(
              'إلغاء',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: () => _stopRecording(send: true),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.send_rounded,
                color: theme.colorScheme.onPrimary,
                size: 19,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReplyPreview() {
    final theme = Theme.of(context);
    final msg = _replyMessage;
    String previewText = msg?.text ?? '';
    if (msg != null && previewText.trim().isEmpty) {
      if (msg.type == 'image') {
        previewText = '📷 صورة';
      } else if (msg.type == 'audio' || msg.type == 'voice') {
        previewText = '🎤 رسالة صوتية';
      } else if (msg.type == 'file') {
        previewText = '📎 ${msg.fileName ?? "ملف مرفق"}';
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      margin: const EdgeInsets.only(bottom: 6, left: 4, right: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
        border: Border(
          right: BorderSide(color: theme.colorScheme.primary, width: 3.5),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.reply_rounded,
            size: 16,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'الرد على رسالة',
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _cancelReply,
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditingPreview() {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      margin: const EdgeInsets.only(bottom: 6, left: 4, right: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border(
          right: BorderSide(color: theme.colorScheme.secondary, width: 3.5),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.edit_outlined,
            size: 16,
            color: theme.colorScheme.secondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'تعديل الرسالة الحالية',
              style: TextStyle(
                color: theme.colorScheme.secondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            onPressed: _cancelEdit,
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(
    Message msg,
    bool isMe,
    bool isFirst,
    bool isLast,
  ) {
    if (msg.isSystemMessage || msg.type == 'system') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            msg.text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    final bubble = MessageBubble(
      message: msg,
      isMe: isMe,
      isGroup: widget.isGroup,
      isFirstInGroup: isFirst,
      isLastInGroup: isLast,
      onSwipeReply: () => _onReply(msg),
      onLongPress: (details) =>
          _showMessageOptions(context, msg, details.globalPosition),
      onImageTap: (url) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FullScreenImageScreen(
              imageUrl: url,
              heroTag: 'msg_img_${msg.id}',
            ),
          ),
        );
      },
      onAudioSeek: (position) async {
        if (_playingAudioId == msg.id) {
          await _audioPlayer.seek(position);
        }
      },
      onAudioPlay: (url, msgId) async {
        if (_playingAudioId == msgId) {
          await _audioPlayer.pause();
          setState(() => _playingAudioId = null);
        } else {
          await _audioPlayer.stop();
          setState(() => _playingAudioId = msgId);

          if (!url.startsWith('/') &&
              !url.contains('\\') &&
              !url.startsWith('http')) {
            try {
              final bytes = base64Decode(url);
              final temp = await getTemporaryDirectory();
              final file = File('${temp.path}/temp_audio_$msgId.m4a');
              await file.writeAsBytes(bytes);
              await _audioPlayer.play(DeviceFileSource(file.path));
            } catch (e) {
              debugPrint('Audio play error: $e');
            }
          } else {
            await _audioPlayer.play(
              DeviceFileSource(url.replaceFirst('file://', '')),
            );
          }
        }
      },
      isAudioPlaying: _playingAudioId == msg.id,
      audioPosition: _currentPosition,
      audioDuration: _totalDuration,
      onRequestResync: (message) {
        if (_roomId != null) {
          ref
              .read(chatRepositoryProvider)
              .requestFileResync(_roomId!, message.id);
        }
      },
    );

    if (widget.isGroup && !isMe && isFirst) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 2),
            child: MessageSenderName(senderId: msg.senderId),
          ),
          bubble,
        ],
      );
    }

    return bubble;
  }

  void _showMessageOptions(
    BuildContext context,
    Message msg,
    Offset tapPosition,
  ) {
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;
    final isMe = msg.senderId == currentUserId;

    // Strict separation of logic: Groups vs Private
    if (widget.isGroup) {
      _showGroupMessageOptions(context, msg, tapPosition, isMe);
    } else {
      _showPrivateMessageOptions(context, msg, tapPosition, isMe);
    }
  }

  void _showGroupMessageOptions(
    BuildContext context,
    Message msg,
    Offset tapPosition,
    bool isMe,
  ) {
    final isAdmin =
        _roomId != null && ref.read(chatRepositoryProvider).amIAdmin(_roomId!);
    final canDeleteForEveryone = isMe || isAdmin;
    final audioOrFileUrl = msg.audioUrl ?? msg.fileUrl;

    MessageContextMenu.show(
      context,
      message: msg,
      isMe: isMe,
      tapPosition: tapPosition,
      onReaction: (emoji) => _onReaction(msg, emoji),
      onReply: () => _onReply(msg),
      onDeleteForMe: () => _confirmDelete(msg.id),
      onDeleteForEveryone: canDeleteForEveryone
          ? () => _confirmDeleteForEveryone(msg.id)
          : null,
      onSave:
          (msg.type == 'image' && msg.imageUrl != null) ||
              ((msg.type == 'file' ||
                      msg.type == 'audio' ||
                      msg.type == 'voice') &&
                  audioOrFileUrl != null)
          ? () {
              if (msg.type == 'image' && msg.imageUrl != null) {
                _saveImage(msg.imageUrl!);
              } else if (audioOrFileUrl != null) {
                _saveDocument(
                  audioOrFileUrl,
                  msg.fileName ??
                      (msg.type == 'audio' || msg.type == 'voice'
                          ? 'voice_${msg.id}.m4a'
                          : 'ملف'),
                );
              }
            }
          : null,
      onEdit: () => _onEdit(msg),
      onTestDeleteLocal: (msg.type == 'image' || msg.type == 'file')
          ? () async {
              final path = msg.type == 'image' ? msg.imageUrl : msg.fileUrl;
              if (path != null && !path.startsWith('http')) {
                try {
                  final file = File(path.replaceFirst('file://', ''));
                  if (file.existsSync()) {
                    file.deleteSync();
                    if (mounted) {
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'تمت إزالة النسخة المحلية من الجهاز. يمكنك الضغط على البطاقة لاستعادتها.',
                          ),
                        ),
                      );
                    }
                  }
                } catch (e) {
                  debugPrint('Error deleting local file: $e');
                }
              }
            }
          : null,
    );
  }

  void _showPrivateMessageOptions(
    BuildContext context,
    Message msg,
    Offset tapPosition,
    bool isMe,
  ) {
    final canDeleteForEveryone = isMe;
    final audioOrFileUrl = msg.audioUrl ?? msg.fileUrl;

    MessageContextMenu.show(
      context,
      message: msg,
      isMe: isMe,
      tapPosition: tapPosition,
      onReaction: (emoji) => _onReaction(msg, emoji),
      onReply: () => _onReply(msg),
      onDeleteForMe: () => _confirmDelete(msg.id),
      onDeleteForEveryone: canDeleteForEveryone
          ? () => _confirmDeleteForEveryone(msg.id)
          : null,
      onSave:
          (msg.type == 'image' && msg.imageUrl != null) ||
              ((msg.type == 'file' ||
                      msg.type == 'audio' ||
                      msg.type == 'voice') &&
                  audioOrFileUrl != null)
          ? () {
              if (msg.type == 'image' && msg.imageUrl != null) {
                _saveImage(msg.imageUrl!);
              } else if (audioOrFileUrl != null) {
                _saveDocument(
                  audioOrFileUrl,
                  msg.fileName ??
                      (msg.type == 'audio' || msg.type == 'voice'
                          ? 'voice_${msg.id}.m4a'
                          : 'ملف'),
                );
              }
            }
          : null,
      onEdit: () => _onEdit(msg),
      onTestDeleteLocal: (msg.type == 'image' || msg.type == 'file')
          ? () async {
              final path = msg.type == 'image' ? msg.imageUrl : msg.fileUrl;
              if (path != null && !path.startsWith('http')) {
                try {
                  final file = File(path.replaceFirst('file://', ''));
                  if (file.existsSync()) {
                    file.deleteSync();
                    if (mounted) {
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'تمت إزالة النسخة المحلية من الجهاز. يمكنك الضغط على البطاقة لاستعادتها.',
                          ),
                        ),
                      );
                    }
                  }
                } catch (e) {
                  debugPrint('Error deleting local file: $e');
                }
              }
            }
          : null,
    );
  }

  void _showReadInfo(Message msg) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Column(
          children: [
            AppBar(
              title: const Text('معلومات الرسالة'),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
              backgroundColor: Colors.transparent,
              elevation: 0,
            ),
            Expanded(
              child: FutureBuilder<List<String>>(
                future: ref
                    .read(chatRepositoryProvider)
                    .getMessageReadBy(_roomId!, msg.id),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final ids = snapshot.data!;
                  if (ids.isEmpty) {
                    return Center(
                      child: Text(
                        'لم يشاهدها أحد بعد',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    itemCount: ids.length,
                    itemBuilder: (context, index) {
                      return _ReadByItem(userId: ids[index]);
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  void _onReaction(Message msg, String emoji) {
    if (_roomId != null) {
      ref.read(chatRepositoryProvider).sendReaction(_roomId!, msg.id, emoji);
    }
  }

  void _confirmDeleteForEveryone(String messageId) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 48,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 16),
              const Text(
                'حذف لدى الجميع',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'سيتم حذف الرسالة نهائياً لدى كل الأطراف. هل أنت متأكد؟',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('إلغاء'),
                    ),
                  ),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        if (_roomId != null) {
                          ref
                              .read(chatRepositoryProvider)
                              .deleteMessage(_roomId!, messageId);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('تأكيد الحذف'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmDelete(String messageId) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.delete_outline,
                size: 48,
                color: Theme.of(context).iconTheme.color,
              ),
              const SizedBox(height: 16),
              const Text(
                'حذف الرسالة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'سيتم حذف هذه الرسالة من عندك فقط.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('إلغاء'),
                    ),
                  ),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        if (_roomId != null) {
                          ref
                              .read(chatRepositoryProvider)
                              .deleteMessageLocally(_roomId!, messageId);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('حذف'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveImage(String url) async {
    try {
      // Check/Request Permission first
      bool hasAccess = await Gal.hasAccess();
      if (!hasAccess) {
        hasAccess = await Gal.requestAccess();
      }

      if (!hasAccess) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('يجب منح صلاحية الوصول للصور للحفظ')),
          );
        }
        return;
      }

      if (url.startsWith('http')) {
        // Handle URL download if needed, but for now mostly Base64
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Saving HTTP images not currently supported directly',
              ),
            ),
          );
        }
        return;
      }

      if (url.startsWith('/')) {
        await Gal.putImage(url);
      } else {
        // Base64 -> Temp File (Robustness)
        final bytes = base64Decode(url);
        final tempDir = await getTemporaryDirectory();
        final tempEntry = File(
          '${tempDir.path}/${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
        await tempEntry.writeAsBytes(bytes);
        await Gal.putImage(tempEntry.path);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ الصورة في الاستوديو ✅')),
        );
      }
    } catch (e) {
      debugPrint('Save Error: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('فشل الحفظ: $e')));
      }
    }
  }

  Future<void> _saveDocument(String url, String fileName) async {
    try {
      final cleanPath = url.replaceFirst('file://', '');
      final file = File(cleanPath);

      if (!file.existsSync()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('الملف غير موجود في ذاكرة الهاتف المحلية'),
            ),
          );
        }
        return;
      }

      final ext = fileName.split('.').last.toLowerCase();
      final isMedia = [
        'jpg',
        'jpeg',
        'png',
        'webp',
        'mp4',
        'mov',
        'avi',
      ].contains(ext);

      if (isMedia) {
        // Save media to Gallery
        final hasAccess = await Gal.requestAccess();
        if (hasAccess) {
          if (['mp4', 'mov', 'avi'].contains(ext)) {
            await Gal.putVideo(file.path);
          } else {
            await Gal.putImage(file.path);
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تم حفظ الوسائط في المعرض (Gallery) بنجاح'),
              ),
            );
          }
          return;
        }
      } else if (Platform.isAndroid) {
        // Save generic files to Downloads/Nisaba on Android
        final downloadDir = Directory('/storage/emulated/0/Download/Nisaba');
        if (!downloadDir.existsSync()) {
          downloadDir.createSync(recursive: true);
        }
        final newFile = File('${downloadDir.path}/$fileName');
        await file.copy(newFile.path);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'تم الحفظ بنجاح في مجلد التنزيلات:\nDownloads/Nisaba/$fileName',
              ),
            ),
          );
        }
        return;
      }

      // Fallback: Share sheet (allows "Save to Files" on iOS, or sharing to other apps)
      if (mounted) {
        await Share.shareXFiles([XFile(file.path)], text: fileName);
      }
    } catch (e) {
      debugPrint('Error saving file directly: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('فشل الحفظ: $e')));
      }
    }
  }

  // Helpers
  String _formatDuration(Duration d) {
    if (d == Duration.zero) return "0:00";
    String twoDigits(int n) => n.toString().padLeft(2, "0");
    String twoDigitSeconds = twoDigits(d.inSeconds.remainder(60));
    return "${d.inMinutes}:$twoDigitSeconds";
  }

  bool _isSameDay(DateTime d1, DateTime d2) {
    return d1.year == d2.year && d1.month == d2.month && d1.day == d2.day;
  }

  Widget _buildDateHeader(DateTime date) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    String text;
    if (_isSameDay(date, now)) {
      text = 'اليوم';
    } else if (_isSameDay(date, now.subtract(const Duration(days: 1)))) {
      text = 'أمس';
    } else {
      text =
          "${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}";
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14.0),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadByItem extends ConsumerWidget {
  final String userId;
  const _ReadByItem({required this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(userProfileProvider(userId));
    return userAsync.when(
      data: (user) {
        final photoURL = user?.photoURL;
        ImageProvider? imageProvider;
        if (photoURL != null && photoURL.isNotEmpty) {
          if (photoURL.startsWith('http')) {
            imageProvider = NetworkImage(photoURL);
          } else {
            try {
              imageProvider = MemoryImage(base64Decode(photoURL));
            } catch (_) {}
          }
        }

        final displayName = user?.displayName ?? '?';
        final initial = displayName.isNotEmpty ? displayName[0] : '?';

        return ListTile(
          leading: CircleAvatar(
            backgroundImage: imageProvider,
            child: imageProvider == null ? Text(initial) : null,
          ),
          title: Text(user?.displayName ?? 'مجهول'),
          subtitle: user?.username != null ? Text('@${user!.username}') : null,
        );
      },
      loading: () =>
          const ListTile(leading: CircleAvatar(), title: Text('...')),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

// Optimized Widget for Sender Name (Prevents rebuilding the whole bubble)
class MessageSenderName extends ConsumerWidget {
  final String senderId;
  const MessageSenderName({super.key, required this.senderId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(userProfileProvider(senderId));

    return userAsync.when(
      data: (user) {
        final color =
            Colors.primaries[senderId.hashCode % Colors.primaries.length];
        final displayName = user?.displayName ?? 'مجهول';
        return Text(
          displayName.split(' ')[0],
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        );
      },
      loading: () =>
          const SizedBox(width: 20, height: 10), // Placeholder to prevent jump
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}
