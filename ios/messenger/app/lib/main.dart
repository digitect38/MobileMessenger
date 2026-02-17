import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'services/api_service.dart';
import 'services/auth_service.dart';
import 'services/websocket_service.dart';
import 'services/llm_service.dart';
import 'services/web_search_service.dart';
import 'providers/auth_provider.dart';
import 'providers/chat_provider.dart';
import 'providers/room_provider.dart';
import 'providers/ai_chat_provider.dart';
import 'providers/presence_provider.dart';
import 'providers/settings_provider.dart';
import 'screens/login_screen.dart';
import 'screens/chat_list_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/group_create_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/new_chat_screen.dart';
import 'screens/settings_screen.dart';

String? _startupError;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    _startupError = details.exception.toString();
    FlutterError.presentError(details);
  };

  try {
    final settingsProvider = SettingsProvider();
    await settingsProvider.load();
    runApp(MessengerApp(settingsProvider: settingsProvider));
  } catch (e, stack) {
    runApp(MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Text('STARTUP ERROR:\n$e\n\n$stack', style: const TextStyle(color: Colors.red, fontSize: 12)),
          ),
        ),
      ),
    ));
  }
}

class MessengerApp extends StatelessWidget {
  final SettingsProvider settingsProvider;

  const MessengerApp({super.key, required this.settingsProvider});

  @override
  Widget build(BuildContext context) {
    final apiService = ApiService();
    final authService = AuthService();
    final wsService = WebSocketService();
    final llmService = LlmService();
    final webSearchService = WebSearchService();

    final roomProvider = RoomProvider(apiService: apiService);
    final aiChatProvider = AiChatProvider(
      apiService: apiService,
      llmService: llmService,
      webSearchService: webSearchService,
    );

    return MultiProvider(
      providers: [
        Provider<IApiService>.value(value: apiService),
        Provider<IAuthService>.value(value: authService),
        ChangeNotifierProvider<IWebSocketService>.value(value: wsService),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(
            apiService: apiService,
            authService: authService,
          ),
        ),
        ChangeNotifierProvider.value(value: settingsProvider),
        ChangeNotifierProvider.value(value: roomProvider),
        ChangeNotifierProvider.value(value: aiChatProvider),
        ChangeNotifierProxyProvider<SettingsProvider, ChatProvider>(
          create: (_) => ChatProvider(
            apiService: apiService,
            wsService: wsService,
            roomProvider: roomProvider,
            aiChatProvider: aiChatProvider,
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
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    try {
      await context.read<AuthProvider>().tryAutoLogin();
      setState(() => _initialized = true);
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Text('AUTH ERROR:\n$_error', style: const TextStyle(color: Colors.red, fontSize: 12)),
          ),
        ),
      );
    }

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
