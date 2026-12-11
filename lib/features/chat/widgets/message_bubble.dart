import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import '../models/message.dart';
import '../repositories/chat_repository.dart';
import 'linkable_message_text.dart';
import 'system_message_widget.dart';

class MessageBubble extends ConsumerWidget {
  final Message message;
  final bool isMe;
  final bool isGroup;
  final bool isFirstInGroup;
  final bool isLastInGroup;
  final Function(LongPressStartDetails) onLongPress;
  final VoidCallback? onSwipeReply;
  final Function(String replyToId)? onReplyTap;
  final Function(String url)? onImageTap;
  final Function(String url, String msgId)? onAudioPlay;
  final Function(Duration position)? onAudioSeek;
  final bool isAudioPlaying;
  final Duration audioPosition;
  final Duration audioDuration;
  final Function(Message)? onRequestResync;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.isGroup = false,
    required this.isFirstInGroup,
    required this.isLastInGroup,
    required this.onLongPress,
    this.onSwipeReply,
    this.onReplyTap,
    this.onImageTap,
    this.onAudioPlay,
    this.onAudioSeek,
    this.isAudioPlaying = false,
    this.audioPosition = Duration.zero,
    this.audioDuration = Duration.zero,
    this.onRequestResync,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (message.isSystemMessage) {
      if (isMe) {
        return const SystemMessageWidget(
          message: 'انضممت إلى المجموعة',
          icon: Icons.person_add,
        );
      } else {
        return _SystemMessageLoader(userId: message.senderId);
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    const double rLarge = 18.0;
    const double rSmall = 5.0;

    final BorderRadius borderRadius = BorderRadius.only(
      topLeft: Radius.circular(
        isMe ? rLarge : (isFirstInGroup ? rLarge : rSmall),
      ),
      topRight: Radius.circular(
        isMe ? (isFirstInGroup ? rLarge : rSmall) : rLarge,
      ),
      bottomLeft: Radius.circular(
        isMe ? rLarge : (isLastInGroup ? rSmall : rLarge),
      ),
      bottomRight: Radius.circular(
        isMe ? (isLastInGroup ? rSmall : rLarge) : rLarge,
      ),
    );

    final decoration = _getBubbleDecoration(context, borderRadius, isDark);
    final hasReactions =
        message.reactions != null && message.reactions!.isNotEmpty;

    Widget bubbleCore = Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment:
            isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment:
                isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              if (!isMe && isGroup && isFirstInGroup) ...[
                _UserAvatar(userId: message.senderId, size: 28),
                const SizedBox(width: 8),
              ] else if (!isMe && isGroup) ...[
                const SizedBox(width: 36),
              ],
              GestureDetector(
                onLongPressStart: onLongPress,
                child: Container(
                  margin: EdgeInsets.only(
                    top: isFirstInGroup ? 3 : 1.5,
                    bottom: hasReactions ? 12 : (isLastInGroup ? 3 : 1.5),
                  ),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.77,
                  ),
                  decoration: decoration,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          message.type == 'image' ? 4.0 : 6.0,
                          message.type == 'image' ? 4.0 : 5.0,
                          message.type == 'image' ? 4.0 : 6.0,
                          4.0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (message.replyToId != null)
                              _buildReplyPreview(context),
                            if (message.type == 'image')
                              _buildImage(context, ref)
                            else if (message.type == 'audio' ||
                                message.type == 'voice')
                              _buildAudio(context)
                            else if (message.type == 'file' ||
                                message.fileUrl != null)
                              _buildFile(context, ref)
                            else
                              _buildText(context),
                            _buildFooter(context),
                          ],
                        ),
                      ),
                      if (hasReactions)
                        Positioned(
                          bottom: -11,
                          right: isMe ? null : 8,
                          left: isMe ? 8 : null,
                          child: _buildReactionBadge(context),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (isMe && isLastInGroup && isGroup && message.readBy.isNotEmpty)
            _buildReadReceipts(context, ref),
        ],
      ),
    );

    if (onSwipeReply != null) {
      return _SwipeToReplyWrapper(
        onSwipeReply: onSwipeReply!,
        isMe: isMe,
        child: bubbleCore,
      );
    }

    return bubbleCore;
  }

  BoxDecoration _getBubbleDecoration(
    BuildContext context,
    BorderRadius borderRadius,
    bool isDark,
  ) {
    final theme = Theme.of(context);
    if (isMe) {
      return BoxDecoration(
        color: theme.colorScheme.primary,
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withValues(
              alpha: isDark ? 0.18 : 0.14,
            ),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      );
    } else {
      return BoxDecoration(
        color: isDark
            ? const Color(0xFF1B2430)
            : theme.colorScheme.surfaceContainerLow,
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.12 : 0.04),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.25 : 0.45,
          ),
          width: 0.8,
        ),
      );
    }
  }

  Widget _buildReadReceipts(BuildContext context, WidgetRef ref) {
    final readers = message.readBy.toSet().toList();
    if (readers.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 2, right: 4),
      child: SizedBox(
        height: 16,
        child: Stack(
          alignment: Alignment.centerRight,
          children: [
            for (int i = 0; i < readers.length && i < 5; i++)
              Positioned(
                right: i * 12.0,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context).colorScheme.surface,
                      width: 1,
                    ),
                  ),
                  child: _UserAvatar(userId: readers[i], size: 14),
                ),
              ),
            if (readers.length > 5)
              Positioned(
                right: 5 * 12.0,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '+',
                      style: TextStyle(
                        fontSize: 8,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplyPreview(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final myUid = FirebaseAuth.instance.currentUser?.uid;

    final snapshot = message.replySnapshot;
    final replySenderId = snapshot?['senderId']?.toString();
    final replyType = snapshot?['type']?.toString() ?? 'text';
    final rawReplyText = snapshot?['text']?.toString().trim() ?? '';

    String senderLabel = 'رد على رسالة';
    if (replySenderId != null && replySenderId.isNotEmpty) {
      senderLabel = (myUid != null && replySenderId == myUid)
          ? 'أنت'
          : 'الطرف الآخر';
    }

    String snippetText;
    IconData? snippetIcon;
    if (replyType == 'image') {
      snippetText = 'صورة';
      snippetIcon = Icons.photo_outlined;
    } else if (replyType == 'audio' || replyType == 'voice') {
      snippetText = 'رسالة صوتية';
      snippetIcon = Icons.mic_none_rounded;
    } else if (replyType == 'file') {
      snippetText = rawReplyText.isNotEmpty ? rawReplyText : 'ملف مرفق';
      snippetIcon = Icons.attach_file_rounded;
    } else {
      snippetText = rawReplyText.isNotEmpty ? rawReplyText : 'رسالة سابقة';
    }

    final accentColor = isMe
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.primary;
    final bodyColor = isMe
        ? theme.colorScheme.onPrimary.withValues(alpha: 0.85)
        : theme.colorScheme.onSurfaceVariant;

    return GestureDetector(
      onTap: message.replyToId != null && onReplyTap != null
          ? () => onReplyTap!(message.replyToId!)
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        margin: const EdgeInsets.only(bottom: 5, left: 2, right: 2, top: 2),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.black.withValues(alpha: 0.14)
              : theme.colorScheme.primary.withValues(
                  alpha: isDark ? 0.12 : 0.07,
                ),
          borderRadius: BorderRadius.circular(10),
          border: Border(
            right: BorderSide(
              color: accentColor.withValues(alpha: 0.9),
              width: 3,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.reply_rounded,
                  size: 12,
                  color: accentColor.withValues(alpha: 0.9),
                ),
                const SizedBox(width: 4),
                Text(
                  senderLabel,
                  style: TextStyle(
                    fontSize: 11,
                    color: accentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (snippetIcon != null) ...[
                  Icon(snippetIcon, size: 13, color: bodyColor),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    snippetText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: bodyColor,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildText(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: LinkableMessageText(
        text: message.text,
        style: TextStyle(
          fontSize: 15.2,
          height: 1.38,
          color: isMe
              ? Theme.of(context).colorScheme.onPrimary
              : Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _buildImage(BuildContext context, WidgetRef ref) {
    final isTransferring =
        message.status == MessageStatus.sending ||
        message.status == MessageStatus.receiving;

    final theme = Theme.of(context);
    final rawUrl = (message.imageUrl ?? message.fileUrl)?.trim() ?? '';
    final isInlineBase64 =
        rawUrl.length > 100 &&
        !rawUrl.contains('/') &&
        !rawUrl.contains('\\') &&
        !rawUrl.startsWith('http');
    final file = rawUrl.isNotEmpty && !isInlineBase64
        ? File(rawUrl.replaceFirst('file://', ''))
        : null;
    final isMissing =
        !isInlineBase64 &&
        (file == null || !file.existsSync()) &&
        !isTransferring &&
        message.status != MessageStatus.failed;

    if (message.status == MessageStatus.permanently_lost) {
      return Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.5,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_rounded, color: Colors.red, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'الصورة محذوفة من الطرفين ولا يمكن استردادها.',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (isMissing) {
      return _MissingFileCard(
        message: message,
        title: 'صورة',
        icon: Icons.image_not_supported_rounded,
        onRequestResync: onRequestResync,
      );
    }

    return GestureDetector(
      onTap: () => onImageTap?.call(message.imageUrl ?? ''),
      child: Hero(
        tag: 'msg_img_${message.id}',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            alignment: Alignment.center,
            children: [
              _getImageWidget(context, message.imageUrl),
              if (isTransferring) _buildUploadOverlay(context, ref),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUploadOverlay(BuildContext context, WidgetRef ref) {
    final uploadStateAsync = ref.watch(uploadProgressProvider(message.id));

    return uploadStateAsync.when(
      data: (progress) {
        final pct = (progress.progress * 100).toInt();
        final isCancelled = progress.status.name == 'cancelled';
        final isFailed = progress.status.name == 'failed';
        final isCompressing = progress.status.name == 'compressing';

        if (progress.status.name == 'sent') return const SizedBox.shrink();

        return Container(
          color: Colors.black.withValues(alpha: 0.5),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isCancelled || isFailed)
                  const Icon(Icons.error_outline, color: Colors.white, size: 40)
                else
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: progress.progress > 0 ? progress.progress : null,
                        color: Colors.white,
                      ),
                      if (isCompressing)
                        const Icon(
                          Icons.compress,
                          color: Colors.white,
                          size: 20,
                        )
                      else
                        IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: Colors.white,
                            size: 20,
                          ),
                          onPressed: () {
                            ref
                                .read(chatRepositoryProvider)
                                .cancelUpload(message.id);
                          },
                        ),
                    ],
                  ),
                const SizedBox(height: 8),
                Text(
                  isCancelled
                      ? 'تم الإلغاء'
                      : isFailed
                      ? 'فشل الإرسال'
                      : isCompressing
                      ? 'جاري ضغط الصورة...'
                      : '$pct%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ).animate().fadeIn(duration: 200.ms),
          ),
        );
      },
      loading: () => Container(
        color: Colors.black.withValues(alpha: 0.5),
        child: const Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      ),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  Widget _getImageWidget(BuildContext context, String? url) {
    if (url == null || url.isEmpty) {
      return const SizedBox(
        width: 180,
        height: 140,
        child: Center(child: Icon(Icons.broken_image_outlined)),
      );
    }

    Widget image;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      image = Image.network(
        url,
        fit: BoxFit.cover,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return SizedBox(
            width: 220,
            height: 180,
            child: Center(
              child: CircularProgressIndicator(
                value: loadingProgress.expectedTotalBytes != null
                    ? loadingProgress.cumulativeBytesLoaded /
                          loadingProgress.expectedTotalBytes!
                    : null,
              ),
            ),
          );
        },
        errorBuilder: (_, __, ___) => const SizedBox(
          width: 180,
          height: 140,
          child: Center(child: Icon(Icons.broken_image_outlined)),
        ),
      );
    } else {
      final cleanPath = url.replaceFirst('file://', '');
      final file = File(cleanPath);

      if (file.existsSync()) {
        try {
          image = Image.file(
            file,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              return const SizedBox(
                width: 180,
                height: 140,
                child: Center(child: Icon(Icons.broken_image_outlined)),
              );
            },
          );
        } catch (e) {
          return _tryBase64Image(context, url);
        }
      } else {
        return _tryBase64Image(context, url);
      }
    }

    return Container(
      constraints: const BoxConstraints(maxWidth: 270, maxHeight: 360),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: image,
    );
  }

  Widget _tryBase64Image(BuildContext context, String url) {
    try {
      if (url.length > 50 &&
          !url.contains(' ') &&
          RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(url)) {
        final bytes = base64Decode(url);
        return Container(
          constraints: const BoxConstraints(maxWidth: 270, maxHeight: 360),
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Image.memory(bytes, fit: BoxFit.cover),
        );
      }
    } catch (_) {}
    return const SizedBox(
      width: 180,
      height: 140,
      child: Center(child: Icon(Icons.broken_image_outlined)),
    );
  }

  Widget _buildAudio(BuildContext context) {
    final theme = Theme.of(context);
    final isTransferring =
        message.status == MessageStatus.sending ||
        message.status == MessageStatus.receiving;

    final rawAudioUrl = (message.audioUrl ?? message.fileUrl)?.trim() ?? '';
    final file = rawAudioUrl.isNotEmpty
        ? File(rawAudioUrl.replaceFirst('file://', ''))
        : null;
    final isMissing =
        (file == null || !file.existsSync()) &&
        !isTransferring &&
        message.status != MessageStatus.failed;

    if (message.status == MessageStatus.permanently_lost) {
      return Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.5,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.mic_off_rounded, color: Colors.red, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'المقطع الصوتي محذوف من الطرفين ولا يمكن استرداده.',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (isMissing) {
      return _MissingFileCard(
        message: message,
        title: 'مقطع صوتي',
        icon: Icons.audio_file_rounded,
        onRequestResync: onRequestResync,
      );
    }

    final effectiveTotalDuration = audioDuration.inMilliseconds > 0
        ? audioDuration
        : Duration(seconds: message.audioDuration ?? 0);

    final displayDuration = isAudioPlaying
        ? audioPosition
        : effectiveTotalDuration;

    final double progressRatio =
        (isAudioPlaying && effectiveTotalDuration.inMilliseconds > 0)
        ? (audioPosition.inMilliseconds / effectiveTotalDuration.inMilliseconds)
              .clamp(0.0, 1.0)
        : 0.0;

    final durationText = _formatDuration(displayDuration);
    const int barCount = 24;
    const wavePattern = [
      0.35, 0.55, 0.75, 0.45, 0.90, 0.65, 0.40, 0.85,
      1.00, 0.60, 0.50, 0.80, 0.95, 0.55, 0.40, 0.70,
      0.85, 0.50, 0.65, 0.90, 0.55, 0.40, 0.60, 0.35,
    ];

    return Container(
      constraints: const BoxConstraints(maxWidth: 265, minWidth: 210),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () =>
                  onAudioPlay?.call(message.audioUrl ?? '', message.id),
              borderRadius: BorderRadius.circular(22),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isMe
                      ? theme.colorScheme.onPrimary
                      : theme.colorScheme.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isAudioPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: isMe
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onPrimary,
                  size: 24,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (details) {
                        if (isAudioPlaying &&
                            onAudioSeek != null &&
                            effectiveTotalDuration.inMilliseconds > 0 &&
                            constraints.maxWidth > 0) {
                          final ratio =
                              (details.localPosition.dx / constraints.maxWidth)
                                  .clamp(0.0, 1.0);
                          final targetMs =
                              (effectiveTotalDuration.inMilliseconds * ratio)
                                  .round();
                          onAudioSeek!(Duration(milliseconds: targetMs));
                        } else {
                          onAudioPlay?.call(
                            message.audioUrl ?? '',
                            message.id,
                          );
                        }
                      },
                      child: SizedBox(
                        height: 24,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: List.generate(barCount, (index) {
                            final barFactor =
                                wavePattern[index % wavePattern.length];
                            final barProgress = index / barCount;
                            final isPlayed =
                                isAudioPlaying && barProgress <= progressRatio;

                            final activeColor = isMe
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.primary;
                            final inactiveColor = isMe
                                ? theme.colorScheme.onPrimary.withValues(
                                    alpha: 0.38,
                                  )
                                : theme.colorScheme.primary.withValues(
                                    alpha: 0.30,
                                  );

                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: 3,
                              height: 6.0 + (barFactor * 16.0),
                              decoration: BoxDecoration(
                                color: isPlayed ? activeColor : inactiveColor,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            );
                          }),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.mic_rounded,
                      size: 12,
                      color: isMe
                          ? theme.colorScheme.onPrimary.withValues(alpha: 0.75)
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      durationText,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isMe
                            ? theme.colorScheme.onPrimary.withValues(
                                alpha: 0.85,
                              )
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);
    final metaColor = isMe
        ? theme.colorScheme.onPrimary.withValues(alpha: 0.78)
        : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8);

    return Padding(
      padding: const EdgeInsets.only(left: 6, right: 6, bottom: 1, top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (message.isEdited)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 4),
              child: Text(
                'معدّلة',
                style: TextStyle(
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                  color: metaColor,
                ),
              ),
            ),
          Text(
            "${message.timestamp.hour.toString().padLeft(2, '0')}:${message.timestamp.minute.toString().padLeft(2, '0')}",
            style: TextStyle(
              fontSize: 10.5,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: metaColor,
            ),
          ),
          if (isMe) ...[const SizedBox(width: 4), _buildStatusIcon(context)],
        ],
      ),
    );
  }

  Widget _buildStatusIcon(BuildContext context) {
    IconData icon;
    Color color;

    final theme = Theme.of(context);
    final onPrimaryMuted = theme.colorScheme.onPrimary.withValues(alpha: 0.72);
    const readHighlightColor = Color(0xFF90F4FF);

    switch (message.status) {
      case MessageStatus.sending:
        icon = Icons.schedule_rounded;
        color = onPrimaryMuted;
        break;
      case MessageStatus.failed:
        icon = Icons.error_outline_rounded;
        color = const Color(0xFFFFB4AB);
        break;
      case MessageStatus.sent:
        icon = Icons.check_rounded;
        color = onPrimaryMuted;
        break;
      case MessageStatus.delivered:
        icon = Icons.done_all_rounded;
        color = onPrimaryMuted;
        break;
      case MessageStatus.read:
        icon = Icons.done_all_rounded;
        color = readHighlightColor;
        break;
      case MessageStatus.receiving:
        icon = Icons.downloading_rounded;
        color = theme.colorScheme.onPrimary;
        break;
      case MessageStatus.requesting_resync:
        icon = Icons.sync_rounded;
        color = onPrimaryMuted;
        break;
      case MessageStatus.permanently_lost:
        icon = Icons.warning_amber_rounded;
        color = const Color(0xFFFFB4AB);
        break;
    }

    if (message.isRead) {
      icon = Icons.done_all_rounded;
      color = readHighlightColor;
    }

    return Icon(icon, size: 14, color: color);
  }

  Widget _buildReactionBadge(BuildContext context) {
    final reactions = message.reactions;
    if (reactions == null || reactions.isEmpty) {
      return const SizedBox.shrink();
    }

    final counts = <String, int>{};
    for (final emoji in reactions.values) {
      counts[emoji] = (counts[emoji] ?? 0) + 1;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant.withValues(
            alpha: 0.5,
          ),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: counts.entries.map((entry) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.5),
            child: Text(
              entry.value > 1 ? '${entry.key} ${entry.value}' : entry.key,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  String _formatDuration(Duration d) {
    if (d == Duration.zero) return "0:00";
    String twoDigits(int n) => n.toString().padLeft(2, "0");
    String twoDigitSeconds = twoDigits(d.inSeconds.remainder(60));
    return "${d.inMinutes}:$twoDigitSeconds";
  }

  IconData _getFileIcon(String? fileName, String? type) {
    final ext = fileName?.split('.').last.toLowerCase() ?? '';
    if (['pdf'].contains(ext)) return Icons.picture_as_pdf_rounded;
    if (['doc', 'docx', 'txt', 'rtf'].contains(ext)) {
      return Icons.description_rounded;
    }
    if (['zip', 'rar', '7z', 'tar', 'gz'].contains(ext)) {
      return Icons.folder_zip_rounded;
    }
    if (['mp3', 'wav', 'm4a', 'aac', 'ogg'].contains(ext)) {
      return Icons.audio_file_rounded;
    }
    if (['mp4', 'mkv', 'avi', 'mov'].contains(ext)) {
      return Icons.video_file_rounded;
    }
    if (['jpg', 'jpeg', 'png', 'gif', 'webp'].contains(ext)) {
      return Icons.image_rounded;
    }
    if (['apk'].contains(ext)) return Icons.android_rounded;
    return Icons.insert_drive_file_rounded;
  }

  Future<void> _handleFileTap(BuildContext context, Message message) async {
    final url = message.fileUrl;
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'جاري نقل/تحميل الملف... يرجى الانتظار حتى اكتمال النقل',
          ),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final cleanPath = url.replaceFirst('file://', '');
    final file = File(cleanPath);

    if (!file.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الملف غير موجود في ذاكرة الهاتف المحلية'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    try {
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) {
        if (context.mounted) {
          await Share.shareXFiles([
            XFile(file.path),
          ], text: message.fileName ?? 'ملف');
        }
      }
    } catch (e) {
      if (context.mounted) {
        await Share.shareXFiles([
          XFile(file.path),
        ], text: message.fileName ?? 'ملف');
      }
    }
  }

  Future<void> _handleFileShare(BuildContext context, Message message) async {
    final url = message.fileUrl;
    if (url == null || url.isEmpty) return;

    final cleanPath = url.replaceFirst('file://', '');
    final file = File(cleanPath);

    if (!file.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الملف غير موجود في ذاكرة الهاتف المحلية'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final fileName = message.fileName ?? file.path.split('/').last;

    if (context.mounted) {
      await Share.shareXFiles([XFile(file.path)], text: fileName);
    }
  }

  Widget _buildFile(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final uploadStateAsync = ref.watch(uploadProgressProvider(message.id));
    final double? liveProgress = uploadStateAsync.value?.progress;
    final double? progressVal = liveProgress ?? message.transferProgress;

    final bool isSending = message.status == MessageStatus.sending;
    final bool isReceiving = message.status == MessageStatus.receiving;
    final bool isTransferring =
        isSending || isReceiving || (progressVal != null && progressVal < 1.0);
    final bool isFailed = message.status == MessageStatus.failed;
    final bool isReady =
        message.fileUrl != null &&
        message.fileUrl!.isNotEmpty &&
        !isTransferring &&
        !isFailed;

    final iconData = _getFileIcon(message.fileName, message.type);

    final rawFileUrl = message.fileUrl?.trim() ?? '';
    final file = rawFileUrl.isNotEmpty
        ? File(rawFileUrl.replaceFirst('file://', ''))
        : null;
    final isMissing =
        (file == null || !file.existsSync()) && !isTransferring && !isFailed;

    if (message.status == MessageStatus.permanently_lost) {
      return Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.5,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Colors.red,
              size: 24,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'الملف محذوف من الطرفين ولا يمكن استرداده.',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (isMissing) {
      return _MissingFileCard(
        message: message,
        title: 'ملف',
        icon: Icons.insert_drive_file_rounded,
        onRequestResync: onRequestResync,
      );
    }

    return InkWell(
      onTap: () => _handleFileTap(context, message),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 270),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.black.withValues(alpha: 0.12)
              : (isDark
                    ? theme.colorScheme.surfaceContainerHighest
                    : theme.colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.55,
                      )),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isFailed
                ? Colors.red.withValues(alpha: 0.4)
                : (isReady
                      ? (isMe
                            ? theme.colorScheme.onPrimary.withValues(
                                alpha: 0.18,
                              )
                            : theme.colorScheme.primary.withValues(alpha: 0.18))
                      : Colors.transparent),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (isTransferring)
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: (progressVal != null && progressVal > 0)
                              ? progressVal
                              : null,
                          strokeWidth: 2.8,
                          backgroundColor: isMe
                              ? Colors.white24
                              : theme.colorScheme.primary.withValues(
                                  alpha: 0.2,
                                ),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isMe ? Colors.white : theme.colorScheme.primary,
                          ),
                        ),
                        Icon(
                          isSending
                              ? Icons.upload_rounded
                              : Icons.download_rounded,
                          size: 18,
                          color:
                              isMe ? Colors.white : theme.colorScheme.primary,
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: isFailed
                          ? Colors.red.withValues(alpha: 0.1)
                          : (isMe
                                ? Colors.white.withValues(alpha: 0.2)
                                : theme.colorScheme.primaryContainer),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isFailed ? Icons.error_outline : iconData,
                      color: isFailed
                          ? Colors.red
                          : (isMe ? Colors.white : theme.colorScheme.primary),
                      size: 22,
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message.fileName ?? 'ملف',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: isMe
                              ? Colors.white
                              : theme.colorScheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isTransferring
                                  ? (isSending
                                        ? 'جاري الإرسال... ${((progressVal ?? 0.0) * 100).toInt()}%'
                                        : 'جاري التحميل... ${((progressVal ?? 0.0) * 100).toInt()}%')
                                  : _formatFileSize(message.fileSize),
                              style: TextStyle(
                                fontSize: 11,
                                color: isMe
                                    ? Colors.white70
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isReady) ...[
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () => _handleFileShare(context, message),
                              child: Padding(
                                padding: const EdgeInsets.all(4.0),
                                child: Icon(
                                  Icons.share_rounded,
                                  size: 16,
                                  color: isMe
                                      ? Colors.white
                                      : theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (isFailed) ...[
              const SizedBox(height: 4),
              const Text(
                'فشل نقل الملف',
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatFileSize(int? bytes) {
    if (bytes == null || bytes <= 0) return 'ملف مرفق';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }
}

class _SwipeToReplyWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onSwipeReply;
  final bool isMe;

  const _SwipeToReplyWrapper({
    required this.child,
    required this.onSwipeReply,
    required this.isMe,
  });

  @override
  State<_SwipeToReplyWrapper> createState() => _SwipeToReplyWrapperState();
}

class _SwipeToReplyWrapperState extends State<_SwipeToReplyWrapper> {
  double _dragOffset = 0.0;
  bool _triggered = false;

  static const double _triggerThreshold = 46.0;
  static const double _maxDrag = 68.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = (_dragOffset.abs() / _triggerThreshold).clamp(0.0, 1.0);

    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        setState(() {
          final next = _dragOffset + details.delta.dx * 0.75;
          _dragOffset = next.clamp(-_maxDrag, _maxDrag);
          if (_dragOffset.abs() >= _triggerThreshold && !_triggered) {
            _triggered = true;
            HapticFeedback.lightImpact();
          } else if (_dragOffset.abs() < _triggerThreshold) {
            _triggered = false;
          }
        });
      },
      onHorizontalDragEnd: (_) {
        if (_triggered) {
          widget.onSwipeReply();
        }
        setState(() {
          _dragOffset = 0.0;
          _triggered = false;
        });
      },
      onHorizontalDragCancel: () {
        setState(() {
          _dragOffset = 0.0;
          _triggered = false;
        });
      },
      child: Stack(
        alignment: widget.isMe ? Alignment.centerRight : Alignment.centerLeft,
        children: [
          if (progress > 0.05)
            Positioned(
              right: widget.isMe ? 8 : null,
              left: widget.isMe ? null : 8,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.7 + (0.3 * progress),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 17,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: _dragOffset == 0
                ? const Duration(milliseconds: 180)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(_dragOffset, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _SystemMessageLoader extends ConsumerStatefulWidget {
  final String userId;

  const _SystemMessageLoader({required this.userId});

  @override
  ConsumerState<_SystemMessageLoader> createState() =>
      _SystemMessageLoaderState();
}

class _SystemMessageLoaderState extends ConsumerState<_SystemMessageLoader> {
  String userName = 'عضو جديد';

  @override
  void initState() {
    super.initState();
    _loadName();
  }

  void _loadName() async {
    final user = await ref
        .read(chatRepositoryProvider)
        .getUserData(widget.userId);
    if (mounted && user != null && user.displayName.isNotEmpty) {
      setState(() {
        userName = user.displayName;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SystemMessageWidget(
      message: '$userName انضم للمجموعة',
      icon: Icons.person_add,
    );
  }
}

class _UserAvatar extends ConsumerStatefulWidget {
  final String userId;
  final double size;

  const _UserAvatar({required this.userId, required this.size});

  @override
  ConsumerState<_UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends ConsumerState<_UserAvatar> {
  String? _photoUrl;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  void _loadUser() async {
    final user = await ref
        .read(chatRepositoryProvider)
        .getUserData(widget.userId);
    if (mounted && user != null) {
      setState(() {
        _photoUrl = user.photoURL;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ImageProvider? imageProvider;
    if (_photoUrl != null && _photoUrl!.isNotEmpty) {
      if (_photoUrl!.startsWith('http')) {
        imageProvider = NetworkImage(_photoUrl!);
      } else {
        try {
          imageProvider = MemoryImage(base64Decode(_photoUrl!));
        } catch (_) {}
      }
    }

    return CircleAvatar(
      radius: widget.size / 2,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      backgroundImage: imageProvider,
      onBackgroundImageError: imageProvider != null
          ? (exception, stackTrace) {}
          : null,
      child: imageProvider == null
          ? Icon(
              Icons.person,
              size: widget.size * 0.6,
              color: Theme.of(context).colorScheme.onSurface,
            )
          : null,
    );
  }
}

class _MissingFileCard extends StatelessWidget {
  final Message message;
  final String title;
  final IconData icon;
  final Function(Message)? onRequestResync;

  const _MissingFileCard({
    required this.message,
    required this.title,
    required this.icon,
    this.onRequestResync,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRequesting = message.status == MessageStatus.requesting_resync;

    return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onRequestResync == null
                ? null
                : () => onRequestResync!(message),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isRequesting
                      ? theme.colorScheme.primary.withValues(alpha: 0.5)
                      : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    theme.colorScheme.primaryContainer,
                                    theme.colorScheme.primaryContainer
                                        .withValues(alpha: 0.7),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: isRequesting
                                  ? Icon(
                                          Icons.cloud_sync_rounded,
                                          color: theme
                                              .colorScheme
                                              .onPrimaryContainer,
                                          size: 24,
                                        )
                                        .animate(
                                          onPlay: (c) =>
                                              c.repeat(reverse: true),
                                        )
                                        .scaleXY(
                                          begin: 0.9,
                                          end: 1.12,
                                          duration: 700.ms,
                                          curve: Curves.easeInOut,
                                        )
                                  : Icon(
                                      icon,
                                      color:
                                          theme.colorScheme.onPrimaryContainer,
                                      size: 24,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    message.fileName?.isNotEmpty == true
                                        ? message.fileName!
                                        : title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.onSurface,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 250),
                                    child: Text(
                                      isRequesting
                                          ? 'جاري الاستعادة المشفرة...'
                                          : 'اضغط لاستعادة الملف من الطرف الآخر',
                                      key: ValueKey(isRequesting),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isRequesting
                                            ? theme.colorScheme.primary
                                            : theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                        isRequesting
                                            ? Icons.sync_rounded
                                            : Icons.download_rounded,
                                        size: 16,
                                        color: theme.colorScheme.primary,
                                      )
                                      .animate(target: isRequesting ? 1 : 0)
                                      .rotate(
                                        duration: 1200.ms,
                                        curve: Curves.linear,
                                      ),
                                  if (!isRequesting) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      'استعادة',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isRequesting)
                        LinearProgressIndicator(
                          minHeight: 3,
                          backgroundColor: theme.colorScheme.primaryContainer
                              .withValues(alpha: 0.3),
                          color: theme.colorScheme.primary,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        )
        .animate(target: isRequesting ? 1 : 0)
        .shimmer(
          duration: const Duration(seconds: 2),
          color: theme.colorScheme.primary.withValues(alpha: 0.18),
        );
  }
}
