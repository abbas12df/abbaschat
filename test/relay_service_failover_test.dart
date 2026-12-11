import 'package:flutter_test/flutter_test.dart';
import 'package:qqqq/features/chat/services/relay_service.dart';

void main() {
  group('RelayService Failover & Unified Architecture Tests', () {
    test('RelayPacket correctly holds metadata from both Firebase and Supabase', () {
      final fbPacket = RelayPacket(
        messageId: 'msg_fb_123',
        senderId: 'user_alice',
        data: {
          'sender_id': 'user_alice',
          'payload': {'ciphertext': 'enc_abc', 'signature': 'sig_123'},
        },
        payload: {'ciphertext': 'enc_abc', 'signature': 'sig_123'},
        source: 'firebase',
      );

      expect(fbPacket.messageId, 'msg_fb_123');
      expect(fbPacket.senderId, 'user_alice');
      expect(fbPacket.source, 'firebase');
      expect(fbPacket.payload['ciphertext'], 'enc_abc');

      final sbPacket = RelayPacket(
        messageId: 'msg_sb_456',
        senderId: 'user_bob',
        data: {
          'sender_id': 'user_bob',
          'payload': {'ciphertext': 'enc_def', 'signature': 'sig_456'},
        },
        payload: {'ciphertext': 'enc_def', 'signature': 'sig_456'},
        source: 'supabase',
      );

      expect(sbPacket.messageId, 'msg_sb_456');
      expect(sbPacket.senderId, 'user_bob');
      expect(sbPacket.source, 'supabase');
    });

    test('RelaySendResult distinguishes primary vs failover engines', () {
      const primaryResult = RelaySendResult(
        success: true,
        engine: RelayEngine.firebase,
      );
      expect(primaryResult.success, isTrue);
      expect(primaryResult.engine, RelayEngine.firebase);
      expect(primaryResult.error, isNull);

      const failoverResult = RelaySendResult(
        success: true,
        engine: RelayEngine.supabase,
      );
      expect(failoverResult.success, isTrue);
      expect(failoverResult.engine, RelayEngine.supabase);
      expect(failoverResult.error, isNull);

      const errorResult = RelaySendResult(
        success: false,
        engine: RelayEngine.supabase,
        error: 'Network unreachable',
      );
      expect(errorResult.success, isFalse);
      expect(errorResult.error, 'Network unreachable');
    });
  });
}
