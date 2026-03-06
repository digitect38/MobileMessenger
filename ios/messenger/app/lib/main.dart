import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'config.dart';
import 'services/api_service.dart';
import 'services/auth_service.dart';
import 'services/websocket_service.dart';
import 'services/llm_service.dart';
import 'services/web_search_service.dart';
import 'services/platform_service.dart';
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
    print('Flutter Error: ${details.exception}');
    _startupError = details.exception.toString();
    FlutterError.presentError(details);
  };

  try {
    print('DEBUG: Starting main');
    final settingsProvider = SettingsProvider();
    print('DEBUG: SettingsProvider created');
    await settingsProvider.load();
    print('DEBUG: SettingsProvider loaded');
    print('DEBUG: About to run app');
    runApp(MessengerApp(settingsProvider: settingsProvider));
    print('DEBUG: runApp called');
  } catch (e, stack) {
    print('STARTUP ERROR CAUGHT: $e\n$stack');
    runApp(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('STARTUP ERROR', style: TextStyle(color: Colors.red, fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 20),
                Text(e.toString(), style: const TextStyle(color: Colors.red, fontSize: 14)),
                const SizedBox(height: 20),
                Text(stack.toString(), style: const TextStyle(color: Colors.red, fontSize: 10, fontFamily: 'Courier')),
              ],
            ),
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
    print('DEBUG: MessengerApp.build() called');
    try {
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

      print('DEBUG: Services created');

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
            print('DEBUG: Consumer<SettingsProvider>.builder called');
            return MaterialApp(
              title: 'Messenger',
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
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
    } catch (e, stack) {
      print('ERROR in MessengerApp.build: $e\n$stack');
      return MaterialApp(
        home: Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('APP ERROR', style: TextStyle(color: Colors.red, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 20),
                  Text(e.toString(), style: const TextStyle(color: Colors.red, fontSize: 14)),
                  const SizedBox(height: 20),
                  Text(stack.toString(), style: const TextStyle(color: Colors.red, fontSize: 10, fontFamily: 'Courier')),
                ],
              ),
            ),
          ),
        ),
      );
    }
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _initialized = false;
  bool _needsTailscaleInstall = false;
  String? _error;
  List<String> _debugLog = [];

  @override
  void initState() {
    super.initState();
    _addDebug('initState called');
    _checkAuth();
  }

  void _addDebug(String msg) {
    print('DEBUG: $msg');
    setState(() {
      _debugLog.add(msg);
      if (_debugLog.length > 50) _debugLog.removeAt(0);
    });
  }

  Future<void> _checkAuth() async {
    _addDebug('_checkAuth started');
    setState(() {
      _needsTailscaleInstall = false;
      _error = null;
      _initialized = false;
    });

    try {
      // Check if Tailscale is installed first
      _addDebug('Checking Tailscale installation');
      final isTailscaleInstalled = await PlatformService.isTailscaleInstalled();
      _addDebug('Tailscale installed: $isTailscaleInstalled');

      if (!isTailscaleInstalled) {
        _addDebug('Tailscale not installed, showing install screen');
        setState(() => _needsTailscaleInstall = true);
        return;
      }

      // Tailscale is installed, proceed to normal auth flow
      if (!mounted) {
        _addDebug('Widget not mounted, returning');
        return;
      }
      _addDebug('Attempting auto login');
      await context.read<AuthProvider>().tryAutoLogin();
      if (!mounted) {
        _addDebug('Widget not mounted after auto login, returning');
        return;
      }
      _addDebug('Auto login complete, setting initialized to true');
      setState(() => _initialized = true);
    } catch (e, stack) {
      _addDebug('Error in _checkAuth: $e\n$stack');
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    print('DEBUG: _AuthGate build - tailscaleNeeded: $_needsTailscaleInstall, error: $_error, initialized: $_initialized');

    if (_needsTailscaleInstall) {
      print('DEBUG: Showing Tailscale required screen');
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.vpn_lock,
                  size: 64,
                  color: Colors.orange,
                ),
                const SizedBox(height: 24),
                Text(
                  'Tailscale Required',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'This app uses Tailscale VPN to connect to the server. Please install and open Tailscale.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                FilledButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse('https://apps.apple.com/app/tailscale/id1470499037'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.download),
                  label: const Text('Install Tailscale'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _checkAuth,
                  icon: const Icon(Icons.refresh),
                  label: const Text("I've Installed It"),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () {
                    print('DEBUG: Skipping Tailscale check');
                    setState(() {
                      _needsTailscaleInstall = false;
                      _initialized = true;
                    });
                  },
                  icon: const Icon(Icons.skip_next),
                  label: const Text('Skip for Now'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_error != null) {
      print('DEBUG: Showing error screen: $_error');
      return Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text('AUTH ERROR:\n$_error', style: const TextStyle(color: Colors.red, fontSize: 12)),
                const SizedBox(height: 20),
                const Text('Debug Log:', style: TextStyle(fontWeight: FontWeight.bold)),
                ..._debugLog.map((log) => Text(log, style: const TextStyle(fontSize: 10))),
              ],
            ),
          ),
        ),
      );
    }

    if (!_initialized) {
      print('DEBUG: Showing loading spinner');
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 20),
              SizedBox(
                height: 200,
                child: SingleChildScrollView(
                  child: Column(
                    children: _debugLog.map((log) => Text(log, style: const TextStyle(fontSize: 10))).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    print('DEBUG: Showing auth gate content');
    return Consumer<AuthProvider>(
      builder: (context, auth, _) {
        if (auth.isLoggedIn) {
          print('DEBUG: User logged in, showing ChatListScreen');
          return const ChatListScreen();
        }
        print('DEBUG: User not logged in, showing LoginScreen');
        return const LoginScreen();
      },
    );
  }
}
