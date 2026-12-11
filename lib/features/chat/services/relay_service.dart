import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/supabase_helper_service.dart';

enum RelayEngine { firebase, supabase }

class RelayPacket {
  final String messageId;
  final String senderId;
  final Map<String, dynamic> data;
  final Map<String, dynamic> payload;
  final String source; // 'firebase' or 'supabase'

  RelayPacket({
    required this.messageId,
    required this.senderId,
    required this.data,
    required this.payload,
    required this.source,
  });
}

class RelaySendResult {
  final bool success;
  final RelayEngine engine;
  final String? error;

  const RelaySendResult({
    required this.success,
    required this.engine,
    this.error,
  });
}

final relayServiceProvider = Provider<RelayService>((ref) {
  return RelayService(FirebaseDatabase.instance, FirebaseAuth.instance);
});

class RelayService {
  final FirebaseDatabase _rtdb;
  final FirebaseAuth _auth;

  // Circuit Breaker state
  int _consecutiveFirebaseFailures = 0;
  DateTime? _lastFirebaseFailureTime;
  static const int _circuitBreakerThreshold = 2;
  static const Duration _circuitCooldown = Duration(seconds: 25);
  static const Duration _firebaseTimeout = Duration(milliseconds: 2800);

  // Active inbox streaming
  StreamSubscription? _rtdbInboxSub;
  RealtimeChannel? _supabaseChannel;
  final StreamController<RelayPacket> _unifiedInboxController =
      StreamController<RelayPacket>.broadcast();
  bool _isListening = false;
  final Set<String> _processedIdsInSession = <String>{};

  RelayService(this._rtdb, this._auth);

  /// Current health status of the relay engines
  bool get isFirebaseCircuitOpen {
    if (_consecutiveFirebaseFailures < _circuitBreakerThreshold) return false;
    if (_lastFirebaseFailureTime == null) return false;
    final elapsed = DateTime.now().difference(_lastFirebaseFailureTime!);
    return elapsed < _circuitCooldown;
  }

  /// Unified inbox stream yielding packets regardless of whether they arrived
  /// via Firebase RTDB or Supabase failover.
  Stream<RelayPacket> get unifiedInboxStream => _unifiedInboxController.stream;

  /// Backward-compatible RTDB stream for components expecting DatabaseEvent
  Stream<DatabaseEvent> get myInboxStream {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return const Stream.empty();
    return _rtdb.ref('relay_messages/$myId').onChildAdded;
  }

  /// Starts listening to both Firebase RTDB and Supabase Realtime inboxes.
  void startInboxListening() {
    if (_isListening) return;
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;
    _isListening = true;

    // 1. Primary Inbox: Firebase RTDB
    _rtdbInboxSub?.cancel();
    _rtdbInboxSub = _rtdb.ref('relay_messages/$myId').onChildAdded.listen((event) {
      if (event.snapshot.value == null) return;
      final messageId = event.snapshot.key;
      if (messageId == null) return;
      final data = Map<String, dynamic>.from(event.snapshot.value as Map);
      final senderId = data['sender_id'] as String? ?? '';
      final payload = Map<String, dynamic>.from(data['payload'] as Map? ?? {});

      _dispatchPacket(
        messageId: messageId,
        senderId: senderId,
        data: data,
        payload: payload,
        source: 'firebase',
      );
    }, onError: (e) {
      debugPrint('FIREBASE INBOX: Stream error: $e');
      pollPendingSupabaseMessages();
    });

    // 2. Auxiliary / Failover Inbox: Supabase Realtime
    _subscribeSupabaseRealtime(myId);

    // 3. Initial sync of any pending messages stored in Supabase
    pollPendingSupabaseMessages();
  }

  void _dispatchPacket({
    required String messageId,
    required String senderId,
    required Map<String, dynamic> data,
    required Map<String, dynamic> payload,
    required String source,
  }) {
    if (_processedIdsInSession.contains(messageId)) {
      return;
    }
    _processedIdsInSession.add(messageId);
    if (_processedIdsInSession.length > 500) {
      _processedIdsInSession.remove(_processedIdsInSession.first);
    }

    _unifiedInboxController.add(
      RelayPacket(
        messageId: messageId,
        senderId: senderId,
        data: data,
        payload: payload,
        source: source,
      ),
    );
  }

