import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/models/user.dart';

void main() {
  group('User.fromJson', () {
    test('parses all fields', () {
      final json = {
        'id': 'user-1',
        'username': 'alice',
        'display_name': 'Alice Smith',
        'avatar_url': 'https://example.com/alice.png',
        'created_at': '2024-03-15T08:00:00.000Z',
      };
      final user = User.fromJson(json);

      expect(user.id, 'user-1');
      expect(user.username, 'alice');
      expect(user.displayName, 'Alice Smith');
      expect(user.avatarUrl, 'https://example.com/alice.png');
      expect(user.createdAt, DateTime.utc(2024, 3, 15, 8));
    });

    test('handles missing fields', () {
      final user = User.fromJson({});

      expect(user.id, '');
      expect(user.username, '');
      expect(user.displayName, '');
      expect(user.avatarUrl, '');
    });
  });

  group('User.toJson', () {
    test('serializes all fields', () {
      final user = User(
        id: 'user-1',
        username: 'bob',
        displayName: 'Bob Jones',
        avatarUrl: 'https://example.com/bob.png',
        createdAt: DateTime.utc(2024, 6, 1, 12),
      );
      final json = user.toJson();

      expect(json['id'], 'user-1');
      expect(json['username'], 'bob');
      expect(json['display_name'], 'Bob Jones');
      expect(json['avatar_url'], 'https://example.com/bob.png');
      expect(json['created_at'], '2024-06-01T12:00:00.000Z');
    });
  });

  group('User fromJson/toJson round-trip', () {
    test('produces equivalent data', () {
      final original = User(
        id: 'user-1',
        username: 'charlie',
        displayName: 'Charlie',
        avatarUrl: '',
        createdAt: DateTime.utc(2024, 1, 1),
      );
      final json = original.toJson();
      final restored = User.fromJson(json);

      expect(restored.id, original.id);
      expect(restored.username, original.username);
      expect(restored.displayName, original.displayName);
      expect(restored.avatarUrl, original.avatarUrl);
      expect(restored.createdAt, original.createdAt);
    });
  });
}
