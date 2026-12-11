import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';

class SupabaseHelperService {
  static final SupabaseHelperService _instance =
      SupabaseHelperService._internal();
  factory SupabaseHelperService() => _instance;
  SupabaseHelperService._internal();

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  SupabaseClient? get client =>
      _isInitialized ? Supabase.instance.client : null;

  /// تهيئة اتصال Supabase عند بدء تشغيل التطبيق
  Future<void> initialize() async {
    if (_isInitialized) return;
    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        anonKey: SupabaseConfig.anonKey, // ignore: deprecated_member_use
        realtimeClientOptions: const RealtimeClientOptions(
          eventsPerSecond: 20,
        ),
      );
      _isInitialized = true;
      debugPrint('SUPABASE: Initialized successfully as a high-capacity relay channel.');
    } catch (e) {
      debugPrint('SUPABASE: Initialization notice: $e');
    }
  }

  /// قناة البث اللحظي السريع للمتصلين المتزامنين (Broadcast Presence/Typing)
  RealtimeChannel? createRoomChannel(String roomId) {
    if (!_isInitialized) return null;
    try {
      return client?.channel('room_$roomId');
    } catch (e) {
      debugPrint('SUPABASE: Error creating channel: $e');
      return null;
    }
  }
}

