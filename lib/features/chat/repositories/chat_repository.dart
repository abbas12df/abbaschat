import 'dart:async';
import 'dart:io';
import 'package:qqqq/features/chat/models/upload_progress.dart';
import 'package:uuid/uuid.dart'; // Added
import 'dart:convert';
import 'package:pointycastle/export.dart' as pc;
import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart'; // Added
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/local/local_storage_service.dart';
import '../../../core/security/crypto_service.dart';
import '../../../core/security/encryption_helper.dart';
import '../../../core/security/rate_limiter.dart';
import '../../../core/security/security_telemetry_service.dart';
import '../../auth/repositories/key_repository.dart';
import '../../auth/services/auth_service.dart';
import '../services/relay_service.dart';
import '../models/message.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';
import '../models/chat_room.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../../../core/services/push_notification_service.dart';
import '../models/sync_request.dart';

enum SyncStatus { idle, requesting, downloading, restoring, completed, error }

class SyncProgressInfo {
  final SyncStatus status;
  final int current;
  final int total;
  final String message;

  const SyncProgressInfo({
    required this.status,
    this.current = 0,
    this.total = 0,
    this.message = '',
  });

  double get progress => total > 0 ? (current / total).clamp(0.0, 1.0) : 0.0;
}

final syncProgressProvider = StreamProvider.autoDispose<SyncProgressInfo>((ref) {
  return ref.watch(chatRepositoryProvider).syncProgressStream;
});

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  // Watch auth state to force rebuild/dispose on login/logout
  ref.watch(authStateProvider);

  final repo = ChatRepository(
    ref.read(localStorageServiceProvider),
    ref.read(relayServiceProvider),
    ref.read(keyRepositoryProvider),
    FirebaseAuth.instance,
  );

  ref.onDispose(() => repo.dispose());

  return repo;
});

final chatMessagesProvider = StreamProvider.autoDispose
    .family<List<Message>, String>((ref, roomId) {
      return ref.watch(chatRepositoryProvider).getMessages(roomId);
    });

final userChatsProvider = StreamProvider<List<ChatRoom>>((ref) {
  return ref.watch(chatRepositoryProvider).getUserChats();
});

// Caching Provider for User Data (Prevents flickering in list)
final userProfileProvider = StreamProvider.family<UserModel?, String>((
  ref,
  uid,
) {
  // Use stream for real-time updates (name changes, online status, etc.)
  return ref.read(chatRepositoryProvider).getUserStream(uid);
});

// Tracks the currently open chat room ID (if any) to suppress notifications
final activeChatRoomIdProvider = StateProvider<String?>((ref) => null);

// Provider for upload progress UI tracking
final uploadProgressProvider = StreamProvider.family
    .autoDispose<UploadProgress, String>((ref, messageId) {
      final repo = ref.watch(chatRepositoryProvider);
      return repo.uploadProgressStream.where((p) => p.fileId == messageId);
    });

class ChatRepository with WidgetsBindingObserver {
  final Map<String, Map<String, dynamic>> _pendingSegments = {};
  final LocalStorageService _local;
  final RelayService _relay;
  final KeyRepository _keyRepo;
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // In-Memory Cache for Users to prevent flickering and Firestore spam
  final Map<String, UserModel> _userCache = {};

  // Sync Cache & Deduplication
  final Map<String, DateTime> _lastGroupSyncTime = {};
  final Map<String, DateTime> _lastSyncRequestHandled = {}; // Sync rate limit
  final Map<String, DateTime> _lastSyncRequestSent = {}; // Pull throttle
  final Map<String, Future<void>> _activeGroupSyncs = {}; // Deduplication

  // File Transfer State (Chunking)
  final Map<String, RandomAccessFile> _activeDownloads = {};
  final Map<String, Set<int>> _downloadReceivedChunks = {};
  final Map<String, int> _downloadTotalChunks = {};
  final Map<String, int> _downloadChunkSizes = {};
  final Map<String, String> _downloadExpectedHashes = {};
  final Map<String, String> _downloadFileNames = {};
  final Map<String, String> _downloadFileTypes = {};
  final Map<String, Future<void>> _downloadLocks = {}; // Mutex for concurrency
  // Chunks can arrive before their authenticated file_header because relay
  // delivery is asynchronous. Keep a bounded, per-room buffer until the
  // header establishes the metadata needed for safe disk writes.
  final Map<String, Map<int, Map<String, dynamic>>> _pendingFileChunks = {};
  final Map<String, int> _pendingFileChunkBytes = {};
  static const int _maxPendingFileTransfers = 32;
  static const int _maxPendingBytesPerTransfer = 16 * 1024 * 1024;

  // Security Limits
  static const int _maxFileSize = 500 * 1024 * 1024; // 500MB
  static const int _maxChunkSize = 2 * 1024 * 1024; // 2MB
  static const int _maxChunks = 10000;

  // Replay Protection (In-flight messages)
  final Set<String> _processingMessageHashes = {};

  // Upload Tracking
  final Map<String, UploadProgress> _activeUploads = {};
  final StreamController<UploadProgress> _uploadProgressController =
      StreamController<UploadProgress>.broadcast();
  Stream<UploadProgress> get uploadProgressStream =>
      _uploadProgressController.stream;

  void cancelUpload(String fileId) {
    if (_activeUploads.containsKey(fileId)) {
      _activeUploads[fileId]!.cancelToken.cancel();
      _activeUploads[fileId] = _activeUploads[fileId]!.copyWith(
        status: UploadStatus.cancelled,
      );
      _uploadProgressController.add(_activeUploads[fileId]!);
    }
  }

  Future<void> cancelDownload(String fileId) async {
    final raf = _activeDownloads.remove(fileId);
    if (raf != null) {
      try {
        await raf.close();
      } catch (_) {}
    }
    _downloadReceivedChunks.remove(fileId);
    _downloadTotalChunks.remove(fileId);
    _downloadChunkSizes.remove(fileId);
    _downloadExpectedHashes.remove(fileId);
    _downloadFileNames.remove(fileId);
    _downloadFileTypes.remove(fileId);
    _downloadLocks.remove(fileId);
    _pendingFileChunks.remove(fileId);
    _pendingFileChunkBytes.remove(fileId);

    try {
      final dir = await getApplicationDocumentsDirectory();
      final tempFile = File('${dir.path}/${fileId}_temp');
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    } catch (_) {}
  }

  // P2P Sync Status Broadcast
  final StreamController<SyncStatus> _syncStatusController =
      StreamController<SyncStatus>.broadcast();
  Stream<SyncStatus> get syncStatus => _syncStatusController.stream;

  final StreamController<SyncProgressInfo> _syncProgressController =
      StreamController<SyncProgressInfo>.broadcast();
  Stream<SyncProgressInfo> get syncProgressStream =>
      _syncProgressController.stream;

  Timer? _syncRequestTimeoutTimer;

  void _emitSyncState(
    SyncStatus status, {
    int current = 0,
    int total = 0,
    String message = '',
  }) {
    if (!_syncStatusController.isClosed) {
      _syncStatusController.add(status);
    }
    if (!_syncProgressController.isClosed) {
      _syncProgressController.add(
        SyncProgressInfo(
          status: status,
          current: current,
          total: total,
          message: message,
        ),
      );
    }
  }

  StreamSubscription? _inboxSubscription;
  Set<String> _blockedUsersCache = {};
  final RateLimiter _sendRateLimiter = RateLimiter(
    maxEvents: 30,
    window: const Duration(seconds: 10),
  );

