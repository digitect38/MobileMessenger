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

  group('multiple users typing', () {
    test('tracks multiple users in same room', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-2',
        'room_id': 'room-1',
        'username': 'Bob',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);

      final typing = provider.getTypingUsers('room-1');
      expect(typing.length, 2);
      expect(typing, contains('user-1'));
      expect(typing, contains('user-2'));
    });

    test('different rooms track independently', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-2',
        'room_id': 'room-2',
        'username': 'Bob',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);

      expect(provider.getTypingUsers('room-1'), ['user-1']);
      expect(provider.getTypingUsers('room-2'), ['user-2']);
    });
  });

  group('multiple users presence', () {
    test('tracks multiple users independently', () async {
      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-1',
        'content': 'online',
      });
      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-2',
        'content': 'offline',
      });
      await Future.delayed(Duration.zero);

      expect(provider.isOnline('user-1'), isTrue);
      expect(provider.isOnline('user-2'), isFalse);
    });
  });

  group('typing activity updates', () {
    test('overrides previous activity for same user', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);
      expect(provider.getActivity('user-1'), 'typing');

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
  });

  group('username updates', () {
    test('updates username on new typing event', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);
      expect(provider.getUsername('user-1'), 'Alice');

      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice Updated',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);
      expect(provider.getUsername('user-1'), 'Alice Updated');
    });

    test('does not overwrite with empty username', () async {
      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': 'Alice',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);

      mockWs.emitMessage({
        'type': 'typing',
        'user_id': 'user-1',
        'room_id': 'room-1',
        'username': '',
        'content': 'typing',
      });
      await Future.delayed(Duration.zero);

      expect(provider.getUsername('user-1'), 'Alice');
    });
  });

  group('start/stop listening', () {
    test('can restart listening', () async {
      provider.stopListening();
      provider.startListening();

      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-1',
        'content': 'online',
      });
      await Future.delayed(Duration.zero);

      expect(provider.isOnline('user-1'), isTrue);
    });
  });

  group('ignores unknown message types', () {
    test('unknown type does not crash', () async {
      mockWs.emitMessage({
        'type': 'unknown_type',
        'user_id': 'user-1',
        'content': 'something',
      });
      await Future.delayed(Duration.zero);
      // No crash
      expect(provider.isOnline('user-1'), isFalse);
    });

    test('null type does not crash', () async {
      mockWs.emitMessage({
        'user_id': 'user-1',
        'content': 'something',
      });
      await Future.delayed(Duration.zero);
      // No crash
    });
  });
}
