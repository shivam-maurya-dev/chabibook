import 'package:flutter/material.dart';

import 'presentation/screens/auth_screens.dart';
import 'presentation/screens/settings_screen.dart';
import 'presentation/screens/vault_screens.dart';
import 'presentation/state/app_state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChabiBookApp());
}

class ChabiBookApp extends StatefulWidget {
  const ChabiBookApp({super.key});

  @override
  State<ChabiBookApp> createState() => _ChabiBookAppState();
}

class _ChabiBookAppState extends State<ChabiBookApp>
    with WidgetsBindingObserver {
  final AppState state = AppState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    state.addListener(_onState);
    state.init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    state.removeListener(_onState);
    super.dispose();
  }

  void _onState() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden) {
      state.onBackground();
    } else if (lifecycle == AppLifecycleState.resumed) {
      state.onForeground();
    }
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0D4754);
    return MaterialApp(
      title: 'ChabiBook',
      debugShowCheckedModeBanner: false,
      themeMode: state.themeMode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme:
            ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: GestureDetector(
        onTap: state.touch,
        child: _home(),
      ),
    );
  }

  Widget _home() {
    if (state.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!state.vaultExists) {
      return OnboardingScreen(state: state);
    }
    if (!state.unlocked) {
      return UnlockScreen(state: state);
    }
    return MainShell(state: state);
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.state});

  final AppState state;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      VaultHomeScreen(state: widget.state),
      HealthScreen(state: widget.state),
      SettingsScreen(state: widget.state),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          widget.state.touch();
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.key), label: 'Vault'),
          NavigationDestination(
              icon: Icon(Icons.health_and_safety), label: 'Health'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
