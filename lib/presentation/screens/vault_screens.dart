import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/vault_crypto.dart';
import '../../data/native_bridge.dart';
import '../../data/vault_item.dart';
import '../state/app_state.dart';
import '../widgets/app_toast.dart';
import '../widgets/common.dart';
import '../widgets/liquid_glass_tab_bar.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/swipe_actions.dart';
import 'auth_screens.dart';

IconData iconForType(ItemType type) => switch (type) {
      ItemType.login => Icons.key,
      ItemType.pin => Icons.pin,
      ItemType.card => Icons.credit_card,
      ItemType.note => Icons.note,
      ItemType.bank => Icons.account_balance,
    };

Future<void> copyWithToast(
    BuildContext context, String label, String value) async {
  await NativeBridge.copySensitive(value);
  if (context.mounted) {
    AppToast.success(context, '$label copied. It will clear itself soon.');
  }
}

Future<bool> _confirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title, softWrap: true),
      content: SingleChildScrollView(child: Text(body, softWrap: true)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel', softWrap: true),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel, softWrap: true),
        ),
      ],
    ),
  );
  return result ?? false;
}

class VaultHomeScreen extends StatefulWidget {
  const VaultHomeScreen({super.key, required this.state, this.onMenu});

  final AppState state;
  final VoidCallback? onMenu;

