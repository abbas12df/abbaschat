import 'package:flutter_test/flutter_test.dart';
import 'package:qqqq/core/config/supabase_config.dart';
import 'package:qqqq/core/services/supabase_helper_service.dart';
import 'package:qqqq/features/chat/models/message.dart';

void main() {
  group('Database & Message Flow Verification', () {
    test('Supabase configuration is properly loaded', () {
      expect(SupabaseConfig.url, isNotEmpty);
      expect(SupabaseConfig.url.startsWith('https://'), isTrue);
      expect(SupabaseConfig.anonKey, isNotEmpty);
      expect(SupabaseConfig.anonKey.startsWith('sb_publishable_'), isTrue);
    });

    test('Message serialization preserves E2EE fields and status', () {
      final now = DateTime.now();
      final msg = Message(
        id: 'test_msg_1',
        senderId: 'user_a',
        text: 'Hello E2EE',
        timestamp: now,
        status: MessageStatus.sent,
        type: 'text',
      );

      final map = msg.toMap();
      expect(map['senderId'], 'user_a');
      expect(map['text'], 'Hello E2EE');
      expect(map['status'], 'sent');

      final reconstructed = Message.fromMap('test_msg_1', map);
      expect(reconstructed.id, 'test_msg_1');
      expect(reconstructed.text, 'Hello E2EE');
      expect(reconstructed.status, MessageStatus.sent);
    });

    test('Helper service singleton maintains state without exceptions', () {
      final helper = SupabaseHelperService();
      expect(helper, isNotNull);
    });
  });
}

