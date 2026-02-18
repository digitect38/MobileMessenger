import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/llm_config.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/room_provider.dart';
import '../services/websocket_service.dart';
import '../providers/presence_provider.dart';
import '../widgets/user_avatar.dart';

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  void _initialize() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final auth = context.read<AuthProvider>();
      final chat = context.read<ChatProvider>();
      final presence = context.read<PresenceProvider>();
      final ws = context.read<IWebSocketService>();

      if (auth.token != null) {
        ws.connect(auth.token!);
        chat.startListening();
        presence.startListening();
        chat.loadRooms();
      }
    });
  }

  void _navigateToNewChat() async {
    final result = await Navigator.of(context).pushNamed('/new-chat');
    if (result == true) {
      context.read<ChatProvider>().loadRooms();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('Messages'),
            const SizedBox(width: 8),
            Consumer<IWebSocketService>(
              builder: (context, ws, _) {
                final Color color;
                final String tooltip;
                switch (ws.status) {
                  case ConnectionStatus.connected:
                    color = Colors.greenAccent;
                    tooltip = 'Connected';
                  case ConnectionStatus.connecting:
                    color = Colors.orangeAccent;
                    tooltip = 'Connecting...';
                  case ConnectionStatus.disconnected:
                    color = Colors.redAccent;
                    tooltip = 'Disconnected';
                }
                return Tooltip(
                  message: tooltip,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.group_add),
            onPressed: () => Navigator.of(context).pushNamed('/create-group'),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).pushNamed('/settings'),
          ),
          IconButton(
            icon: const Icon(Icons.person),
            onPressed: () => Navigator.of(context).pushNamed('/profile'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _navigateToNewChat,
        child: const Icon(Icons.chat),
      ),
      body: Consumer<RoomProvider>(
        builder: (context, roomProvider, _) {
          final rooms = roomProvider.rooms;
          if (roomProvider.isLoading && rooms.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          if (rooms.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.chat_bubble_outline, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('No conversations yet',
                      style: TextStyle(color: Colors.grey, fontSize: 16)),
                  SizedBox(height: 8),
                  Text('Tap + to start a new chat',
                      style: TextStyle(color: Colors.grey)),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () => context.read<ChatProvider>().loadRooms(),
            child: ListView.builder(
              itemCount: rooms.length,
              itemBuilder: (context, index) {
                final room = rooms[index];
                final isAi = LlmConfig.isAiRoom(room.id);

                String subtitle = isAi
                    ? (room.id == LlmConfig.agentRoomId(LlmProvider.openai) && roomProvider.serverChatGPTEnabled
                        ? 'AI Assistant · Server API'
                        : 'AI Assistant')
                    : room.isGroup
                        ? '${room.members.length} members'
                        : 'Tap to chat';

                final tile = ListTile(
                  leading: isAi
                      ? CircleAvatar(
                          backgroundColor: Colors.deepPurple.shade100,
                          child: const Icon(Icons.smart_toy, color: Colors.deepPurple),
                        )
                      : UserAvatar(
                          userId: room.id,
                          displayName: room.name,
                        ),
                  title: Text(
                    room.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(subtitle),
                  onTap: () {
                    Navigator.of(context).pushNamed(
                      '/chat',
                      arguments: {
                        'roomId': room.id,
                        'roomName': room.name,
                      },
                    );
                  },
                );

                if (isAi) {
                  return KeyedSubtree(
                    key: ValueKey(room.id),
                    child: tile,
                  );
                }

                return Dismissible(
                  key: Key(room.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    color: Colors.red,
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  confirmDismiss: (_) async {
                    return await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Delete Chat'),
                        content: Text(
                            'Delete "${room.name}" and all its messages?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete',
                                style: TextStyle(color: Colors.red)),
                          ),
                        ],
                      ),
                    );
                  },
                  onDismissed: (_) {
                    context.read<ChatProvider>().deleteRoom(room.id);
                  },
                  child: tile,
                );
              },
            ),
          );
        },
      ),
    );
  }
}