  @override
  State<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends State<VaultHomeScreen> {
  String _query = '';
  String? _category;
  bool _favoritesOnly = false;

  List<VaultItem> get _filtered {
    final q = _query.toLowerCase();
    return widget.state.activeItems.where((item) {
      if (_favoritesOnly && !item.favorite) return false;
      if (_category != null && item.category != _category) return false;
      if (q.isEmpty) return true;
      return item.title.toLowerCase().contains(q) ||
          item.username.toLowerCase().contains(q) ||
          item.url.toLowerCase().contains(q) ||
          item.category.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final scheme = Theme.of(context).colorScheme;
    final name = state.profileName.trim();
    final categories = {
      ...defaultCategories,
      ...state.activeItems.map((i) => i.category),
    }.toList()
      ..sort();
    final items = _filtered;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.menu),
          tooltip: 'Menu',
          onPressed: widget.onMenu,
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            ProfileAvatar(
              name: name,
              photoPath: state.profilePhotoPath,
              radius: 19,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name.isEmpty ? 'Hello!' : 'Hello, $name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  Text(
                    '${state.activeItems.length} saved item(s) in your vault',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.lock),
            tooltip: 'Lock now',
            onPressed: state.lock,
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: kLiquidGlassBarClearance - 28),
        child: SpeedDialFab(
          options: [
            for (final type in ItemType.values)
              SpeedDialOption(
                icon: iconForType(type),
                label: 'Add ${type.label.toLowerCase()}',
                onTap: () => _openEditor(context, initialType: type),
              ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: SearchBar(
              hintText: 'Search passwords',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor:
                  WidgetStatePropertyAll(scheme.surfaceContainerLow),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.6)),
                ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                FilterChip(
                  avatar: const Icon(Icons.star, size: 17),
                  label: const Text('Favourites'),
                  selected: _favoritesOnly,
                  onSelected: (v) => setState(() => _favoritesOnly = v),
                ),
                const SizedBox(width: 8),
                for (final category in categories) ...[
                  FilterChip(
                    label: Text(category),
                    selected: _category == category,
                    onSelected: (v) =>
                        setState(() => _category = v ? category : null),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: state.activeItems.isEmpty
                        ? const EmptyState(
                            icon: Icons.key,
                            title: 'Your vault is empty',
                            subtitle: 'Tap Add to save your first password. '
                                'Everything stays encrypted on this phone.',
                          )
                        : const EmptyState(
                            icon: Icons.search_off,
                            title: 'Nothing matches',
                            subtitle:
                                'Try a different search or clear the filters above.',
                          ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                        16, 2, 16, kLiquidGlassBarClearance + 72),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Appear(
                          index: index,
                          child: SwipeActionRow(
                            actions: [
                              SwipeAction(
                                icon: Icons.visibility,
                                label: 'View',
                                background: scheme.primaryContainer,
                                foreground: scheme.onPrimaryContainer,
                                onTap: () => _openDetail(context, item),
                              ),
                              SwipeAction(
                                icon: Icons.edit,
                                label: 'Edit',
                                background: scheme.secondaryContainer,
                                foreground: scheme.onSecondaryContainer,
                                onTap: () =>
                                    _openEditor(context, existing: item),
                              ),
                              SwipeAction(
                                icon: Icons.delete_outline,
                                label: 'Delete',
                                background: scheme.errorContainer,
                                foreground: scheme.onErrorContainer,
                                onTap: () => _trash(context, item),
                              ),
                            ],
                            child: Card(
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 6),
                                leading: CircleAvatar(
                                  backgroundColor: scheme.primaryContainer,
                                  foregroundColor: scheme.onPrimaryContainer,
                                  child: Text(
                                    item.title.isEmpty
                                        ? '?'
                                        : item.title[0].toUpperCase(),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                                title: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  item.subtitle.isEmpty
                                      ? item.type.label
                                      : item.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(iconForType(item.type),
                                        size: 19,
                                        color: scheme.onSurfaceVariant),
                                    if (item.favorite) ...[
                                      const SizedBox(width: 6),
                                      const Icon(Icons.star,
                                          color: Colors.amber, size: 20),
                                    ],
                                  ],
                                ),
                                onTap: () => _openDetail(context, item),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openDetail(BuildContext context, VaultItem item) async {
    widget.state.touch();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ItemDetailScreen(state: widget.state, item: item),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _trash(BuildContext context, VaultItem item) async {
    await widget.state.trashItem(item);
    if (!mounted || !context.mounted) return;
    setState(() {});
    AppToast.success(
      context,
      '"${item.title}" moved to trash.',
      actionLabel: 'Undo',
      onAction: () async {
        await widget.state.restoreItem(item);
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _openEditor(
    BuildContext context, {
    VaultItem? existing,
    ItemType? initialType,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ItemEditorScreen(
          state: widget.state,
          existing: existing,
          initialType: initialType,
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({super.key, required this.state, required this.item});

  final AppState state;
  final VaultItem item;

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  bool _showPassword = false;
  String? _totp;
  Timer? _totpTimer;

  @override
  void initState() {
    super.initState();
    _refreshTotp();
    _totpTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshTotp(),
    );
  }

  @override
  void dispose() {
    _totpTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshTotp() async {
    if (widget.item.totpSecret.isEmpty) return;
    final code = await totpCode(widget.item.totpSecret);
    if (mounted && code != _totp) setState(() => _totp = code);
  }

  /// One labelled value. Long values (passwords, URLs, package
  /// names) wrap fully instead of hiding — no ellipsis here.
  Widget _row(String label, String value, {bool secret = false}) {
    if (value.isEmpty) return const SizedBox.shrink();
    final hidden = secret && !_showPassword;
    return ListTile(
      title: Text(label,
          softWrap: true, style: Theme.of(context).textTheme.bodySmall),
      subtitle: Text(
        hidden ? '••••••••••' : value,
        softWrap: true,
        style: const TextStyle(fontSize: 17),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (secret)
            IconButton(
              icon:
                  Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
              tooltip: _showPassword ? 'Hide' : 'Show',
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          IconButton(
            icon: const Icon(Icons.copy),
            tooltip: 'Copy $label',
            onPressed: () => copyWithToast(context, label, value),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final scheme = Theme.of(context).colorScheme;
    final secondsLeft = 30 - (DateTime.now().second % 30);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: Icon(item.favorite ? Icons.star : Icons.star_border,
                color: item.favorite ? Colors.amber : null),
            tooltip: item.favorite ? 'Remove favourite' : 'Mark favourite',
            onPressed: () async {
              item.favorite = !item.favorite;
              await widget.state.updateItem(item);
              if (mounted) setState(() {});
            },
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      ItemEditorScreen(state: widget.state, existing: item),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Move to trash',
            onPressed: () async {
              final confirm = await _confirmDialog(
                context,
                title: 'Move to trash?',
                body: 'It stays in trash for 30 days, then is deleted forever.',
                confirmLabel: 'Move to trash',
              );
              if (confirm && context.mounted) {
                await widget.state.trashItem(item);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: scheme.primaryContainer,
                    foregroundColor: scheme.onPrimaryContainer,
                    child: Icon(iconForType(item.type)),
                  ),
                  title: Text(item.type.label, softWrap: true),
                  subtitle: Text(item.category, softWrap: true),
                ),
                _row('Username', item.username),
                _row(item.type == ItemType.pin ? 'PIN' : 'Password',
                    item.password,
                    secret: true),
                if (item.password.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: StrengthMeter(password: item.password),
                  ),
                _row('Website', item.url),
                _row('App package', item.packageName),
                for (final field in item.fields)
                  _row(field.label, field.value, secret: field.secret),
                if (item.totpSecret.isNotEmpty)
                  ListTile(
                    title: const Text('2FA code', softWrap: true),
                    subtitle: Text(
                      _totp ?? '------',
                      softWrap: true,
                      style: const TextStyle(fontSize: 24, letterSpacing: 3),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${secondsLeft}s'),
                        IconButton(
                          icon: const Icon(Icons.copy),
                          tooltip: 'Copy 2FA code',
                          onPressed: _totp == null
                              ? null
                              : () =>
                                  copyWithToast(context, '2FA code', _totp!),
                        ),
                      ],
                    ),
                  ),
                if (item.notes.isNotEmpty)
                  ListTile(
                    title: const Text('Notes', softWrap: true),
                    subtitle: Text(item.notes, softWrap: true),
                  ),
              ],
            ),
          ),
          if (item.history.isNotEmpty) ...[
            const SectionHeader(title: 'Password history', icon: Icons.history),
            Card(
              child: Column(
                children: [
                  for (final entry in item.history.reversed)
                    ListTile(
                      title: Text(
                        _showPassword ? entry.password : '••••••••••',
                        softWrap: true,
                      ),
                      subtitle: Text(
                        DateTime.fromMillisecondsSinceEpoch(entry.changedAt)
                            .toLocal()
                            .toString()
                            .split('.')
                            .first,
                        softWrap: true,
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.copy),
                        tooltip: 'Copy old password',
                        onPressed: () => copyWithToast(
                            context, 'Old password', entry.password),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ItemEditorScreen extends StatefulWidget {
  const ItemEditorScreen({
    super.key,
    required this.state,
    this.existing,
    this.initialType,
  });

  final AppState state;
  final VaultItem? existing;
  final ItemType? initialType;

  @override
  State<ItemEditorScreen> createState() => _ItemEditorScreenState();
}

class _ItemEditorScreenState extends State<ItemEditorScreen> {
  late ItemType _type;
  late String _category;
  final _title = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _url = TextEditingController();
  final _packageName = TextEditingController();
  final _notes = TextEditingController();
  final _totp = TextEditingController();
  final List<(TextEditingController, TextEditingController, bool)> _fields = [];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? widget.initialType ?? ItemType.login;
    _category = e?.category ?? 'General';
    _title.text = e?.title ?? '';
    _username.text = e?.username ?? '';
    _password.text = e?.password ?? '';
    _url.text = e?.url ?? '';
    _packageName.text = e?.packageName ?? '';
    _notes.text = e?.notes ?? '';
    _totp.text = e?.totpSecret ?? '';
    for (final f in e?.fields ?? <CustomField>[]) {
      _fields.add((
        TextEditingController(text: f.label),
        TextEditingController(text: f.value),
        f.secret,
      ));
    }
    _applyTemplate();
  }

  void _applyTemplate() {
    if (widget.existing != null || _fields.isNotEmpty) return;
    final templates = switch (_type) {
      ItemType.card => [
          ('Card number', true),
          ('Expiry (MM/YY)', false),
          ('CVV', true),
          ('Name on card', false),
        ],
      ItemType.bank => [
          ('Account number', true),
          ('IFSC', false),
          ('UPI ID', false),
          ('Customer ID', false),
        ],
      ItemType.pin => [('PIN for', false)],
      _ => <(String, bool)>[],
    };
    for (final (label, secret) in templates) {
      _fields.add((
        TextEditingController(text: label),
        TextEditingController(),
        secret
      ));
    }
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _username,
      _password,
      _url,
      _packageName,
      _notes,
      _totp,
    ]) {
      c.dispose();
    }
    for (final (a, b, _) in _fields) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  Future<void> _generate() async {
    final generated = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const GeneratorSheet(),
    );
    if (generated != null) {
      setState(() => _password.text = generated);
    }
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      AppToast.warning(context, 'Give it a name first.');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final fields = _fields
        .where((f) => f.$1.text.trim().isNotEmpty)
        .map((f) => CustomField(
              label: f.$1.text.trim(),
              value: f.$2.text,
              secret: f.$3,
            ))
        .toList();
    final existing = widget.existing;
    if (existing == null) {
      await widget.state.addItem(VaultItem(
        id: newId(),
        type: _type,
        title: _title.text.trim(),
        username: _username.text.trim(),
        password: _password.text,
        url: _url.text.trim(),
        packageName: _packageName.text.trim(),
        notes: _notes.text,
        category: _category,
        fields: fields,
        totpSecret: _totp.text.trim(),
        createdAt: now,
        updatedAt: now,
      ));
    } else {
      if (existing.password.isNotEmpty && existing.password != _password.text) {
        existing.history.add(PasswordHistoryEntry(
          password: existing.password,
          changedAt: now,
        ));
      }
      existing
        ..type = _type
        ..title = _title.text.trim()
        ..username = _username.text.trim()
        ..password = _password.text
        ..url = _url.text.trim()
        ..packageName = _packageName.text.trim()
        ..notes = _notes.text
        ..category = _category
        ..fields = fields
        ..totpSecret = _totp.text.trim()
        ..updatedAt = now;
      await widget.state.updateItem(existing);
    }
    if (mounted) {
      AppToast.success(
          context, existing == null ? 'Item saved.' : 'Changes saved.');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = {
      ...defaultCategories,
      ...widget.state.activeItems.map((i) => i.category),
      _category,
    }.toList()
      ..sort();
    // Narrow screens / large font: stack extra-field label + value
    // instead of squeezing them into one row where text hides.
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final stackFields =
        MediaQuery.sizeOf(context).width < 380 || textScale > 1.3;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Add item' : 'Edit item'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in ItemType.values)
                ChoiceChip(
                  label: Text(type.label),
                  avatar: Icon(iconForType(type), size: 18),
                  selected: _type == type,
                  onSelected: (_) => setState(() {
                    _type = type;
                    _applyTemplate();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'Name (e.g. Gmail, HDFC Bank)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _username,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Username / email / mobile',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: PasswordField(
                  controller: _password,
                  label: _type == ItemType.pin ? 'PIN' : 'Password',
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.casino),
                tooltip: 'Generate strong password',
                onPressed: _generate,
              ),
            ],
          ),
          const SizedBox(height: 8),
          StrengthMeter(password: _password.text),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Website (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _packageName,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'App package for autofill (optional)',
              hintText: 'e.g. com.google.android.gm',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Category',
              border: OutlineInputBorder(),
            ),
            items: categories
                .map((c) => DropdownMenuItem(
                      value: c,
                      child:
                          Text(c, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _category = v ?? 'General'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _totp,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: '2FA secret key (optional)',
              hintText: 'The setup key from the website, not the 6-digit code',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text('Extra fields',
                    softWrap: true,
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              TextButton.icon(
                onPressed: () => setState(() => _fields.add((
                      TextEditingController(),
                      TextEditingController(),
                      false,
                    ))),
                icon: const Icon(Icons.add),
                label: const Text('Add field'),
              ),
            ],
          ),
          for (var i = 0; i < _fields.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: stackFields
                  ? Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _fields[i].$1,
                                decoration: const InputDecoration(
                                  labelText: 'Label',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Remove field',
                              onPressed: () =>
                                  setState(() => _fields.removeAt(i)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _fields[i].$2,
                          obscureText: _fields[i].$3,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: const InputDecoration(
                            labelText: 'Value',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _fields[i].$1,
                            decoration: const InputDecoration(
                              labelText: 'Label',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _fields[i].$2,
                            obscureText: _fields[i].$3,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Value',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Remove field',
                          onPressed: () => setState(() => _fields.removeAt(i)),
                        ),
                      ],
                    ),
            ),
          const SizedBox(height: 4),
          TextField(
            controller: _notes,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Notes',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _save,
            child: const Text('Save', softWrap: true),
          ),
        ],
      ),
    );
  }
}

/// Password generator body, shared by the bottom sheet (inside the
/// editor) and the Generator tab.
class GeneratorBody extends StatefulWidget {
  const GeneratorBody({super.key, this.onUse});

  /// When set (bottom-sheet mode), shows a "Use this" button.
  final ValueChanged<String>? onUse;

  @override
  State<GeneratorBody> createState() => _GeneratorBodyState();
}

class _GeneratorBodyState extends State<GeneratorBody> {
  bool _passphrase = false;
  double _length = 16;
  bool _upper = true;
  bool _digits = true;
  bool _symbols = true;
  String _generated = '';

  @override
  void initState() {
    super.initState();
    _regenerate();
  }

  void _regenerate() {
    _generated = _passphrase
        ? generatePassphrase(words: 4)
        : generatePassword(
            length: _length.round(),
            upper: _upper,
            digits: _digits,
            symbols: _symbols,
          );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              _generated,
              style: const TextStyle(fontSize: 18, fontFamily: 'monospace'),
            ),
          ),
        ),
        const SizedBox(height: 10),
        StrengthMeter(password: _generated),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Passphrase (easy to type)', softWrap: true),
          value: _passphrase,
          onChanged: (v) => setState(() {
            _passphrase = v;
            _regenerate();
          }),
        ),
        if (!_passphrase) ...[
          Row(
            children: [
              const Text('Length'),
              Expanded(
                child: Slider(
                  value: _length,
                  min: 8,
                  max: 40,
                  divisions: 32,
                  label: _length.round().toString(),
                  onChanged: (v) => setState(() {
                    _length = v;
                    _regenerate();
                  }),
                ),
              ),
              Text(_length.round().toString()),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('ABC'),
                selected: _upper,
                onSelected: (v) => setState(() {
                  _upper = v;
                  _regenerate();
                }),
              ),
              FilterChip(
                label: const Text('123'),
                selected: _digits,
                onSelected: (v) => setState(() {
                  _digits = v;
                  _regenerate();
                }),
              ),
              FilterChip(
                label: const Text('#@!'),
                selected: _symbols,
                onSelected: (v) => setState(() {
                  _symbols = v;
                  _regenerate();
                }),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            OutlinedButton.icon(
              onPressed: () => setState(_regenerate),
              icon: const Icon(Icons.refresh),
              label: const Text('New one', softWrap: true),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  copyWithToast(context, 'Generated password', _generated),
              icon: const Icon(Icons.copy),
              label: const Text('Copy', softWrap: true),
            ),
            if (widget.onUse != null)
              FilledButton(
                onPressed: () => widget.onUse!(_generated),
                child: const Text('Use this', softWrap: true),
              ),
          ],
        ),
      ],
    );
  }
}

class GeneratorSheet extends StatelessWidget {
  const GeneratorSheet({super.key});

  @override
  Widget build(BuildContext context) {
    // Scrollable so nothing hides on small screens / large fonts.
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 4, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Password generator',
                softWrap: true, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            GeneratorBody(
              onUse: (value) => Navigator.pop(context, value),
            ),
          ],
        ),
      ),
    );
  }
}

/// Generator tab in the main shell.
class GeneratorScreen extends StatelessWidget {
  const GeneratorScreen({super.key, required this.state, this.onMenu});

  final AppState state;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.menu),
          tooltip: 'Menu',
          onPressed: onMenu,
        ),
        title: const Text('Generator'),
        actions: [
          IconButton(
            icon: const Icon(Icons.lock),
            tooltip: 'Lock now',
            onPressed: state.lock,
          ),
        ],
      ),
      body: ListView(
        padding:
            const EdgeInsets.fromLTRB(16, 12, 16, kLiquidGlassBarClearance),
        children: const [
          Text(
            'Make a strong password here, copy it, and use it '
            'wherever you are signing up. Nothing leaves this phone.',
            softWrap: true,
          ),
          SizedBox(height: 16),
          GeneratorBody(),
        ],
      ),
    );
  }
}

class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key, required this.state, this.onMenu});

  final AppState state;
  final VoidCallback? onMenu;

  Widget _section(
    BuildContext context,
    int index,
    String title,
    String subtitle,
    List<VaultItem> items,
    IconData icon,
    Color color,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Appear(
        index: index,
        child: Card(
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: Icon(icon, color: color),
            title: Text('$title (${items.length})', softWrap: true),
            subtitle: Text(subtitle, softWrap: true),
            children: items.isEmpty
                ? [
                    const ListTile(
                      leading: Icon(Icons.check_circle, color: Colors.green),
                      title: Text('All good here', softWrap: true),
                    ),
                  ]
                : items
                    .map((item) => ListTile(
                          title: Text(item.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(item.subtitle,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  ItemDetailScreen(state: state, item: item),
                            ),
                          ),
                        ))
                    .toList(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = state.activeItems.length;
    final issues = state.weakItems.length +
        state.reusedItems.length +
        state.oldItems.length;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.menu),
          tooltip: 'Menu',
          onPressed: onMenu,
        ),
        title: const Text('Password health'),
        actions: [
          IconButton(
            icon: const Icon(Icons.lock),
            tooltip: 'Lock now',
            onPressed: state.lock,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: kLiquidGlassBarClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: issues == 0
                          ? Colors.green.withValues(alpha: 0.15)
                          : scheme.errorContainer,
                      child: Icon(
                        issues == 0
                            ? Icons.verified_user
                            : Icons.health_and_safety,
                        size: 30,
                        color: issues == 0
                            ? Colors.green.shade700
                            : scheme.onErrorContainer,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            issues == 0
                                ? 'Your vault looks healthy'
                                : '$issues thing(s) to look at',
                            softWrap: true,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Checked on this phone only, across '
                            '$total saved item(s). ChabiBook has no '
                            'internet, so it cannot check if a password '
                            'leaked online.',
                            softWrap: true,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _section(context, 0, 'Weak passwords', 'Easy to guess. Change these.',
              state.weakItems, Icons.warning_amber, Colors.orange),
          _section(
              context,
              1,
              'Reused passwords',
              'Same password in more than one place.',
              state.reusedItems,
              Icons.copy_all,
              Colors.red),
          _section(context, 2, 'Old passwords', 'Not changed in over a year.',
              state.oldItems, Icons.history, Colors.blueGrey),
        ],
      ),
    );
  }
}

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key, required this.state});

  final AppState state;

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  Future<void> _deleteForever(VaultItem item) async {
    final confirm = await _confirmDialog(
      context,
      title: 'Delete forever?',
      body: 'This cannot be undone.',
      confirmLabel: 'Delete forever',
    );
    if (confirm) {
      await widget.state.deleteForever(item);
      if (mounted) {
        setState(() {});
        AppToast.success(context, '"${item.title}" deleted forever.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final scheme = Theme.of(context).colorScheme;
    final trashed = state.trashedItems;
    return Scaffold(
      appBar: AppBar(title: const Text('Trash')),
      body: trashed.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.delete_outline,
                title: 'Trash is empty',
                subtitle:
                    'Deleted items stay here for 30 days, then vanish forever.',
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              itemCount: trashed.length,
              itemBuilder: (context, index) {
                final item = trashed[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Appear(
                    index: index,
                    child: SwipeActionRow(
                      actions: [
                        SwipeAction(
                          icon: Icons.restore,
                          label: 'Restore',
                          background: scheme.primaryContainer,
                          foreground: scheme.onPrimaryContainer,
                          onTap: () async {
                            await state.restoreItem(item);
                            if (mounted && context.mounted) {
                              setState(() {});
                              AppToast.success(
                                  context, '"${item.title}" restored.');
                            }
                          },
                        ),
                        SwipeAction(
                          icon: Icons.delete_forever,
                          label: 'Delete',
                          background: scheme.errorContainer,
                          foreground: scheme.onErrorContainer,
                          onTap: () => _deleteForever(item),
                        ),
                      ],
                      child: Card(
                        child: ListTile(
                          leading: Icon(iconForType(item.type)),
                          title: Text(item.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: const Text(
                            'Deleted items vanish after 30 days',
                            softWrap: true,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.restore),
                                tooltip: 'Restore',
                                onPressed: () async {
                                  await state.restoreItem(item);
                                  if (mounted) setState(() {});
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_forever),
                                tooltip: 'Delete forever',
                                onPressed: () => _deleteForever(item),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Parse Chrome password CSV (name,url,username,password,note).
List<VaultItem> parseChromeCsv(String content) {
  final lines = const LineSplitter().convert(content);
  if (lines.isEmpty) return [];
  final items = <VaultItem>[];
  final now = DateTime.now().millisecondsSinceEpoch;
  for (var i = 1; i < lines.length; i++) {
    final cells = _parseCsvLine(lines[i]);
    if (cells.length < 4) continue;
    final name = cells[0].trim();
    if (name.isEmpty && cells[2].trim().isEmpty) continue;
    items.add(VaultItem(
      id: newId(),
      type: ItemType.login,
      title: name.isEmpty ? cells[1].trim() : name,
      url: cells[1].trim(),
      username: cells[2].trim(),
      password: cells[3],
      notes: cells.length > 4 ? cells[4] : '',
      createdAt: now,
      updatedAt: now,
    ));
  }
  return items;
}

List<String> _parseCsvLine(String line) {
  final cells = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buffer.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      cells.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  cells.add(buffer.toString());
  return cells;
}

// Re-export for settings screen use.
Uint8List encodeUtf8(String s) => Uint8List.fromList(utf8.encode(s));
