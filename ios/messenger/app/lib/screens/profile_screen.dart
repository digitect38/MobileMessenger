import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/user_avatar.dart';
import '../providers/chat_provider.dart';
import '../providers/presence_provider.dart';
import '../services/websocket_service.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Consumer<AuthProvider>(
        builder: (context, auth, _) {
          final user = auth.currentUser;
          if (user == null) return const SizedBox.shrink();

          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              UserAvatar(
                userId: user.id,
                displayName: user.displayName,
                avatarUrl: user.avatarUrl,
                radius: 50,
              ),
              const SizedBox(height: 16),
              Text(
                user.displayName,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '@${user.username}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey, fontSize: 16),
              ),
              const SizedBox(height: 32),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('User ID'),
                subtitle: Text(user.id),
              ),
              ListTile(
                leading: const Icon(Icons.calendar_today),
                title: const Text('Joined'),
                subtitle: Text(user.createdAt.toString().split('.').first),
              ),
              const Divider(),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () async {
                  context.read<WebSocketService>().disconnect();
                  context.read<ChatProvider>().stopListening();
                  context.read<PresenceProvider>().stopListening();
                  await auth.logout();
                  if (context.mounted) {
                    Navigator.of(context)
                        .pushNamedAndRemoveUntil('/login', (route) => false);
                  }
                },
                icon: const Icon(Icons.logout),
                label: const Text('Logout'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
