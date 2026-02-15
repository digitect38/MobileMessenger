import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'services/api_service.dart';
import 'services/auth_service.dart';
import 'services/websocket_service.dart';
import 'providers/auth_provider.dart';
import 'providers/chat_provider.dart';
import 'providers/presence_provider.dart';
import 'providers/settings_provider.dart';
import 'screens/login_screen.dart';
import 'screens/chat_list_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/group_create_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/new_chat_screen.dart';
import 'screens/settings_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settingsProvider = SettingsProvider();
  await settingsProvider.load();
  runApp(MessengerApp(settingsProvider: settingsProvider));
}

class MessengerApp extends StatelessWidget {
  final SettingsProvider settingsProvider;

  const MessengerApp({super.key, required this.settingsProvider});

  @override
  Widget build(BuildContext context) {
    final apiService = ApiService();
    final authService = AuthService();
    final wsService = WebSocketService();

    return MultiProvider(
      providers: [
        Provider<ApiService>.value(value: apiService),
        Provider<AuthService>.value(value: authService),
        ChangeNotifierProvider<WebSocketService>.value(value: wsService),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(
            apiService: apiService,
            authService: authService,
          ),
        ),
        ChangeNotifierProvider.value(value: settingsProvider),
        ChangeNotifierProxyProvider<SettingsProvider, ChatProvider>(
          create: (_) => ChatProvider(
            apiService: apiService,
            wsService: wsService,
          ),
          update: (_, settings, chat) {
            chat!.updateSettings(settings);
            return chat;
          },
        ),
        ChangeNotifierProvider(
          create: (_) => PresenceProvider(wsService: wsService),
        ),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          return MaterialApp(
            title: 'Messenger',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              colorSchemeSeed: settings.theme.seed,
              useMaterial3: true,
              brightness: settings.theme.brightness,
              scaffoldBackgroundColor: settings.theme.scaffold,
              appBarTheme: AppBarTheme(
                backgroundColor: settings.theme.appBar,
                foregroundColor: settings.theme.foreground,
              ),
              textTheme: settings.buildTextTheme(),
              fontFamily: settings.resolvedFontFamily,
            ),
            home: const _AuthGate(),
            onGenerateRoute: (routeSettings) {
              switch (routeSettings.name) {
                case '/login':
                  return MaterialPageRoute(
                      builder: (_) => const LoginScreen());
                case '/chats':
                  return MaterialPageRoute(
                      builder: (_) => const ChatListScreen());
                case '/chat':
                  final args =
                      routeSettings.arguments as Map<String, dynamic>;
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
                case '/settings':
                  return MaterialPageRoute(
                      builder: (_) => const SettingsScreen());
                default:
                  return MaterialPageRoute(
                      builder: (_) => const LoginScreen());
              }
            },
          );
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
