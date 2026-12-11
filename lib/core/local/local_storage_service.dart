import '../utils/app_logger.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';

import '../security/secure_storage_service.dart';

final localStorageServiceProvider = Provider<LocalStorageService>((ref) {
  final secureStorage = ref.watch(secureStorageServiceProvider);
  return LocalStorageService(secureStorage);
});

final chatMuteProvider = StreamProvider.family
    .autoDispose<bool, ({String userId, String roomId})>((ref, arg) {
      return ref
          .watch(localStorageServiceProvider)
          .watchMuteStatus(arg.userId, arg.roomId);
    });

class LocalStorageService {
  final SecureStorageService _secureStorage;
  Uint8List? _encryptionKey;

  LocalStorageService(this._secureStorage);

  static const String conversationBox = 'conversations';
  static const String messagesBoxPrefix = 'messages_';
  static const String contactsBox = 'contacts';

  Future<void> init() async {
    if (_encryptionKey != null) return;
    if (_initCompleter != null) return _initCompleter!.future;

    _initCompleter = Completer<void>();

    try {
      await Hive.initFlutter();
      _encryptionKey = await _secureStorage.getHiveEncryptionKey();
      _initCompleter!.complete();
    } catch (e) {
      _initCompleter!.completeError(e);
      _initCompleter = null; // Reset on error so we can retry
      rethrow;
    }
  }

  Completer<void>? _initCompleter;

  /// Opens an encrypted box by [name] using the service's initialized key,
  /// migrating any legacy unencrypted box on disk if necessary.
  Future<Box> openSecureBox(String name) => _openSecureBox(name);

  /// Opens a box securely, migrating legacy plaintext data if present.
  Future<Box> _openSecureBox(String name) async {
    if (_encryptionKey == null) {
      await init();
    }
    return openEncryptedBoxWithMigration(name, _encryptionKey!);
  }

  /// Opens an AES-encrypted Hive box using [encryptionKey].
  /// If opening encrypted fails because a legacy plaintext box exists,
  /// migrates the data into an encrypted box and removes the plaintext file.
  static Future<Box> openEncryptedBoxWithMigration(
    String name,
    Uint8List encryptionKey,
  ) async {
    if (Hive.isBoxOpen(name)) {
      return Hive.box(name);
    }

    try {
      // 1. Try opening with encryption
      return await Hive.openBox(
        name,
        encryptionCipher: HiveAesCipher(encryptionKey),
      );
    } catch (e) {
      // 1.5 Check for PathNotFound (File missing)
      // If file is missing, Hive should have created it, but if it failed with PathNotFound,
      // it might be a race condition or OS error. We should NOT try to migrate (read) a missing file.
      if (e.toString().contains('PathNotFoundException') ||
          e.toString().contains('No such file')) {
        // Just try opening again (it might create it now) or rethrow if persistent
        return await Hive.openBox(
          name,
          encryptionCipher: HiveAesCipher(encryptionKey),
        );
      }

      // 2. Encryption failed. Assuming old plaintext data.
      appLog(
        'DEBUG: Encrypted open failed for $name. Attempting migration. Error: $e',
      );

      // Try opening plain
      Box plainBox;
      try {
        plainBox = await Hive.openBox(name);
      } catch (e2) {
        // Just rethrow original if plain also fails
        appLog('DEBUG: Plain open also failed for $name: $e2');
        rethrow;
      }

      // 3. Migrate Data
      final data = Map<dynamic, dynamic>.from(plainBox.toMap());
      await plainBox.close();
      await Hive.deleteBoxFromDisk(name); // Delete plaintext file

      // 4. Re-open Encrypted and Restore
      final encryptedBox = await Hive.openBox(
        name,
        encryptionCipher: HiveAesCipher(encryptionKey),
      );
      await encryptedBox.putAll(data);
      appLog('DEBUG: Successfully migrated $name to Encrypted Storage.');

      return encryptedBox;
    }
  }

  // --- User Specific ---
  Future<void> openUserBox(String userId) async {
    await _openSecureBox('conversations_$userId');
    await _openSecureBox('settings_$userId'); // Open settings box
    await _openSecureBox('contacts_meta_$userId'); // Encrypted contact aliases

    // Open deduplication box and run cleanup
    await _openSecureBox('processed_message_hashes_$userId');
    _cleanupProcessedHashes(userId); // Run async without blocking
  }

