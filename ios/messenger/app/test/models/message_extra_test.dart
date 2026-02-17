import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/models/message.dart';

void main() {
  group('Message.fromJson edge cases', () {
    test('prefers id over message_id', () {
      final msg = Message.fromJson({
        'id': 'primary',
        'message_id': 'secondary',
      });
      expect(msg.id, 'primary');
    });

    test('prefers sender_id over user_id', () {
      final msg = Message.fromJson({
        'sender_id': 'primary',
        'user_id': 'secondary',
      });
      expect(msg.senderId, 'primary');
    });

    test('prefers sender_name over username', () {
      final msg = Message.fromJson({
        'sender_name': 'Alice',
        'username': 'Bob',
      });
      expect(msg.senderName, 'Alice');
    });

    test('prefers created_at over timestamp', () {
      final msg = Message.fromJson({
        'created_at': '2024-01-01T00:00:00.000Z',
        'timestamp': '2025-06-01T00:00:00.000Z',
      });
      expect(msg.createdAt.year, 2024);
    });

    test('handles null values in json', () {
      final msg = Message.fromJson({
        'id': null,
        'room_id': null,
        'sender_id': null,
        'content': null,
        'media_url': null,
        'message_type': null,
        'created_at': null,
      });
      expect(msg.id, '');
      expect(msg.content, '');
      expect(msg.messageType, 'text');
    });

    test('preserves special characters in content', () {
      final msg = Message.fromJson({
        'content': 'Hello <b>world</b> & "quotes" \'apostrophe\'',
      });
      expect(msg.content, contains('<b>world</b>'));
      expect(msg.content, contains('&'));
    });

    test('handles very long content', () {
      final longContent = 'x' * 100000;
      final msg = Message.fromJson({'content': longContent});
      expect(msg.content.length, 100000);
    });

    test('handles empty string date falls back', () {
      final msg = Message.fromJson({'created_at': ''});
      expect(msg.createdAt.year, DateTime.now().year);
    });
  });
}
