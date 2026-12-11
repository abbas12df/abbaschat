import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qqqq/features/chat/models/sync_request.dart';
import 'package:qqqq/features/chat/models/message.dart';

void main() {
  testWidgets('Basic widget smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: Text('ok'))),
      ),
    );

    expect(find.text('ok'), findsOneWidget);
  });

  test('SyncRequest differential sync fields serialize and deserialize', () {
    const req = SyncRequest(
      id: 'req_1',
      requesterId: 'user_a',
      requesterPublicKey: 'PEM_KEY',
      timestamp: 1700000000000,
      clearedAt: 1699999000000,
      deletedIds: ['del_1', 'del_2'],
      completeIds: ['comp_1', 'comp_2', 'comp_3'],
    );

    final map = req.toMap();
    final restored = SyncRequest.fromMap(map);

    expect(restored.id, 'req_1');
    expect(restored.requesterId, 'user_a');
    expect(restored.clearedAt, 1699999000000);
    expect(restored.deletedIds, ['del_1', 'del_2']);
    expect(restored.completeIds, ['comp_1', 'comp_2', 'comp_3']);
  });

  test('Message.fromMap falls back to fileUrl for chunked image and audio', () {
    final imgMsg = Message.fromMap('m1', {
      'senderId': 'u1',
      'text': '',
      'fileUrl': '/local/path/photo.jpg',
      'timestamp': 1700000000000,
      'type': 'image',
      'status': 'sent',
    });
    expect(imgMsg.imageUrl, '/local/path/photo.jpg');

    final voiceMsg = Message.fromMap('m2', {
      'senderId': 'u1',
      'text': '',
      'fileUrl': '/local/path/voice.m4a',
      'timestamp': 1700000000000,
      'type': 'voice',
      'status': 'sent',
    });
    expect(voiceMsg.audioUrl, '/local/path/voice.m4a');
  });
}
