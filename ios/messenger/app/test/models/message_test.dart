import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/models/message.dart';

void main() {
  group('Message.fromJson', () {
    test('parses all fields', () {
      final json = {
        'id': 'msg-1',
        'room_id': 'room-1',
        'sender_id': 'user-1',
        'sender_name': 'Alice',
        'content': 'Hello',
        'media_url': 'https://example.com/img.png',
        'message_type': 'image',
        'created_at': '2024-01-15T10:30:00.000Z',
      };
      final msg = Message.fromJson(json);

      expect(msg.id, 'msg-1');
      expect(msg.roomId, 'room-1');
      expect(msg.senderId, 'user-1');
      expect(msg.senderName, 'Alice');
      expect(msg.content, 'Hello');
      expect(msg.mediaUrl, 'https://example.com/img.png');
      expect(msg.messageType, 'image');
      expect(msg.createdAt, DateTime.utc(2024, 1, 15, 10, 30));
    });

    test('uses alternate key names (message_id, user_id, username, timestamp)', () {
      final json = {
        'message_id': 'msg-2',
        'room_id': 'room-2',
        'user_id': 'user-2',
        'username': 'Bob',
        'content': 'Hi',
        'timestamp': '2024-06-01T12:00:00.000Z',
      };
      final msg = Message.fromJson(json);

      expect(msg.id, 'msg-2');
      expect(msg.senderId, 'user-2');
      expect(msg.senderName, 'Bob');
      expect(msg.createdAt, DateTime.utc(2024, 6, 1, 12));
    });

    test('handles missing fields with defaults', () {
      final msg = Message.fromJson({});

      expect(msg.id, '');
      expect(msg.roomId, '');
      expect(msg.senderId, '');
      expect(msg.senderName, '');
      expect(msg.content, '');
      expect(msg.mediaUrl, '');
      expect(msg.messageType, 'text');
    });

    test('handles invalid date gracefully', () {
      final msg = Message.fromJson({
        'created_at': 'not-a-date',
      });
      // Should fall back to DateTime.now() approximately
      expect(msg.createdAt.year, DateTime.now().year);
    });
  });

  group('Message constructor', () {
    test('sets default values', () {
      final msg = Message(
        id: 'id',
        roomId: 'room',
        senderId: 'sender',
        content: 'test',
        createdAt: DateTime(2024),
      );
      expect(msg.senderName, '');
      expect(msg.mediaUrl, '');
      expect(msg.messageType, 'text');
    });
  });
}
