import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/models/chat_room.dart';

void main() {
  group('ChatRoom.fromJson', () {
    test('parses all fields including members', () {
      final json = {
        'id': 'room-1',
        'name': 'General',
        'is_group': true,
        'created_by': 'user-1',
        'created_at': '2024-01-01T00:00:00.000Z',
        'members': [
          {
            'id': 'user-1',
            'username': 'alice',
            'display_name': 'Alice',
            'avatar_url': '',
            'created_at': '2024-01-01T00:00:00.000Z',
          },
          {
            'id': 'user-2',
            'username': 'bob',
            'display_name': 'Bob',
            'avatar_url': 'https://example.com/bob.png',
            'created_at': '2024-01-01T00:00:00.000Z',
          },
        ],
      };
      final room = ChatRoom.fromJson(json);

      expect(room.id, 'room-1');
      expect(room.name, 'General');
      expect(room.isGroup, true);
      expect(room.createdBy, 'user-1');
      expect(room.createdAt, DateTime.utc(2024, 1, 1));
      expect(room.members.length, 2);
      expect(room.members[0].username, 'alice');
      expect(room.members[1].displayName, 'Bob');
    });

    test('handles missing fields with defaults', () {
      final room = ChatRoom.fromJson({});

      expect(room.id, '');
      expect(room.name, '');
      expect(room.isGroup, false);
      expect(room.createdBy, '');
      expect(room.members, isEmpty);
    });

    test('handles null members list', () {
      final room = ChatRoom.fromJson({
        'id': 'room-1',
        'name': 'DM',
        'members': null,
      });
      expect(room.members, isEmpty);
    });

    test('handles empty members list', () {
      final room = ChatRoom.fromJson({
        'id': 'room-1',
        'name': 'Empty',
        'members': [],
      });
      expect(room.members, isEmpty);
    });
  });
}