  void _subscribeSupabaseRealtime(String myId) {
    try {
      final supaClient = SupabaseHelperService().client;
      if (supaClient == null) return;

      _supabaseChannel?.unsubscribe();
      final channel = supaClient.channel('inbox_$myId');
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'relay_messages',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'receiver_id',
          value: myId,
        ),
        callback: (payload) {
          final record = payload.newRecord;
          if (record.isNotEmpty) {
            _handleSupabaseRow(record);
          }
        },
      ).subscribe();
      _supabaseChannel = channel;
    } catch (e) {
      debugPrint('SUPABASE REALTIME: Subscription notice: $e');
    }
  }

  void _handleSupabaseRow(Map<String, dynamic> row) {
    try {
      final rawId = row['id']?.toString() ?? '';
      final myId = _auth.currentUser?.uid ?? '';
      String messageId = rawId;
      if (myId.isNotEmpty && rawId.startsWith('${myId}_')) {
        messageId = rawId.substring(myId.length + 1);
      }
      final senderId = row['sender_id']?.toString() ?? '';
      final payload = Map<String, dynamic>.from(row['payload'] as Map? ?? {});

      final data = {
        'sender_id': senderId,
        'payload': payload,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      _dispatchPacket(
        messageId: messageId,
        senderId: senderId,
        data: data,
        payload: payload,
        source: 'supabase',
      );
    } catch (e) {
      debugPrint('SUPABASE INBOX: Error parsing row: $e');
    }
  }

  /// Fetches pending messages from Supabase auxiliary relay inbox.
  Future<List<Map<String, dynamic>>> fetchSupabasePendingInbox() async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return [];
    try {
      final supaClient = SupabaseHelperService().client;
      if (supaClient == null) return [];
      final response = await supaClient
          .from('relay_messages')
          .select()
          .eq('receiver_id', myId);
      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      debugPrint('SUPABASE RELAY: Fetch pending error: $e');
    }
    return [];
  }

  /// Polls Supabase and dispatches any pending unread messages
  Future<void> pollPendingSupabaseMessages() async {
    final pending = await fetchSupabasePendingInbox();
    for (final row in pending) {
      _handleSupabaseRow(row);
    }
  }

  /// Pushes an encrypted message bundle using Smart Failover & Circuit Breaker:
  /// 1. If Firebase circuit is open, routes directly to Supabase.
  /// 2. If Firebase times out or fails, trips circuit and fails over to Supabase immediately.
  /// 3. If Firebase succeeds, mirrors silently to Supabase to guarantee dual-availability.
  Future<RelaySendResult> pushToRelay({
    required String receiverId,
    required String messageId,
    required Map<String, dynamic> encryptedBundle,
  }) async {
    final senderId = _auth.currentUser?.uid;
    if (senderId == null) throw Exception('Not authenticated');

    final payload = {
      'sender_id': senderId,
      'timestamp': ServerValue.timestamp,
      'payload': encryptedBundle,
    };

    // 1. Check if Firebase Circuit Breaker is OPEN (degraded/failing)
    if (isFirebaseCircuitOpen) {
      debugPrint('RELAY CIRCUIT: Firebase circuit is OPEN. Directly using Supabase failover.');
      final sbSuccess = await _pushToSupabase(
        receiverId: receiverId,
        messageId: messageId,
        senderId: senderId,
        encryptedBundle: encryptedBundle,
      );
      if (sbSuccess) {
        return const RelaySendResult(success: true, engine: RelayEngine.supabase);
      }
      // If Supabase also failed, try Firebase as fallback
      try {
        await _rtdb
            .ref('relay_messages/$receiverId/$messageId')
            .set(payload)
            .timeout(_firebaseTimeout);
        _consecutiveFirebaseFailures = 0;
        return const RelaySendResult(success: true, engine: RelayEngine.firebase);
      } catch (e) {
        return RelaySendResult(
          success: false,
          engine: RelayEngine.firebase,
          error: e.toString(),
        );
      }
    }

    // 2. Normal Mode: Attempt Primary Relay (Firebase RTDB) first
    bool fbSuccess = false;
    try {
      await _rtdb
          .ref('relay_messages/$receiverId/$messageId')
          .set(payload)
          .timeout(_firebaseTimeout);
      fbSuccess = true;
      _consecutiveFirebaseFailures = 0;
    } catch (e) {
      fbSuccess = false;
      _consecutiveFirebaseFailures++;
      _lastFirebaseFailureTime = DateTime.now();
      debugPrint(
        'RELAY CIRCUIT: Firebase RTDB push failed or timed out: $e. Trip count: $_consecutiveFirebaseFailures',
      );
    }

    if (fbSuccess) {
      // Background mirror to Supabase so that even if receiver is currently offline on Firebase
      // or behind a restricted firewall, the message is available on both channels.
      _mirrorToSupabaseSilently(
        receiverId: receiverId,
        messageId: messageId,
        senderId: senderId,
        encryptedBundle: encryptedBundle,
      );
      return const RelaySendResult(success: true, engine: RelayEngine.firebase);
    }

    // 3. Failover Triggered: Firebase failed -> Immediate push to Supabase
    debugPrint('RELAY FAILOVER: Routing message $messageId to Supabase Free Tier Relay...');
    final sbSuccess = await _pushToSupabase(
      receiverId: receiverId,
      messageId: messageId,
      senderId: senderId,
      encryptedBundle: encryptedBundle,
    );

    if (sbSuccess) {
      return const RelaySendResult(success: true, engine: RelayEngine.supabase);
    }

    return const RelaySendResult(
      success: false,
      engine: RelayEngine.supabase,
      error: 'Both Firebase RTDB and Supabase relays failed to deliver message.',
    );
  }

  Future<bool> _pushToSupabase({
    required String receiverId,
    required String messageId,
    required String senderId,
    required Map<String, dynamic> encryptedBundle,
  }) async {
    try {
      final supaClient = SupabaseHelperService().client;
      if (supaClient == null) return false;
      final compositeId = '${receiverId}_$messageId';
      await supaClient.from('relay_messages').upsert({
        'id': compositeId,
        'receiver_id': receiverId,
        'sender_id': senderId,
        'payload': encryptedBundle,
      });
      debugPrint('SUPABASE RELAY: Message $compositeId pushed to Supabase successfully.');
      return true;
    } catch (e) {
      debugPrint('SUPABASE RELAY: Push error: $e');
      return false;
    }
  }

  void _mirrorToSupabaseSilently({
    required String receiverId,
    required String messageId,
    required String senderId,
    required Map<String, dynamic> encryptedBundle,
  }) {
    _pushToSupabase(
      receiverId: receiverId,
      messageId: messageId,
      senderId: senderId,
      encryptedBundle: encryptedBundle,
    ).catchError((_) => false);
  }

  /// Sends a Delivery ACK to the sender on both Firebase and Supabase.
  Future<void> sendAck({
    required String senderId,
    required String messageId,
  }) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;
    try {
      await _rtdb
          .ref('relay_messages/$senderId/$messageId')
          .update({'status': 'delivered'})
          .timeout(const Duration(seconds: 2));
    } catch (_) {}

    try {
      final supaClient = SupabaseHelperService().client;
      if (supaClient != null) {
        final compositeId = '${senderId}_$messageId';
        await supaClient
            .from('relay_messages')
            .update({'status': 'delivered'})
            .or('id.eq.$compositeId,id.eq.$messageId');
      }
    } catch (_) {}
  }

  /// Removes a specific message from my inbox (after processing) with 0MB storage guarantee.
  Future<void> removeMessage(String messageId) async {
    final myId = _auth.currentUser?.uid;
    if (myId == null) return;

    // 1. Remove from Firebase RTDB immediately
    try {
      await _rtdb.ref('relay_messages/$myId/$messageId').remove();
    } catch (_) {}

    // 2. Remove from Supabase
    Future.delayed(const Duration(seconds: 2), () async {
      try {
        final supaClient = SupabaseHelperService().client;
        if (supaClient != null) {
          final compositeId = '${myId}_$messageId';
          await supaClient
              .from('relay_messages')
              .delete()
              .or('id.eq.$compositeId,id.eq.$messageId');
        }
      } catch (_) {}
    });
  }

  Future<void> nukeConversationFromRelay(String otherId) async {
    debugPrint(
      'Nuking conversation from relay is a no-op on client side without index.',
    );
  }

  /// Deletes a message from MY inbox (after successful decryption & save).
  Future<void> deleteFromRelay(String messageId) async {
    await removeMessage(messageId);
  }

  void dispose() {
    _rtdbInboxSub?.cancel();
    _supabaseChannel?.unsubscribe();
    _unifiedInboxController.close();
    _isListening = false;
  }
}
