import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/providers/presence_provider.dart';
import '../helpers/mocks.dart';

void main() {
  late MockWebSocketService mockWs;
  late PresenceProvider provider;

  setUp(() {
    mockWs = MockWebSocketService();
    provider = PresenceProvider(wsService: mockWs);
    provider.startListening();
  });

  tearDown(() {
    provider.stopListening();
    provider.dispose();
    mockWs.dispose();
  });

  group('presence', () {
    test('tracks user online status', () async {
      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-1',
        'content': 'online',
      });

      // Give the stream listener a tick to process
      await Future.delayed(Duration.zero);

      expect(provider.isOnline('user-1'), isTrue);
    });

    test('tracks user offline status', () async {
      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-1',
        'content': 'online',
      });
      await Future.delayed(Duration.zero);
      expect(provider.isOnline('user-1'), isTrue);

      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-1',
        'content': 'offline',
      });
      await Future.delayed(Duration.zero);
      expect(provider.isOnline('user-1'), isFalse);
    });

    test('returns false for unknown user', () {
      expect(provider.isOnline('unknown'), isFalse);
    });
  });

  group('typing', () {
    test('tracks typing users per room', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);

      final typing = provider.getTypingUsers('room-1');
      expect(typing, contains('user-1'));
    });

    test('stores username for typing user', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);

      expect(provider.getUsername('user-1'), 'Alice');
    });

    test('stores activity for typing user', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'generating image',
      });
      await Future.delayed(Duration.zero);

      expect(provider.getActivity('user-1'), 'generating image');
    });

    test('defaults activity to typing when empty', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': '',
      });
      await Future.delayed(Duration.zero);

      expect(provider.getActivity('user-1'), 'typing');
    });

    test('returns empty list for room with no typing', () {
      expect(provider.getTypingUsers('room-1'), isEmpty);
    });

    test('returns empty string for unknown user', () {
      expect(provider.getUsername('unknown'), '');
      expect(provider.getActivity('unknown'), 'typing');
    });
  });

  group('notifications', () {
    test('notifies on presence change', () async {
      int count = 0;
      provider.addListener(() => count++);

      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-1',
        'content': 'online',
      });
      await Future.delayed(Duration.zero);

      expect(count, 1);
    });

    test('notifies on typing', () async {
      int count = 0;
      provider.addListener(() => count++);

      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);

      expect(count, 1);
    });
  });
}
