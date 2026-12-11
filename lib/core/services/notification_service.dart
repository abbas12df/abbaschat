import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../security/crypto_service.dart';
import '../security/encryption_helper.dart';

// Background Handler (Must be top-level)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint("Handling a background message: ${message.messageId}");
  await NotificationService().handleIncomingPush(message, fromBackground: true);
}

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  // Need reference to SettingsService logic
  // (We'll pass settings dynamically in showNotification methods)

  bool _isInitialized = false;
  bool _localInitialized = false;

  /// Initializes the local notification plugin & Android channel.
  /// Safe to call from both the main isolate and background isolates.
  Future<void> ensureLocalNotificationsInitialized() async {
    if (_localInitialized) return;
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      _localInitialized = true;
      return;
    }

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        debugPrint("Notification tapped with payload: ${response.payload}");
      },
    );

    final androidImplementation = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    if (androidImplementation != null) {
      await androidImplementation.createNotificationChannel(
        const AndroidNotificationChannel(
          'high_importance_channel',
          'High Importance Notifications',
          importance: Importance.max,
          playSound: true,
        ),
      );
    }

    _localInitialized = true;
  }

  /// Decrypts an E2EE push payload locally using the device's private key
  /// and displays a local notification. Vercel and FCM never see plaintext.
  Future<void> handleIncomingPush(
    RemoteMessage message, {
    required bool fromBackground,
  }) async {
    final type = message.data['type'];
    final isAdminBroadcast =
        type == 'e2ee_admin_broadcast' || type == 'admin_broadcast';

    // In foreground, chat notifications are handled by NotificationWatcher
    // (which checks activeRoomId), so only display admin broadcasts here.
    if (!fromBackground && !isAdminBroadcast) {
      return;
    }

    await ensureLocalNotificationsInitialized();

    final encryptedPush = message.data['encrypted_push'];
    if (encryptedPush is String && encryptedPush.isNotEmpty) {
      try {
        final bundle = jsonDecode(encryptedPush) as Map<String, dynamic>;
        final crypto = CryptoService();
        final candidateKeys = <String>[];
        final currentKey = await crypto.getPrivateKeyPem();
        if (currentKey != null && currentKey.isNotEmpty) {
          candidateKeys.add(currentKey);
        }
        candidateKeys.addAll(await crypto.getArchivedPrivateKeys());

        for (final keyPem in candidateKeys) {
          try {
            final plaintext = await EncryptionHelper.decryptMessage(
              bundle,
              keyPem,
            );
            final payload = jsonDecode(plaintext) as Map<String, dynamic>;
            final title = (payload['title'] ?? 'رسالة جديدة').toString();
            final body = (payload['body'] ?? '').toString();
            if (body.isNotEmpty || title.isNotEmpty) {
              await showNotification(title, body);
              return;
            }
          } catch (_) {
            // Try next archived key if key rotation happened.
          }
        }
      } catch (e) {
        debugPrint('Failed to decrypt E2EE push payload: $e');
      }

      // Generic fallback if decryption fails so notification is still delivered
      // without ever leaking plaintext over the relay.
      await showNotification('إشعار جديد', 'لديك رسالة مشفرة جديدة');
      return;
    }

    // Legacy plaintext admin broadcast fallback
    if (isAdminBroadcast) {
      final title = message.notification?.title ?? 'إشعار من الإدارة';
      final body = message.notification?.body ?? '';
      if (body.isNotEmpty) {
        await showNotification(title, body);
      }
    }
  }

  Future<void> initialize() async {
    if (_isInitialized) return;
    
    if (kIsWeb || (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS)) {
      _isInitialized = true;
      return;
    }

    // 1. Request Permissions (safe timeout so startup never hangs)
    try {
      await _requestPermission().timeout(const Duration(seconds: 4));
    } catch (_) {}

    // 2. Setup Local Notifications & Channel
    await ensureLocalNotificationsInitialized();
    final androidImplementation = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidImplementation != null) {
      try {
        await androidImplementation
            .requestNotificationsPermission()
            .timeout(const Duration(seconds: 4));
      } catch (_) {}
    }

    // 3. Setup Background Handler
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    // 4. Foreground Message Handler
    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      debugPrint('Got a message whilst in the foreground!');
      await handleIncomingPush(message, fromBackground: false);
    });

    _isInitialized = true;
  }

  Future<void> _requestPermission() async {
    NotificationSettings settings = await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    debugPrint('User granted permission: ${settings.authorizationStatus}');
  }

  // Public method to show notification manually (for Local Listener)
  Future<void> showNotification(
    String title,
    String body, {
    bool sound = true,
    bool vibrate = true,
  }) async {
    // Note: We are relying on high_importance_channel configuration.
    // To truly dynmaically toggle sound/vibrate per notification on Android,
    // we would need multiple channels or update the channel configuration.
    // For simplicity, we'll keep the channel as is (max importance)
    // but we can choose NOT to show the notification if 'notificationsEnabled' is false
    // at the call site (Watcher).

    // HOWEVER, for sound/vibrate control, Android channels are rigid.
    // We can use 'playSound: false' in AndroidNotificationDetails details.

    final androidDetails = AndroidNotificationDetails(
      'high_importance_channel',
      'High Importance Notifications',
      importance: Importance.max,
      priority: Priority.high,
      playSound: sound,
      enableVibration: vibrate,
    );
    final notificationDetails = NotificationDetails(android: androidDetails);

    await _localNotifications.show(
      DateTime.now().millisecond, // Unique ID
      title,
      body,
      notificationDetails,
    );
  }

  // Get and Save Token
  Future<void> saveTokenToDatabase() async {
    if (kIsWeb || (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS)) return;
    String? token = await _firebaseMessaging.getToken();
    if (token == null) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update(
        {'fcmToken': token},
      );
      debugPrint('FCM token saved.');
    }

    // Listen for token refreshes
    _firebaseMessaging.onTokenRefresh.listen((newToken) async {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .update({'fcmToken': newToken});
        debugPrint('FCM token refreshed and saved.');
      }
    });
  }
}