  // --- Replay Protection (Deduplication) ---
  Future<bool> isMessageHashProcessed(
    String userId,
    String hash, {
    Duration window = const Duration(minutes: 5),
  }) async {
    final boxName = 'processed_message_hashes_$userId';
    var box = await _openSecureBox(boxName);
    if (!box.isOpen) box = await _openSecureBox(boxName);

    if (box.isOpen) {
      final timestamp = box.get(hash);
      if (timestamp != null) {
        final time = DateTime.fromMillisecondsSinceEpoch(timestamp as int);
        if (DateTime.now().difference(time) <= window) {
          return true; // Recently processed, reject
        }
      }
    }
    return false;
  }

  Future<void> markMessageHashProcessed(String userId, String hash) async {
    final boxName = 'processed_message_hashes_$userId';
    var box = await _openSecureBox(boxName);
    if (!box.isOpen) box = await _openSecureBox(boxName);

    if (box.isOpen) {
      await box.put(hash, DateTime.now().millisecondsSinceEpoch);
    }
  }

  Future<void> _cleanupProcessedHashes(
    String userId, {
    Duration maxAge = const Duration(hours: 48),
  }) async {
    final boxName = 'processed_message_hashes_$userId';
    try {
      if (!Hive.isBoxOpen(boxName)) return;
      final box = Hive.box(boxName);

      final now = DateTime.now();
      final keysToDelete = [];
      for (final key in box.keys) {
        final timestamp = box.get(key);
        if (timestamp != null) {
          final time = DateTime.fromMillisecondsSinceEpoch(timestamp as int);
          if (now.difference(time) > maxAge) {
            keysToDelete.add(key);
          }
        }
      }
      if (keysToDelete.isNotEmpty) {
        await box.deleteAll(keysToDelete);
        appLog('DEBUG: Cleaned up ${keysToDelete.length} old processed hashes.');
      }
    } catch (e) {
      appLog('DEBUG: Error cleaning up hashes: $e');
    }
  }

  // --- Settings ---
  Future<void> saveUserSetting(String userId, String key, dynamic value) async {
    final box = await _openSecureBox('settings_$userId');
    await box.put(key, value);
  }

  dynamic getUserSetting(String userId, String key) {
    if (!Hive.isBoxOpen('settings_$userId')) return null;
    final box = Hive.box('settings_$userId');
    return box.get(key);
  }

  // --- Mute Settings ---
  Future<void> setMuteStatus(String userId, String roomId, bool isMuted) async {
    await saveUserSetting(userId, 'mute_$roomId', isMuted);
  }

  bool isMuted(String userId, String roomId) {
    final val = getUserSetting(userId, 'mute_$roomId');
    return val == true;
  }

  Stream<bool> watchMuteStatus(String userId, String roomId) async* {
    final boxName = 'settings_$userId';
    if (!Hive.isBoxOpen(boxName)) {
      await openUserBox(userId);
    }
    if (Hive.isBoxOpen(boxName)) {
      final box = Hive.box(boxName);
      final key = 'mute_$roomId';
      yield box.get(key) == true;
      yield* box.watch(key: key).map((event) => event.value == true);
    } else {
      yield false;
    }
  }

  // --- Permanent Deletion & Sync Cutoff Tracking ---
  static const Set<String> _controlMessageTypes = {
    'reaction',
    'delete',
    'edit',
    'delete_conversation',
    'cmd_screenshot_protection_request',
    'file_header',
    'file_chunk',
    'file_request',
    'file_not_found',
    'read_receipt',
    'join_request',
    'group_create',
    'group_update',
    'group_member_add',
    'group_member_remove',
    'group_admin_update',
    'group_admin_perms_update',
  };

