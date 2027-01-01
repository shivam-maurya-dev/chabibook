import 'package:chabibook/core/app_theme.dart';
import 'package:chabibook/data/vault_item.dart';
import 'package:chabibook/presentation/screens/auth_screens.dart';
import 'package:chabibook/presentation/screens/settings_screen.dart';
import 'package:chabibook/presentation/screens/vault_screens.dart';
import 'package:chabibook/presentation/state/app_state.dart';
import 'package:chabibook/presentation/widgets/app_drawer.dart';
import 'package:chabibook/presentation/widgets/app_toast.dart';
import 'package:chabibook/presentation/widgets/liquid_glass_tab_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Text-hide regression tests: every screen must render without
/// overflow errors on a small phone (320dp wide) with a large
/// system font size (2.0x), using deliberately long content.
const _longTitle =
    'A very long account name that would normally hide on a small screen';
const _longValue =
    'averylongunbrokenvalue-with-dashes_1234567890@example-domain.co.in';

VaultItem _item({bool deleted = false, bool favorite = false}) => VaultItem(
      id: 'test-${deleted ? 'trash' : 'active'}-$favorite',
      type: ItemType.bank,
      title: _longTitle,
      username: _longValue,
      password: 'Xk9#mQ2\$vL8!pR4&zW7@',
      url: 'https://www.a-very-long-website-address.example.com/login/page',
      packageName: 'com.example.very.long.package.name.for.autofill',
      notes: 'A long note that keeps going and going so we can be sure it '
          'wraps onto many lines instead of being cut off at the edge.',
      category: 'A very long category name',
      favorite: favorite,
      fields: [
        CustomField(label: 'Account number', value: _longValue, secret: true),
        CustomField(label: 'IFSC', value: 'EXAM0123456'),
      ],
      createdAt: 1700000000000,
      updatedAt: 1700000000000,
      deletedAt: deleted ? 1700000000000 : null,
      history: [
        PasswordHistoryEntry(
            password: 'OldPassword123!Long', changedAt: 1700000000000),
      ],
    );

AppState _state() {
  final state = AppState();
  state.loading = false;
  state.vaultExists = true;
  state.profileName = 'A Person With A Long Name';
  state.items = [_item(favorite: true), _item(deleted: true)];
  return state;
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(320, 568),
  double textScale = 2.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildChabiTheme(
        colorThemeId: 'teal',
        fontId: 'default',
        brightness: Brightness.light,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  expect(tester.takeException(), isNull,
      reason: 'overflow/layout error at $size, textScale $textScale');
}

Future<void> _scrollToEnd(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull,
        reason: 'overflow while scrolling (step $i)');
  }
}

void main() {
  testWidgets('vault home: small screen, large font', (tester) async {
    await _pump(tester, VaultHomeScreen(state: _state(), onMenu: () {}));
    expect(find.textContaining('Hello,'), findsOneWidget);
  });

  testWidgets('vault home empty state', (tester) async {
    final state = _state()..items = [];
    await _pump(tester, VaultHomeScreen(state: state, onMenu: () {}));
    expect(find.text('Your vault is empty'), findsOneWidget);
  });

  testWidgets('generator tab', (tester) async {
    await _pump(tester, GeneratorScreen(state: _state(), onMenu: () {}));
    await _scrollToEnd(tester);
  });

  testWidgets('generator sheet content scrolls, nothing hides', (tester) async {
    await _pump(
      tester,
      const Scaffold(body: GeneratorSheet()),
    );
    expect(find.text('Password generator'), findsOneWidget);
  });

  testWidgets('health screen', (tester) async {
    await _pump(tester, HealthScreen(state: _state(), onMenu: () {}));
    await _scrollToEnd(tester);
  });

  testWidgets('settings: all sections incl. appearance', (tester) async {
    await _pump(tester, SettingsScreen(state: _state(), onMenu: () {}));
    await _scrollToEnd(tester);
    expect(find.textContaining('Version 1.1.1'), findsOneWidget);
  });

  testWidgets('item detail: long values wrap fully', (tester) async {
    await _pump(
      tester,
      ItemDetailScreen(state: _state(), item: _item()),
    );
    await _scrollToEnd(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('item editor with extra fields', (tester) async {
    await _pump(
      tester,
      ItemEditorScreen(state: _state(), existing: _item()),
    );
    await _scrollToEnd(tester);
  });

  testWidgets('trash screen', (tester) async {
    await _pump(tester, TrashScreen(state: _state()));
  });

  testWidgets('unlock screen', (tester) async {
    await _pump(tester, UnlockScreen(state: _state()));
    expect(find.text('ChabiBook locked'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('onboarding screen', (tester) async {
    await _pump(tester, OnboardingScreen(state: _state()));
    await tester.drag(
        find.byType(SingleChildScrollView).first, const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sidebar drawer', (tester) async {
    await _pump(
      tester,
      Scaffold(
        drawer: AppDrawer(
          state: _state(),
          selectedTab: 0,
          onSelectTab: (_) {},
          onOpenTrash: () {},
        ),
        body: const SizedBox.expand(),
      ),
    );
    final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold).first);
    scaffold.openDrawer();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.text('Vault'), findsOneWidget);
    // Remaining sections are reachable by scrolling the sidebar.
    await tester.scrollUntilVisible(
      find.text('Password health'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Password health'), findsOneWidget);
  });

  testWidgets('liquid glass tab bar labels never hide', (tester) async {
    await _pump(
      tester,
      Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: LiquidGlassTabBar(
          selectedIndex: 1,
          onSelected: (_) {},
          tabs: const [
            LiquidGlassTab(icon: Icons.key, label: 'Vault'),
            LiquidGlassTab(icon: Icons.casino, label: 'Generator'),
            LiquidGlassTab(icon: Icons.health_and_safety, label: 'Health'),
            LiquidGlassTab(icon: Icons.settings, label: 'Settings'),
          ],
        ),
      ),
    );
    expect(find.text('Generator'), findsOneWidget);
  });

  testWidgets('top-right toast with long message and action', (tester) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => AppToast.success(
                context,
                'A very long toast message that must wrap fully instead '
                'of hiding off the edge of a small screen.',
                actionLabel: 'Undo',
                onAction: () {},
              ),
              child: const Text('Show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Show'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.text('Undo'), findsOneWidget);
    // Let the toast auto-dismiss (timer must not leak).
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('recovery key text wraps', (tester) async {
    await _pump(
      tester,
      const Scaffold(
        body: Padding(
          padding: EdgeInsets.all(20),
          child: RecoveryKeyText(
            text: 'ABCD-EFGH-JKLM-NPQR-STUV-WXYZ-2345-6789-ABCD-EFGH',
            fontSize: 21,
          ),
        ),
      ),
    );
  });

  testWidgets('normal size, normal font still fine', (tester) async {
    await _pump(
      tester,
      VaultHomeScreen(state: _state(), onMenu: () {}),
      size: const Size(412, 915),
      textScale: 1.0,
    );
  });
}