  Future<void> _fetchBlockedUsersCache() async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(myId)
          .get();
      if (doc.exists) {
        final list = List<String>.from(doc.data()?['blockedUsers'] ?? []);
        _blockedUsersCache = list.toSet();
      }
    } catch (e) {
      debugPrint('DEBUG: Error fetching blocked users cache: $e');
    }
  }

  ChatRepository(this._local, this._relay, this._keyRepo, this._auth) {
    WidgetsBinding.instance.addObserver(this);
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      // Initialize the purely local storage for this user
      _local.openUserBox(uid).then((_) {
        _fetchBlockedUsersCache();
        // Only start listening after box is ready
        _initializeInboxListener();
        _initializeSyncListeners(); // Added for P2P Sync
        restoreActiveChats();
      });
      setupPresence();
    }
    _autoUploadPublicKey();
    _initializeConnectivityListener();
  }

  // --- OFFLINE QUEUE ---
  StreamSubscription? _connectivitySubscription;

  void _initializeConnectivityListener() {
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      List<ConnectivityResult> results,
    ) {
      final isOnline = results.any(
        (r) => r == ConnectivityResult.mobile || r == ConnectivityResult.wifi,
      );
      if (isOnline) {
        debugPrint('DEBUG: Connection restored. Processing message queue...');
        _processMessageQueue();
      }
    });
  }

  Future<void> _processMessageQueue() async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Get all conversations to scan
    // This is a heavy operation for MVP, but ensures reliability.
    // Optimization: In future, use a dedicated 'pending_queue' box.
    final chats = await _local.getAllConversations(myId);

    for (final chat in chats) {
      final roomId = chat['id'];
      final messages = await _local.getMessages(myId, roomId);

      // Find pending messages
      final pending = messages.where((m) {
        final status = m['status'];
        // Only retry messages authored by this device. A synchronized copy of
        // a peer's failed/sending record is history, not an upload job.
        final senderId = m['senderId']?.toString();
        return senderId == myId && (status == 'sending' || status == 'failed');
      }).toList();

      if (pending.isNotEmpty) {
        debugPrint(
          'DEBUG: Found ${pending.length} pending messages in $roomId',
        );
        for (final msg in pending) {
          await _retrySendMessage(myId, roomId, msg);
        }
      }
    }
  }

  Future<void> _retrySendMessage(
    String myId,
    String roomId,
    Map<String, dynamic> msg,
  ) async {
    final messageId = msg['id']?.toString() ?? '';
    final type = msg['type']?.toString() ?? 'text';
    if (messageId.isEmpty) return;

    // Never retry control packets
    if (!['text', 'image', 'audio', 'voice', 'file'].contains(type) &&
        !_isAttachmentType(type)) {
      return;
    }

    String? content;
    if (type == 'text') {
      content = msg['text']?.toString();
    } else if (type == 'image') {
      content = (msg['imageUrl'] ?? msg['fileUrl'])?.toString();
    } else if (type == 'audio' || type == 'voice') {
      content = (msg['audioUrl'] ?? msg['fileUrl'])?.toString();
    } else {
      content =
          (msg['fileUrl'] ?? msg['imageUrl'] ?? msg['audioUrl'])?.toString();
    }

    if (content == null || content.trim().isEmpty) {
      debugPrint('DEBUG: Skipping retry for $messageId - empty content');
      return;
    }

    if (type != 'text') {
      final cleanPath = content.replaceFirst('file://', '');
      if (!File(cleanPath).existsSync()) {
        debugPrint(
          'DEBUG: Skipping retry for $messageId - local media file missing: $cleanPath',
        );
        return;
      }
      content = cleanPath;
    }

    // Update status to sending (UI feedback)
    if (msg['status'] != 'sending') {
      msg['status'] = 'sending';
      await _local.saveMessage(myId, roomId, msg);
    }

    try {
      // Recipients
      final room = _local.getConversation(myId, roomId);
      final isGroup = room?['isGroup'] == true;
      List<String> receiverIds = [];
      if (isGroup) {
        final participants = List<String>.from(room?['participants'] ?? []);
        receiverIds = participants.where((id) => id != myId).toList();
      } else {
        receiverIds = [_getReceiverIdFromRoom(roomId, myId)];
      }

      bool allFailed = true;

      for (final receiverId in receiverIds) {
        if (receiverId == 'unknown') continue;
        try {
          final receiverKey = await _keyRepo.getUserPublicKey(receiverId);
          if (receiverKey == null) continue;

          final myPrivateKey = await CryptoService().getPrivateKeyPem();

          // Basic Args
          final encryptionArgs = {
            'type': type,
            'content': content,
            'replyToId': msg['replyToId'],
            'replySnapshot': msg['replySnapshot'],
            'receiverKey': receiverKey,
            'groupId': isGroup ? roomId : null,
            'senderPrivateKey': myPrivateKey,
            'fileName': msg['fileName'],
          };

          final encryptedBundle = await compute(
            _encryptInBackground,
            encryptionArgs,
          );

          await _relay.pushToRelay(
            receiverId: receiverId,
            messageId: messageId,
            encryptedBundle: encryptedBundle,
          );
          allFailed = false;
        } catch (e) {
          debugPrint('DEBUG: Retry failed for $receiverId: $e');
        }
      }

      if (!allFailed) {
        msg['status'] = 'sent';
        await _local.saveMessage(myId, roomId, msg);
        debugPrint('DEBUG: Re-sent message $messageId successfully');
      } else {
        msg['status'] = 'failed';
        await _local.saveMessage(myId, roomId, msg);
      }
    } catch (e) {
      debugPrint('DEBUG: Retry Error: $e');
      msg['status'] = 'failed';
      await _local.saveMessage(myId, roomId, msg);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setupPresence();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      setOffline();
    }
  }

  StreamSubscription? _presenceSubscription;
  Timer? _presenceHeartbeatTimer;

  // PRESENCE
  void setupPresence() {
    // 1. Cancel existing subscription to prevent duplicates
    _presenceSubscription?.cancel();
    _presenceHeartbeatTimer?.cancel();

    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    // Ensure connection is established when we have a user
    FirebaseDatabase.instance.goOnline();

    final database = FirebaseDatabase.instance;
    final myStatusRef = database.ref('status/$uid');
    final connectedRef = database.ref('.info/connected');

    _presenceSubscription = connectedRef.onValue.listen((event) async {
      final connected = event.snapshot.value as bool? ?? false;
      if (connected) {
        _relay.pollPendingSupabaseMessages();
        // CHECK PRIVACY SETTING FIRST
        final isVisible = await _isSettingEnabled('privacy_online_status');
        if (!isVisible) return;

        // On disconnect: set state to offline, timestamp
        // Added error handling to prevent crash on Permission Denied
        myStatusRef
            .onDisconnect()
            .update({'state': 'offline', 'last_changed': ServerValue.timestamp})
            .then(
              (_) => debugPrint('DEBUG: Presence onDisconnect setup success'),
            )
            .catchError((e) {
              debugPrint('DEBUG: Presence onDisconnect failed: $e');
            });

        // On connect: set state to online, timestamp, and attach IP Geo for SOC Map
        myStatusRef
            .update({'state': 'online', 'last_changed': ServerValue.timestamp})
            .then((_) {
              debugPrint('DEBUG: Set status to online success');
              _startPresenceHeartbeat(myStatusRef);
              _syncClientIpGeo(myStatusRef);
            })
            .catchError((e) {
              debugPrint('DEBUG: Set status to online failed: $e');
            });
      } else {
        _presenceHeartbeatTimer?.cancel();
        _relay.pollPendingSupabaseMessages();
      }
    });
  }

  Map<String, dynamic>? _cachedIpGeo;

  Future<void> _syncClientIpGeo(DatabaseReference myStatusRef) async {
    try {
      if (_cachedIpGeo == null) {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 4);
        final req = await client.getUrl(Uri.parse('https://ipwho.is/'));
        final res = await req.close().timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final body = await res.transform(utf8.decoder).join();
          final decoded = jsonDecode(body);
          if (decoded is Map && decoded['success'] != false) {
            final ip = decoded['ip']?.toString() ?? '';
            final lat = (decoded['latitude'] as num?)?.toDouble();
            final lon = (decoded['longitude'] as num?)?.toDouble();
            final country = decoded['country_code']?.toString() ?? '';
            final isp = (decoded['connection'] is Map)
                ? (decoded['connection']['isp']?.toString() ?? '')
                : '';
            if (ip.isNotEmpty && lat != null && lon != null) {
              _cachedIpGeo = {
                'ip': ip,
                'lat': country == 'IQ' ? 33.3152 : lat,
                'lon': country == 'IQ' ? 44.3661 : lon,
                if (country.isNotEmpty) 'country': country,
                if (isp.isNotEmpty) 'isp': isp,
              };
            }
          }
        }
        client.close();
      }
      if (_cachedIpGeo != null) {
        await myStatusRef.update({
          'state': 'online',
          'last_changed': ServerValue.timestamp,
          ..._cachedIpGeo!,
        });
      }
    } catch (_) {}
  }

  void _startPresenceHeartbeat(DatabaseReference myStatusRef) {
    _presenceHeartbeatTimer?.cancel();
    _presenceHeartbeatTimer =
        Timer.periodic(const Duration(seconds: 90), (timer) async {
      final uid = _auth.currentUser?.uid;
      if (uid == null) {
        timer.cancel();
        return;
      }
      final isVisible = await _isSettingEnabled('privacy_online_status');
      if (!isVisible) return;

      myStatusRef.update({
        'state': 'online',
        'last_changed': ServerValue.timestamp,
      }).catchError((_) {});
    });
  }

  Future<void> setOffline() async {
    _presenceHeartbeatTimer?.cancel();
    await _presenceSubscription?.cancel();
    _presenceSubscription = null;

    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    try {
      final myStatusRef = FirebaseDatabase.instance.ref('status/$uid');
      await myStatusRef.update({
        'state': 'offline',
        'last_changed': ServerValue.timestamp,
      });
      debugPrint('DEBUG: Explicitly set status to offline for $uid');
    } catch (_) {}
  }

  Stream<Map<String, dynamic>> getUserPresence(String uid) {
    if (uid.isEmpty) return const Stream.empty();
    return FirebaseDatabase.instance
        .ref('status/$uid')
        .onValue
        .map((event) {
          if (event.snapshot.value == null) return <String, dynamic>{};
          return Map<String, dynamic>.from(event.snapshot.value as Map);
        })
        .handleError((_) {})
        .asBroadcastStream();
  }

  // --- PRIVACY CONTROLS ---

  Future<void> updateOnlinePrivacy(bool isVisible) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    // 1. Save Setting
    await _local.saveUserSetting(uid, 'privacy_online_status', isVisible);

    // 2. Apply Immediately
    final myStatusRef = FirebaseDatabase.instance.ref('status/$uid');
    if (isVisible) {
      // Go Online
      await myStatusRef.update(<String, dynamic>{
        'state': 'online',
        'last_changed': ServerValue.timestamp,
      });
      await myStatusRef.onDisconnect().update(<String, dynamic>{
        'state': 'offline',
        'last_changed': ServerValue.timestamp,
      });
    } else {
      // Go Offline (Ghost Mode)
      await myStatusRef.onDisconnect().cancel();
      await myStatusRef
          .remove(); // Removes the status node entirely or set offline
    }
  }


  Future<bool> _isSettingEnabled(String key, {bool defaultValue = true}) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return defaultValue;
    final val = _local.getUserSetting(uid, key);
    if (val == null) return defaultValue;
    return val as bool;
  }

  Future<void> _autoUploadPublicKey() async {
    try {
      FirebaseDatabase.instance.goOnline();
    } catch (_) {}
    // Ensure our public key is on the relay for others to encrypt for us
    await _keyRepo.uploadMyPublicKey();
  }

  void _initializeInboxListener() {
    _relay.startInboxListening();
    _inboxSubscription = _relay.unifiedInboxStream.listen((packet) async {
      final String messageId = packet.messageId;
      final String senderId = packet.senderId;
      final data = packet.data;
      debugPrint(
        'DEBUG: Received Unified Relay Packet: key=$messageId from $senderId via ${packet.source}',
      );

      if (_blockedUsersCache.contains(senderId)) {
        debugPrint(
          'SECURITY ALERT: Dropping message $messageId from blocked user $senderId.',
        );
        await _relay.sendAck(senderId: senderId, messageId: messageId);
        await _relay.deleteFromRelay(messageId);
        return;
      }

      final currentUser = _auth.currentUser;
      if (currentUser == null) {
        debugPrint('DEBUG: No current user!');
        return;
      }

      final Map<String, dynamic> encryptedBundle = Map<String, dynamic>.from(
        data['payload'],
      );

      // Diagnostic pulse packets from the admin dashboard must be acknowledged
      // and dropped silently without triggering false missing_signature alerts.
      if (encryptedBundle['type'] == 'diagnostic_ping') {
        debugPrint('DEBUG: Diagnostic ping received ($messageId). Acknowledging silently.');
        await _relay.sendAck(senderId: senderId, messageId: messageId);
        await _relay.deleteFromRelay(messageId);
        return;
      }

      String? currentHash;

      try {
        // 1. Decrypt
        final myPrivateKey = await CryptoService().getPrivateKeyPem();
        if (myPrivateKey == null) {
          debugPrint('DEBUG: No private key found!');
          throw Exception('No Private Key found');
        }

        final decryptedText = await _attemptDecryption(
          encryptedBundle,
          myPrivateKey,
        );
        debugPrint('DEBUG: Message decrypted successfully.');

        // --- VERIFY SIGNATURE ---
        final signature = encryptedBundle['signature'] as String?;
        if (signature == null || signature.isEmpty) {
          debugPrint(
            'SECURITY ALERT: Missing Signature for message $messageId from $senderId. Dropping.',
          );
          SecurityTelemetryService.instance.logEvent(
            type: 'missing_signature',
            severity: 'high',
            targetUid: senderId,
            details: 'Message $messageId arrived without signature',
          );
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        final senderKey = await _keyRepo.getUserPublicKey(senderId);
        if (senderKey == null || senderKey.isEmpty) {
          debugPrint(
            'SECURITY ALERT: No trusted public key for sender $senderId. Dropping.',
          );
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        try {
          // The signature MUST be valid for the decryptedText using the exact senderId's public key.
          final isValid = CryptoService().verifyString(
            decryptedText,
            signature,
            senderKey,
          );

          if (!isValid) {
            debugPrint(
              'SECURITY ALERT: Invalid Signature for message $messageId from $senderId. Dropping.',
            );
            SecurityTelemetryService.instance.logEvent(
              type: 'invalid_signature',
              severity: 'critical',
              targetUid: senderId,
              details: 'Tampered or forged signature on message $messageId',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }
          debugPrint('DEBUG: Signature Verified from $senderId');

          // --- SECURITY: REPLAY PROTECTION (DEDUPLICATION) ---
          final ciphertext = encryptedBundle['ciphertext'] as String?;
          if (ciphertext != null) {
            final hashBytes = sha256.convert(utf8.encode(ciphertext));
            currentHash = hashBytes.toString();

            if (_processingMessageHashes.contains(currentHash)) {
              debugPrint(
                'SECURITY ALERT: Message hash is already in flight. Dropping message $messageId.',
              );
              return;
            }

            final isDuplicate = await _local.isMessageHashProcessed(
              currentUser.uid,
              currentHash!,
            );
            if (isDuplicate) {
              debugPrint(
                'SECURITY ALERT: Duplicate message detected (replay protection). Dropping message $messageId from $senderId.',
              );
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }

            // Mark as in-flight
            _processingMessageHashes.add(currentHash!);
          }
          // ---------------------------------------------------
        } catch (e) {
          debugPrint(
            'SECURITY ALERT: Error verifying signature for message $messageId from $senderId: $e',
          );
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }
        // ------------------------

        // 2. Hydrate Message
        // We construct the roomId based on participants sorted
        // PARSE JSON PAYLOAD FIRST
        Map<String, dynamic> messagePayload = {};
        try {
          messagePayload = jsonDecode(decryptedText);
        } catch (e) {
          // Fallback for legacy plain text messages
          messagePayload = {'type': 'text', 'content': decryptedText};
        }

        debugPrint(
          'DEBUG: Decrypted payload parsed. type=${messagePayload['type']}',
        );

        // Determine Room ID (Group vs 1-on-1)
        String roomId;
        // CRITICAL FIX: Check for 'id' field first (used by group commands),
        // then 'groupId' (used by some messages), then fallback to 1-on-1
        if (messagePayload.containsKey('id') &&
            messagePayload['id'] != null &&
            messagePayload['id'].toString().startsWith('group_')) {
          roomId = messagePayload['id'];
          debugPrint('DEBUG: Resolved Group Room ID from "id" field: $roomId');
        } else if (messagePayload.containsKey('groupId')) {
          roomId = messagePayload['groupId'];
          debugPrint(
            'DEBUG: Resolved Group Room ID from "groupId" field: $roomId',
          );
        } else {
          roomId = _getRoomId(senderId, currentUser.uid);
          debugPrint(
            'DEBUG: Resolved 1-on-1 Room ID: $roomId (No group ID in payload)',
          );
        }
        debugPrint('DEBUG: Final Resolved Room ID: $roomId');

        String msgType = messagePayload['type'] ?? 'text';
        String msgContent = messagePayload['content'] ?? '';
        final replyToId = messagePayload['replyToId']; // Extract reply ID

        // --- SECURITY: VALIDATE GROUP MEMBERSHIP & EXISTENCE ---
        if (roomId.startsWith('group_')) {
          var groupRoom = _local.getConversation(currentUser.uid, roomId);

          // 1. Check if group exists (Prevents Zombie Groups)
          if (groupRoom == null) {
            // Try to sync if it's a valid group I'm in (e.g. missed invite or new group while offline)
            try {
              await _smartSyncGroup(roomId);
              groupRoom = _local.getConversation(currentUser.uid, roomId);
            } catch (e) {
              // Still null or kicked
            }

            // Allow 'group_create' to pass (invitation)
            if (groupRoom == null && msgType != 'group_create') {
              debugPrint(
                'SECURITY: Ignored message for deleted/unknown group $roomId (Type: $msgType)',
              );
              // Ack to remove from relay so we don't fetch it again
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }
          }

          if (groupRoom != null) {
            // 2. Check if sender is a participant (Prevents Removed Members from posting)
            var participants = List<String>.from(
              groupRoom['participants'] ?? [],
            );
            if (!participants.contains(senderId)) {
              debugPrint(
                'SECURITY: Sender $senderId not in local participants. Attempting sync...',
              );
              // Attempt sync to fetch latest participants (Fix for "Messages from new members not appearing")
              try {
                await _smartSyncGroup(roomId);
                final updatedRoom = _local.getConversation(
                  currentUser.uid,
                  roomId,
                );
                participants = List<String>.from(
                  updatedRoom?['participants'] ?? [],
                );
              } catch (e) {
                debugPrint('DEBUG: Sync failed during participant check: $e');
              }

              if (!participants.contains(senderId)) {
                debugPrint(
                  'SECURITY: Blocked unauthorized message from $senderId in group $roomId (Not a participant)',
                );
                await _relay.sendAck(senderId: senderId, messageId: messageId);
                await _relay.deleteFromRelay(messageId);
                return;
              }
            }
          }
        }
        // -------------------------------------------------------

        // --- NEW: DELETE CONVERSATION COMMAND ---
        if (msgType == 'delete_conversation') {
          debugPrint(
            'DEBUG: Received DELETE_CONVERSATION command for room $roomId',
          );
          final myId = currentUser.uid;
          final cmdTimestamp =
              _asInt(messagePayload['timestamp']) ?? _asInt(data['timestamp']);

          await _local.deleteConversation(
            myId,
            roomId,
            forEveryone: true,
            deletedAtTimestamp: cmdTimestamp,
          );

          // Send ACK so relay deletes the command
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }
        // ----------------------------------------
        // --- NEW: SCREENSHOT PROTECTION COMMAND ---
        if (msgType == 'cmd_screenshot_protection_request') {
          debugPrint(
            'DEBUG: Received SCREENSHOT_PROTECTION_REQUEST from $senderId for $roomId: $msgContent',
          );
          final enabled = msgContent == '1' || msgContent == 'true';
          final myId = currentUser.uid;

          // Update Local: Enforced Remote Protection
          final room =
              _local.getConversation(myId, roomId) ??
              <String, dynamic>{
                'id': roomId,
                'unreadCount': 0,
                'lastMessage': '',
                'lastMessageTime': DateTime.now().millisecondsSinceEpoch,
              };
          room['isRemoteProtectionEnforced'] = enabled;
          await _local.updateConversation(myId, roomId, room);

          // ACK and Delete
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }
        // ----------------------------------------

        // --- NEW: GROUP CREATE COMMAND ---
        if (msgType == 'group_create') {
          debugPrint('DEBUG: Received GROUP_CREATE command for $roomId');

          final groupPayload = messagePayload;
          final existingGroup = _local.getConversation(
            currentUser.uid,
            groupPayload['id'],
          );

          if (existingGroup != null) {
            debugPrint(
              'SECURITY ALERT: GROUP_CREATE received for an existing group. Dropping to prevent hijack/overwrite.',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          final groupId = groupPayload['id'];
          if (groupId == null) return;

          try {
            final groupDoc = await _firestore
                .collection('group_chats')
                .doc(groupId)
                .get();
            if (!groupDoc.exists) {
              debugPrint(
                'SECURITY ALERT: Received group_create for non-existent Firestore group $groupId. Dropping.',
              );
              return; // Do NOT ACK. Let it retry later if Firestore is lagging.
            }

            final data = groupDoc.data()!;
            final realAdmins = List<String>.from(data['admins'] ?? []);
            final realParticipants = List<String>.from(
              data['participants'] ?? [],
            );

            if (!realAdmins.contains(senderId)) {
              debugPrint(
                'SECURITY ALERT: Sender $senderId is not an admin in Firestore. Forged invite!',
              );
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }

            if (!realParticipants.contains(currentUser.uid)) {
              debugPrint(
                'SECURITY ALERT: I am not in the real participants list in Firestore. Forged invite!',
              );
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }

            Map<String, List<String>>? parsedPerms;
            if (data['adminPermissions'] != null) {
              parsedPerms = {};
              final rawPerms = data['adminPermissions'] as Map;
              for (final entry in rawPerms.entries) {
                parsedPerms[entry.key.toString()] = List<String>.from(
                  entry.value,
                );
              }
            }

            // Build local room mixing secure Firestore data and benign Payload metadata
            final groupRoom = ChatRoom(
              id: groupId,
              participants: realParticipants, // FROM FIRESTORE
              lastMessage: 'تمت دعوتك للمجموعة',
              lastMessageTime: DateTime.now(),
              unreadCounts: {
                currentUser.uid: 1,
              }, // Mark as unread so they notice
              isGroup: true,
              groupName:
                  data['groupName'] ??
                  _readFieldText(groupPayload, const [
                    'groupName',
                    'name',
                    'title',
                  ]),
              groupIcon:
                  data['groupIcon'] ??
                  _readFieldText(groupPayload, const [
                    'groupIcon',
                    'icon',
                    'imageUrl',
                  ]),
              description:
                  data['description'] ??
                  _readFieldText(groupPayload, const ['description', 'desc']),
              admins: realAdmins, // FROM FIRESTORE
              deletedBy: [],
              isPublic: data['isPublic'] ?? groupPayload['isPublic'] ?? false,
              onlyAdminsCanPost:
                  data['onlyAdminsCanPost'] ??
                  groupPayload['onlyAdminsCanPost'] ??
                  false,
              groupHandle:
                  data['groupHandle'] ??
                  _readFieldText(groupPayload, const ['groupHandle', 'handle']),
              createdBy:
                  data['createdBy'] ??
                  senderId, // FROM FIRESTORE (or fallback to creator)
              adminPermissions: parsedPerms, // FROM FIRESTORE
              category: _readFieldText(groupPayload, const [
                'category',
                'groupCategory',
                'channelCategory',
                'categoryName',
                'category_name',
                'section',
                'sectionName',
                'section_name',
              ]),
              source: _readFieldText(groupPayload, const [
                'source',
                'sourceName',
                'source_name',
                'provider',
                'providerName',
                'provider_name',
                'playlist',
              ]),
            );

            await _local.updateConversation(
              currentUser.uid,
              groupId,
              groupRoom.toMap(),
            );

            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          } catch (e) {
            debugPrint(
              'ERROR: Failed to verify group_create from Firestore: $e',
            );
            // Do NOT ACK. Might be a network issue. Let Relay retry later.
            return;
          }
        }
        // ----------------------------------------

        // --- NEW: GROUP UPDATE COMMAND ---
        if (msgType == 'group_update') {
          debugPrint('DEBUG: Received GROUP_UPDATE for $roomId');
          final room = _local.getConversation(currentUser.uid, roomId);
          if (room != null) {
            if (!_hasGroupPermission(
              senderId,
              room,
              requiredPerm: 'change_info',
            )) {
              debugPrint(
                'SECURITY ALERT: Unauthorized GROUP_UPDATE from $senderId. Dropping.',
              );
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }
            final newRoom = Map<String, dynamic>.from(room);
            if (messagePayload['name'] != null) {
              newRoom['groupName'] = messagePayload['name'];
            }
            if (messagePayload['description'] != null) {
              newRoom['description'] = messagePayload['description'];
            }
            if (messagePayload['icon'] != null) {
              newRoom['groupIcon'] = messagePayload['icon'];
            }
            if (messagePayload['groupHandle'] != null) {
              newRoom['groupHandle'] = messagePayload['groupHandle'];
            }
            final updatedCategory = _readFieldText(messagePayload, const [
              'category',
              'groupCategory',
              'channelCategory',
              'categoryName',
              'category_name',
              'section',
              'sectionName',
              'section_name',
            ]);
            if (updatedCategory != null) {
              newRoom['category'] = updatedCategory;
            }
            final updatedSource = _readFieldText(messagePayload, const [
              'source',
              'sourceName',
              'source_name',
              'provider',
              'providerName',
              'provider_name',
              'playlist',
            ]);
            if (updatedSource != null) {
              newRoom['source'] = updatedSource;
            }
            if (messagePayload['isPublic'] != null) {
              newRoom['isPublic'] = messagePayload['isPublic'];
            }
            if (messagePayload['onlyAdminsCanPost'] != null) {
              newRoom['onlyAdminsCanPost'] =
                  messagePayload['onlyAdminsCanPost'];
            }
            await _local.updateConversation(currentUser.uid, roomId, newRoom);
          }
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // --- NEW: GROUP MEMBER ADD ---
        if (msgType == 'group_member_add') {
          debugPrint('DEBUG: Received GROUP_MEMBER_ADD for $roomId');
          final room = _local.getConversation(currentUser.uid, roomId);
          if (room != null) {
            if (!_hasGroupPermission(
              senderId,
              room,
              requiredPerm: 'add_members',
            )) {
              debugPrint(
                'SECURITY ALERT: Unauthorized GROUP_MEMBER_ADD from $senderId. Dropping.',
              );
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }
            final addedIds = List<String>.from(
              messagePayload['added_ids'] ?? [],
            );
            final participants = List<String>.from(room['participants'] ?? []);

            // Merge unique
            final Set<String> unique = {...participants, ...addedIds};
            room['participants'] = unique.toList();

            await _local.updateConversation(currentUser.uid, roomId, room);
          }

          // إضافة رسالة نظام محلية (System Message)
          final addedIds = List<String>.from(messagePayload['added_ids'] ?? []);
          if (addedIds.isNotEmpty) {
            await _saveLocalSystemMessage(roomId, 'تمت إضافة أعضاء جدد');
          }

          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // --- NEW: GROUP MEMBER REMOVE ---
        if (msgType == 'group_member_remove') {
          debugPrint('DEBUG: Received GROUP_MEMBER_REMOVE for $roomId');
          final targetId = messagePayload['removed_id'];
          debugPrint(
            'DEBUG: Target removed_id=$targetId, currentUser.uid=${currentUser.uid}',
          );

          final room = _local.getConversation(currentUser.uid, roomId);
          if (room != null) {
            // --- SECURITY: SEPARATE SELF-LEAVE FROM ADMIN REMOVE ---
            if (senderId == targetId) {
              // Legitimate self-leave path
              debugPrint('DEBUG: Self-leave requested by $senderId');
            } else {
              // Must be authorized admin
              if (!_hasGroupPermission(
                senderId,
                room,
                requiredPerm: 'remove_members',
              )) {
                debugPrint(
                  'SECURITY ALERT: Unauthorized GROUP_MEMBER_REMOVE from $senderId. Dropping.',
                );
                await _relay.sendAck(senderId: senderId, messageId: messageId);
                await _relay.deleteFromRelay(messageId);
                return;
              }
            }
          }

          if (targetId == currentUser.uid) {
            // I was removed (or I left) -> Delete chat
            if (senderId == targetId) {
              debugPrint(
                'DEBUG: I left group $roomId voluntarily, deleting conversation',
              );
            } else {
              debugPrint(
                'DEBUG: I was removed from group $roomId by admin $senderId, deleting conversation',
              );
            }
            await _local.deleteConversation(currentUser.uid, roomId);
            debugPrint('DEBUG: Conversation $roomId deleted successfully');
          } else {
            // Someone else was removed
            debugPrint(
              'DEBUG: Someone else ($targetId) was removed, updating participants',
            );
            if (room != null) {
              final participants = List<String>.from(
                room['participants'] ?? [],
              );
              participants.remove(targetId);
              room['participants'] = participants;
              // Also remove from admins if they were one
              final admins = List<String>.from(room['admins'] ?? []);
              admins.remove(targetId);
              room['admins'] = admins;

              await _local.updateConversation(currentUser.uid, roomId, room);
              debugPrint('DEBUG: Updated group $roomId participants');
            }

            // إضافة رسالة نظام محلية عند مغادرة شخص آخر
            final user = await getUserData(targetId);
            final name = user?.displayName ?? 'ط¹ط¶ظˆ';
            await _saveLocalSystemMessage(roomId, '$name غادر المجموعة');
          }
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // --- NEW: GROUP ADMIN UPDATE ---
        if (msgType == 'group_admin_update') {
          debugPrint('DEBUG: Received GROUP_ADMIN_UPDATE for $roomId');
          final room = _local.getConversation(currentUser.uid, roomId);
          if (room != null) {
            if (!_hasGroupPermission(
              senderId,
              room,
              requiredPerm: 'manage_admins',
            )) {
              debugPrint(
                'SECURITY ALERT: Unauthorized GROUP_ADMIN_UPDATE from $senderId. Dropping.',
              );
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }
            final targetId = messagePayload['target_id'];
            final isPromote = messagePayload['is_promote'] ?? true;
            final admins = List<String>.from(room['admins'] ?? []);

            if (isPromote) {
              if (!admins.contains(targetId)) admins.add(targetId);

              // FIX: Assign default permissions so the new admin can actually DO things
              final perms =
                  (room['adminPermissions'] as Map?)?.map(
                    (key, value) => MapEntry(
                      key.toString(),
                      List<String>.from(value ?? []),
                    ),
                  ) ??
                  {};
              if (!perms.containsKey(targetId)) {
                perms[targetId] = [
                  'change_info',
                  'add_members',
                  'remove_members',
                  'manage_admins', // Default full access
                ];
                room['adminPermissions'] = perms;
              }
            } else {
              admins.remove(targetId);
              // Remove permissions on demote
              final perms =
                  (room['adminPermissions'] as Map?)?.map(
                    (key, value) => MapEntry(
                      key.toString(),
                      List<String>.from(value ?? []),
                    ),
                  ) ??
                  {};
              perms.remove(targetId);
              room['adminPermissions'] = perms;
            }
            room['admins'] = admins;
            await _local.updateConversation(currentUser.uid, roomId, room);
          }
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // --- NEW: GROUP ADMIN PERMS UPDATE ---
        if (msgType == 'group_admin_perms_update') {
          debugPrint('DEBUG: Received GROUP_ADMIN_PERMS_UPDATE for $roomId');
          final room = _local.getConversation(currentUser.uid, roomId);
          if (room != null) {
            if (!_hasGroupPermission(
              senderId,
              room,
              requiredPerm: 'manage_admins',
            )) {
              debugPrint(
                'SECURITY ALERT: Unauthorized GROUP_ADMIN_PERMS_UPDATE from $senderId. Dropping.',
              );
              await _relay.sendAck(senderId: senderId, messageId: messageId);
              await _relay.deleteFromRelay(messageId);
              return;
            }
            final targetId = messagePayload['target_id'];
            final permissions = List<String>.from(
              messagePayload['permissions'] ?? [],
            );

            final perms =
                (room['adminPermissions'] as Map?)?.map(
                  (key, value) =>
                      MapEntry(key.toString(), List<String>.from(value ?? [])),
                ) ??
                {};

            perms[targetId] = permissions;
            room['adminPermissions'] = perms;

            await _local.updateConversation(currentUser.uid, roomId, room);
          }
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }
        // ----------------------------------------

        // CHECK FOR DELETE COMMAND
        if (msgType == 'delete') {
          final idToDelete = messagePayload['id']?.toString() ?? msgContent;

          if (idToDelete != null && idToDelete.isNotEmpty) {
            debugPrint('DEBUG: Processing DELETE command for $idToDelete');
            await _local.deleteMessage(currentUser.uid, roomId, idToDelete);
          }

          // ALWAYS ACK/DELETE/RETURN for delete type to prevent fall-through
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // CHECK FOR EDIT COMMAND
        if (msgType == 'edit') {
          final targetMessageId =
              replyToId; // We use replyToId as target for edits
          final newText = msgContent;

          if (targetMessageId != null && newText.isNotEmpty) {
            debugPrint('DEBUG: Processing EDIT for message $targetMessageId');
            await _local.updateMessage(
              currentUser.uid,
              roomId,
              targetMessageId,
              {'text': newText, 'isEdited': true},
            );
          }

          // Always ack/delete
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // CHECK FOR REACTION COMMAND
        if (msgType == 'reaction') {
          final targetMessageId =
              replyToId; // reaction targets a message via replyToId
          final emoji = msgContent;

          // ⚠️ Skip if this is my own reaction (already added locally)
          if (senderId == currentUser.uid) {
            debugPrint(
              'DEBUG: Skipping my own reaction (already applied locally)',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          if (targetMessageId != null && emoji.isNotEmpty) {
            debugPrint(
              'DEBUG: Processing REACTION $emoji for message $targetMessageId',
            );

            // Get the target message
            final messages = await _local.getMessages(currentUser.uid, roomId);
            final targetMsg = messages.firstWhere(
              (m) => m['id'] == targetMessageId,
              orElse: () => <String, dynamic>{},
            );

            if (targetMsg.isNotEmpty) {
              // Update reactions map - safe casting
              final existingReactions = targetMsg['reactions'];
              final reactions = <String, String>{};

              if (existingReactions != null && existingReactions is Map) {
                existingReactions.forEach((key, value) {
                  reactions[key.toString()] = value.toString();
                });
              }

              reactions[senderId] = emoji;

              // Update message with new reaction
              await _local.updateMessage(
                currentUser.uid,
                roomId,
                targetMessageId,
                {'reactions': reactions},
              );

              debugPrint('DEBUG: Reaction added successfully');
            }
          } else {
            debugPrint(
              'DEBUG: Invalid reaction payload (missing target/emoji)',
            );
          }

          // ALWAYS ACK/DELETE/RETURN for reaction type
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // --- JOIN REQUEST ---
        if (msgType == 'join_request') {
          final requesterName = messagePayload['requesterName'] ?? 'Unknown';
          debugPrint(
            'DEBUG: Join request from $requesterName for group $roomId',
          );

          // Store in Local ChatRoom pendingRequests (for Admins)
          final room = _local.getConversation(currentUser.uid, roomId);
          if (room != null) {
            final pending = List<String>.from(room['pendingRequests'] ?? []);
            final requesterId = messagePayload['requesterId'];
            if (requesterId != null && !pending.contains(requesterId)) {
              pending.add(requesterId);
              room['pendingRequests'] = pending;
              await _local.updateConversation(currentUser.uid, roomId, room);

              // Show notification/message only if first request?
              // Actually we can just silently add to list, UI badges will update.
            }
          }

          // Don't save system message to avoid clutter.
          // Real-time badge update relies on LocalStorage update above.

          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // CHECK FOR READ RECEIPT
        if (msgType == 'read_receipt') {
          final targetRoomId = msgContent;
          debugPrint(
            'DEBUG: Processing READ RECEIPT from $senderId for room $targetRoomId',
          );

          // Update local messages: Add senderId to 'readBy' for messages in this room
          // We assume this means "User has seen the conversation up to now"
          await _local.markMessagesAsReadByOther(currentUser.uid, targetRoomId);

          // Force UI update by explicitly updating the last message
          try {
            // Small delay to ensure batch update is committed
            await Future.delayed(const Duration(milliseconds: 50));

            final msgs = await _local.getMessages(
              currentUser.uid,
              targetRoomId,
            );
            if (msgs.isNotEmpty) {
              final lastMsg = Map<String, dynamic>.from(msgs.first);
              // Force status update to ensure a change is detected by the stream
              if (lastMsg['status'] != 'read') {
                lastMsg['status'] = 'read';
              }
              await _local.saveMessage(currentUser.uid, targetRoomId, lastMsg);
            }
          } catch (e) {
            debugPrint('DEBUG: Error forcing read receipt update: $e');
          }

          // Ack/Delete
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // --- NEW: FILE RESYNC PROTOCOL ---
        if (msgType == 'file_request') {
          final targetMessageId = messagePayload['targetMessageId']?.toString();
          final reqRoomId = messagePayload['roomId']?.toString() ?? roomId;
          debugPrint(
            'DEBUG: Processing FILE_REQUEST for message $targetMessageId in room $reqRoomId',
          );

          if (targetMessageId != null && targetMessageId.isNotEmpty) {
            final msgs = await _local.getMessages(currentUser.uid, reqRoomId);
            final msg = msgs.firstWhere(
              (m) => m['id']?.toString() == targetMessageId,
              orElse: () => <String, dynamic>{},
            );

            bool fileSent = false;
            if (msg.isNotEmpty) {
              String? localPath =
                  (msg['imageUrl'] ?? msg['audioUrl'] ?? msg['fileUrl'])
                      ?.toString();
              if (localPath != null && localPath.isNotEmpty) {
                final resolvedFile = await _resolveLocalMediaFile(localPath);

                if (resolvedFile != null && await resolvedFile.exists()) {
                  final fileType = msg['type']?.toString() ?? 'file';
                  final fileName =
                      msg['fileName']?.toString() ??
                      resolvedFile.path.split(RegExp(r'[/\\]')).last;
                  final fileSize = await resolvedFile.length();
                  final origSenderId =
                      msg['senderId']?.toString() ?? currentUser.uid;
                  final origTimestamp =
                      _asInt(msg['timestamp']) ??
                      DateTime.now().millisecondsSinceEpoch;

                  if (fileSize > 1024 * 1024 ||
                      (fileType == 'file' && fileSize > 500 * 1024)) {
                    await _sendFileInChunks(
                      reqRoomId,
                      targetMessageId,
                      resolvedFile,
                      fileName,
                      originalType: fileType,
                      isResyncResponse: true,
                      originalSenderId: origSenderId,
                      originalTimestamp: origTimestamp,
                    );
                  } else {
                    await _sendEncryptedContent(
                      reqRoomId,
                      resolvedFile.path,
                      fileType,
                      messageId: targetMessageId,
                      fileName: fileName,
                      isResyncResponse: true,
                      extraPayload: {
                        'isResyncResponse': true,
                        'originalSenderId': origSenderId,
                        'originalTimestamp': origTimestamp,
                        'fileSize': fileSize,
                      },
                    );
                  }

                  fileSent = true;
                  debugPrint(
                    'DEBUG: File found, initiating resync for $targetMessageId',
                  );
                }
              }
            }

            if (!fileSent) {
              debugPrint(
                'DEBUG: File not found locally. Sending file_not_found relay to requester.',
              );
              final notFoundMsgId =
                  '${DateTime.now().millisecondsSinceEpoch}_nf';
              await _sendEncryptedContent(
                reqRoomId,
                '',
                'file_not_found',
                messageId: notFoundMsgId,
                isResyncResponse: true,
                extraPayload: {'targetMessageId': targetMessageId},
              );
            }
          }

          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        if (msgType == 'file_not_found') {
          final targetMessageId = messagePayload['targetMessageId']?.toString();
          debugPrint(
            'DEBUG: Received FILE_NOT_FOUND for message $targetMessageId',
          );
          if (targetMessageId != null && targetMessageId.isNotEmpty) {
            await _local.updateMessage(
              currentUser.uid,
              roomId,
              targetMessageId,
              {'status': 'permanently_lost'},
            );
          }
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // --- NEW: CHUNKED FILE TRANSFER ---
        if (msgType == 'file_header') {
          debugPrint('DEBUG: Received FILE_HEADER for $messageId');
          final fileId = messagePayload['fileId']?.toString();
          final fileName = messagePayload['fileName']?.toString();
          final fileType = messagePayload['fileType']?.toString() ?? 'file';
          final fileSize = messagePayload['fileSize'] is int
              ? messagePayload['fileSize'] as int
              : int.tryParse(messagePayload['fileSize'].toString()) ?? 0;
          final chunks = messagePayload['chunks'] is int
              ? messagePayload['chunks'] as int
              : int.tryParse(messagePayload['chunks'].toString()) ?? 1;
          final chunkSize = messagePayload['chunkSize'] is int
              ? messagePayload['chunkSize'] as int
              : int.tryParse(messagePayload['chunkSize'].toString()) ??
                    (512 * 1024);
          final fileHash = messagePayload['fileHash'] ?? '';

          // --- SECURITY: METADATA VALIDATION ---
          if (fileId == null || fileName == null) {
            debugPrint('SECURITY ALERT: Missing fileId or fileName. Dropping.');
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          // Never recreate a locally deleted message
          if (await _local.isMessageDeletedForever(
            currentUser.uid,
            roomId,
            fileId,
          )) {
            debugPrint(
              'DEBUG: Dropping FILE_HEADER for locally deleted message $fileId',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          if (fileSize <= 0 || fileSize > _maxFileSize) {
            debugPrint(
              'SECURITY ALERT: Invalid file size $fileSize. Max is $_maxFileSize. Dropping.',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          if (chunks <= 0 || chunks > _maxChunks) {
            debugPrint(
              'SECURITY ALERT: Invalid chunk count $chunks. Max is $_maxChunks. Dropping.',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          if (chunkSize <= 0 || chunkSize > _maxChunkSize) {
            debugPrint(
              'SECURITY ALERT: Invalid chunk size $chunkSize. Max is $_maxChunkSize. Dropping.',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          // --- SECURITY: MATHEMATICAL CONSISTENCY (BUG-03) ---
          final expectedChunks = (fileSize / chunkSize).ceil();
          if (chunks != expectedChunks) {
            debugPrint(
              'SECURITY ALERT: Invalid chunks math ($chunks != $expectedChunks). Dropping.',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          // --- SECURITY: REQUIRED CHECKSUM (BUG-04) ---
          final fileHashStr = fileHash.toString();
          if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(fileHashStr)) {
            debugPrint(
              'SECURITY ALERT: Missing or invalid SHA-256 fileHash. Dropping.',
            );
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }
          final normalizedFileHash = fileHashStr.toLowerCase();

          // --- SECURITY: DUPLICATE HEADER HANDLING ---
          if (_activeDownloads.containsKey(fileId)) {
            if (_downloadTotalChunks[fileId] == chunks &&
                _downloadChunkSizes[fileId] == chunkSize &&
                _downloadExpectedHashes[fileId] == normalizedFileHash &&
                _downloadFileNames[fileId] == fileName) {
              debugPrint(
                'DEBUG: Benign duplicate FILE_HEADER for $fileId. Ignoring.',
              );
            } else {
              debugPrint(
                'SECURITY ALERT: Conflicting duplicate FILE_HEADER for $fileId. Dropping.',
              );
            }
            await _relay.sendAck(senderId: senderId, messageId: messageId);
            await _relay.deleteFromRelay(messageId);
            return;
          }

          // Create Placeholder Message or Update Existing (for resync)
          final dir = await getApplicationDocumentsDirectory();
          final tempPath = '${dir.path}/${fileId}_temp';

          // Initialize Download State
          final file = await File(tempPath).open(mode: FileMode.write);
          _activeDownloads[fileId] = file;
          _downloadReceivedChunks[fileId] = <int>{};
          _downloadTotalChunks[fileId] = chunks;
          _downloadChunkSizes[fileId] = chunkSize;
          _downloadExpectedHashes[fileId] = normalizedFileHash;
          _downloadFileNames[fileId] = fileName;
          _downloadFileTypes[fileId] = fileType;

          final existingMsg = await _local.getMessageRaw(
            currentUser.uid,
            roomId,
            fileId,
          );

          final resolvedSenderId =
              existingMsg?['senderId']?.toString() ??
              messagePayload['originalSenderId']?.toString() ??
              senderId;
          final bool isHeaderResync =
              existingMsg != null || messagePayload['isResyncResponse'] == true;
          final headerClearedAt = await _local.getConversationClearedAt(
            currentUser.uid,
            roomId,
          );
          int resolvedTimestamp =
              _asInt(existingMsg?['timestamp']) ??
              _asInt(messagePayload['originalTimestamp']) ??
              _asInt(data['timestamp']) ??
              DateTime.now().millisecondsSinceEpoch;
          if (!isHeaderResync &&
              headerClearedAt > 0 &&
              resolvedTimestamp <= headerClearedAt) {
            resolvedTimestamp = headerClearedAt + 1;
          }
          final resolvedType = existingMsg?['type']?.toString() ?? fileType;

          final message = {
            if (existingMsg != null) ...existingMsg,
            'id': fileId,
            'senderId': resolvedSenderId,
            'text': existingMsg?['text']?.toString() ?? '',
            'fileName': fileName,
            'fileSize': fileSize,
            'transferProgress': 0.0,
            'fileId': fileId,
            'timestamp': resolvedTimestamp,
            'isRead': existingMsg?['isRead'] ?? false,
            'type': resolvedType,
            'replyToId': existingMsg?['replyToId'] ?? replyToId,
            'replySnapshot':
                existingMsg?['replySnapshot'] ??
                messagePayload['replySnapshot'],
            'status': 'receiving',
          };

          if (!isHeaderResync) {
            await _local.clearConversationDeletion(currentUser.uid, roomId);
            if (!roomId.startsWith('group_')) {
              _markConversationActive(senderId);
            }
          }

          await _local.saveMessage(currentUser.uid, roomId, message);

          if (!isHeaderResync) {
            String previewText = '📁 ملف: $fileName';
            if (resolvedType == 'image') previewText = '📷 صورة';
            if (resolvedType == 'audio' || resolvedType == 'voice') {
              previewText = '🎤 رسالة صوتية';
            }
            await _updateLocalConversation(
              roomId,
              previewText,
              DateTime.fromMillisecondsSinceEpoch(resolvedTimestamp),
              incrementUnread: true,
              allowReopen: true,
            );
          }

          // Drain chunks that were authenticated but arrived before the header.
          final pendingChunks = _pendingFileChunks.remove(fileId);
          _pendingFileChunkBytes.remove(fileId);
          if (pendingChunks != null) {
            for (final pendingChunk in pendingChunks.values) {
              final pendingData = pendingChunk['chunkData'];
              final pendingIndex = _asInt(pendingChunk['chunkIndex']);
              if (pendingData is String && pendingIndex != null) {
                await _writeIncomingFileChunk(
                  roomId,
                  fileId,
                  pendingData,
                  pendingIndex,
                );
              }
              if (!_activeDownloads.containsKey(fileId)) break;
            }
          }

          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        if (msgType == 'file_chunk') {
          final fileId = messagePayload['fileId']?.toString();
          final chunkData = messagePayload['chunkData'];
          final chunkIndex = _asInt(messagePayload['chunkIndex']);

          if (fileId != null && chunkData is String && chunkIndex != null) {
            if (_activeDownloads.containsKey(fileId)) {
              await _writeIncomingFileChunk(
                roomId,
                fileId,
                chunkData,
                chunkIndex,
              );
            } else {
              if (!_pendingFileChunks.containsKey(fileId) &&
                  _pendingFileChunks.length >= _maxPendingFileTransfers) {
                _pendingFileChunks.remove(_pendingFileChunks.keys.first);
              }
              final pending = _pendingFileChunks.putIfAbsent(
                fileId,
                () => <int, Map<String, dynamic>>{},
              );
              final encodedBytes = chunkData.length;
              final currentPendingBytes = _pendingFileChunkBytes[fileId] ?? 0;
              if (pending.length < _maxChunks &&
                  currentPendingBytes + encodedBytes <=
                      _maxPendingBytesPerTransfer) {
                if (!pending.containsKey(chunkIndex)) {
                  pending[chunkIndex] = <String, dynamic>{
                    'chunkData': chunkData,
                    'chunkIndex': chunkIndex,
                  };
                  _pendingFileChunkBytes[fileId] =
                      currentPendingBytes + encodedBytes;
                }
              }
              debugPrint(
                'DEBUG: Buffered file chunk $chunkIndex for $fileId until header arrives',
              );
            }
          } else {
            debugPrint('SECURITY ALERT: Malformed file chunk. Dropping.');
          }

          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // UNKNOWN/CONTROL TYPE GUARD
        if (!['text', 'image', 'audio', 'voice', 'file'].contains(msgType) &&
            !_isAttachmentType(msgType)) {
          debugPrint(
            'DEBUG: Unknown message type caught: $msgType. Skipping save.',
          );
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // Never resurrect a locally deleted message
        if (await _local.isMessageDeletedForever(
          currentUser.uid,
          roomId,
          messageId,
        )) {
          debugPrint(
            'DEBUG: Dropping incoming message $messageId (deleted locally)',
          );
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        // Check if this is a resync of an already existing message
        final existingMsg = await _local.getMessageRaw(
          currentUser.uid,
          roomId,
          messageId,
        );
        final bool isResyncPayload =
            existingMsg != null || messagePayload['isResyncResponse'] == true;

        String text = '';
        String? imageUrl;
        String? audioUrl;

        if (msgType == 'text') text = msgContent;
        if (msgType == 'image') {
          imageUrl = await _saveBase64ToFile(msgContent, 'image');
        }
        if (msgType == 'audio' || msgType == 'voice') {
          audioUrl = await _saveBase64ToFile(msgContent, 'audio');
        }

        String? fileUrl;
        String? fileName = messagePayload['fileName']?.toString();
        if (msgType == 'file' || _isAttachmentType(msgType)) {
          fileUrl = await _saveBase64ToFile(
            msgContent,
            'file',
            fileName: fileName,
          );
        }

        // Guard against empty/failed payload saves
        if (msgType == 'text' && text.trim().isEmpty) {
          await _relay.sendAck(senderId: senderId, messageId: messageId);
          await _relay.deleteFromRelay(messageId);
          return;
        }

        final resolvedSenderId =
            existingMsg?['senderId']?.toString() ??
            messagePayload['originalSenderId']?.toString() ??
            senderId;
        final localClearedAt = await _local.getConversationClearedAt(
          currentUser.uid,
          roomId,
        );
        int resolvedTimestamp =
            _asInt(existingMsg?['timestamp']) ??
            _asInt(messagePayload['originalTimestamp']) ??
            _asInt(data['timestamp']) ??
            DateTime.now().millisecondsSinceEpoch;
        if (!isResyncPayload &&
            localClearedAt > 0 &&
            resolvedTimestamp <= localClearedAt) {
          resolvedTimestamp = localClearedAt + 1;
        }

        final message = <String, dynamic>{
          if (existingMsg != null) ...existingMsg,
          'id': messageId,
          'senderId': resolvedSenderId,
          'text': text,
          'imageUrl': imageUrl ?? existingMsg?['imageUrl'],
          'audioUrl': audioUrl ?? existingMsg?['audioUrl'],
          'fileUrl': fileUrl ?? existingMsg?['fileUrl'],
          'fileName': fileName ?? existingMsg?['fileName'],
          'fileSize': messagePayload['fileSize'] ?? existingMsg?['fileSize'],
          'timestamp': resolvedTimestamp,
          'isRead': existingMsg?['isRead'] ?? isResyncPayload,
          'type': existingMsg?['type'] ?? msgType,
          'replyToId': existingMsg?['replyToId'] ?? replyToId,
          'replySnapshot':
              existingMsg?['replySnapshot'] ?? messagePayload['replySnapshot'],
          'status': 'sent',
        };

        // 3. Save Local
        debugPrint(
          'DEBUG: Saving message locally to ${currentUser.uid}/$roomId (isResync=$isResyncPayload)',
        );

        if (!isResyncPayload) {
          await _local.clearConversationDeletion(currentUser.uid, roomId);
        }

        if (!roomId.startsWith('group_')) {
          _markConversationActive(senderId);
        }

        await _local.saveMessage(currentUser.uid, roomId, message);

        // Only update conversation preview & unread count for genuinely new messages
        if (!isResyncPayload) {
          String previewText = text;
          if (msgType == 'image') previewText = '📷 صورة';
          if (msgType == 'audio' || msgType == 'voice') {
            previewText = '🎤 رسالة صوتية';
          }
          if (msgType == 'file') previewText = '📁 ملف: ${fileName ?? "مستند"}';

          await _updateLocalConversation(
            roomId,
            previewText,
            DateTime.fromMillisecondsSinceEpoch(resolvedTimestamp),
            incrementUnread: true,
            allowReopen: true,
          );
        }

        // 4. Send ACK
        await _relay.sendAck(senderId: senderId, messageId: messageId);

        // 5. Delete from Relay (Self-Cleanup)
        await _relay.deleteFromRelay(messageId);

        // --- SECURITY: REPLAY PROTECTION ---
        // Only mark processed after full success
        if (currentHash != null) {
          await _local.markMessageHashProcessed(currentUser.uid, currentHash!);
        }
      } catch (e) {
        debugPrint('DEBUG: Error processing relay message: $e');
        // If the error is fatal (like Block truncated/Decryption failure), we should delete the message
        // to prevent it from blocking the queue or causing repeat failures.
        // For now, we delete ALL failed messages to keep the inbox clean.
        // Ideally we would move to a Dead Letter Queue.
        try {
          debugPrint(
            'DEBUG: Deleting corrupted message $messageId from relay.',
          );
          await _relay.deleteFromRelay(messageId);
        } catch (delError) {
          debugPrint('DEBUG: Failed to delete corrupted message: $delError');
        }
      } finally {
        // --- SECURITY: REPLAY PROTECTION ---
        // Always clean up in-flight state to prevent memory leaks on returns
        if (currentHash != null) {
          _processingMessageHashes.remove(currentHash);
        }
      }
    });
  }

  // ---------------------------------------------------------------------------
  // HELPER: Save Base64 to Local File
  // ---------------------------------------------------------------------------
  Future<String> _saveBase64ToFile(
    String base64String,
    String type, {
    String? fileName,
  }) async {
    try {
      final bytes = base64Decode(base64String);
      final dir = await getApplicationDocumentsDirectory();
      String ext;
      if (fileName != null && fileName.contains('.')) {
        ext = fileName.split('.').last;
      } else {
        ext = type == 'audio' ? 'm4a' : (type == 'file' ? 'dat' : 'jpg');
      }

      final finalName = fileName != null
          ? '${DateTime.now().millisecondsSinceEpoch}_$fileName'
          : '${DateTime.now().millisecondsSinceEpoch}.$ext';

      final file = File('${dir.path}/$finalName');
      await file.writeAsBytes(bytes);
      debugPrint('DEBUG: Saved $type to ${file.path}');
      return file.path;
    } catch (e) {
      debugPrint('DEBUG: Failed to save Base64 to file: $e');
      return ''; // Fallback, though UI will show error
    }
  }

  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // UNIFIED SENDING LOGIC (Text & Media)
  // ---------------------------------------------------------------------------
  Future<void> _sendEncryptedContent(
    String roomId,
    String content, // Text or URL
    String type, { // 'text', 'image', 'audio', 'file'
    String? replyToId,
    Map<String, dynamic>? replySnapshot, // Snapshot of the replied message
    String? messageId, // Optional, enables optimistic updates
    String? fileName, // Added for files
    Map<String, dynamic>? extraPayload, // Added for flexibility (chunks)
    bool isResyncResponse = false,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    final isCommand =
        isResyncResponse ||
        [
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
        ].contains(type);

    if (!isCommand && !_sendRateLimiter.allow(myId)) {
      SecurityTelemetryService.instance.logEvent(
        type: 'rate_limit_exceeded',
        severity: 'medium',
        targetUid: myId,
        details: 'Outgoing message flood blocked in room $roomId',
      );
      throw Exception(
        'تم إرسال عدد كبير من الرسائل في وقت قصير، يرجى الانتظار قليلاً',
      );
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final finalMessageId = messageId ?? timestamp.toString();

    // 1. Determine Receivers (1-on-1 or Group Fan-out)
    List<String> receiverIds = [];

    final chatData = _local.getConversation(myId, roomId);
    final isGroup = chatData?['isGroup'] == true || roomId.startsWith('group_');

    if (isGroup) {
      final participants = List<String>.from(chatData?['participants'] ?? []);

      // CRITICAL CHECK: Am I still a member?
      if (!participants.contains(myId)) {
        debugPrint(
          'SECURITY BLOCK: User $myId is not in participants list of group $roomId. Sending blocked.',
        );
        return;
      }

      receiverIds = participants.where((id) => id != myId).toList();
    } else {
      // 1-on-1 fallback
      receiverIds = [_getReceiverIdFromRoom(roomId, myId)];

      // P2P Sync Persistence: Mark as active conversation (sending side)
      if (!isCommand &&
          receiverIds.isNotEmpty &&
          receiverIds.first != 'unknown') {
        _markConversationActive(receiverIds.first);
      }
    }

    if (receiverIds.isEmpty && isGroup) {
      debugPrint('DEBUG: Group has no other participants. Sending aborted.');
      return;
    }

    debugPrint(
      'DEBUG: Sending to ${receiverIds.length} receivers: $receiverIds',
    );
    debugPrint('DEBUG: GroupId Payload Flag: ${isGroup ? roomId : "NULL"}');

    // 2. Save Local (Pending/Sent) - SKIPPED FOR COMMANDS & RESYNC RESPONSES
    Map<String, dynamic>? localMsg;

    if (!isCommand) {
      // Map content to correct field
      String text = '';
      String? imageUrl;
      String? audioUrl;
      String? fileUrl;

      if (type == 'text') text = content;
      if (type == 'image') imageUrl = content;
      if (type == 'audio' || type == 'voice') audioUrl = content;
      if (type == 'file') fileUrl = content;

      localMsg = {
        'id': finalMessageId,
        'senderId': myId,
        'text': text,
        'imageUrl': imageUrl,
        'audioUrl': audioUrl,
        'fileUrl': fileUrl,
        'fileName': fileName,
        'timestamp': timestamp,
        'isRead': false,
        'type': type,
        'replyToId': replyToId,
        'replySnapshot': replySnapshot, // Store snapshot locally
        'status': 'pending',
      };

      if (type == 'text') {
        await _local.saveMessage(myId, roomId, localMsg);
        await _updateLocalConversation(roomId, content, DateTime.now());
      }
      // Image/Audio callers save their own initial state, we update later.
    }

    // 3. OFFLINE CHECK
    final connectivityResult = await Connectivity().checkConnectivity();
    final isOnline = connectivityResult.any(
      (r) => r == ConnectivityResult.mobile || r == ConnectivityResult.wifi,
    );

    if (!isOnline && !isCommand) {
      debugPrint('DEBUG: Offline. Message $finalMessageId queued as sending.');
      return;
    }

    // 4. Send Loop
    bool allFailed = true;

    for (final receiverId in receiverIds) {
      try {
        if (receiverId == 'unknown') continue;

        // Get Key
        final receiverKey = await _keyRepo.getUserPublicKey(receiverId);
        if (receiverKey == null) {
          debugPrint('DEBUG: No public key for user $receiverId. Skipping.');
          continue;
        }

        // Encrypt JSON Payload (OFFLOADED TO ISOLATE)
        final myPrivateKey = await CryptoService().getPrivateKeyPem();

        final encryptionArgs = {
          'type': type,
          'content': content,
          'replyToId': replyToId,
          'replySnapshot': replySnapshot, // Include in encrypted payload
          'receiverKey': receiverKey,
          'groupId': isGroup ? roomId : null, // Pass groupId if it's a group
          'senderPrivateKey': myPrivateKey,
          'fileName': fileName,
          'extraPayload': extraPayload,
        };

        final encryptedBundle = await compute(
          _encryptInBackground,
          encryptionArgs,
        );

        // Push to Relay
        // For groups, we use the SAME messageId so ACK handling is simpler?
        // Or unique command ID?
        // We use finalMessageId (the message ID).
        // NOTE: If multiple users ACK the same messageId, we need to handle that.
        // Currently ACKs delete from Relay.
        // If I push messageID 'msg1' to userA and userB...
        // Relay stores at relay_messages/userA/msg1 and relay_messages/userB/msg1
        // So they are independent paths! Safe to use same messageId.

        await _relay.pushToRelay(
          receiverId: receiverId,
          messageId: finalMessageId,
          encryptedBundle: encryptedBundle,
        );
        allFailed = false;

        // Send Push Notification via client-side FCM
        if (!isCommand) {
          try {
            final userDoc = await FirebaseFirestore.instance
                .collection('users')
                .doc(receiverId)
                .get();
            final fcmToken = userDoc.data()?['fcmToken'];
            if (fcmToken != null && fcmToken.toString().isNotEmpty) {
              String senderName = _auth.currentUser?.displayName ?? 'مستخدم';
              String pushTitle = isGroup
                  ? 'رسالة جديدة في المجموعة'
                  : senderName;
              String pushBody = 'لديك رسالة جديدة';

              if (type == 'text') {
                pushBody = content;
              } else if (type == 'image') {
                pushBody = '📷 صورة جديدة';
              } else if (type == 'audio') {
                pushBody = '🎵 مقطع صوتي';
              } else if (type == 'file') {
                pushBody = '📁 ملف جديد';
              }

              if (isGroup) {
                pushBody = '$senderName: $pushBody';
              }

              // End-to-End Encrypt the push notification payload with the
              // receiver's RSA public key so Vercel & FCM only relay ciphertext.
              final pushPayloadJson = jsonEncode({
                'title': pushTitle,
                'body': pushBody,
                'roomId': roomId,
                'type': 'chat',
              });
              final encryptedPushBundle =
                  await EncryptionHelper.encryptMessage(
                    pushPayloadJson,
                    receiverKey,
                  );
              // Keep compact OAEP bundle to fit cleanly inside FCM data limits.
              encryptedPushBundle.remove('encrypted_key');

              final fallbackTitle = isGroup ? 'رسالة في المجموعة' : senderName;
              const fallbackBody = 'لديك رسالة جديدة';

              await PushNotificationService().sendPushMessage(
                targetToken: fcmToken,
                title: fallbackTitle,
                body: fallbackBody,
                data: {
                  'roomId': roomId,
                  'type': 'e2ee_chat',
                  'encrypted_push': jsonEncode(encryptedPushBundle),
                },
              );
            }
          } catch (pushErr) {
            debugPrint(
              'DEBUG: Failed to send push notification to $receiverId: $pushErr',
            );
          }
        }
      } catch (e) {
        debugPrint('DEBUG: Send failed to $receiverId: $e');
      }
    }

    // 4. Update Status (Local)
    if (localMsg != null) {
      localMsg['status'] = allFailed ? 'failed' : 'sent';
      await _local.saveMessage(myId, roomId, localMsg);
    }
  }

  // --- Get Read Receipts ---
  Future<List<String>> getMessageReadBy(String roomId, String messageId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return [];
    final msgs = await _local.getMessages(myId, roomId);
    final msg = msgs.firstWhere((m) => m['id'] == messageId, orElse: () => {});
    return List<String>.from(msg['readBy'] ?? []);
  }

  // ---------------------------------------------------------------------------
  // PUBLIC ACCESSORS
  // ---------------------------------------------------------------------------
  Future<List<Map<String, dynamic>>> getMessagesOnce(String roomId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return [];
    final msgs = await _local.getMessages(myId, roomId);
    // Sort by timestamp descending (newest first)
    msgs.sort((a, b) {
      final tA = a['timestamp'] ?? 0;
      final tB = b['timestamp'] ?? 0;
      return tB.compareTo(tA);
    });

    return msgs;
  }

  Future<List<Map<String, dynamic>>> getMessagesPaginated(
    String roomId, {
    int offset = 0,
    int limit = 20,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return [];
    return await _local.getMessagesPaginated(
      myId,
      roomId,
      offset: offset,
      limit: limit,
    );
  }

  bool amIAdmin(String roomId) {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return false;

    final room = _local.getConversation(myId, roomId);
    if (room == null) return false;

    return _hasGroupPermission(myId, room);
  }

  bool _hasGroupPermission(
    String userId,
    Map<String, dynamic> room, {
    String? requiredPerm,
  }) {
    // Check if creator (legacy or current)
    final bool isCreator = room['createdBy'] == userId;
    final bool isLegacyCreator =
        room['id'] != null &&
        room['id'].toString().endsWith('_$userId') &&
        room['createdBy'] == null;
    final bool isOwner = isCreator || isLegacyCreator;

    if (isOwner) return true;

    // Check admin list
    final admins = List<String>.from(room['admins'] ?? []);
    if (!admins.contains(userId)) return false;

    // If no specific permission requested, being an admin is enough
    if (requiredPerm == null) return true;

    // Check specific permission
    final permissionsMap =
        (room['adminPermissions'] as Map?)?.map(
          (key, value) =>
              MapEntry(key.toString(), List<String>.from(value ?? [])),
        ) ??
        {};
    final userPerms = permissionsMap[userId] ?? [];
    return userPerms.contains(requiredPerm);
  }

  // ---------------------------------------------------------------------------
  // HELPER FOR BACKGROUND ENCRYPTION
  // ---------------------------------------------------------------------------
  static Future<Map<String, dynamic>> _encryptInBackground(
    Map<String, dynamic> args,
  ) async {
    final type = args['type'] as String;
    String content = args['content'] as String;
    final replyToId = args['replyToId'] as String?;
    final replySnapshot = args['replySnapshot'] as Map<String, dynamic>?;
    final receiverKey = args['receiverKey'] as String;
    final groupId = args['groupId'] as String?; // Receive groupId

    // If content is a file path (for image/audio/voice/file), read and encode it here
    if (type == 'image' ||
        type == 'audio' ||
        type == 'voice' ||
        type == 'file') {
      final cleanPath = content.replaceFirst('file://', '');
      final file = File(cleanPath);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        content = base64Encode(bytes);
      }
    }

    final payloadMap = {
      'type': type,
      'content': content,
      if (replyToId != null) 'replyToId': replyToId,
      if (replySnapshot != null) 'replySnapshot': replySnapshot,
      if (groupId != null) 'groupId': groupId,
      if (args['fileName'] != null) 'fileName': args['fileName'],
    };

    // Merge extra payload
    if (args['extraPayload'] != null) {
      payloadMap.addAll(args['extraPayload'] as Map<String, dynamic>);
    }

    final payloadJson = jsonEncode(payloadMap);
    final senderPrivateKey = args['senderPrivateKey'] as String?;

    final bundle = await EncryptionHelper.encryptMessage(
      payloadJson,
      receiverKey,
    );

    if (senderPrivateKey != null) {
      final signature = _signPayload(payloadJson, senderPrivateKey);
      if (signature != null) {
        bundle['signature'] = signature;
      }
    }

    return bundle;
  }

  Future<void> sendReaction(
    String roomId,
    String messageId,
    String emoji,
  ) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Update local message first (optimistic update)
    try {
      final messages = await _local.getMessages(myId, roomId);
      final targetMsg = messages.firstWhere(
        (m) => m['id'] == messageId,
        orElse: () => <String, dynamic>{},
      );

      if (targetMsg.isNotEmpty) {
        // Update reactions map - safe casting
        final existingReactions = targetMsg['reactions'];
        final reactions = <String, String>{};

        if (existingReactions != null && existingReactions is Map) {
          existingReactions.forEach((key, value) {
            reactions[key.toString()] = value.toString();
          });
        }

        // Add or update my reaction
        reactions[myId] = emoji;

        // Update message locally
        await _local.updateMessage(myId, roomId, messageId, {
          'reactions': reactions,
        });

        debugPrint(
          'DEBUG: Reaction $emoji added locally to message $messageId',
        );
      }
    } catch (e) {
      debugPrint('DEBUG: Failed to add reaction locally: $e');
    }

    // 2. Send reaction command to other user via relay
    await _sendEncryptedContent(
      roomId,
      emoji,
      'reaction',
      replyToId: messageId,
    );
  }

  // Edit Message
  Future<void> editMessage(
    String roomId,
    String messageId,
    String newText,
  ) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Optimistic Update Local
    await _local.updateMessage(myId, roomId, messageId, {
      'text': newText,
      'isEdited': true,
    });

    // 2. Send Command
    await _sendEncryptedContent(
      roomId,
      newText,
      'edit',
      replyToId: messageId, // Target message ID
    );
  }

  // Send Message (Text)
  Future<void> sendMessage(
    String roomId,
    String text, {
    String? replyToId,
    Map<String, dynamic>? replySnapshot, // Added
  }) async {
    await _sendEncryptedContent(
      roomId,
      text,
      'text',
      replyToId: replyToId,
      replySnapshot: replySnapshot,
    );
  }

  // Send Image
  Future<void> sendImageMessage(
    String roomId,
    dynamic file, {
    String? replyToId,
    Map<String, dynamic>? replySnapshot, // Added
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // Generate ID for optimistic update
    final messageId = DateTime.now().millisecondsSinceEpoch.toString();

    // Optimistic Save (Pending with Local Path)
    final String localPath = (file is File)
        ? file.path
        : (file as dynamic).path;

    // Create temporary pending message
    final pendingMsg = {
      'id': messageId,
      'senderId': myId,
      'text': '',
      'imageUrl': localPath,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'isRead': false,
      'type': 'image',
      'replyToId': replyToId, // Added replyToId
      'status': 'uploading',
    };
    await _local.saveMessage(myId, roomId, pendingMsg);

    // 2. Send (Encrypted Content with Base64) or Chunked
    try {
      File imageFile;
      if (file is File) {
        imageFile = file;
      } else {
        imageFile = File((file as dynamic).path);
      }

      final fileSize = await imageFile.length();
      if (fileSize > 1024 * 1024) {
        // > 1 MB -> Chunk it
        debugPrint('DEBUG: Image size $fileSize > 1MB. Using Chunked Upload.');
        await _sendFileInChunks(
          roomId,
          messageId,
          imageFile,
          imageFile.path.split('/').last,
          replyToId: replyToId,
          replySnapshot: replySnapshot,
          originalType: 'image',
        );
      } else {
        // 1. Pass PATH to _sendEncryptedContent directly.
        // Do NOT read bytes here on main thread.
        debugPrint(
          'DEBUG: Sending encrypted image content (background processing)...',
        );

        await _sendEncryptedContent(
          roomId,
          imageFile.path, // Pass PATH, not content
          'image',
          messageId: messageId,
          replyToId: replyToId,
          replySnapshot: replySnapshot, // Pass snapshot
        );
        debugPrint('DEBUG: Encrypted image sent.');
      }
    } catch (e) {
      debugPrint('Image send failed: $e');
      pendingMsg['status'] = 'failed';
      await _local.saveMessage(myId, roomId, pendingMsg);
    }
  }

  Future<void> sendFileMessage(
    String roomId,
    File file,
    String fileName, {
    String? replyToId,
    Map<String, dynamic>? replySnapshot,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    final messageId = DateTime.now().millisecondsSinceEpoch.toString();

    // Optimistic Save
    final pendingMsg = {
      'id': messageId,
      'senderId': myId,
      'text': '',
      'fileUrl': file.path, // Local path
      'fileName': fileName,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'isRead': false,
      'type': 'file',
      'replyToId': replyToId,
      'replySnapshot': replySnapshot,
      'status': 'uploading',
    };
    await _local.saveMessage(myId, roomId, pendingMsg);

    try {
      final fileSize = await file.length();
      if (fileSize > 500 * 1024) {
        // > 500KB -> Chunk it
        await _sendFileInChunks(
          roomId,
          messageId,
          file,
          fileName,
          replyToId: replyToId,
          replySnapshot: replySnapshot,
        );
      } else {
        await _sendEncryptedContent(
          roomId,
          file.path,
          'file',
          messageId: messageId,
          replyToId: replyToId,
          replySnapshot: replySnapshot,
          fileName: fileName,
        );
        // Mark sent
        await _local.updateMessage(myId, roomId, messageId, {'status': 'sent'});
      }
    } catch (e) {
      debugPrint('File send failed: $e');
      pendingMsg['status'] = 'failed';
      await _local.saveMessage(myId, roomId, pendingMsg);
    }
  }

  Future<void> _sendFileInChunks(
    String roomId,
    String messageId,
    File file,
    String fileName, {
    String? replyToId,
    Map<String, dynamic>? replySnapshot,
    String originalType = 'file',
    bool isResyncResponse = false,
    String? originalSenderId,
    int? originalTimestamp,
  }) async {
    final fileSize = await file.length();
    final chunkSize = 512 * 1024; // 512KB chunks (Faster)
    final totalChunks = (fileSize / chunkSize).ceil();

    debugPrint(
      'DEBUG: Sending $originalType $fileName in $totalChunks chunks (Size: $fileSize)',
    );

    // Compute SHA-256 of the whole file before chunking
    final digest = await sha256.bind(file.openRead()).first;
    final fileHash = digest.toString();

    // 1. Send Header
    await _sendEncryptedContent(
      roomId,
      '', // No content in header, just metadata
      'file_header',
      messageId: messageId,
      replyToId: replyToId,
      replySnapshot: replySnapshot,
      fileName: fileName,
      isResyncResponse: isResyncResponse,
      extraPayload: {
        'fileId': messageId,
        'fileName': fileName,
        'fileSize': fileSize,
        'chunks': totalChunks,
        'chunkSize': chunkSize,
        'fileHash': fileHash,
        'fileType': originalType,
        if (originalSenderId != null) 'originalSenderId': originalSenderId,
        if (originalTimestamp != null) 'originalTimestamp': originalTimestamp,
      },
    );

    // 2. Send Chunks
    final raf = await file.open();

    try {
      for (int i = 0; i < totalChunks; i++) {
        final bytes = await raf.read(chunkSize);
        final chunkBase64 = base64Encode(bytes);
        final chunkMsgId = '${messageId}_chunk_$i';

        // Wait a small bit to avoid flooding
        if (i % 3 == 0) await Future.delayed(const Duration(milliseconds: 50));

        await _sendEncryptedContent(
          roomId,
          '', // Content is in extraPayload
          'file_chunk',
          messageId: chunkMsgId,
          isResyncResponse: isResyncResponse,
          extraPayload: {
            'fileId': messageId,
            'chunkIndex': i,
            'chunkData': chunkBase64,
          },
        );

        // Update Progress Locally only if this is our own active send (not a peer resync response)
        if (!isResyncResponse) {
          final progress = (i + 1) / totalChunks;
          await _local.updateMessage(
            _auth.currentUser!.uid,
            roomId,
            messageId,
            {'transferProgress': progress},
          );
        }
      }
    } catch (e) {
      debugPrint('Chunk send failed: $e');
      if (!isResyncResponse) {
        await _local.updateMessage(_auth.currentUser!.uid, roomId, messageId, {
          'status': 'failed',
        });
      }
      rethrow;
    } finally {
      await raf.close();
    }

    // Final Update
    if (!isResyncResponse) {
      await _local.updateMessage(_auth.currentUser!.uid, roomId, messageId, {
        'transferProgress': 1.0,
        'status': 'sent',
        if (originalType == 'image') 'imageUrl': file.path,
        if (originalType == 'audio' || originalType == 'voice')
          'audioUrl': file.path,
        'fileUrl': file.path,
      });
    }
    debugPrint('DEBUG: Chunked send complete');
  }

  // Send Audio
  Future<void> sendAudioMessage(
    String roomId,
    dynamic file, {
    String? replyToId,
    Map<String, dynamic>? replySnapshot, // Added
  }) async {
    debugPrint('DEBUG: sendAudioMessage called for room $roomId');
    final myId = _auth.currentUser?.uid;
    if (myId == null) {
      debugPrint('DEBUG: sendAudioMessage aborted. User not logged in.');
      return;
    }

    final messageId = DateTime.now().millisecondsSinceEpoch.toString();

    // Optimistic Save
    final String localPath = (file is File)
        ? file.path
        : (file as dynamic).path;
    debugPrint('DEBUG: Local audio path: $localPath');

    final pendingMsg = {
      'id': messageId,
      'senderId': myId,
      'text': '',
      'audioUrl': localPath,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'isRead': false,
      'type': 'audio',
      'replyToId': replyToId, // Added replyToId
      'status': 'uploading',
    };
    debugPrint('DEBUG: Saving pending audio message locally...');
    await _local.saveMessage(myId, roomId, pendingMsg);

    try {
      File audioFile;
      if (file is File) {
        audioFile = file;
      } else {
        audioFile = File((file as dynamic).path);
      }

      final fileSize = await audioFile.length();
      if (fileSize > 1024 * 1024) {
        // > 1 MB -> Chunk it
        debugPrint('DEBUG: Audio size $fileSize > 1MB. Using Chunked Upload.');
        await _sendFileInChunks(
          roomId,
          messageId,
          audioFile,
          audioFile.path.split('/').last,
          replyToId: replyToId,
          replySnapshot: replySnapshot,
          originalType: 'audio',
        );
      } else {
        // 1. Pass PATH to _sendEncryptedContent directly.
        debugPrint(
          'DEBUG: Sending encrypted audio content (background processing)...',
        );

        await _sendEncryptedContent(
          roomId,
          audioFile.path, // Pass PATH
          'audio',
          messageId: messageId,
          replyToId: replyToId,
          replySnapshot: replySnapshot,
        );
        debugPrint('DEBUG: Encrypted audio sent.');
      }
    } catch (e) {
      debugPrint('DEBUG: Audio send failed: $e');
      pendingMsg['status'] = 'failed';
      await _local.saveMessage(myId, roomId, pendingMsg);
    }
  }

  /// Request a file resync from the peer if the local file is missing.
  Future<void> requestFileResync(String roomId, String messageId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Update local status to requesting_resync
    await _local.updateMessage(myId, roomId, messageId, {
      'status': 'requesting_resync',
    });

    // 2. Fetch the room to get the peer ID
    final room = _local.getConversation(myId, roomId);
    if (room == null) return;

    // Determine receiver
    String receiverId = '';
    if (room['isGroup'] == true) {
      // In groups, ideally we'd ask the sender, but for simplicity we can ask the sender of this specific message
      final msgs = await _local.getMessages(myId, roomId);
      final msg = msgs.firstWhere(
        (m) => m['id'] == messageId,
        orElse: () => <String, dynamic>{},
      );
      if (msg.isNotEmpty && msg['senderId'] != null) {
        receiverId = msg['senderId'];
      }
    } else {
      // In 1on1, the receiver is the other participant
      final participants = List<String>.from(room['participants'] ?? []);
      receiverId = participants.firstWhere(
        (id) => id != myId,
        orElse: () => '',
      );
    }

    if (receiverId.isEmpty) return;

    // 3. Send file_request via relay
    final relayMsgId =
        DateTime.now().millisecondsSinceEpoch.toString() + "_req";
    final payload = {'targetMessageId': messageId, 'roomId': roomId};

    try {
      // Wait, we need to send the payload. We can use _sendEncryptedContent's logic, but let's just use it directly.
      await _sendEncryptedContent(
        roomId,
        '',
        'file_request',
        messageId: relayMsgId,
        extraPayload: payload,
      );
      debugPrint('DEBUG: File resync request sent for message $messageId');
    } catch (e) {
      debugPrint('DEBUG: Failed to send file_request: $e');
      // Revert status
      await _local.updateMessage(myId, roomId, messageId, {'status': 'sent'});
    }
  }

  bool _isAttachmentType(String type) {
    return !{
      'text',
      'image',
      'audio',
      'voice',
      'file',
      'system',
      'reaction',
      'edit',
      'delete',
      'read_receipt',
      'file_request',
      'file_not_found',
      'file_header',
      'file_chunk',
      'join_request',
      'group_create',
      'group_update',
      'group_member_add',
      'group_member_remove',
      'group_admin_update',
      'group_admin_perms_update',
      'delete_conversation',
      'cmd_screenshot_protection_request',
    }.contains(type);
  }

  int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  List<int>? _tryDecodeBase64(String value) {
    try {
      final compact = value.replaceAll(RegExp(r'\s+'), '');
      if (compact.isEmpty) return null;
      final padded = compact.padRight((compact.length + 3) ~/ 4 * 4, '=');
      final decoded = base64Decode(padded);
      return decoded.isEmpty ? null : decoded;
    } catch (_) {
      return null;
    }
  }

  bool _isMediaMessageType(String type) {
    return type == 'image' ||
        type == 'audio' ||
        type == 'voice' ||
        type == 'file' ||
        _isAttachmentType(type);
  }

  Future<File?> _resolveLocalMediaFile(String rawPath) async {
    final cleanPath = rawPath.replaceFirst('file://', '').trim();
    if (cleanPath.isEmpty) return null;

    final directFile = File(cleanPath);
    if (await directFile.exists()) return directFile;

    // Fallback: check ApplicationDocumentsDirectory and TemporaryDirectory by basename
    try {
      final baseName = cleanPath.split(RegExp(r'[/\\]')).last;
      if (baseName.isNotEmpty) {
        final docDir = await getApplicationDocumentsDirectory();
        final docCandidate = File('${docDir.path}/$baseName');
        if (await docCandidate.exists()) return docCandidate;

        final tempDir = await getTemporaryDirectory();
        final tempCandidate = File('${tempDir.path}/$baseName');
        if (await tempCandidate.exists()) return tempCandidate;
      }
    } catch (_) {}
    return null;
  }

  void _setAttachmentPath(
    Map<String, dynamic> message,
    String type,
    String path,
  ) {
    if (type == 'image') {
      message['imageUrl'] = path;
      message['fileUrl'] = path;
    } else if (type == 'audio' || type == 'voice') {
      message['audioUrl'] = path;
      message['fileUrl'] = path;
    } else {
      // Generic documents, videos, archives, and future attachment types all
      // use fileUrl so the existing file bubble can render them safely.
      message['fileUrl'] = path;
    }
  }

  String? _readFieldText(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = _extractFirstText(data[key]);
      if (value != null) return value;
    }
    return null;
  }

  String? _extractFirstText(dynamic value) {
    if (value == null) return null;
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (value is num || value is bool) {
      return value.toString();
    }
    if (value is Map) {
      return _extractFirstText(
        value['name'] ?? value['title'] ?? value['label'] ?? value['id'],
      );
    }
    if (value is Iterable) {
      for (final item in value) {
        final text = _extractFirstText(item);
        if (text != null) return text;
      }
    }
    return null;
  }

  Future<void> _writeIncomingFileChunk(
    String roomId,
    String fileId,
    String chunkData,
    int chunkIndex,
  ) async {
    final previousLock = _downloadLocks[fileId];
    final completer = Completer<void>();
    _downloadLocks[fileId] = completer.future;

    try {
      if (previousLock != null) await previousLock;
      final raf = _activeDownloads[fileId];
      final receivedSet = _downloadReceivedChunks[fileId];
      final totalChunks = _downloadTotalChunks[fileId];
      final chunkSize = _downloadChunkSizes[fileId];
      if (raf == null ||
          receivedSet == null ||
          totalChunks == null ||
          chunkSize == null) {
        return;
      }
      if (chunkIndex < 0 ||
          chunkIndex >= totalChunks ||
          totalChunks > _maxChunks) {
        debugPrint(
          'SECURITY ALERT: Invalid chunk index $chunkIndex for $fileId.',
        );
        return;
      }

      final bytes = _tryDecodeBase64(chunkData);
      if (bytes == null || bytes.length > chunkSize || bytes.isEmpty) {
        debugPrint('SECURITY ALERT: Invalid or oversized chunk for $fileId.');
        return;
      }

      await raf.setPosition(chunkIndex * chunkSize);
      await raf.writeFrom(bytes);
      receivedSet.add(chunkIndex);
      final progress = receivedSet.length / totalChunks;
      await _local.updateMessage(_auth.currentUser!.uid, roomId, fileId, {
        'transferProgress': progress,
        'status': 'receiving',
      });

      if (receivedSet.length != totalChunks ||
          !List<int>.generate(
            totalChunks,
            (i) => i,
          ).every(receivedSet.contains)) {
        return;
      }

      await raf.flush();
      await raf.close();
      _activeDownloads.remove(fileId);
      final dir = await getApplicationDocumentsDirectory();
      final tempFile = File('${dir.path}/${fileId}_temp');
      final expectedHash = _downloadExpectedHashes[fileId] ?? '';
      final digest = await sha256.bind(tempFile.openRead()).first;
      final actualHash = digest.toString();
      if (expectedHash.isEmpty || actualHash != expectedHash) {
        debugPrint('SECURITY ALERT: Checksum mismatch for $fileId.');
        if (await tempFile.exists()) await tempFile.delete();
        await _local.updateMessage(_auth.currentUser!.uid, roomId, fileId, {
          'status': 'failed_checksum',
        });
        return;
      }

      final safeName = (_downloadFileNames[fileId] ?? 'file').replaceAll(
        RegExp(r'[^A-Za-z0-9._-]'),
        '_',
      );
      final finalPath =
          '${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$safeName';
      await tempFile.rename(finalPath);
      final fileType = _downloadFileTypes[fileId] ?? 'file';
      await _local.updateMessage(_auth.currentUser!.uid, roomId, fileId, {
        'transferProgress': 1.0,
        'status': 'sent',
        if (fileType == 'image') 'imageUrl': finalPath,
        if (fileType == 'audio' || fileType == 'voice') 'audioUrl': finalPath,
        'fileUrl': finalPath,
      });
    } catch (e) {
      debugPrint('Error writing chunk for $fileId: $e');
    } finally {
      completer.complete();
      if (identical(_downloadLocks[fileId], completer.future)) {
        _downloadLocks.remove(fileId);
      }
      if (!_activeDownloads.containsKey(fileId)) {
        _downloadReceivedChunks.remove(fileId);
        _downloadTotalChunks.remove(fileId);
        _downloadChunkSizes.remove(fileId);
        _downloadExpectedHashes.remove(fileId);
        _downloadFileNames.remove(fileId);
        _downloadFileTypes.remove(fileId);
      }
    }
  }

  Future<void> _updateLocalConversation(
    String roomId,
    String lastMessage,
    DateTime timestamp, {
    bool incrementUnread = false,
    bool allowReopen = false,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    final currentData = _local.getConversation(myId, roomId);
    final updatedData = currentData != null
        ? Map<String, dynamic>.from(currentData)
        : <String, dynamic>{};

    final unreadCounts = Map<String, int>.from(
      (updatedData['unreadCounts'] as Map?)?.map(
            (key, value) => MapEntry(
              key.toString(),
              value is num
                  ? value.toInt()
                  : int.tryParse(value.toString()) ?? 0,
            ),
          ) ??
          {},
    );

    final participants = List<String>.from(
      updatedData['participants'] ??
          (roomId.startsWith('group_') ? const <String>[] : roomId.split('_')),
    );
    final isGroup =
        updatedData['isGroup'] == true || roomId.startsWith('group_');

    if (incrementUnread) {
      unreadCounts[myId] = (unreadCounts[myId] ?? 0) + 1;
    } else {
      // If I sent checking/updating, I've read it.
      unreadCounts[myId] = 0;
    }

    updatedData['id'] = roomId;
    updatedData['participants'] = participants;
    updatedData['isGroup'] = isGroup;

    // Sync batches may arrive out of order. Never let an older historical
    // message replace the conversation's newer preview, EXCEPT when a new live
    // message arrives (incrementUnread) or the current preview is blank.
    final currentLastMessage =
        updatedData['lastMessage']?.toString().trim() ?? '';
    final currentLastMessageTime = _asInt(updatedData['lastMessageTime']);
    final incomingTime = timestamp.millisecondsSinceEpoch;
    if (currentLastMessage.isEmpty ||
        currentLastMessageTime == null ||
        incomingTime >= currentLastMessageTime ||
        incrementUnread) {
      updatedData['lastMessage'] = lastMessage;
      updatedData['lastMessageTime'] =
          (currentLastMessageTime != null &&
                  incomingTime <= currentLastMessageTime &&
                  incrementUnread)
              ? currentLastMessageTime + 1
              : incomingTime;
    }
    updatedData['unreadCounts'] = unreadCounts;

    await _local.updateConversation(
      myId,
      roomId,
      updatedData,
      allowReopen: allowReopen || incrementUnread || lastMessage.trim().isNotEmpty,
    );
  }

  Future<void> deleteMessage(String roomId, String messageId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Delete Locally
    await deleteMessageLocally(roomId, messageId);

    // 2. Determine Receivers (Group vs 1-on-1)
    List<String> receiverIds = [];
    final room = _local.getConversation(myId, roomId);
    final isGroup = room?['isGroup'] == true || roomId.startsWith('group_');

    if (isGroup) {
      final participants = List<String>.from(room?['participants'] ?? []);
      receiverIds = participants.where((id) => id != myId).toList();
    } else {
      receiverIds = [_getReceiverIdFromRoom(roomId, myId)];
    }

    // 3. Send "Delete Command" to all receivers
    final Map<String, dynamic> payloadMap = {'type': 'delete', 'id': messageId};
    if (isGroup) {
      payloadMap['groupId'] = roomId;
    }
    final payloadJson = jsonEncode(payloadMap);
    final myPrivateKey = await CryptoService().getPrivateKeyPem();

    for (final receiverId in receiverIds) {
      if (receiverId == 'unknown' || receiverId.isEmpty) continue;

      try {
        final receiverKey = await _keyRepo.getUserPublicKey(receiverId);
        if (receiverKey == null) continue;

        final encryptedBundle = await EncryptionHelper.encryptMessage(
          payloadJson,
          receiverKey,
        );

        if (myPrivateKey != null) {
          final signature = _signPayload(payloadJson, myPrivateKey);
          if (signature != null) {
            encryptedBundle['signature'] = signature;
          }
        }

        final commandId =
            'del_${DateTime.now().millisecondsSinceEpoch}_$receiverId';

        await _relay.pushToRelay(
          receiverId: receiverId,
          messageId: commandId,
          encryptedBundle: encryptedBundle,
        );
      } catch (e) {
        debugPrint('Failed to send delete command to $receiverId: $e');
      }
    }
  }

  Future<void> deleteMessageLocally(String roomId, String messageId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;
    await _local.deleteMessage(myId, roomId, messageId);
  }

  // ---------------------------------------------------------------------------
  // HELPER METHODS
  // ---------------------------------------------------------------------------

  String _getRoomId(String userId1, String userId2) {
    return userId1.compareTo(userId2) < 0
        ? '${userId1}_$userId2'
        : '${userId2}_$userId1';
  }

  String _getReceiverIdFromRoom(String roomId, String myId) {
    if (!roomId.contains('_')) return 'unknown'; // Group?
    final parts = roomId.split('_');
    return parts[0] == myId ? parts[1] : parts[0];
  }

  Future<String> createOrGetChatRoom(
    String otherUserId, {
    bool persist = true,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) throw Exception('Not authenticated');

    final roomId = _getRoomId(myId, otherUserId);

    // Check if exists locally
    final room = _local.getConversation(myId, roomId);
    if (room == null && persist) {
      // This path is reached by an explicit user action (send message/file),
      // so it is the only automatic entry point allowed to reopen a deleted
      // chat. Sync/restore paths are guarded before calling this method.
      await _local.clearConversationDeletion(myId, roomId);
      final newRoom = ChatRoom(
        id: roomId,
        participants: [myId, otherUserId],
        lastMessage: '',
        lastMessageTime: DateTime.now(),
        unreadCounts: {},
        isGroup: false,
        admins: [],
      );
      await _local.updateConversation(myId, roomId, newRoom.toMap());
    }
    return roomId;
  }

  // markMessagesAsRead removed (duplicate)

  // ---------------------------------------------------------------------------
  // USER & PROFILE METHODS (Firestore)
  // ---------------------------------------------------------------------------

  Future<UserModel?> getUserData(String uid) async {
    // 1. Check Cache
    if (_userCache.containsKey(uid)) {
      return _userCache[uid];
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      if (doc.exists) {
        final user = UserModel.fromMap(doc.data()!, doc.id);
        _userCache[uid] = user; // Cache it
        return user;
      }
    } catch (e) {
      debugPrint('Error getting user data: $e');
    }
    return null;
  }

  /// Helper: Get user data stream
  Stream<UserModel?> getUserStream(String userId) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .snapshots()
        .map((doc) {
          if (doc.exists && doc.data() != null) {
            return UserModel.fromMap(doc.data()!, doc.id);
          }
          return null;
        });
  }

  Future<bool> checkUsernameAvailability(String username) async {
    final result = await FirebaseFirestore.instance
        .collection('users')
        .where('username', isEqualTo: username)
        .get();
    return result.docs.isEmpty;
  }

  Future<void> updateUserProfile({
    required String uid,
    String? displayName,
    String? username,
    String? bio,
    String? phoneNumber,
  }) async {
    final updates = <String, dynamic>{};
    if (displayName != null) updates['displayName'] = displayName;
    if (username != null) updates['username'] = username;
    if (bio != null) updates['bio'] = bio;
    if (phoneNumber != null) updates['phoneNumber'] = phoneNumber;

    if (updates.isNotEmpty) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .update(updates);
      _userCache.remove(uid);
      if (displayName != null && _auth.currentUser?.uid == uid) {
        try {
          await _auth.currentUser?.updateDisplayName(displayName);
          await _auth.currentUser?.reload();
        } catch (_) {}
      }
    }
  }

  Future<String> updateProfilePicture(String uid, File imageFile) async {
    // 1. Read File & Encode Base64 (Bypass Storage)
    final bytes = await imageFile.readAsBytes();
    final base64Image = base64Encode(bytes);

    // 2. Update Firestore
    // Update BOTH fields to ensure backward compatibility and preference logic in UserModel works.
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'profilePick': base64Image,
      'photoURL': base64Image,
    });
    _userCache.remove(uid);
    return base64Image;
  }

  // ---------------------------------------------------------------------------
  // CONTACTS & BLOCKING
  // ---------------------------------------------------------------------------

  Future<void> addContact(String contactUid) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // Add to 'contacts' subcollection or array
    await FirebaseFirestore.instance.collection('users').doc(myId).update({
      'contacts': FieldValue.arrayUnion([contactUid]),
    });
  }

  Future<void> removeContact(String contactUid) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    await FirebaseFirestore.instance.collection('users').doc(myId).update({
      'contacts': FieldValue.arrayRemove([contactUid]),
    });
  }

  Future<void> blockUser(String uidToBlock) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    await FirebaseFirestore.instance.collection('users').doc(myId).update({
      'blockedUsers': FieldValue.arrayUnion([uidToBlock]),
    });
    _blockedUsersCache.add(uidToBlock);
  }

  Future<void> unblockUser(String uidToUnblock) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    await FirebaseFirestore.instance.collection('users').doc(myId).update({
      'blockedUsers': FieldValue.arrayRemove([uidToUnblock]),
    });
    _blockedUsersCache.remove(uidToUnblock);
  }

  // ---------------------------------------------------------------------------
  // TYPING STATUS (Realtime Database)
  // ---------------------------------------------------------------------------

  Future<void> setTypingStatus(String roomId, bool isTyping) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    // CHECK PRIVACY
    if (isTyping) {
      final allowed = await _isSettingEnabled('privacy_typing');
      if (!allowed) return;
    }

    try {
      final ref = FirebaseDatabase.instance.ref('typing/$roomId/$uid');
      if (isTyping) {
        // Set to true, auto-remove on disconnect to prevent stuck "typing"
        await ref.set(true);
        await ref.onDisconnect().remove();
      } else {
        await ref.remove();
        await ref.onDisconnect().cancel();
      }
    } catch (e) {
      // Silently fail if permission denied (rules not set yet)
      debugPrint('INFO: Typing status update failed (likely permission): $e');
    }
  }

  Stream<List<String>> getTypingUsers(String roomId) {
    if (roomId.isEmpty) return const Stream.empty();
    return FirebaseDatabase.instance
        .ref('typing/$roomId')
        .onValue
        .map((event) {
          if (event.snapshot.value == null) return <String>[];
          final data = Map<String, dynamic>.from(event.snapshot.value as Map);
          return data.keys.cast<String>().toList();
        })
        .handleError((_) {})
        .asBroadcastStream();
  }

  // ---------------------------------------------------------------------------
  // READ RECEIPTS
  // ---------------------------------------------------------------------------

  Future<void> markMessagesAsRead(String roomId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 0. Safety Check: Ensure conversation exists locally before proceeding
    final exists = _local.getConversation(myId, roomId);
    if (exists == null) return;

    // 0. Check if there are actually unread messages to avoid network spam
    final chatData = _local.getConversation(myId, roomId);
    if (chatData != null) {
      final Map<String, int> unreadCounts = Map<String, int>.from(
        chatData['unreadCounts'] ?? {},
      );
      final myUnread = unreadCounts[myId] ?? 0;

      if (myUnread == 0) {
        // Already read, do nothing
        return;
      }

      // RESET unread count
      unreadCounts[myId] = 0;

      final updatedChat = Map<String, dynamic>.from(chatData);
      updatedChat['unreadCounts'] = unreadCounts;
      await _local.updateConversation(myId, roomId, updatedChat);
    }

    // 1. Update Local Messages (Optimistic)
    await _local.markRoomMessagesAsRead(myId, roomId);

    // 2. Broadcast Read Receipt to ALL Participants
    try {
      final room = _local.getConversation(myId, roomId);
      if (room == null) return;

      final participants = List<String>.from(room['participants'] ?? []);

      // If it's a 1-on-1 chat and participants list is empty/malformed, fallback
      if (participants.isEmpty && !room['isGroup']) {
        participants.add(_getReceiverIdFromRoom(roomId, myId));
      }

      // CHECK PRIVACY once
      final allowed = await _isSettingEnabled('privacy_read_receipts');
      if (!allowed) {
        debugPrint('DEBUG: Read receipt suppressed by privacy setting.');
        return;
      }

      final payload = jsonEncode({
        'type': 'read_receipt',
        'content': roomId,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });

      final myPrivateKey = await CryptoService().getPrivateKeyPem();

      // Fan-out
      for (final receiverId in participants) {
        if (receiverId == myId) continue;

        try {
          final receiverKey = await _keyRepo.getUserPublicKey(receiverId);
          if (receiverKey == null) continue;

          final encryptedBundle = await EncryptionHelper.encryptMessage(
            payload,
            receiverKey,
          );

          if (myPrivateKey != null) {
            final signature = _signPayload(payload, myPrivateKey);
            if (signature != null) {
              encryptedBundle['signature'] = signature;
            }
          }

          final cmdId = DateTime.now().millisecondsSinceEpoch.toString();
          await _relay.pushToRelay(
            receiverId: receiverId,
            messageId: cmdId,
            encryptedBundle: encryptedBundle,
          );
        } catch (e) {
          debugPrint('DEBUG: Failed to send read receipt to $receiverId: $e');
        }
      }
    } catch (e) {
      debugPrint('DEBUG: Failed to initiate read receipt broadcast: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // GROUPS (Stubbed/Basic)
  // ---------------------------------------------------------------------------

  Future<String> createGroup(
    String groupName,
    List<String> userIds,
    File? image, {
    String? description,
    bool isPublic = false,
    bool onlyAdminsCanPost = false,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) throw Exception('Not authenticated');

    // 1. Generate Group ID
    final groupId = 'group_${DateTime.now().millisecondsSinceEpoch}_$myId';

    // 2. Process Image (Base64)
    String? imageUrl;
    if (image != null && await image.exists()) {
      final bytes = await image.readAsBytes();
      imageUrl = base64Encode(bytes);
    }

    // 3. Create Local ChatRoom (Group)
    final allParticipants = [...userIds, myId];
    final groupRoom = ChatRoom(
      id: groupId,
      participants: allParticipants,
      lastMessage: 'تم إنشاء المجموعة',
      lastMessageTime: DateTime.now(),
      unreadCounts: {myId: 0},
      isGroup: true,
      groupName: groupName,
      groupIcon: imageUrl,
      description: description,
      admins: [myId],
      deletedBy: [],
      isPublic: isPublic,
      onlyAdminsCanPost: onlyAdminsCanPost,
      createdBy: myId,
      adminPermissions: {
        myId: ['change_info', 'add_members', 'remove_members', 'manage_admins'],
      },
    );

    // Save locally
    await _local.updateConversation(myId, groupId, groupRoom.toMap());

    // 3.5 WRITE TO FIRESTORE (Source of Truth)
    // This is required for validateGroupState to pass.
    try {
      await FirebaseFirestore.instance
          .collection('group_chats')
          .doc(groupId)
          .set({
            'id': groupId,
            'participants': allParticipants,
            'admins': [myId],
            'groupName': groupName,
            'groupIcon': imageUrl,
            'description': description,
            'isPublic': isPublic,
            'onlyAdminsCanPost': onlyAdminsCanPost,
            'createdBy': myId,
            'adminPermissions': {
              myId: [
                'change_info',
                'add_members',
                'remove_members',
                'manage_admins',
              ],
            },
            'createdAt': FieldValue.serverTimestamp(),
          });
    } catch (e) {
      debugPrint('CRITICAL: Failed to create group in Firestore: $e');
      // Should we revert? Or let offline queue handle it (if enabled)?
      // For now, allow proceeding locally, but validateGroupState might fail if still offline.
      // Ideally, validateGroupState should handle "offline and I created it recently" logic,
      // but syncing is safer.
    }

    // 3.6 If Public, save to Public Registry
    if (isPublic) {
      try {
        await FirebaseFirestore.instance
            .collection('public_groups')
            .doc(groupId)
            .set({
              'id': groupId,
              'name': groupName,
              'description': description,
              'icon': imageUrl,
              'createdAt': FieldValue.serverTimestamp(),
              'membersCount': allParticipants.length,
              'createdBy': myId,
            });
      } catch (e) {
        debugPrint('Warning: Failed to publish group to registry: $e');
      }
    }

    // 4. Broadcast 'group_create' Command to ALL Participants
    final payload = jsonEncode({
      'type': 'group_create',
      'id': groupId,
      'name': groupName,
      'icon': imageUrl,
      'description': description,
      'participants': allParticipants,
      'admins': [myId],
      'isPublic': isPublic,
      'onlyAdminsCanPost': onlyAdminsCanPost,
      'createdBy': myId,
      'adminPermissions': {
        myId: ['change_info', 'add_members', 'remove_members', 'manage_admins'],
      },
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    for (final userId in userIds) {
      if (userId == myId) continue;
      try {
        await _sendToUser(userId, payload);
      } catch (e) {
        debugPrint('DEBUG: Failed to invite $userId: $e');
      }
    }

    return groupId;
  }

  // ---------------------------------------------------------------------------
  // DELETE CONVERSATION (LOCAL ONLY)
  // ---------------------------------------------------------------------------
  Future<void> deleteChat(String roomId, {bool forEveryone = false}) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) {
      debugPrint('ERROR: deleteChat called but user is not logged in!');
      return;
    }
    debugPrint('DEBUG: deleteChat called by user $myId for roomId=$roomId');

    // 1. Delete Local Conversation & Messages
    await _local.deleteConversation(myId, roomId, forEveryone: forEveryone);

    // 2. Remove from Firestore "Active Chats" (Prevent Resurrection at startup)
    try {
      final isGroup = roomId.startsWith('group_');
      if (!isGroup) {
        // Determine peerId from roomId
        final peerId = _getReceiverIdFromRoom(roomId, myId);
        if (peerId != 'unknown' && peerId.isNotEmpty) {
          await _firestore
              .collection('users')
              .doc(myId)
              .collection('active_chats')
              .doc(peerId)
              .delete();
          debugPrint('DEBUG: Removed $peerId from active_chats');
        }
      } else {
        // For groups, we might want to ensure we don't auto-sync it back immediately
        // if we just left it. But usually deleteChat for groups means "Clear History" or "Leave".
        // If "Leave", we already handle it in leaveGroup.
      }
    } catch (e) {
      debugPrint('Failed to remove from active_chats: $e');
    }

    debugPrint('DEBUG: deleteChat completed for roomId=$roomId');
  }

  // ---------------------------------------------------------------------------
  // DELETE CONVERSATION FOR EVERYONE
  // ---------------------------------------------------------------------------
  Future<void> deleteConversationForEveryone(String roomId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Fetch participants BEFORE deleting locally
    final roomData = _local.getConversation(myId, roomId);
    if (roomData == null) return; // Already deleted or invalid

    List<String> receiverIds = [];
    final isGroup = roomData['isGroup'] == true;

    if (isGroup) {
      // CRITICAL SAFEGUARD: Never treat group deletion like 1-on-1 deletion.
      // Groups use 'deleteGroupForEveryone' (Owner only) or 'leaveGroup'.
      // This method is for Private Chats only.
      debugPrint(
        'ERROR: deleteConversationForEveryone called on a GROUP. Ignored.',
      );
      return;
    }

    receiverIds = [_getReceiverIdFromRoom(roomId, myId)];

    // 2. Loop & Send "Delete Command"
    final deleteTs = DateTime.now().millisecondsSinceEpoch;
    final payload = jsonEncode({
      'type': 'delete_conversation',
      'content': roomId,
      'timestamp': deleteTs,
    });

    for (final receiverId in receiverIds) {
      if (receiverId == 'unknown' || receiverId.isEmpty) continue;
      try {
        final receiverKey = await _keyRepo.getUserPublicKey(receiverId);
        if (receiverKey != null) {
          final encryptedBundle = await EncryptionHelper.encryptMessage(
            payload,
            receiverKey,
          );

          final myPrivateKey = await CryptoService().getPrivateKeyPem();
          if (myPrivateKey != null) {
            final signature = _signPayload(payload, myPrivateKey);
            if (signature != null) {
              encryptedBundle['signature'] = signature;
            }
          }

          final cmdId =
              'del_conv_${DateTime.now().millisecondsSinceEpoch}_$receiverId';
          await _relay.pushToRelay(
            receiverId: receiverId,
            messageId: cmdId,
            encryptedBundle: encryptedBundle,
          );
        }
      } catch (e) {
        debugPrint(
          'DEBUG: Failed to send delete_conversation to $receiverId: $e',
        );
      }
    }

    // 3. Finally Delete Locally (forEveryone: true)
    await deleteChat(roomId, forEveryone: true);
  }

  // ---------------------------------------------------------------------------
  // STREAM MESSAGE WRAPPER
  // ---------------------------------------------------------------------------

  Stream<List<Message>> getMessages(String roomId) {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value([]);
    return _local.watchMessages(uid, roomId).map((list) {
      // Convert Maps to Message Objects
      return list.map((m) => Message.fromMap(m['id'], m)).toList();
    });
  }

  Stream<List<ChatRoom>> getUserChats() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value([]);
    return _local.watchConversations(uid).map((list) {
      return list.map((data) => ChatRoom.fromMap(data['id'], data)).toList();
    });
  }

  Stream<ChatRoom?> watchChatData(String roomId) {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(null);
    return _local.watchConversation(uid, roomId).map((data) {
      if (data == null || data.isEmpty) return null;
      return ChatRoom.fromMap(data['id'] ?? roomId, data);
    });
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _presenceHeartbeatTimer?.cancel();
    setOffline();
    _relay.dispose();
    _inboxSubscription?.cancel();
    _presenceSubscription?.cancel();
    _connectivitySubscription?.cancel();
    _syncRequestSubscription?.cancel();
    _syncInboxSubscription?.cancel();
    _syncRequestTimeoutTimer?.cancel();
    _syncStatusController.close();
    _syncProgressController.close();
  }

  // ---------------------------------------------------------------------------
  // GROUP MANAGEMENT (NEW)
  // ---------------------------------------------------------------------------

  Future<void> updateGroupInfo(
    String groupId, {
    String? name,
    String? description,
    File? image,
    bool? isPublic,
    bool? onlyAdminsCanPost,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Process Image if any
    String? imageUrl;
    if (image != null) {
      final bytes = await image.readAsBytes();
      imageUrl = base64Encode(bytes);
    }

    // 2. Local Update
    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final newRoom = Map<String, dynamic>.from(room);
      if (name != null) newRoom['groupName'] = name;
      if (description != null) newRoom['description'] = description;
      if (imageUrl != null) newRoom['groupIcon'] = imageUrl;
      if (isPublic != null) newRoom['isPublic'] = isPublic;
      if (onlyAdminsCanPost != null) {
        newRoom['onlyAdminsCanPost'] = onlyAdminsCanPost;
      }

      await _local.updateConversation(myId, groupId, newRoom);
    }

    // 3. Update Firestore (Source of Truth)
    try {
      final updates = <String, dynamic>{};
      if (name != null) updates['groupName'] = name;
      if (description != null) updates['description'] = description;
      if (imageUrl != null) updates['groupIcon'] = imageUrl;
      if (isPublic != null) updates['isPublic'] = isPublic;
      if (onlyAdminsCanPost != null) {
        updates['onlyAdminsCanPost'] = onlyAdminsCanPost;
      }

      if (updates.isNotEmpty) {
        await _firestore.collection('group_chats').doc(groupId).update(updates);
      }
    } catch (e) {
      debugPrint('Error syncing group info to Firestore: $e');
      // If permission denied or offline, we might want to warn user, but let's proceed for now
    }

    // Firestore Public Registry Sync
    if (isPublic != null) {
      try {
        // We need the current room data to get existing name/desc/icon if not provided in update
        final currentRoom = room ?? _local.getConversation(myId, groupId);
        if (currentRoom != null) {
          if (isPublic) {
            // Update/Create in registry
            final cName =
                name ?? currentRoom['groupName']; // Use new or existing
            final cDesc = description ?? currentRoom['description'];
            final cIcon = imageUrl ?? currentRoom['groupIcon'];

            await FirebaseFirestore.instance
                .collection('public_groups')
                .doc(groupId)
                .set({
                  'id': groupId,
                  'name': cName,
                  'description': cDesc,
                  'icon': cIcon,
                  'updatedAt': FieldValue.serverTimestamp(),
                }, SetOptions(merge: true));
          } else {
            // Remove from registry if turned off
            await FirebaseFirestore.instance
                .collection('public_groups')
                .doc(groupId)
                .delete();
          }
        }
      } catch (e) {
        debugPrint('WARNING: Failed to sync public registry: $e');
        // We don't throw here to allow local/group update to succeed
      }
    }

    // 4. Broadcast 'group_update'
    final payload = jsonEncode({
      'type': 'group_update',
      'id': groupId,
      'name': name,
      'description': description,
      'icon': imageUrl,
      if (isPublic != null) 'isPublic': isPublic,
      if (onlyAdminsCanPost != null) 'onlyAdminsCanPost': onlyAdminsCanPost,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    await _broadcastToGroup(groupId, payload, myId);
  }

  Future<void> addGroupMembers(String groupId, List<String> newUserIds) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Update Local
    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final participants = List<String>.from(room['participants'] ?? []);
      participants.addAll(newUserIds);
      room['participants'] = participants.toSet().toList(); // Unique
      await _local.updateConversation(myId, groupId, room);
    }

    // 2. Update Firestore (Source of Truth)
    try {
      await _firestore.collection('group_chats').doc(groupId).update({
        'participants': FieldValue.arrayUnion(newUserIds),
      });
    } catch (e) {
      debugPrint('Error syncing members to Firestore: $e');
    }

    // 3. Broadcast 'group_member_add'
    final payload = jsonEncode({
      'type': 'group_member_add',
      'id': groupId,
      'added_ids': newUserIds,
    });

    await _broadcastToGroup(groupId, payload, myId);

    // Send full INVITE to new members (Sync)
    // Reuse existing room variable or fetch if needed (it is already fetched above)
    if (room != null) {
      final syncPayload = jsonEncode({
        'type': 'group_create',
        'id': groupId,
        'name': room['groupName'],
        'icon': room['groupIcon'],
        'description': room['description'],
        'participants': room['participants'],
        'admins': room['admins'],
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });

      for (final uid in newUserIds) {
        await _sendToUser(uid, syncPayload);
      }
    }
  }

  Future<void> acceptJoinRequest(String groupId, String userId) async {
    // 1. Remove from pendingRequests locally
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final pending = List<String>.from(room['pendingRequests'] ?? []);
      pending.remove(userId);
      room['pendingRequests'] = pending;
      await _local.updateConversation(myId, groupId, room);
    }

    // 2. Add as member
    await addGroupMembers(groupId, [userId]);
  }

  Future<void> rejectJoinRequest(String groupId, String userId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final pending = List<String>.from(room['pendingRequests'] ?? []);
      pending.remove(userId);
      room['pendingRequests'] = pending;
      await _local.updateConversation(myId, groupId, room);
    }
  }

  Future<void> demoteAdmin(String groupId, String adminId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 0. Update Firestore (Source of Truth)
    try {
      await _firestore.collection('group_chats').doc(groupId).update({
        'admins': FieldValue.arrayRemove([adminId]),
        'adminPermissions.$adminId': FieldValue.delete(),
      });
    } catch (e) {
      debugPrint('Error syncing demote to Firestore: $e');
    }

    // 1. Local Update
    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final admins = List<String>.from(room['admins'] ?? []);
      admins.remove(adminId);
      room['admins'] = admins;

      // Remove permissions
      final perms =
          (room['adminPermissions'] as Map?)?.map(
            (key, value) =>
                MapEntry(key.toString(), List<String>.from(value ?? [])),
          ) ??
          {};
      perms.remove(adminId);
      room['adminPermissions'] = perms;

      await _local.updateConversation(myId, groupId, room);
    }

    // 2. Broadcast Update
    final payload = jsonEncode({
      'type': 'group_admin_update',
      'id': groupId,
      'target_id': adminId,
      'is_promote': false, // Demote
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    await _broadcastToGroup(groupId, payload, myId);
  }

  // --- Toggle Mute ---
  Future<void> toggleMute(String groupId, bool isMuted) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;
    await _local.setMuteStatus(myId, groupId, isMuted);
  }

  // --- Group Handles ---

  Future<void> setGroupHandle(String roomId, String handle) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) throw Exception('Not authenticated');

    // 1. Validate format
    final cleanHandle = handle.toLowerCase().trim();
    if (cleanHandle.isEmpty) throw Exception('المعرف لا يمكن أن يكون فارغاً');
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(cleanHandle)) {
      throw Exception('المعرف يجب أن يكون أحرف إنجليزية وأرقام وبطول 3-20');
    }

    // 2. Check Uniqueness (Firestore Transaction)
    final handleRef = _firestore.collection('group_handles').doc(cleanHandle);
    final roomRef = _firestore.collection('group_chats').doc(roomId);

    // Prepare local data for "Healing" if remote doc is missing
    final localRoom = _local.getConversation(myId, roomId);

    try {
      await _firestore.runTransaction((transaction) async {
        final handleDoc = await transaction.get(handleRef);
        if (handleDoc.exists && handleDoc.data()?['roomId'] != roomId) {
          throw Exception('هذا المعرف مستخدم بالفعل لمجموعة أخرى');
        }

        // Check current handle to cleanup old one if changing
        final roomDoc = await transaction.get(roomRef);

        // SELF-HEALING: If doc missing but we have local data, create it!
        if (!roomDoc.exists) {
          if (localRoom != null) {
            transaction.set(roomRef, {
              'id': roomId,
              'participants': localRoom['participants'],
              'admins': localRoom['admins'],
              'groupName': localRoom['groupName'],
              'isPublic': localRoom['isPublic'] ?? false,
              'groupHandle': cleanHandle, // Set directly
              'createdAt': FieldValue.serverTimestamp(),
            });
          } else {
            throw Exception('بيانات المجموعة غير موجودة (Meta-data missing)');
          }
        } else {
          final oldHandle = roomDoc.data()?['groupHandle'];
          if (oldHandle != null && oldHandle != cleanHandle) {
            transaction.delete(
              _firestore.collection('group_handles').doc(oldHandle),
            );
          }
          // Update room metadata
          transaction.update(roomRef, {'groupHandle': cleanHandle});
        }

        // Set new handle mapping
        transaction.set(handleRef, {
          'roomId': roomId,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (e) {
      debugPrint('Handle Error: $e');
      if (e.toString().contains('permission-denied')) {
        throw Exception('لا تملك صلاحية لتعديل المعرف (Permission Denied)');
      }
      rethrow;
    }

    // 3. Local Update
    final room = _local.getConversation(myId, roomId);
    if (room != null) {
      final newRoom = Map<String, dynamic>.from(room);
      newRoom['groupHandle'] = cleanHandle;
      await _local.updateConversation(myId, roomId, newRoom);
    }

    // 4. Broadcast Update
    final payload = jsonEncode({
      'type': 'group_update',
      'id': roomId,
      'groupHandle': cleanHandle,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    await _broadcastToGroup(roomId, payload, myId);
  }

  Future<ChatRoom?> _fetchRoomFromFirestore(String roomId) async {
    try {
      final doc = await _firestore.collection('group_chats').doc(roomId).get();
      if (!doc.exists) return null;
      final data = doc.data()!;
      return ChatRoom(
        id: roomId,
        participants: List<String>.from(data['participants'] ?? []),
        lastMessage: '',
        lastMessageTime: DateTime.now(),
        unreadCounts: {},
        isGroup: true,
        groupName: data['groupName'],
        groupIcon: data['groupIcon'],
        description: data['description'],
        admins: data['admins'] != null
            ? List<String>.from(data['admins'])
            : null,
        isPublic: data['isPublic'] ?? false,
        onlyAdminsCanPost: data['onlyAdminsCanPost'] ?? false,
        groupHandle: data['groupHandle'],
        category: _readFieldText(data, const [
          'category',
          'groupCategory',
          'channelCategory',
          'categoryName',
          'category_name',
          'section',
          'sectionName',
          'section_name',
        ]),
        source: _readFieldText(data, const [
          'source',
          'sourceName',
          'source_name',
          'provider',
          'providerName',
          'provider_name',
          'playlist',
        ]),
      );
    } catch (e) {
      debugPrint('Error fetching room: $e');
      return null;
    }
  }

  /// **SMART SYNC:**
  /// Wraps validateGroupState with Caching & Deduplication to prevent server spam.
  Future<void> _smartSyncGroup(String roomId) async {
    // 1. Check if sync is already in progress (Deduplication)
    if (_activeGroupSyncs.containsKey(roomId)) {
      return _activeGroupSyncs[roomId];
    }

    // 2. Check cooldown (Cache) - e.g., 1 minute
    final lastSync = _lastGroupSyncTime[roomId];
    if (lastSync != null &&
        DateTime.now().difference(lastSync) < const Duration(minutes: 1)) {
      return; // Skip sync, use local data
    }

    // 3. Start Sync
    final future = validateGroupState(roomId)
        .then((_) {
          _lastGroupSyncTime[roomId] = DateTime.now();
        })
        .whenComplete(() {
          _activeGroupSyncs.remove(roomId);
        });

    _activeGroupSyncs[roomId] = future;
    return future;
  }

  /// **SECURITY: STRICT STATE VALIDATION**
  /// Fetches latest data from Firestore.
  /// 1. If user is NOT in participants -> Deletes local chat & throws SecurityException.
  /// 2. If user IS in participants -> Updates local cache (Admins, Permissions, etc).
  Future<void> validateGroupState(String roomId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    debugPrint('SECURITY: Validating group state for $roomId...');

    try {
      final doc = await _firestore.collection('group_chats').doc(roomId).get();

      if (!doc.exists) {
        // Group deleted remotely
        debugPrint(
          'SECURITY ALERT: Group $roomId no longer exists. Deleting local.',
        );
        await deleteChat(roomId);
        throw Exception('المجموعة لم تعد موجودة');
      }

      final data = doc.data()!;
      final participants = List<String>.from(data['participants'] ?? []);

      // 1. STRICT MEMBERSHIP CHECK
      if (!participants.contains(myId)) {
        debugPrint(
          'SECURITY ALERT: User $myId is NO LONGER a member of $roomId.',
        );
        // IMMEDIATE REVOCATION
        await deleteChat(roomId);
        throw Exception('security_kicked');
      }

      // 2. STATE SYNC (Admins, Permissions, Roles, Group Info)
      final room = _local.getConversation(myId, roomId);
      if (room != null) {
        final newRoom = Map<String, dynamic>.from(room);

        // Sync critical fields
        newRoom['participants'] = participants;
        newRoom['admins'] = List<String>.from(data['admins'] ?? []);
        newRoom['adminPermissions'] = data['adminPermissions']; // Map
        newRoom['onlyAdminsCanPost'] = data['onlyAdminsCanPost'] ?? false;
        newRoom['isPublic'] = data['isPublic'] ?? false;

        // CRITICAL FIX: Sync group info fields to prevent deletion
        if (data.containsKey('groupHandle')) {
          newRoom['groupHandle'] = data['groupHandle'];
        }
        if (data.containsKey('groupName')) {
          newRoom['groupName'] = data['groupName'];
        }
        if (data.containsKey('groupIcon')) {
          newRoom['groupIcon'] = data['groupIcon'];
        }
        if (data.containsKey('description')) {
          newRoom['description'] = data['description'];
        }
        final syncedCategory = _readFieldText(data, const [
          'category',
          'groupCategory',
          'channelCategory',
          'categoryName',
          'category_name',
          'section',
          'sectionName',
          'section_name',
        ]);
        if (syncedCategory != null) {
          newRoom['category'] = syncedCategory;
        }
        final syncedSource = _readFieldText(data, const [
          'source',
          'sourceName',
          'source_name',
          'provider',
          'providerName',
          'provider_name',
          'playlist',
        ]);
        if (syncedSource != null) {
          newRoom['source'] = syncedSource;
        }

        // Check if I am now Owner (rare but possible via transfer)
        // newRoom['createdBy'] = data['createdBy']; // If we stored this locally

        await _local.updateConversation(myId, roomId, newRoom);
        debugPrint('SECURITY: Local state synchronized with Firestore.');
      } else {
        // NEW: Create if missing locally but valid remotely (Self-Healing)
        debugPrint(
          'SECURITY: Group $roomId found remotely but missing locally. Syncing...',
        );
        await _createLocalGroupConversation(roomId, data);
      }
    } catch (e) {
      if (e.toString().contains('security_kicked')) rethrow;
      debugPrint('Warning: Failed to validate group state (Offline?): $e');
      // If offline, we trust local state for now, but we tried.
    }
  }

  Future<void> removeGroupMember(String groupId, String memberId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    debugPrint('DEBUG: removing member $memberId from group $groupId');

    final payload = jsonEncode({
      'type': 'group_member_remove',
      'id': groupId,
      'removed_id': memberId,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    // 0. Force send to the removed member
    await _sendToUser(memberId, payload);

    // 0.5 Update Firestore (Source of Truth)
    try {
      await _firestore.collection('group_chats').doc(groupId).update({
        'participants': FieldValue.arrayRemove([memberId]),
        'admins': FieldValue.arrayRemove([memberId]), // Also remove from admins
      });
    } catch (e) {
      debugPrint('Error syncing removal to Firestore: $e');
    }

    // 1. Broadcast to everyone currently in the group
    await _broadcastToGroup(groupId, payload, myId);

    // 2. Local Update (Optimistic removal from participant list)
    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final participants = List<String>.from(room['participants'] ?? []);
      participants.remove(memberId);
      final newRoom = Map<String, dynamic>.from(room);
      newRoom['participants'] = participants;
      await _local.updateConversation(myId, groupId, newRoom);
    }
  }

  Future<void> leaveGroup(String roomId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Notify others
    try {
      final payload = jsonEncode({
        'type': 'group_member_remove',
        'id': roomId,
        'removed_id': myId,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });

      await _broadcastToGroup(roomId, payload, myId);
    } catch (e) {
      debugPrint('Warning: Failed to broadcast leave group: $e');
    }

    // 1.5 Update Firestore (CRITICAL FIX: Remove self from remote list)
    try {
      await _firestore.collection('group_chats').doc(roomId).update({
        'participants': FieldValue.arrayRemove([myId]),
        'admins': FieldValue.arrayRemove([myId]),
      });
    } catch (e) {
      debugPrint('Error removing self from Firestore group: $e');
    }

    // 2. Delete Local Copy
    try {
      await deleteChat(roomId);
    } catch (e) {
      debugPrint('Error deleting local chat after leave: $e');
    }
  }

  Future<void> promoteAdmin(String groupId, String memberId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    final payload = jsonEncode({
      'type': 'group_admin_update',
      'id': groupId,
      'target_id': memberId,
      'is_promote': true,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    await _broadcastToGroup(groupId, payload, myId);

    // Update Firestore
    try {
      final defaultPerms = [
        'change_info',
        'add_members',
        'remove_members',
        'manage_admins',
      ];
      await _firestore.collection('group_chats').doc(groupId).update({
        'admins': FieldValue.arrayUnion([memberId]),
        'adminPermissions.$memberId': defaultPerms,
      });
    } catch (e) {
      debugPrint('Error syncing promo to Firestore: $e');
    }

    // Local Update
    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final admins = List<String>.from(room['admins'] ?? []);
      if (!admins.contains(memberId)) {
        admins.add(memberId);

        // Initialize default permissions for new admin
        final perms =
            (room['adminPermissions'] as Map?)?.map(
              (key, value) =>
                  MapEntry(key.toString(), List<String>.from(value ?? [])),
            ) ??
            {};
        perms[memberId] = [
          'change_info',
          'add_members',
          'remove_members',
          'manage_admins',
        ];

        final newRoom = Map<String, dynamic>.from(room);
        newRoom['admins'] = admins;
        newRoom['adminPermissions'] = perms;

        await _local.updateConversation(myId, groupId, newRoom);
      }
    }
  }

  // Helper to send to all room participants
  Future<void> _broadcastToGroup(
    String groupId,
    String payload,
    String senderId,
  ) async {
    final room = _local.getConversation(senderId, groupId);
    if (room == null) {
      debugPrint('DEBUG: _broadcastToGroup failed - room not found locally');
      return;
    }

    final participants = List<String>.from(room['participants'] ?? []);
    debugPrint(
      'DEBUG: Broadcasting to ${participants.length} participants: $participants',
    );

    for (final uid in participants) {
      if (uid == senderId) continue; // Skip self
      await _sendToUser(uid, payload);
    }
  }

  Future<void> _sendToUser(String userId, String payload) async {
    try {
      final key = await _keyRepo.getUserPublicKey(userId);
      if (key == null) return;

      final encryptedBundle = await EncryptionHelper.encryptMessage(
        payload,
        key,
      );

      final myPrivateKey = await CryptoService().getPrivateKeyPem();
      if (myPrivateKey != null) {
        final signature = _signPayload(payload, myPrivateKey);
        if (signature != null) {
          encryptedBundle['signature'] = signature;
        }
      }

      final cmdId = 'cmd_${DateTime.now().millisecondsSinceEpoch}_$userId';

      await _relay.pushToRelay(
        receiverId: userId,
        messageId: cmdId,
        encryptedBundle: encryptedBundle,
      );
    } catch (e) {
      debugPrint('DEBUG: Failed to send command to $userId: $e');
    }
  }

  // --- JOIN REQUESTS ---
  Future<void> requestToJoinGroup(String groupId, String adminId) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) return;

    final payload = jsonEncode({
      'type': 'join_request',
      'groupId': groupId,
      'requesterId': currentUser.uid,
      'requesterName': currentUser.displayName ?? 'Unknown',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    await _sendToUser(adminId, payload);
  }

  // ---------------------------------------------------------------------------
  // HELPER FOR ROBUST DECRYPTION (PFS-Lite)
  // ---------------------------------------------------------------------------
  Future<String> _attemptDecryption(
    Map<String, dynamic> bundle,
    String primaryKey,
  ) async {
    try {
      // 1. Try Primary Key
      return await EncryptionHelper.decryptMessage(bundle, primaryKey);
    } catch (e) {
      debugPrint(
        'DEBUG: Decryption with primary key failed. Trying archives...',
      );

      // 2. Try Archived Keys
      final archivedKeys = await CryptoService().getArchivedPrivateKeys();
      for (final key in archivedKeys) {
        try {
          final result = await EncryptionHelper.decryptMessage(bundle, key);
          debugPrint('DEBUG: Recovered message using archived key.');
          return result;
        } catch (_) {
          // Continue to next key
        }
      }

      // 3. All Failed
      debugPrint('ERROR: All decryption attempts failed.');
      throw Exception('Decryption Failed: Invalid Key');
    }
  }

  Future<void> updateAdminPermissions(
    String groupId,
    String targetAdminId,
    List<String> permissions,
  ) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Update Firestore (Source of Truth)
    try {
      await _firestore.collection('group_chats').doc(groupId).update({
        'adminPermissions.$targetAdminId': permissions,
      });
    } catch (e) {
      debugPrint('Error syncing permissions to Firestore: $e');
    }

    // 2. Local Update
    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final perms =
          (room['adminPermissions'] as Map?)?.map(
            (key, value) =>
                MapEntry(key.toString(), List<String>.from(value ?? [])),
          ) ??
          {};
      perms[targetAdminId] = permissions;
      room['adminPermissions'] = perms;
      await _local.updateConversation(myId, groupId, room);
    }

    // 3. Broadcast
    final payload = jsonEncode({
      'type': 'group_admin_perms_update',
      'id': groupId,
      'target_id': targetAdminId,
      'permissions': permissions,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    await _broadcastToGroup(groupId, payload, myId);
  }

  bool hasPermission(String groupId, String permission) {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return false;

    final room = _local.getConversation(myId, groupId);
    if (room == null) return false;

    // Owner has all permissions
    if (room['createdBy'] == myId) return true;
    if (room['createdBy'] == null &&
        (room['id'] as String).endsWith('_$myId')) {
      return true;
    }

    // Check specific permission
    final permsMap = room['adminPermissions'] as Map?;
    if (permsMap == null) return false;

    final myPerms = List<String>.from(permsMap[myId] ?? []);
    return myPerms.contains(permission);
  }

  Future<void> deleteGroupForEveryone(String groupId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;
    // 1 Clean up 'group_handles' if exists
    final room = _local.getConversation(myId, groupId);
    if (room != null) {
      final handle = room['groupHandle'];
      if (handle != null) {
        try {
          await _firestore.collection('group_handles').doc(handle).delete();
        } catch (e) {
          debugPrint('Handle delete warning: $e');
        }
      }
    }

    // 2. Broadcast 'delete_conversation' to all participants
    // We send this BEFORE deleting Firestore doc, so participants can receive it via Relay logic.
    // (Relay logic relies on P2P, so Firestore doc not strictly required for key exchange if cached,
    // but better to keep doc alive until message sent).
    final payload = jsonEncode({
      'type': 'delete_conversation',
      'id': groupId,
      'groupId': groupId,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    await _broadcastToGroup(groupId, payload, myId);

    // Delete Locally
    await _local.deleteConversation(myId, groupId);

    try {
      await _firestore.collection('group_chats').doc(groupId).delete();
    } catch (e) {
      debugPrint('Firestore group delete warning: $e');
    }
  }

  // --- SELF HEALING: SYNC DELETED GROUPS ---
  // Call this on app startup or periodically
  Future<void> syncDeletedGroups() async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Get all local groups
    final allChats = await _local.watchConversations(myId).first;
    final groups = allChats.where((c) => c['isGroup'] == true).toList();

    for (final group in groups) {
      final roomId = group['id'];
      if (roomId == null) continue;

      try {
        // 2. Check Firestore existence
        final doc = await _firestore
            .collection('group_chats')
            .doc(roomId)
            .get();
        if (!doc.exists) {
          debugPrint(
            'SYNC: Found deleted group locally ($roomId). Cleaning up...',
          );
          await _local.deleteConversation(myId, roomId);
        }
      } catch (e) {
        // Ignore errors (offline, etc) - we only delete if we are SURE it doesn't exist
      }
    }
  }

  // =========================================================================
  // DEEP LINKING: Join Group by Handle
  // =========================================================================

  /// Get current user ID (helper for widgets)
  String? get currentUserId => _auth.currentUser?.uid;

  /// Get group info by handle (for link preview/handling)
  Future<Map<String, dynamic>?> getGroupInfoByHandle(String handle) async {
    try {
      // 1. Look up group ID from handle
      final handleDoc = await _firestore
          .collection('group_handles')
          .doc(handle.toLowerCase())
          .get();

      if (!handleDoc.exists) {
        return null;
      }

      final groupId = handleDoc.data()?['roomId'] as String?;
      if (groupId == null) {
        return null;
      }

      // 2. Get group info
      final groupDoc = await _firestore
          .collection('group_chats')
          .doc(groupId)
          .get();

      if (!groupDoc.exists) {
        return null;
      }

      final data = groupDoc.data()!;
      return {
        'id': groupId,
        'groupName': data['groupName'],
        'groupIcon': data['groupIcon'],
        'description': data['description'],
        'groupHandle': data['groupHandle'],
        'isPublic': data['isPublic'] ?? false,
        'participants': data['participants'] ?? [],
        'admins': data['admins'] ?? [],
      };
    } catch (e) {
      debugPrint('ERROR: Failed to get group info by handle: $e');
      return null;
    }
  }

  /// Join a group by its handle (@handle)
  /// This is used by deep linking to join groups from shared links
  /// SAFE: Uses existing Firestore logic, doesn't touch encryption
  Future<void> joinGroupByHandle(String handle) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) {
      throw Exception('يجب تسجيل الدخول أولاً');
    }

    debugPrint('DEBUG: Looking up group with handle: @$handle');

    try {
      // 1. Look up group ID from handle
      final handleDoc = await _firestore
          .collection('group_handles')
          .doc(handle.toLowerCase())
          .get();

      if (!handleDoc.exists) {
        throw Exception('المجموعة غير موجودة');
      }

      final groupId = handleDoc.data()?['roomId'] as String?;
      if (groupId == null) {
        throw Exception('بيانات المجموعة غير صحيحة');
      }

      debugPrint('DEBUG: Found group ID: $groupId');

      // 2. Get group info from Firestore
      final groupDoc = await _firestore
          .collection('group_chats')
          .doc(groupId)
          .get();

      if (!groupDoc.exists) {
        throw Exception('المجموعة غير موجودة');
      }

      final groupData = groupDoc.data()!;
      final participants = List<String>.from(groupData['participants'] ?? []);
      final isPublic = groupData['isPublic'] ?? false;

      // 3. Check if already a member
      if (participants.contains(myId)) {
        debugPrint('DEBUG: User is already a member of this group');
        // Just create/update local conversation
        await _createLocalGroupConversation(groupId, groupData);
        return;
      }

      // 4. Join based on group type
      if (isPublic) {
        debugPrint('DEBUG: Joining public group directly');
        await _joinPublicGroupDirect(groupId, groupData);
      } else {
        debugPrint('DEBUG: Group is private, would need to send join request');
        // For now, just throw an error
        // In the future, implement join request system
        throw Exception('المجموعة خاصة - يجب إرسال طلب انضمام');
      }

      debugPrint('DEBUG: Successfully joined group @$handle');
    } catch (e) {
      debugPrint('ERROR: Failed to join group by handle: $e');
      rethrow;
    }
  }

  /// Helper: Join a public group directly
  Future<void> _joinPublicGroupDirect(
    String groupId,
    Map<String, dynamic> groupData,
  ) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // Add user to participants in Firestore
    await _firestore.collection('group_chats').doc(groupId).update({
      'participants': FieldValue.arrayUnion([myId]),
    });

    // Create local conversation
    await _createLocalGroupConversation(groupId, groupData);

    // Send system message about join
    await _sendSystemMessage(
      groupId: groupId,
      userId: myId,
      messageText: 'انضممت إلى المجموعة',
    );

    // Broadcast join to existing members
    final payload = jsonEncode({
      'type': 'group_member_add',
      'id': groupId,
      'added_id': myId,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    await _broadcastToGroup(groupId, payload, myId);
  }

  /// Helper: Create local group conversation
  Future<void> _createLocalGroupConversation(
    String groupId,
    Map<String, dynamic> groupData,
  ) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    final groupName = _readFieldText(groupData, const [
      'groupName',
      'name',
      'title',
    ]);
    final groupIcon = _readFieldText(groupData, const [
      'groupIcon',
      'icon',
      'imageUrl',
    ]);
    final groupDescription = _readFieldText(groupData, const [
      'description',
      'desc',
    ]);
    final groupHandle = _readFieldText(groupData, const [
      'groupHandle',
      'handle',
    ]);
    final category = _readFieldText(groupData, const [
      'category',
      'groupCategory',
      'channelCategory',
      'categoryName',
      'category_name',
      'section',
      'sectionName',
      'section_name',
    ]);
    final source = _readFieldText(groupData, const [
      'source',
      'sourceName',
      'source_name',
      'provider',
      'providerName',
      'provider_name',
      'playlist',
    ]);

    final conversation = {
      'id': groupId,
      'isGroup': true,
      'groupName': groupName ?? 'Group',
      'groupIcon': groupIcon,
      'description': groupDescription,
      'groupHandle': groupHandle,
      'participants': groupData['participants'] ?? [],
      'admins': groupData['admins'] ?? [],
      'isPublic': groupData['isPublic'] ?? false,
      'onlyAdminsCanPost': groupData['onlyAdminsCanPost'] ?? false,
      'adminPermissions': groupData['adminPermissions'],
      'lastMessageTime': DateTime.now().millisecondsSinceEpoch,
      'lastMessage': 'You joined the group',
      'unreadCounts': <String, int>{myId: 0},
      if (category != null) 'category': category,
      if (source != null) 'source': source,
      if (groupData['createdBy'] != null) 'createdBy': groupData['createdBy'],
    };

    await _local.updateConversation(myId, groupId, conversation);
  }

  /// Helper: Send a system message to a group
  Future<void> _sendSystemMessage({
    required String groupId,
    required String userId,
    required String messageText,
  }) async {
    try {
      final messageId = const Uuid().v4();
      final now = DateTime.now();

      final message = Message(
        id: messageId,
        senderId: userId,
        text: messageText,
        timestamp: now,
        isRead: true,
        type: 'system', // Special type for system messages
        isSystemMessage: true,
        status: MessageStatus.sent,
      );

      // Save to Firestore
      await _firestore
          .collection('group_chats')
          .doc(groupId)
          .collection('messages')
          .doc(messageId)
          .set(message.toMap());

      // Save locally for self
      await _local.saveMessage(userId, groupId, message.toMap());

      // Update last message in conversation
      await _local.updateConversationLastMessage(
        userId,
        groupId,
        messageText,
        now,
      );
    } catch (e) {
      debugPrint('ERROR: Failed to send system message: $e');
    }
  }

  /// Helper: Save a system message locally only (for incoming events)
  Future<void> _saveLocalSystemMessage(String groupId, String text) async {
    try {
      final messageId = const Uuid().v4();
      final message = Message(
        id: messageId,
        senderId: 'system',
        text: text,
        timestamp: DateTime.now(),
        isRead: true,
        type: 'system',
        isSystemMessage: true,
        status: MessageStatus.read,
      );
      await _local.saveMessage(
        _auth.currentUser!.uid,
        groupId,
        message.toMap(),
      );
    } catch (e) {
      debugPrint('Failed to save local system message: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // P2P HISTORY SYNC (Peer-to-Peer Recovery)
  // ---------------------------------------------------------------------------

  StreamSubscription? _syncRequestSubscription;
  StreamSubscription? _syncInboxSubscription;

  void _initializeSyncListeners() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    // 1. Listen for requests FROM others
    _syncRequestSubscription = _firestore
        .collection('users')
        .doc(uid)
        .collection('sync_requests')
        .snapshots()
        .listen(
          (snapshot) {
            for (final change in snapshot.docChanges) {
              if (change.type == DocumentChangeType.added) {
                final data = change.doc.data();
                if (data != null) {
                  _processSyncRequest(SyncRequest.fromMap(data), change.doc.id);
                }
              }
            }
          },
          onError: (e) {
            debugPrint('Error listening to sync_requests: $e');
          },
        );

    // 2. Listen for synced data FOR me
    // 2. Listen for synced data FOR me
    _syncInboxSubscription = _firestore
        .collection('users')
        .doc(uid)
        .collection('sync_inbox')
        .snapshots()
        .listen(
          (snapshot) {
            for (final change in snapshot.docChanges) {
              if (change.type == DocumentChangeType.added) {
                final data = change.doc.data();
                if (data != null) {
                  _processSyncIncomingBundle(data, uid, change.doc.id);
                }
              }
            }
          },
          onError: (e) {
            debugPrint('DEBUG: Error listening to sync_inbox: $e');
          },
          cancelOnError: false,
        );
  }

  /// Step 1: I request sync from a peer
  Future<void> requestHistorySync(String peerId, {bool force = false}) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null || peerId.isEmpty || peerId == myId) return;

    // Throttle: 3s debounce for manual force sync, 15s for automatic sync.
    final lastSent = _lastSyncRequestSent[peerId];
    final minInterval = force
        ? const Duration(seconds: 3)
        : const Duration(seconds: 15);
    if (lastSent != null && DateTime.now().difference(lastSent) < minInterval) {
      debugPrint('P2P Sync: Request to $peerId throttled');
      return;
    }
    _lastSyncRequestSent[peerId] = DateTime.now();

    _syncRequestTimeoutTimer?.cancel();
    _emitSyncState(
      SyncStatus.requesting,
      message: 'جاري الاتصال بالطرف الآخر ومطابقة السجل المشفر...',
    );

    try {
      await CryptoService().initializeKeys();
      final myPublicKey = await CryptoService().getPublicKeyPem();
      if (myPublicKey == null) throw Exception('No public key found');

      final roomId = _getRoomId(myId, peerId);
      final localMsgs = await _local.getMessages(myId, roomId);

      // If the user explicitly initiates a manual sync (force == true),
      // clear any local conversation-deletion marker so incoming sync bundles
      // are accepted. If the chat is completely empty locally (data was lost
      // or deleted on this side only), reset clearedAt so the peer's remaining
      // history can be restored while still respecting individually deleted IDs.
      final wasDeletedForEveryone = await _local
          .isConversationDeletedForEveryone(myId, roomId);
      if (force) {
        if (localMsgs.isEmpty && !wasDeletedForEveryone) {
          await _local.resetConversationClearedAt(myId, roomId);
        }
        await _local.clearConversationDeletion(myId, roomId);
      }

      final clearedAt = await _local.getConversationClearedAt(myId, roomId);
      final deletedSet = await _local.getDeletedMessageIds(myId, roomId);

      // Build list of message IDs that are already complete locally
      // (so the peer only sends missing messages or messages with missing media files).
      final List<String> completeIds = [];
      for (final m in localMsgs) {
        final msgId = m['id']?.toString() ?? '';
        if (msgId.isEmpty) continue;
        if (m['status'] == 'requesting_resync') continue;

        final type = m['type']?.toString() ?? 'text';
        if (type == 'text') {
          if ((m['text']?.toString() ?? '').trim().isNotEmpty) {
            completeIds.add(msgId);
          }
        } else if (_isMediaMessageType(type)) {
          final rawPath =
              (m['imageUrl'] ?? m['audioUrl'] ?? m['fileUrl'])?.toString() ??
              '';
          final resolvedFile = await _resolveLocalMediaFile(rawPath);
          if (resolvedFile != null) {
            completeIds.add(msgId);
          }
        }
      }

      // Cap lists to keep Firestore document lightweight
      final cappedDeleted = deletedSet.length > 500
          ? deletedSet.toList().sublist(deletedSet.length - 500)
          : deletedSet.toList();
      final cappedComplete = completeIds.length > 500
          ? completeIds.sublist(completeIds.length - 500)
          : completeIds;

      final request = SyncRequest(
        id: const Uuid().v4(),
        requesterId: myId,
        requesterPublicKey: myPublicKey,
        timestamp: DateTime.now().millisecondsSinceEpoch,
        clearedAt: clearedAt > 0 ? clearedAt : null,
        deletedIds: cappedDeleted,
        completeIds: cappedComplete,
      );

      // Send to Peer's request queue
      await _firestore
          .collection('users')
          .doc(peerId)
          .collection('sync_requests')
          .doc(request.id)
          .set(request.toMap());

      debugPrint(
        'P2P Sync: Differential request sent to $peerId (deleted=${cappedDeleted.length}, complete=${cappedComplete.length}, clearedAt=$clearedAt)',
      );

      // Auto-complete timeout if peer is offline or has no new messages
      _syncRequestTimeoutTimer = Timer(const Duration(seconds: 12), () {
        _emitSyncState(
          SyncStatus.completed,
          message: 'السجل محدّث بالكامل ✓',
        );
        Future.delayed(const Duration(milliseconds: 2200), () {
          _emitSyncState(SyncStatus.idle);
        });
      });
    } catch (e) {
      debugPrint('P2P Sync Error: Failed to send request: $e');
      _emitSyncState(
        SyncStatus.error,
        message: 'تعذر إرسال طلب المزامنة',
      );
      Future.delayed(const Duration(seconds: 3), () {
        _emitSyncState(SyncStatus.idle);
      });
    }
  }

  /// Step 2: specialized processing of SyncRequest
  Future<void> _processSyncRequest(SyncRequest request, String docId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // Ignore requests older than 5 minutes
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - request.timestamp > 5 * 60 * 1000) {
      _firestore
          .collection('users')
          .doc(myId)
          .collection('sync_requests')
          .doc(docId)
          .delete();
      return;
    }

    try {
      debugPrint('P2P Sync: Processing request from ${request.requesterId}');

      // Rate-limit repeated sync requests from the same requester (5 seconds)
      final lastHandled = _lastSyncRequestHandled[request.requesterId];
      if (lastHandled != null &&
          DateTime.now().difference(lastHandled) < const Duration(seconds: 5)) {
        debugPrint(
          'P2P Sync: Ignoring rapid repeated request from ${request.requesterId}',
        );
        await _firestore
            .collection('users')
            .doc(myId)
            .collection('sync_requests')
            .doc(docId)
            .delete();
        return;
      }

      // 1. Get Conversation ID & messages
      final roomId = _getRoomId(myId, request.requesterId);
      final localRoom = _local.getConversation(myId, roomId);
      final messages = await _local.getMessages(myId, roomId);

      // SECURITY: Only respond if a real local conversation or message history exists
      if (localRoom == null && messages.isEmpty) {
        debugPrint(
          'P2P Sync: No local conversation with ${request.requesterId}. Ignoring request.',
        );
        await _firestore
            .collection('users')
            .doc(myId)
            .collection('sync_requests')
            .doc(docId)
            .delete();
        return;
      }

      _lastSyncRequestHandled[request.requesterId] = DateTime.now();

      final effectiveClearedAt = request.clearedAt ?? 0;

      final localDeletedIds = await _local.getDeletedMessageIds(myId, roomId);
      final excludedIds = <String>{
        ...localDeletedIds,
        ...request.deletedIds,
        ...request.completeIds,
      };

      final validMessages = messages.where((m) {
        if (m['isDeletedEverywhere'] == true) return false;
        if (m['isDeleted'] == true) return false;
        final msgId = m['id']?.toString() ?? '';
        if (msgId.isEmpty || excludedIds.contains(msgId)) return false;

        final msgTs = _asInt(m['timestamp']) ?? 0;
        if (effectiveClearedAt > 0 && msgTs <= effectiveClearedAt) {
          return false;
        }

        final type = m['type']?.toString() ?? 'text';
        if (!['text', 'image', 'audio', 'voice', 'file'].contains(type) &&
            !_isAttachmentType(type)) {
          return false;
        }
        return true;
      }).toList();

      if (validMessages.isEmpty) {
        debugPrint(
          'P2P Sync: No new/missing messages to sync. Sending empty confirmation batch.',
        );
      }

      // 3. Re-Encrypt and Bundle
      final List<Map<String, dynamic>> reEncryptedBundle = [];
      final myPrivKey = await CryptoService().getPrivateKeyPem();

      for (final msg in validMessages) {
        String? decryptedContent;
        final String type = msg['type']?.toString() ?? 'text';

        // Extract content based on message type with full fallback support
        try {
          if (type == 'text') {
            decryptedContent = msg['text']?.toString();
          } else if (type == 'image') {
            decryptedContent = (msg['imageUrl'] ?? msg['fileUrl'])?.toString();
          } else if (type == 'audio' || type == 'voice') {
            decryptedContent = (msg['audioUrl'] ?? msg['fileUrl'])?.toString();
          } else if (_isMediaMessageType(type)) {
            decryptedContent =
                (msg['fileUrl'] ?? msg['imageUrl'] ?? msg['audioUrl'])
                    ?.toString();
          } else {
            continue;
          }

          if (decryptedContent == null || decryptedContent.trim().isEmpty) {
            debugPrint(
              'DEBUG: Skipping message ${msg['id']} - type=$type has no content',
            );
            continue;
          }
        } catch (e) {
          debugPrint(
            'DEBUG: Error extracting content for sync message ${msg['id']}: $e',
          );
          continue;
        }

        // Handling Media (Image/Audio/Voice/File): Resolve local file & convert to Base64
        if (_isMediaMessageType(type)) {
          try {
            final file = await _resolveLocalMediaFile(decryptedContent);
            if (file == null || !await file.exists()) {
              debugPrint(
                'DEBUG: Media file not found for sync: $decryptedContent (type=$type, msgId=${msg['id']})',
              );
              continue;
            }

            final length = await file.length();
            // Allow up to 100MB per file in P2P Sync (handles videos, documents, and large archives like 70MB).
            const maxFileSize = 100 * 1024 * 1024; // 100MB max direct P2P sync

            if (length == 0) {
              continue;
            }

            if (length > maxFileSize) {
              debugPrint(
                'DEBUG: Media file exceeds max direct sync size ($length > $maxFileSize bytes) for msgId=${msg['id']}. Syncing metadata with requesting_resync status.',
              );
              // For files exceeding 100MB, sync metadata so the bubble appears in chat
              // and the user can stream it chunk-by-chunk via requestFileResync.
              final fname = msg['fileName']?.toString() ?? file.path.split(RegExp(r'[/\\]')).last;
              decryptedContent = '__NISABA_OVERSIZED_MEDIA__:$fname';
            } else {
              final bytes = await file.readAsBytes();
              decryptedContent = base64Encode(bytes);
            }
          } catch (e) {
            debugPrint(
              'DEBUG: Error processing media file for sync: $e (type=$type, msgId=${msg['id']})',
            );
            continue;
          }
        }

        if (myPrivKey == null) {
          debugPrint('SECURITY: Cannot export sync message without private key');
          continue;
        }

        // Encrypt for Peer
        final encrypted = await EncryptionHelper.encryptMessage(
          decryptedContent,
          request.requesterPublicKey,
        );

        final Map<String, dynamic> syncMsg = {};
        syncMsg['id'] = msg['id']?.toString() ?? const Uuid().v4();
        syncMsg['senderId'] = msg['senderId']?.toString() ?? myId;
        syncMsg['type'] = type;
        syncMsg['payload'] = jsonEncode(encrypted);

        final sig = _signPayload(syncMsg['payload'] as String, myPrivKey);
        if (sig == null || sig.isEmpty) {
          debugPrint(
            'SECURITY: Cannot export unsigned sync message ${syncMsg['id']}.',
          );
          continue;
        }
        syncMsg['syncSignature'] = sig;

        if (msg['fileName'] != null) {
          syncMsg['fileName'] = msg['fileName']?.toString();
        }
        if (msg['audioDuration'] != null) {
          syncMsg['audioDuration'] = msg['audioDuration'];
        }
        if (msg['timestamp'] != null) {
          syncMsg['timestamp'] = msg['timestamp'];
        }
        if (msg['replyToId'] != null) {
          syncMsg['replyToId'] = msg['replyToId']?.toString();
        }
        if (msg['reactions'] != null && msg['reactions'] is Map) {
          syncMsg['reactions'] = Map<String, dynamic>.from(
            msg['reactions'] as Map,
          );
        }
        if (msg['replySnapshot'] != null) {
          final replySnap = msg['replySnapshot'];
          if (replySnap is Map) {
            final textValue = replySnap['text']?.toString() ?? '';
            final textLength = textValue.length;
            final optimizedReply = <String, dynamic>{
              'id': replySnap['id'],
              'text': textLength > 100
                  ? textValue.substring(0, 100)
                  : textValue,
              'senderId': replySnap['senderId'],
              'type': replySnap['type'],
            };
            final snapJson = jsonEncode(optimizedReply);
            if (snapJson.length < 500) {
              syncMsg['replySnapshot'] = optimizedReply;
            } else {
              syncMsg['replySnapshot'] = {
                'id': replySnap['id'],
                'text': textLength > 50
                    ? textValue.substring(0, 50)
                    : textValue,
                'type': replySnap['type'] ?? 'text',
              };
            }
          }
        }
        if (msg['isRead'] != null) {
          syncMsg['isRead'] = msg['isRead'];
        }
        final exportedStatus = msg['status']?.toString();
        syncMsg['status'] =
            exportedStatus == 'sending' ||
                exportedStatus == 'pending' ||
                exportedStatus == 'failed' ||
                exportedStatus == 'uploading' ||
                exportedStatus == 'requesting_resync'
            ? 'sent'
            : (exportedStatus ?? 'sent');

        reEncryptedBundle.add(syncMsg);
      }

      // PHASE 1: SEGMENTATION (Break down large single messages)
      final List<Map<String, dynamic>> segmentedBundle = [];
      const int maxMsgSize = 400 * 1024; // 400 KB per segment

      for (final msg in reEncryptedBundle) {
        try {
          final String msgJson = jsonEncode(msg);
          final int msgSize = utf8.encode(msgJson).length;

          if (msgSize <= maxMsgSize) {
            segmentedBundle.add(msg);
          } else {
            final encodedBytes = utf8.encode(msgJson);
            final totalLen = encodedBytes.length;
            int offset = 0;
            int partIndex = 0;
            final totalParts = (totalLen / maxMsgSize).ceil();
            final String originalId = msg['id'].toString();

            while (offset < totalLen) {
              final int end = (offset + maxMsgSize < totalLen)
                  ? offset + maxMsgSize
                  : totalLen;
              final subBytes = encodedBytes.sublist(offset, end);
              final String chunkStr = base64Encode(subBytes);

              segmentedBundle.add({
                'isSegment': true,
                'originalId': originalId,
                'partIndex': partIndex,
                'totalParts': totalParts,
                'data': chunkStr,
                'senderId': myId,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              });

              offset += maxMsgSize;
              partIndex++;
            }
          }
        } catch (e) {
          debugPrint('DEBUG: Error segmenting message ${msg['id']}: $e');
          continue;
        }
      }

      // PHASE 2: BATCHING (Group items into upload batches)
      const int maxBatchSize = 750 * 1024; // 750 KB per batch
      List<Map<String, dynamic>> currentBatch = [];
      int currentBatchSize = 0;
      int chunksSent = 0;

      final myPubKey = await CryptoService().getPublicKeyPem();
      try {
        await _keyRepo.uploadMyPublicKey();
      } catch (_) {}

      Future<void> sendBatch(List<Map<String, dynamic>> batch) async {
        final batchId = const Uuid().v4();
        final String bundleJson = jsonEncode(batch);
        await _firestore
            .collection('users')
            .doc(request.requesterId)
            .collection('sync_inbox')
            .doc(batchId)
            .set({
              'timestamp': DateTime.now().millisecondsSinceEpoch,
              'senderId': myId,
              if (myPubKey != null && myPubKey.isNotEmpty)
                'senderPublicKey': myPubKey,
              'sync_bundle_json': bundleJson,
            });
      }

      if (segmentedBundle.isEmpty) {
        // Always send an empty confirmation batch so the requester immediately
        // knows the conversation is up-to-date without hanging on timeout.
        await sendBatch(const []);
        chunksSent = 1;
      } else {
        for (var i = 0; i < segmentedBundle.length; i++) {
          final item = segmentedBundle[i];
          try {
            final String itemJson = jsonEncode(item);
            final int itemSize = utf8.encode(itemJson).length;

            if (currentBatch.isNotEmpty &&
                (currentBatchSize + itemSize + 2048) > maxBatchSize) {
              await sendBatch(currentBatch);
              chunksSent++;
              currentBatch = [];
              currentBatchSize = 0;
            }

            currentBatch.add(item);
            currentBatchSize += itemSize;
          } catch (e) {
            debugPrint('DEBUG: Error processing item $i for batching: $e');
            continue;
          }
        }

        if (currentBatch.isNotEmpty) {
          await sendBatch(currentBatch);
          chunksSent++;
        }
      }

      // 5. Cleanup Request
      await _firestore
          .collection('users')
          .doc(myId)
          .collection('sync_requests')
          .doc(docId)
          .delete();

      debugPrint(
        'P2P Sync: Completed. Sent $chunksSent batches (${segmentedBundle.length} items) to ${request.requesterId}',
      );
    } catch (e) {
      debugPrint('P2P Sync Error: $e');
    }
  }

  /// Step 3: Receive and Apply Sync Bundle
  Future<void> _processSyncIncomingBundle(
    Map<String, dynamic> data,
    String myId,
    String docId,
  ) async {
    try {
      _syncRequestTimeoutTimer?.cancel();
      _emitSyncState(
        SyncStatus.downloading,
        message: 'جاري استلام وفك تشفير الحزم الآمنة...',
      );

      List<Map<String, dynamic>> rawItems = [];

      if (data['sync_bundle_json'] != null) {
        try {
          final List<dynamic> decoded = jsonDecode(data['sync_bundle_json']);
          rawItems = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
        } catch (e) {
          debugPrint('Error decoding sync_bundle_json: $e');
        }
      } else if (data['messages'] != null) {
        rawItems = List<Map<String, dynamic>>.from(data['messages']);
      }

      final senderId = data['senderId']?.toString();
      if (senderId == null || senderId.isEmpty || senderId == myId) {
        debugPrint('SECURITY: Ignoring sync bundle with invalid senderId');
        await _firestore
            .collection('users')
            .doc(myId)
            .collection('sync_inbox')
            .doc(docId)
            .delete();
        _emitSyncState(SyncStatus.idle);
        return;
      }

      final roomId = _getRoomId(myId, senderId);

      // Conversation deletion is a local user decision. Do not decrypt, write
      // files, or recreate the conversation when its tombstone is active.
      if (await _local.isConversationDeleted(myId, roomId)) {
        debugPrint(
          'P2P Sync: Ignoring bundle for locally deleted chat $roomId',
        );
        await _firestore
            .collection('users')
            .doc(myId)
            .collection('sync_inbox')
            .doc(docId)
            .delete();
        _emitSyncState(SyncStatus.idle);
        return;
      }

      final clearedAt = await _local.getConversationClearedAt(myId, roomId);
      final deletedIds = await _local.getDeletedMessageIds(myId, roomId);
      final myPrivateKey = await CryptoService().getPrivateKeyPem();

      int restoredCount = 0;

      // RECONSTRUCTION LOGIC
      final List<Map<String, dynamic>> finalMessagesToProcess = [];

      for (final item in rawItems) {
        try {
          if (item['isSegment'] == true) {
            final String originalId = item['originalId'].toString();
            final int partIndex = _asInt(item['partIndex']) ?? 0;
            final int totalParts = _asInt(item['totalParts']) ?? 1;
            final String chunkData = item['data'].toString();

            if (!_pendingSegments.containsKey(originalId)) {
              final cutoff = DateTime.now()
                  .subtract(const Duration(minutes: 10))
                  .millisecondsSinceEpoch;
              _pendingSegments.removeWhere(
                (_, v) => (v['timestamp'] as int? ?? 0) < cutoff,
              );
              _pendingSegments[originalId] = {
                'parts': <int, String>{},
                'total': totalParts,
                'received': 0,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              };
            }

            final buffer = _pendingSegments[originalId]!;
            final Map<int, String> parts = buffer['parts'];

            if (!parts.containsKey(partIndex)) {
              parts[partIndex] = chunkData;
              buffer['received'] = (buffer['received'] as int) + 1;
            }

            _emitSyncState(
              SyncStatus.downloading,
              current: buffer['received'] as int,
              total: totalParts,
              message:
                  'جاري تجميع ملف مشفر كبير (${buffer['received']}/$totalParts)...',
            );

            if ((buffer['received'] as int) == totalParts) {
              try {
                final StringBuffer fullPayloadBase64 = StringBuffer();
                for (int i = 0; i < totalParts; i++) {
                  fullPayloadBase64.write(parts[i]);
                }

                final List<int> decodedBytes = base64Decode(
                  fullPayloadBase64.toString(),
                );
                final String decodedJson = utf8.decode(decodedBytes);
                final Map<String, dynamic> reconstructedMsg = jsonDecode(
                  decodedJson,
                );

                finalMessagesToProcess.add(reconstructedMsg);
              } catch (e) {
                debugPrint('ERROR reassembling message $originalId: $e');
              }
              _pendingSegments.remove(originalId);
            }
          } else {
            finalMessagesToProcess.add(item);
          }
        } catch (e) {
          debugPrint('Error processing sync item: $e');
        }
      }

      // If this batch only contained partial segments and more segments are still
      // incoming, delete this batch document and wait for the remaining parts.
      if (rawItems.isNotEmpty &&
          finalMessagesToProcess.isEmpty &&
          _pendingSegments.isNotEmpty) {
        await _firestore
            .collection('users')
            .doc(myId)
            .collection('sync_inbox')
            .doc(docId)
            .delete();
        return;
      }

      // Sort messages by timestamp (oldest first)
      finalMessagesToProcess.sort((a, b) {
        final tsA = _asInt(a['timestamp']) ?? 0;
        final tsB = _asInt(b['timestamp']) ?? 0;
        return tsA.compareTo(tsB);
      });

      final List<Map<String, dynamic>> messagesToSave = [];
      final rtdbSenderKey = await _keyRepo.getUserPublicKey(senderId);
      final bundleSenderKey = data['senderPublicKey']?.toString();
      final syncSenderKey =
          (rtdbSenderKey != null && rtdbSenderKey.trim().isNotEmpty)
              ? rtdbSenderKey
              : bundleSenderKey;
      final totalToProcess = finalMessagesToProcess.length;

      if (totalToProcess > 0) {
        _emitSyncState(
          SyncStatus.restoring,
          current: 0,
          total: totalToProcess,
          message: 'جاري استعادة الرسائل والوسائط (0/$totalToProcess)...',
        );
      }

      for (int idx = 0; idx < finalMessagesToProcess.length; idx++) {
        final syncMsg = finalMessagesToProcess[idx];
        final msgId = syncMsg['id']?.toString() ?? '';
        if (msgId.isEmpty || syncMsg['senderId'] == null) {
          continue;
        }

        final normalizedTimestamp = _asInt(syncMsg['timestamp']);
        if (normalizedTimestamp == null || normalizedTimestamp <= 0) {
          continue;
        }
        syncMsg['timestamp'] = normalizedTimestamp;

        // 1. PERMANENT TOMBSTONE & CUTOFF GUARD:
        // Never restore a message deleted locally or older than a local chat clear/delete cutoff.
        if (clearedAt > 0 && normalizedTimestamp <= clearedAt) {
          debugPrint(
            'P2P Sync: Skipping message $msgId older than local clear cutoff ($normalizedTimestamp <= $clearedAt)',
          );
          continue;
        }
        if (deletedIds.contains(msgId) ||
            await _local.isMessageDeletedForever(myId, roomId, msgId)) {
          debugPrint(
            'P2P Sync: Skipping permanently deleted message $msgId',
          );
          continue;
        }

        // 2. STRICT TYPE GUARD (Prevent control packets or ghost bubbles)
        final rawType = syncMsg['type']?.toString() ?? 'text';
        if (!['text', 'image', 'audio', 'voice', 'file'].contains(rawType) &&
            !_isAttachmentType(rawType)) {
          debugPrint('P2P Sync: Skipping non-chat message type $rawType');
          continue;
        }

        final restoredSenderId = syncMsg['senderId']?.toString();
        syncMsg['status'] = restoredSenderId == myId ? 'sent' : 'read';
        syncMsg['isRead'] = true;

        // 3. Check existing message in Hive
        Map<String, dynamic>? existingMsg;
        try {
          existingMsg = await _local.getMessageRaw(myId, roomId, msgId);
          if (existingMsg != null && existingMsg['isDeleted'] == true) {
            await _local.addDeletedMessageIds(myId, roomId, [msgId]);
            continue;
          }
        } catch (_) {}

        // 4. SECURITY: Verify peer's RSA signature on the encrypted sync payload
        final syncSig = syncMsg['syncSignature'] as String?;
        if (syncSig == null || syncSig.isEmpty || syncSenderKey == null) {
          debugPrint(
            'SECURITY ALERT: Missing sync signature/key for message $msgId. Skipping.',
          );
          continue;
        }
        bool isValid = CryptoService().verifyString(
          syncMsg['payload'].toString(),
          syncSig,
          syncSenderKey,
        );
        if (!isValid &&
            bundleSenderKey != null &&
            bundleSenderKey.isNotEmpty &&
            bundleSenderKey != syncSenderKey) {
          isValid = CryptoService().verifyString(
            syncMsg['payload'].toString(),
            syncSig,
            bundleSenderKey,
          );
        }
        if (!isValid) {
          debugPrint(
            'SECURITY ALERT: Invalid sync signature for message $msgId from $senderId. Skipping.',
          );
          continue;
        }

        final payloadRaw = syncMsg['payload'];
        if (payloadRaw == null || payloadRaw.toString().isEmpty) {
          continue;
        }

        try {
          _emitSyncState(
            SyncStatus.restoring,
            current: idx + 1,
            total: totalToProcess,
            message:
                'جاري استعادة الرسائل والوسائط (${idx + 1}/$totalToProcess)...',
          );

          final encryptedMap = Map<String, dynamic>.from(
            jsonDecode(payloadRaw.toString()) as Map,
          );
          final decryptedContent = await _attemptDecryption(
            encryptedMap,
            myPrivateKey!,
          );

          if (rawType == 'text') {
            syncMsg['text'] = decryptedContent;
          } else if (_isMediaMessageType(rawType)) {
            if (decryptedContent.startsWith('__NISABA_OVERSIZED_MEDIA__:')) {
              final rawName = decryptedContent.substring('__NISABA_OVERSIZED_MEDIA__:'.length);
              syncMsg['fileName'] = rawName;
              syncMsg['status'] = 'requesting_resync';
              syncMsg['text'] = '';
              _setAttachmentPath(syncMsg, rawType, rawName);
            } else {
              final decodedBytes = _tryDecodeBase64(decryptedContent);
              final isBase64 =
                  decodedBytes != null && decryptedContent.length > 16;

            if (isBase64) {
              bool skipFileWrite = false;

              if (existingMsg != null) {
                final existingPath =
                    (existingMsg['imageUrl'] ??
                            existingMsg['audioUrl'] ??
                            existingMsg['fileUrl'])
                        ?.toString() ??
                    '';
                final existingFile = await _resolveLocalMediaFile(existingPath);

                // Only skip writing if the local media file ACTUALLY EXISTS on disk
                // and the user did not explicitly request a resync.
                if (existingFile != null &&
                    existingMsg['status'] != 'requesting_resync') {
                  _setAttachmentPath(syncMsg, rawType, existingFile.path);
                  skipFileWrite = true;
                }
              }

              if (!skipFileWrite) {
                try {
                  final bytes = decodedBytes;
                  final appDir = await getApplicationDocumentsDirectory();
                  String extension = 'bin';
                  final rawFileName = syncMsg['fileName']?.toString();
                  if (rawFileName != null && rawFileName.contains('.')) {
                    final candidate = rawFileName
                        .split('.')
                        .last
                        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
                    if (candidate.isNotEmpty && candidate.length <= 12) {
                      extension = candidate;
                    }
                  }
                  if (rawType == 'image') extension = 'jpg';
                  if (rawType == 'audio' || rawType == 'voice') {
                    extension = 'm4a';
                  }

                  final filename =
                      'synced_${DateTime.now().millisecondsSinceEpoch}_${const Uuid().v4()}.$extension';
                  final localFile = File('${appDir.path}/$filename');

                  await localFile.writeAsBytes(bytes, flush: true);

                  if (await localFile.exists()) {
                    _setAttachmentPath(
                      syncMsg,
                      rawType,
                      localFile.absolute.path,
                    );
                  }
                } catch (e) {
                  debugPrint('DEBUG: ✗ Error writing synced media file: $e');
                }
              }
            } else {
              // Legacy path fallback: only set if it resolves locally
              final resolved = await _resolveLocalMediaFile(decryptedContent);
              if (resolved != null) {
                _setAttachmentPath(syncMsg, rawType, resolved.path);
              }
            }
          }
        }

          // Preserve local reactions if the incoming sync record doesn't have any
          if (existingMsg != null &&
              existingMsg['reactions'] != null &&
              syncMsg['reactions'] == null) {
            syncMsg['reactions'] = existingMsg['reactions'];
          }

          // Final validation: never save blank text or attachment-less media bubbles
          final restoredType = syncMsg['type']?.toString() ?? 'text';
          final restoredText = syncMsg['text']?.toString() ?? '';
          final hasRestoredAttachment =
              syncMsg['imageUrl']?.toString().trim().isNotEmpty == true ||
              syncMsg['audioUrl']?.toString().trim().isNotEmpty == true ||
              syncMsg['fileUrl']?.toString().trim().isNotEmpty == true;
          if ((restoredType == 'text' && restoredText.trim().isEmpty) ||
              (restoredType != 'text' && !hasRestoredAttachment)) {
            debugPrint(
              'DEBUG: Skipping empty/malformed sync message $msgId (type=$restoredType)',
            );
            continue;
          }

          syncMsg['type'] = restoredType;
          syncMsg.remove('payload');
          syncMsg.remove('syncSignature');

          messagesToSave.add(syncMsg);
          restoredCount++;
        } catch (e) {
          debugPrint(
            'DEBUG: Error decrypting/processing sync message $msgId: $e',
          );
          continue;
        }
      }

      // Batch save restored messages
      if (messagesToSave.isNotEmpty) {
        try {
          const batchSize = 10;
          for (int i = 0; i < messagesToSave.length; i += batchSize) {
            final batch = messagesToSave.sublist(
              i,
              (i + batchSize < messagesToSave.length)
                  ? i + batchSize
                  : messagesToSave.length,
            );
            await Future.wait(
              batch.map((msg) => _local.saveMessage(myId, roomId, msg)),
            );
            if (i + batchSize < messagesToSave.length) {
              await Future.delayed(const Duration(milliseconds: 10));
            }
          }
        } catch (e) {
          for (final msg in messagesToSave) {
            try {
              await _local.saveMessage(myId, roomId, msg);
            } catch (_) {}
          }
        }
      }

      // Update conversation preview using the newest restored message
      if (restoredCount > 0 && messagesToSave.isNotEmpty) {
        final lastMsg = messagesToSave.last;
        final lastType = lastMsg['type']?.toString() ?? 'text';
        final preview = lastType == 'image'
            ? '📷 صورة'
            : (lastType == 'audio' || lastType == 'voice')
            ? '🎤 رسالة صوتية'
            : (lastType == 'file' || _isAttachmentType(lastType))
            ? '📁 ملف: ${lastMsg['fileName'] ?? "مستند"}'
            : (lastMsg['text'] ?? '').toString();
        final ts = DateTime.fromMillisecondsSinceEpoch(
          _asInt(lastMsg['timestamp']) ?? DateTime.now().millisecondsSinceEpoch,
        );

        if (_local.getConversation(myId, roomId) == null) {
          await createOrGetChatRoom(senderId);
        }
        await _updateLocalConversation(
          roomId,
          preview,
          ts,
          incrementUnread: false,
          allowReopen: true,
        );
      }

      // Cleanup Inbox Item
      await _firestore
          .collection('users')
          .doc(myId)
          .collection('sync_inbox')
          .doc(docId)
          .delete();

      debugPrint('P2P Sync: Restored $restoredCount messages.');
      _emitSyncState(
        SyncStatus.completed,
        current: restoredCount,
        total: restoredCount,
        message: restoredCount > 0
            ? 'تمت استعادة $restoredCount رسالة/ملف بنجاح ✓'
            : 'المحادثة محدّثة بالكامل ✓',
      );

      // Reset to idle after a short delay
      Future.delayed(const Duration(milliseconds: 2500), () {
        _emitSyncState(SyncStatus.idle);
      });
    } catch (e) {
      debugPrint('P2P Sync Error (Incoming): $e');
      _emitSyncState(
        SyncStatus.error,
        message: 'حدث خطأ أثناء استعادة بعض الرسائل',
      );
      Future.delayed(const Duration(seconds: 3), () {
        _emitSyncState(SyncStatus.idle);
      });
    }
  }

  // ---------------------------------------------------------------------------
  // SMART SYNC PERSISTENCE (Active Chats)
  // ---------------------------------------------------------------------------

  /// Records that I have an active history with [peerId]
  /// Called when I send a message or receive one.
  Future<void> _markConversationActive(String peerId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    try {
      await _firestore
          .collection('users')
          .doc(myId)
          .collection('active_chats')
          .doc(peerId)
          .set({
            'last_updated': DateTime.now().millisecondsSinceEpoch,
          }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Failed to mark conversation active: $e');
    }
  }

  /// Checks if I have a remote record of chat with [peerId].
  /// Used by UI to determine if "Pull to Sync" should be shown.
  Future<bool> hasRemoteChatHistory(String peerId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return false;

    try {
      final doc = await _firestore
          .collection('users')
          .doc(myId)
          .collection('active_chats')
          .doc(peerId)
          .get();
      return doc.exists;
    } catch (e) {
      debugPrint('Failed to check remote history: $e');
      return false;
    }
  }

  /// Restore Active Chats (for Home Screen)
  /// Checks remote active_chats list and ensures local placeholders exist.
  Future<void> restoreActiveChats() async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(myId)
          .collection('active_chats')
          .get();

      for (final doc in snapshot.docs) {
        final peerId = doc.id;

        // Skip if peerId is myself (sanity check, shouldn't happen)
        if (peerId == myId) continue;

        final roomId = _getRoomId(myId, peerId);

        // Check if exists locally or was intentionally deleted on this device.
        final localRoom = _local.getConversation(myId, roomId);
        if (localRoom == null &&
            !await _local.isConversationDeleted(myId, roomId)) {
          // Create placeholder
          debugPrint('DEBUG: Restoring active chat placeholder for $peerId');
          // This creates a blank conversation so it appears in the list
          await createOrGetChatRoom(peerId);
        }
      }
    } catch (e) {
      debugPrint('Failed to restore active chats: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // SCREENSHOT PROTECTION
  // ---------------------------------------------------------------------------
  Future<void> requestPeerProtection(
    String roomId,
    bool enabled, {
    bool isSync = false,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Update Local: Outgoing Protection
    // This tracks my desire to block them (and me).
    final room = _local.getConversation(myId, roomId);
    if (room != null) {
      room['isOutgoingProtectionEnabled'] = enabled;
      await _local.updateConversation(myId, roomId, room);
    }

    if (isSync) return; // Propagated from remote

    // 2. Propagate
    if (roomId.startsWith('group_')) {
      // Group: Update Firestore
      final newSafety = enabled;
      await _firestore.collection('group_chats').doc(roomId).update({
        'isRemoteProtectionEnforced': newSafety,
      });
    } else {
      // 1-on-1: Send Command to Peer using standard encrypted/signed channel
      await _sendEncryptedContent(
        roomId,
        enabled.toString(),
        'cmd_screenshot_protection_request',
      );
      debugPrint(
        'DEBUG: Sent screenshot protection request to $_getReceiverIdFromRoom(roomId, myId)',
      );
    }
  }
}

// ---------------------------------------------------------------------------
// ISOLATE HELPERS
// ---------------------------------------------------------------------------

String? _signPayload(String payload, String privateKeyPem) {
  try {
    final privateKey = CryptoUtils.rsaPrivateKeyFromPem(privateKeyPem);
    final signer = pc.Signer("SHA-256/RSA");
    signer.init(true, pc.PrivateKeyParameter<pc.RSAPrivateKey>(privateKey));
    final signature = signer.generateSignature(
      Uint8List.fromList(utf8.encode(payload)),
    );
    if (signature is pc.RSASignature) {
      return base64Encode(signature.bytes);
    }
  } catch (e) {
    debugPrint('Signing failed: $e');
  }
  return null;
}
