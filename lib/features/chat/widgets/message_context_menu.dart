import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart' as intl;
import '../models/message.dart';

class MessageContextMenu extends StatelessWidget {
  final Message message;
  final bool isMe;
  final Offset tapPosition;
  final Function(String emoji) onReaction;
  final VoidCallback onReply;
  final VoidCallback onDeleteForMe;
  final VoidCallback? onDeleteForEveryone;
  final VoidCallback? onSave;
  final VoidCallback? onEdit;
  final VoidCallback? onTestDeleteLocal;

  const MessageContextMenu({
    super.key,
    required this.message,
    required this.isMe,
    required this.tapPosition,
    required this.onReaction,
    required this.onReply,
    required this.onDeleteForMe,
    this.onDeleteForEveryone,
    this.onSave,
    this.onEdit,
    this.onTestDeleteLocal,
  });

  static Future<void> show(
    BuildContext context, {
    required Message message,
    required bool isMe,
    required Offset tapPosition,
    required Function(String emoji) onReaction,
    required VoidCallback onReply,
    required VoidCallback onDeleteForMe,
    VoidCallback? onDeleteForEveryone,
    VoidCallback? onSave,
    VoidCallback? onEdit,
    VoidCallback? onTestDeleteLocal,
  }) {
    HapticFeedback.mediumImpact();
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.42),
        pageBuilder: (context, animation, secondaryAnimation) {
          return MessageContextMenu(
            message: message,
            isMe: isMe,
            tapPosition: tapPosition,
            onReaction: onReaction,
            onReply: onReply,
            onDeleteForMe: onDeleteForMe,
            onDeleteForEveryone: onDeleteForEveryone,
            onSave: onSave,
            onEdit: onEdit,
            onTestDeleteLocal: onTestDeleteLocal,
          );
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final size = MediaQuery.of(context).size;
    final padding = MediaQuery.of(context).padding;

    const double menuWidth = 240;
    const double estimatedMenuHeight = 340;

    double top = tapPosition.dy - 24;
    final minTop = padding.top + 16;
    final maxTop = size.height - padding.bottom - estimatedMenuHeight - 16;
    if (top > maxTop) top = maxTop;
    if (top < minTop) top = minTop;

    final double left = isMe
        ? (size.width - menuWidth - 16).clamp(16.0, size.width - menuWidth - 16)
        : 16.0;

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            behavior: HitTestBehavior.opaque,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Positioned(
          top: top,
          left: left,
          child: Material(
            color: Colors.transparent,
            child: Column(
              crossAxisAlignment:
                  isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildReactionsPill(context, theme, isDark),
                const SizedBox(height: 8),
                Container(
                  width: menuWidth,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1A222C).withValues(alpha: 0.96)
                        : Colors.white.withValues(alpha: 0.97),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.25 : 0.45,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildMessageInfoHeader(theme),
                        Divider(
                          height: 1,
                          color: theme.dividerColor.withValues(alpha: 0.12),
                        ),
                        _buildActionItem(
                          context,
                          icon: Icons.reply_rounded,
                          label: 'الرد على الرسالة',
                          onTap: onReply,
                        ),
                        if (message.type == 'text' &&
                            message.text.trim().isNotEmpty)
                          _buildActionItem(
                            context,
                            icon: Icons.content_copy_rounded,
                            label: 'نسخ النص',
                            onTap: () {
                              Clipboard.setData(
                                ClipboardData(text: message.text),
                              );
                              HapticFeedback.lightImpact();
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('تم نسخ النص إلى الحافظة'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                          ),
                        if (isMe && message.type == 'text')
                          _buildActionItem(
                            context,
                            icon: Icons.edit_outlined,
                            label: 'تعديل الرسالة',
                            onTap: () => onEdit?.call(),
                          ),
                        if (message.type == 'image' ||
                            message.type == 'audio' ||
                            message.type == 'voice' ||
                            message.type == 'file')
                          _buildActionItem(
                            context,
                            icon: Icons.download_rounded,
                            label: message.type == 'image'
                                ? 'حفظ الصورة في المعرض'
                                : (message.type == 'audio' ||
                                          message.type == 'voice'
                                      ? 'حفظ المقطع الصوتي'
                                      : 'حفظ الملف في الجهاز'),
                            onTap: () => onSave?.call(),
                          ),
                        Divider(
                          height: 1,
                          color: theme.dividerColor.withValues(alpha: 0.12),
                        ),
                        if (onTestDeleteLocal != null)
                          _buildActionItem(
                            context,
                            icon: Icons.cleaning_services_outlined,
                            label: 'إزالة النسخة المحلية فقط',
                            color: Colors.amber.shade700,
                            onTap: onTestDeleteLocal!,
                          ),
                        _buildActionItem(
                          context,
                          icon: Icons.delete_outline_rounded,
                          label: 'الحذف من جهازي',
                          color: theme.colorScheme.error,
                          onTap: onDeleteForMe,
                        ),
                        if (onDeleteForEveryone != null)
                          _buildActionItem(
                            context,
                            icon: Icons.delete_forever_rounded,
                            label: 'الحذف لدى الجميع',
                            color: theme.colorScheme.error,
                            onTap: onDeleteForEveryone!,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            )
                .animate()
                .scale(
                  begin: const Offset(0.92, 0.92),
                  end: const Offset(1, 1),
                  duration: 180.ms,
                  curve: Curves.easeOutCubic,
                  alignment: isMe ? Alignment.topRight : Alignment.topLeft,
                )
                .fadeIn(duration: 140.ms),
          ),
        ),
      ],
    );
  }

  Widget _buildMessageInfoHeader(ThemeData theme) {
    final timeStr = intl.DateFormat('hh:mm a').format(message.timestamp);
    String statusText = 'مشفرة طرفياً';
    IconData statusIcon = Icons.lock_outline_rounded;

    if (isMe) {
      if (message.status == MessageStatus.read || message.isRead) {
        statusText = 'تمت القراءة • $timeStr';
        statusIcon = Icons.done_all_rounded;
      } else if (message.status == MessageStatus.delivered) {
        statusText = 'تم الاستلام • $timeStr';
        statusIcon = Icons.done_all_rounded;
      } else if (message.status == MessageStatus.sent) {
        statusText = 'تم الإرسال • $timeStr';
        statusIcon = Icons.check_rounded;
      } else {
        statusText = timeStr;
      }
    } else {
      statusText = 'وصلت الساعة $timeStr';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      child: Row(
        children: [
          Icon(
            statusIcon,
            size: 14,
            color: (message.status == MessageStatus.read || message.isRead)
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              statusText,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (message.isEdited)
            Text(
              'معدّلة',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontSize: 10,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReactionsPill(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    const reactions = ['❤️', '👍', '😂', '😮', '😢', '🙏', '🔥'];
    final myUid = message.senderId; // Used only for visual highlight if present
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1A222C).withValues(alpha: 0.96)
            : Colors.white.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(
            alpha: isDark ? 0.25 : 0.45,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(reactions.length, (index) {
          final emoji = reactions[index];
          final reactionsMap = message.reactions;
          final isSelected =
              reactionsMap != null &&
              reactionsMap.values.contains(emoji) &&
              reactionsMap.containsKey(myUid);
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              Navigator.pop(context);
              onReaction(emoji);
            },
            child: Container(
              width: 34,
              height: 34,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: isSelected
                    ? theme.colorScheme.primary.withValues(alpha: 0.16)
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(emoji, style: const TextStyle(fontSize: 20)),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildActionItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    final theme = Theme.of(context);
    final itemColor = color ?? theme.colorScheme.onSurface;

    return InkWell(
      onTap: () {
        Navigator.pop(context);
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: itemColor.withValues(alpha: 0.88)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: itemColor,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
