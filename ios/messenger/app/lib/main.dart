import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'services/api_service.dart';
import 'services/auth_service.dart';
import 'services/websocket_service.dart';
import 'providers/auth_provider.dart';
import 'providers/chat_provider.dart';
import 'providers/presence_provider.dart';
import 'screens/login_screen.dart';
import 'screens/chat_list_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/group_create_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/new_chat_screen.dart';

void main() {
  runApp(const MessengerApp());
}

class MessengerApp extends StatelessWidget {
  const MessengerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final apiService = ApiService();
    final authService = AuthService();
    final wsService = WebSocketService();

    return MultiProvider(
      providers: [
        Provider<ApiService>.value(value: apiService),
        Provider<AuthService>.value(value: authService),
        Provider<WebSocketService>.value(value: wsService),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(
            apiService: apiService,
            authService: authService,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => ChatProvider(
            apiService: apiService,
            wsService: wsService,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => PresenceProvider(wsService: wsService),
        ),
      ],
      child: MaterialApp(
        title: 'Messenger',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFCE93D8),
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFFF3E5F5),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFFBA68C8),
            foregroundColor: Colors.white,
          ),
        ),
        home: const _AuthGate(),
        onGenerateRoute: (settings) {
          switch (settings.name) {
            case '/login':
              return MaterialPageRoute(
                  builder: (_) => const LoginScreen());
            case '/chats':
              return MaterialPageRoute(
                  builder: (_) => const ChatListScreen());
            case '/chat':
              final args = settings.arguments as Map<String, dynamic>;
              return MaterialPageRoute(
                builder: (_) => ChatScreen(
                  roomId: args['roomId'] as String,
                  roomName: args['roomName'] as String,
                ),
              );
            case '/create-group':
              return MaterialPageRoute(
                  builder: (_) => const GroupCreateScreen());
            case '/new-chat':
              return MaterialPageRoute(
                  builder: (_) => const NewChatScreen());
            case '/profile':
              return MaterialPageRoute(
                  builder: (_) => const ProfileScreen());
            default:
              return MaterialPageRoute(
                  builder: (_) => const LoginScreen());
          }
        },
      ),
    );
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    await context.read<AuthProvider>().tryAutoLogin();
    setState(() => _initialized = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Consumer<AuthProvider>(
      builder: (context, auth, _) {
        if (auth.isLoggedIn) {
          return const ChatListScreen();
        }
        return const LoginScreen();
      },
    );
  }
}
