import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class PushNotificationService {
  static final PushNotificationService _instance = PushNotificationService._internal();
  factory PushNotificationService() => _instance;
  PushNotificationService._internal();

  // --- SECURE RELAY (Vercel) ---
  // Configure at build/run time with:
  //   --dart-define=PUSH_RELAY_URL=https://your-project.vercel.app/api/send-push
  //   --dart-define=PUSH_RELAY_KEY=<optional-relay-secret>
  static const String _relayUrl = String.fromEnvironment(
    'PUSH_RELAY_URL',
    defaultValue: 'https://vercel-relay-steel-xi.vercel.app/api/send-push',
  );
  static const String _relayKey = String.fromEnvironment(
    'PUSH_RELAY_KEY',
    defaultValue: '',
  );

  /// Sends push notification through the server-side relay.
  /// The Firebase service account lives ONLY on the server, never in the app.
  Future<bool> _sendViaRelay({
    required String targetToken,
    required String title,
    required String body,
    required Map<String, dynamic> data,
  }) async {
    if (_relayUrl.isEmpty) {
      debugPrint(
        'PushNotificationService: PUSH_RELAY_URL is not configured; skipping remote push.',
      );
      return false;
    }

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        debugPrint('PushNotificationService: No authenticated user token.');
        return false;
      }

      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $idToken',
      };
      if (_relayKey.isNotEmpty) {
        headers['x-relay-key'] = _relayKey;
      }

      final stringData = data.map((k, v) => MapEntry(k, v?.toString() ?? ''));
      final response = await http
          .post(
            Uri.parse(_relayUrl),
            headers: headers,
            body: jsonEncode({
              'targetToken': targetToken,
              'title': title,
              'body': body,
              'data': stringData,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        debugPrint('Push notification sent via relay.');
        return true;
      }
      debugPrint('Relay responded ${response.statusCode}: ${response.body}');
      return false;
    } catch (e) {
      debugPrint('Relay push failed: $e');
      return false;
    }
  }

  Future<void> init() async {}

  Future<void> sendPushMessage({
    required String targetToken,
    required String title,
    required String body,
    required Map<String, dynamic> data,
  }) async {
    await _sendViaRelay(
      targetToken: targetToken,
      title: title,
      body: body,
      data: data,
    );
  }
}