  int _parseTimestamp(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw) ?? 0;
    return 0;
  }

  bool _isValidChatMessage(Map<String, dynamic> m) {
    final type = m['type']?.toString() ?? 'text';
    if (_controlMessageTypes.contains(type)) return false;

    final status = m['status']?.toString() ?? '';
    final isTransferOrSpecialState =
        status == 'receiving' ||
        status == 'uploading' ||
        status == 'sending' ||
        status == 'requesting_resync' ||
        status == 'permanently_lost';

    if (type == 'text' || type == 'system') {
      final text = m['text']?.toString().trim() ?? '';
      return text.isNotEmpty;
    }

    final hasMedia =
        (m['imageUrl']?.toString().trim().isNotEmpty ?? false) ||
        (m['audioUrl']?.toString().trim().isNotEmpty ?? false) ||
        (m['fileUrl']?.toString().trim().isNotEmpty ?? false) ||
        (m['fileName']?.toString().trim().isNotEmpty ?? false);

    return hasMedia || isTransferOrSpecialState;
  }

  bool _shouldDisplayMessage(
    Map<String, dynamic> m,
    Set<String> deletedIds,
    int clearedAt,
  ) {
    if (m['isDeleted'] == true || m['isDeletedEverywhere'] == true) {
      return false;
    }
    final id = m['id']?.toString() ?? '';
    if (id.isEmpty || deletedIds.contains(id)) {
      return false;
    }
    final ts = _parseTimestamp(m['timestamp']);
    if (clearedAt > 0 && ts > 0 && ts <= clearedAt) {
      return false;
    }
    return _isValidChatMessage(m);
  }

  Set<String> getDeletedMessageIdsSync(String userId, String chatId) {
    if (!Hive.isBoxOpen('settings_$userId')) return const <String>{};
    final box = Hive.box('settings_$userId');
    final raw = box.get('deleted_ids_$chatId');
    if (raw is Iterable) {
      return raw.map((e) => e.toString()).toSet();
    }
    return const <String>{};
  }

  Future<Set<String>> getDeletedMessageIds(String userId, String chatId) async {
    final box = await _openSecureBox('settings_$userId');
    final raw = box.get('deleted_ids_$chatId');
    if (raw is Iterable) {
      return raw.map((e) => e.toString()).toSet();
    }
    return <String>{};
  }

  Future<void> addDeletedMessageIds(
    String userId,
    String chatId,
    Iterable<String> messageIds,
  ) async {
    final box = await _openSecureBox('settings_$userId');
    final current = await getDeletedMessageIds(userId, chatId);
    current.addAll(messageIds.where((id) => id.isNotEmpty));
    // Keep bounded to most recent 5000 IDs per chat
    final list = current.toList();
    final bounded = list.length > 5000
        ? list.sublist(list.length - 5000)
        : list;
    await box.put('deleted_ids_$chatId', bounded);
  }

  Future<bool> isMessageDeletedForever(
    String userId,
    String chatId,
    String messageId,
  ) async {
    if (messageId.isEmpty) return false;
    final deletedIds = await getDeletedMessageIds(userId, chatId);
    if (deletedIds.contains(messageId)) return true;

    final raw = await getMessageRaw(userId, chatId, messageId);
    if (raw != null &&
        (raw['isDeleted'] == true || raw['isDeletedEverywhere'] == true)) {
      return true;
    }
    return false;
  }

  int getConversationClearedAtSync(String userId, String chatId) {
    if (!Hive.isBoxOpen('settings_$userId')) return 0;
    final box = Hive.box('settings_$userId');
    final val = box.get('cleared_at_$chatId');
    return _parseTimestamp(val);
  }

  Future<int> getConversationClearedAt(String userId, String chatId) async {
    final box = await _openSecureBox('settings_$userId');
    final val = box.get('cleared_at_$chatId');
    return _parseTimestamp(val);
  }

  Future<void> setConversationClearedAt(
    String userId,
    String chatId,
    int timestamp,
  ) async {
    final box = await _openSecureBox('settings_$userId');
    final existing = _parseTimestamp(box.get('cleared_at_$chatId'));
    if (timestamp > existing) {
      await box.put('cleared_at_$chatId', timestamp);
    }
  }

  Future<void> resetConversationClearedAt(String userId, String chatId) async {
    final box = await _openSecureBox('settings_$userId');
    await box.delete('cleared_at_$chatId');
  }

  // --- Messages ---
  Future<void> saveMessage(
    String userId,
    String chatId,
    Map<String, dynamic> message,
  ) async {
    try {
      final msgId = message['id']?.toString() ?? '';
      if (msgId.isEmpty) return;

      // Never save control packets or empty ghost bubbles as normal messages
      if (message['isDeleted'] != true && !_isValidChatMessage(message)) {
        appLog(
          'DEBUG: Blocked saving invalid/ghost message $msgId (type=${message['type']})',
        );
        return;
      }

      // Check permanent deletion & conversation clear cutoff
      if (message['isDeleted'] != true) {
        if (await isMessageDeletedForever(userId, chatId, msgId)) {
          appLog(
            'DEBUG: Blocked resurrecting permanently deleted message $msgId',
          );
          return;
        }
        final clearedAt = await getConversationClearedAt(userId, chatId);
        final msgTs = _parseTimestamp(message['timestamp']);
        if (clearedAt > 0 && msgTs > 0 && msgTs <= clearedAt) {
          appLog(
            'DEBUG: Blocked saving historical message $msgId older than clearedAt ($msgTs <= $clearedAt)',
          );
          return;
        }
      }

      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);

      // Retry if box is not open (handles race conditions after deletion)
      if (!box.isOpen) {
        box = await _openSecureBox(boxName);
      }

      if (box.isOpen) {
        // Prevent overwriting a tombstone
        final existing = box.get(msgId);
        if (existing != null) {
          final existingMap = Map<String, dynamic>.from(existing);
          if (existingMap['isDeleted'] == true) {
            return; // It was deleted locally, do not resurrect
          }
        }

        await box.put(msgId, message);
      } else {
        appLog('DEBUG: Error - Box still closed after retry in saveMessage');
      }
    } catch (e) {
      appLog('DEBUG: Error saving message: $e');
    }
  }

  Future<List<Map<String, dynamic>>> getMessages(
    String userId,
    String chatId,
  ) async {
    try {
      await _openSecureBox('settings_$userId');
      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);

      if (!box.isOpen) {
        box = await _openSecureBox(boxName);
      }

      if (!box.isOpen) {
        return [];
      }

      final deletedIds = getDeletedMessageIdsSync(userId, chatId);
      final clearedAt = getConversationClearedAtSync(userId, chatId);

      return box.values
          .map((e) => Map<String, dynamic>.from(e))
          .where((m) => _shouldDisplayMessage(m, deletedIds, clearedAt))
          .toList()
        ..sort(
          (a, b) =>
              _parseTimestamp(b['timestamp']).compareTo(_parseTimestamp(a['timestamp'])),
        );
    } catch (e) {
      appLog('DEBUG: Error getting messages for $chatId: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>?> getMessageRaw(
    String userId,
    String chatId,
    String messageId,
  ) async {
    try {
      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);
      if (!box.isOpen) box = await _openSecureBox(boxName);

      if (box.isOpen) {
        final data = box.get(messageId);
        if (data != null) {
          return Map<String, dynamic>.from(data);
        }
      }
      return null;
    } catch (e) {
      appLog('DEBUG: Error in getMessageRaw: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getMessagesPaginated(
    String userId,
    String chatId, {
    int offset = 0,
    int limit = 20,
  }) async {
    try {
      await _openSecureBox('settings_$userId');
      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);

      if (!box.isOpen) {
        box = await _openSecureBox(boxName);
      }

      if (!box.isOpen) {
        return [];
      }

      final deletedIds = getDeletedMessageIdsSync(userId, chatId);
      final clearedAt = getConversationClearedAtSync(userId, chatId);

      final allMessages = box.values
          .map((e) => Map<String, dynamic>.from(e))
          .where((m) => _shouldDisplayMessage(m, deletedIds, clearedAt))
          .toList();

      // Sort Descending (Newest first)
      allMessages.sort(
        (a, b) =>
            _parseTimestamp(b['timestamp']).compareTo(_parseTimestamp(a['timestamp'])),
      );

      // Pagination logic
      if (offset >= allMessages.length) return [];

      final end = (offset + limit > allMessages.length)
          ? allMessages.length
          : offset + limit;

      return allMessages.sublist(offset, end);
    } catch (e) {
      appLog('DEBUG: Error getting paginated messages for $chatId: $e');
      return [];
    }
  }

  Stream<List<Map<String, dynamic>>> watchMessages(
    String userId,
    String chatId,
  ) {
    final boxName = '$messagesBoxPrefix${userId}_$chatId';

    // Use Stream.fromFuture to handle async box opening gracefully
    return Stream.fromFuture(
      Future.wait([
        _openSecureBox('settings_$userId'),
        _openSecureBox(boxName),
      ]).then((boxes) => boxes[1]),
    ).asyncExpand((box) async* {
      List<Map<String, dynamic>> readFiltered() {
        if (!box.isOpen) return <Map<String, dynamic>>[];
        final deletedIds = getDeletedMessageIdsSync(userId, chatId);
        final clearedAt = getConversationClearedAtSync(userId, chatId);
        return box.values
            .map((e) => Map<String, dynamic>.from(e))
            .where((m) => _shouldDisplayMessage(m, deletedIds, clearedAt))
            .toList()
          ..sort(
            (a, b) => _parseTimestamp(
              b['timestamp'],
            ).compareTo(_parseTimestamp(a['timestamp'])),
          );
      }

      // Yield initial data immediately
      try {
        yield readFiltered();
      } catch (e) {
        yield [];
      }

      // Return stream that follows with updates
      yield* box.watch().map((_) {
        try {
          return readFiltered();
        } catch (e) {
          return <Map<String, dynamic>>[];
        }
      });
    });
  }

  // New: Watch a SINGLE conversation (High Performance)
  Stream<Map<String, dynamic>?> watchConversation(
    String userId,
    String chatId,
  ) async* {
    if (!Hive.isBoxOpen('conversations_$userId')) {
      await _openSecureBox('conversations_$userId');
    }
    final box = Hive.box('conversations_$userId');

    // Yield initial
    yield Map<String, dynamic>.from(box.get(chatId) ?? {});

    // Watch specific key
    yield* box.watch(key: chatId).map((event) {
      if (event.value == null) return null;
      return Map<String, dynamic>.from(event.value);
    });
  }

  Future<void> markMessageAsRead(
    String userId,
    String chatId,
    String messageId,
  ) async {
    try {
      // Check if conversation exists first to avoid opening deleted box
      if (!Hive.box('conversations_$userId').containsKey(chatId)) {
        return;
      }

      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);

      if (!box.isOpen) {
        box = await _openSecureBox(boxName);
      }

      if (box.isOpen) {
        final data = box.get(messageId);
        if (data != null) {
          final msg = Map<String, dynamic>.from(data);
          msg['isRead'] = true;
          await box.put(messageId, msg);
        }
      }
    } catch (e) {
      appLog('DEBUG: Error marking message as read: $e');
    }
  }

  Future<void> deleteMessage(
    String userId,
    String chatId,
    String messageId,
  ) async {
    try {
      // 1. Permanently record in user's persistent deleted IDs set
      await addDeletedMessageIds(userId, chatId, [messageId]);

      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);

      if (!box.isOpen) {
        box = await _openSecureBox(boxName);
      }

      if (box.isOpen) {
        // Use tombstone instead of deleting to prevent resurrection during sync
        final existing = box.get(messageId);
        if (existing != null) {
          final existingMap = Map<String, dynamic>.from(existing);
          existingMap['isDeleted'] = true;
          await box.put(messageId, existingMap);
        } else {
          await box.put(messageId, {
            'id': messageId,
            'isDeleted': true,
            'timestamp': DateTime.now().millisecondsSinceEpoch,
          });
        }
      }
    } catch (e) {
      appLog('DEBUG: Error deleting message: $e');
    }
  }

  Future<void> updateConversationLastMessage(
    String userId,
    String chatId,
    String lastMessage,
    DateTime timestamp,
  ) async {
    try {
      final conv = getConversation(userId, chatId);
      if (conv != null) {
        conv['lastMessage'] = lastMessage;
        conv['timestamp'] = timestamp.millisecondsSinceEpoch;
        await updateConversation(userId, chatId, conv);
      }
    } catch (e) {
      appLog('DEBUG: Error updating conversation last message: $e');
    }
  }

  Future<void> updateMessage(
    String userId,
    String chatId,
    String messageId,
    Map<String, dynamic> updates,
  ) async {
    try {
      if (await isMessageDeletedForever(userId, chatId, messageId)) {
        return;
      }

      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);

      if (!box.isOpen) {
        box = await _openSecureBox(boxName);
      }

      if (box.isOpen) {
        final data = box.get(messageId);
        if (data != null) {
          final msg = Map<String, dynamic>.from(data);
          // A local tombstone is authoritative. Late sync packets must not
          // revive a message that the user deleted on this device.
          if (msg['isDeleted'] == true) return;
          updates.forEach((key, value) => msg[key] = value);
          await box.put(messageId, msg);
        }
      }
    } catch (e) {
      appLog('DEBUG: Error updating message: $e');
    }
  }

  // Used when I read the chat -> mark OTHERS' messages as read
  Future<void> markRoomMessagesAsRead(String userId, String chatId) async {
    try {
      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);
      if (!box.isOpen) box = await _openSecureBox(boxName); // Retry

      if (box.isOpen) {
        final keys = box.keys.toList();
        for (var key in keys) {
          final val = box.get(key);
          if (val != null) {
            final msg = Map<String, dynamic>.from(val);
            // If message is NOT from me, and not read, mark read
            if (msg['senderId'] != userId && (msg['isRead'] == false)) {
              msg['isRead'] = true;
              await box.put(key, msg);
            }
          }
        }
      }
    } catch (e) {
      appLog('DEBUG: Error marking room as read: $e');
    }
  }

  // Used when OTHER receives my read_receipt -> mark MY messages as read
  Future<void> markMessagesAsReadByOther(String userId, String chatId) async {
    try {
      final boxName = '$messagesBoxPrefix${userId}_$chatId';
      var box = await _openSecureBox(boxName);
      if (!box.isOpen) box = await _openSecureBox(boxName); // Retry

      if (box.isOpen) {
        final keys = box.keys.toList();
        for (var key in keys) {
          final val = box.get(key);
          if (val != null) {
            final msg = Map<String, dynamic>.from(val);
            // If message IS from me, and not read, mark read (double check)
            if (msg['senderId'] == userId &&
                (msg['isRead'] == false || msg['status'] != 'read')) {
              msg['isRead'] = true;
              msg['status'] = 'read';
              await box.put(key, msg);
            }
          }
        }
      }
    } catch (e) {
      appLog('DEBUG: Error marking messages as read by other: $e');
    }
  }

  // --- Conversations ---
  Future<void> updateConversation(
    String userId,
    String chatId,
    Map<String, dynamic> data, {
    bool allowReopen = false,
  }) async {
    if (!Hive.isBoxOpen('conversations_$userId')) {
      await _openSecureBox('conversations_$userId');
    }
    final box = Hive.box('conversations_$userId');

    // A locally deleted conversation must not be recreated by empty startup
    // placeholders, but MUST reopen automatically when a genuinely new message
    // arrives after the deletion timestamp or when explicitly reopened.
    final existingParams = box.get(chatId);
    if (existingParams != null) {
      final existing = Map<String, dynamic>.from(existingParams);
      if (existing['isDeleted'] == true) {
        final deletedAt = _parseTimestamp(existing['deletedAt']);
        final incomingTime = _parseTimestamp(data['lastMessageTime']);
        final hasNewMessage =
            (data['lastMessage']?.toString().trim().isNotEmpty ?? false) &&
            incomingTime > deletedAt;
        if (!allowReopen && !hasNewMessage) {
          return;
        }
      }
      if (data['pendingRequests'] == null &&
          existing['pendingRequests'] != null) {
        data['pendingRequests'] = existing['pendingRequests'];
      }
    }

    final cleanData = Map<String, dynamic>.from(data)
      ..remove('isDeleted')
      ..remove('deletedAt')
      ..remove('deletedForEveryone');

    await box.put(chatId, cleanData);
  }

  Future<bool> isConversationDeleted(String userId, String chatId) async {
    if (!Hive.isBoxOpen('conversations_$userId')) {
      await _openSecureBox('conversations_$userId');
    }
    final raw = Hive.box('conversations_$userId').get(chatId);
    return raw is Map && raw['isDeleted'] == true;
  }

  Future<bool> isConversationDeletedForEveryone(
    String userId,
    String chatId,
  ) async {
    if (!Hive.isBoxOpen('conversations_$userId')) {
      await _openSecureBox('conversations_$userId');
    }
    final raw = Hive.box('conversations_$userId').get(chatId);
    return raw is Map && raw['deletedForEveryone'] == true;
  }

  /// Clears only an intentional local conversation-delete marker. Automatic
  /// sync/restore code must never call this method.
  /// NOTE: We intentionally preserve `cleared_at_$chatId` and `deleted_ids_$chatId`
  /// in `settings_$userId` so reopening a chat never resurrects old history!
  Future<void> clearConversationDeletion(String userId, String chatId) async {
    if (!Hive.isBoxOpen('conversations_$userId')) {
      await _openSecureBox('conversations_$userId');
    }
    final box = Hive.box('conversations_$userId');
    final raw = box.get(chatId);
    if (raw is Map && raw['isDeleted'] == true) {
      await box.delete(chatId);
    }
  }

  Future<void> deleteConversation(
    String userId,
    String chatId, {
    bool forEveryone = false,
    int? deletedAtTimestamp,
  }) async {
    // SAFETY: Validate parameters
    if (userId.isEmpty || chatId.isEmpty) {
      appLog('ERROR: deleteConversation called with empty userId or chatId!');
      appLog('  userId: "$userId"');
      appLog('  chatId: "$chatId"');
      return;
    }

    appLog(
      'DEBUG: deleteConversation called for userId=$userId, chatId=$chatId (forEveryone=$forEveryone)',
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    final cutoff = (deletedAtTimestamp != null && deletedAtTimestamp <= now)
        ? deletedAtTimestamp
        : now;

    // 0. Record permanent cutoff timestamp so history before `cutoff` does not auto-return
    await setConversationClearedAt(userId, chatId, cutoff);

    // 1. Delete the messages box (or messages older than cutoff if remote command arrived out of order)
    final messagesBoxName = '$messagesBoxPrefix${userId}_$chatId';
    bool hasNewerSurvivingMessages = false;

    try {
      Box messagesBox;
      if (Hive.isBoxOpen(messagesBoxName)) {
        messagesBox = Hive.box(messagesBoxName);
      } else {
        messagesBox = await _openSecureBox(messagesBoxName);
      }

      if (deletedAtTimestamp != null) {
        final keysToRemove = <dynamic>[];
        final idsToTombstone = <String>[];
        for (final key in messagesBox.keys) {
          final val = messagesBox.get(key);
          if (val is Map) {
            final msgTs = _parseTimestamp(val['timestamp']);
            if (msgTs <= cutoff) {
              keysToRemove.add(key);
              idsToTombstone.add(key.toString());
            } else {
              hasNewerSurvivingMessages = true;
            }
          } else {
            keysToRemove.add(key);
          }
        }
        if (forEveryone && idsToTombstone.isNotEmpty) {
          await addDeletedMessageIds(userId, chatId, idsToTombstone);
        }
        if (keysToRemove.isNotEmpty) {
          await messagesBox.deleteAll(keysToRemove);
        }
      } else {
        if (forEveryone) {
          final existingKeys =
              messagesBox.keys.map((k) => k.toString()).toList();
          if (existingKeys.isNotEmpty) {
            await addDeletedMessageIds(userId, chatId, existingKeys);
          }
        }
        await messagesBox.clear();
      }

      appLog('DEBUG: Successfully cleared messages box: $messagesBoxName');
    } catch (e) {
      appLog('DEBUG: Error clearing messages box $messagesBoxName: $e');
    }

    // 2. Tombstone conversation entry ONLY if no newer messages survived
    if (!hasNewerSurvivingMessages) {
      if (!Hive.isBoxOpen('conversations_$userId')) {
        await _openSecureBox('conversations_$userId');
      }
      final conversationsBox = Hive.box('conversations_$userId');
      await conversationsBox.put(chatId, {
        'id': chatId,
        'isDeleted': true,
        'deletedAt': cutoff,
        'deletedForEveryone': forEveryone,
      });
      appLog('DEBUG: Tombstoned conversation $chatId in conversations box');
    }
  }

  Map<String, dynamic>? getConversation(String userId, String chatId) {
    if (!Hive.isBoxOpen('conversations_$userId')) return null;
    final box = Hive.box('conversations_$userId');
    final data = box.get(chatId);
    if (data == null || (data is Map && data['isDeleted'] == true)) return null;
    final m = Map<String, dynamic>.from(data);
    m['id'] = chatId;
    return m;
  }

  Future<List<Map<String, dynamic>>> getAllConversations(String userId) async {
    if (!Hive.isBoxOpen('conversations_$userId')) {
      await _openSecureBox('conversations_$userId');
    }
    final box = Hive.box('conversations_$userId');
    return box
        .toMap()
        .entries
        .where(
          (entry) =>
              entry.value is Map && (entry.value as Map)['isDeleted'] != true,
        )
        .map((entry) {
          final key = entry.key.toString();
          final value = Map<String, dynamic>.from(entry.value as Map);
          value['id'] = key;
          return value;
        })
        .toList();
  }

  Stream<List<Map<String, dynamic>>> watchConversations(String userId) async* {
    appLog('DEBUG: watchConversations called for userId=$userId');
    if (!Hive.isBoxOpen('conversations_$userId')) {
      await _openSecureBox('conversations_$userId');
    }
    final box = Hive.box('conversations_$userId');

    int getTimestamp(Map<String, dynamic> m) {
      final val = m['lastMessageTime'];
      if (val is int) return val;
      if (val is double) return val.toInt();
      return 0; // Fallback
    }

    List<Map<String, dynamic>> getList() {
      final list =
          box
              .toMap()
              .entries
              .where(
                (entry) =>
                    entry.value is Map &&
                    (entry.value as Map)['isDeleted'] != true,
              )
              .map((entry) {
                final key = entry.key.toString();
                final value = Map<String, dynamic>.from(entry.value as Map);
                value['id'] = key;
                return value;
              })
              .toList()
            ..sort((a, b) => getTimestamp(b).compareTo(getTimestamp(a)));

      appLog(
        'DEBUG: watchConversations getList() returned ${list.length} conversations for user $userId',
      );
      if (list.isEmpty) {
        appLog('WARNING: Conversation list is EMPTY for user $userId!');
        appLog('DEBUG: Box keys: ${box.keys.toList()}');
      }
      return list;
    }

    // Yield initial values
    yield getList();

    // Yield on changes
    yield* box.watch().map((_) {
      appLog(
        'DEBUG: watchConversations detected change in box for user $userId',
      );
      return getList();
    });
  }

  /// Clears all messages for a user by deleting all message boxes
  Future<void> clearAllMessages(String userId) async {
    try {
      // Get all conversations to find all message boxes
      final conversations = await getAllConversations(userId);
      final now = DateTime.now().millisecondsSinceEpoch;

      int clearedCount = 0;
      for (final chat in conversations) {
        final chatId = chat['id']?.toString() ?? '';
        if (chatId.isEmpty) continue;
        await setConversationClearedAt(userId, chatId, now);

        final messagesBoxName = '$messagesBoxPrefix${userId}_$chatId';

        try {
          Box? messagesBox;
          if (Hive.isBoxOpen(messagesBoxName)) {
            messagesBox = Hive.box(messagesBoxName);
          } else {
            try {
              messagesBox = await _openSecureBox(messagesBoxName);
            } catch (_) {
              // Box doesn't exist, skip
              continue;
            }
          }

          if (messagesBox.isOpen) {
            final existingKeys = messagesBox.keys
                .map((k) => k.toString())
                .toList();
            if (existingKeys.isNotEmpty) {
              await addDeletedMessageIds(userId, chatId, existingKeys);
            }
            await messagesBox.clear();
            clearedCount++;
          }
        } catch (e) {
          appLog('DEBUG: Error clearing messages box $messagesBoxName: $e');
        }
      }

      appLog(
        'DEBUG: Cleared all messages. Deleted $clearedCount message boxes.',
      );
    } catch (e) {
      appLog('DEBUG: Error in clearAllMessages: $e');
      rethrow;
    }
  }
}
