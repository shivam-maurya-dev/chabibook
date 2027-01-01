import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'profile_avatar.dart';
import 'swipe_actions.dart';

/// Animated hamburger left sidebar (KharchaBook pattern): profile
/// header on top, every section below with a staggered entrance,
/// Lock now pinned at the bottom. All labels wrap fully.
class AppDrawer extends StatelessWidget {
  const AppDrawer({
    super.key,
    required this.state,
    required this.selectedTab,
    required this.onSelectTab,
    required this.onOpenTrash,
  });

  final AppState state;

  /// 0 Vault, 1 Generator, 2 Health, 3 Settings.
  final int selectedTab;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onOpenTrash;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = state.profileName.trim();
    final width = MediaQuery.sizeOf(context).width;
    return Drawer(
      width: width < 360 ? width * 0.84 : 320,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              flex: 0,
              child: SingleChildScrollView(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        scheme.primaryContainer,
                        scheme.primaryContainer.withValues(alpha: 0.45),
                      ],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ProfileAvatar(
                        name: name,
                        photoPath: state.profilePhotoPath,
                        radius: 30,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        name.isEmpty ? 'Hello!' : 'Hello, $name',
                        softWrap: true,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: scheme.onPrimaryContainer,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Your vault is on this phone only',
                        softWrap: true,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onPrimaryContainer
                                  .withValues(alpha: 0.8),
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 10),
                children: [
                  _item(context, 0, Icons.key, 'Vault', 'All your saved items',
                      () => onSelectTab(0)),
                  _item(context, 1, Icons.casino, 'Generator',
                      'Make a strong password', () => onSelectTab(1)),
                  _item(context, 2, Icons.health_and_safety, 'Password health',
                      'Weak, reused and old passwords', () => onSelectTab(2)),
                  _item(context, -1, Icons.delete_outline, 'Trash',
                      'Deleted items stay 30 days', onOpenTrash),
                  const Divider(indent: 20, endIndent: 20),
                  _item(context, 3, Icons.settings, 'Settings',
                      'Security, autofill, backup, look', () => onSelectTab(3)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  state.lock();
                },
                icon: const Icon(Icons.lock),
                label: const Text('Lock now',
                    softWrap: true, textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context,
    int tabIndex,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final selected = tabIndex >= 0 && tabIndex == selectedTab;
    final order = tabIndex < 0 ? 3 : tabIndex;
    return Appear(
      index: order,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: Material(
          color: selected
              ? scheme.primaryContainer.withValues(alpha: 0.75)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            leading: Icon(
              icon,
              color: selected ? scheme.onPrimaryContainer : scheme.primary,
            ),
            title: Text(
              title,
              softWrap: true,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
              ),
            ),
            subtitle: Text(subtitle, softWrap: true),
            onTap: () {
              Navigator.of(context).pop();
              onTap();
            },
          ),
        ),
      ),
    );
  }
}
