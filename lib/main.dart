import 'package:flutter/material.dart';

import 'core/app_theme.dart';
import 'presentation/screens/auth_screens.dart';
import 'presentation/screens/settings_screen.dart';
import 'presentation/screens/vault_screens.dart';
import 'presentation/state/app_state.dart';
import 'presentation/widgets/app_drawer.dart';
import 'presentation/widgets/common.dart';
import 'presentation/widgets/liquid_glass_tab_bar.dart';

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
    return MaterialApp(
      title: 'ChabiBook',
      debugShowCheckedModeBanner: false,
      themeMode: state.themeMode,
      theme: buildChabiTheme(
        colorThemeId: state.colorThemeId,
        fontId: state.fontId,
        brightness: Brightness.light,
      ),
      darkTheme: buildChabiTheme(
        colorThemeId: state.colorThemeId,
        fontId: state.fontId,
        brightness: Brightness.dark,
      ),
      home: GestureDetector(
        onTap: state.touch,
        child: _home(),
      ),
    );
  }

  Widget _home() {
    if (state.loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('ChabiBook')),
        body: const SkeletonList(),
      );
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

/// Main shell: animated hamburger sidebar + liquid-glass bottom
/// tab bar (Vault, Generator, Health, Settings), KharchaBook style.
class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.state});

  final AppState state;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  void _openDrawer() => _scaffoldKey.currentState?.openDrawer();

  void _select(int index) {
    widget.state.touch();
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final pages = [
      VaultHomeScreen(state: state, onMenu: _openDrawer),
      GeneratorScreen(state: state, onMenu: _openDrawer),
      HealthScreen(state: state, onMenu: _openDrawer),
      SettingsScreen(state: state, onMenu: _openDrawer),
    ];
    return Scaffold(
      key: _scaffoldKey,
      drawer: AppDrawer(
        state: state,
        selectedTab: _index,
        onSelectTab: _select,
        onOpenTrash: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => TrashScreen(state: state)),
        ),
      ),
      extendBody: true,
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: LiquidGlassTabBar(
        selectedIndex: _index,
        onSelected: _select,
        tabs: const [
          LiquidGlassTab(icon: Icons.key, label: 'Vault'),
          LiquidGlassTab(icon: Icons.casino, label: 'Generator'),
          LiquidGlassTab(icon: Icons.health_and_safety, label: 'Health'),
          LiquidGlassTab(icon: Icons.settings, label: 'Settings'),
        ],
      ),
    );
  }
}
