import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/vault_crypto.dart';
import '../../data/native_bridge.dart';
import '../../data/vault_item.dart';
import '../state/app_state.dart';
import 'auth_screens.dart';

IconData iconForType(ItemType type) => switch (type) {
      ItemType.login => Icons.key,
      ItemType.pin => Icons.pin,
      ItemType.card => Icons.credit_card,
      ItemType.note => Icons.note,
      ItemType.bank => Icons.account_balance,
    };

Future<void> copyWithToast(BuildContext context, String label, String value) async {
  await NativeBridge.copySensitive(value);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied. It will clear itself soon.')),
    );
  }
}

class VaultHomeScreen extends StatefulWidget {
  const VaultHomeScreen({super.key, required this.state});

  final AppState state;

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
    final categories = {
      ...defaultCategories,
      ...widget.state.activeItems.map((i) => i.category),
    }.toList()
      ..sort();
    return Scaffold(
      appBar: AppBar(
        title: const Text('ChabiBook'),
        actions: [
          IconButton(
            icon: const Icon(Icons.lock),
            tooltip: 'Lock now',
            onPressed: widget.state.lock,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SearchBar(
              hintText: 'Search passwords',
              leading: const Icon(Icons.search),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                FilterChip(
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
          const SizedBox(height: 8),
          Expanded(
            child: _filtered.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'Nothing here yet.\nTap Add to save your first password.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: _filtered.length,
                    itemBuilder: (context, index) {
                      final item = _filtered[index];
                      return ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            item.title.isEmpty
                                ? '?'
                                : item.title[0].toUpperCase(),
                          ),
                        ),
                        title: Text(item.title),
                        subtitle: Text(item.subtitle),
                        trailing: item.favorite
                            ? const Icon(Icons.star, color: Colors.amber)
                            : null,
                        onTap: () {
                          widget.state.touch();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ItemDetailScreen(
                                state: widget.state,
                                item: item,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openEditor(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ItemEditorScreen(state: widget.state),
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

  Widget _row(String label, String value, {bool secret = false}) {
    if (value.isEmpty) return const SizedBox.shrink();
    final hidden = secret && !_showPassword;
    return ListTile(
      title: Text(label, style: Theme.of(context).textTheme.bodySmall),
      subtitle: Text(
        hidden ? '••••••••••' : value,
        style: const TextStyle(fontSize: 17),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (secret)
            IconButton(
              icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          IconButton(
            icon: const Icon(Icons.copy),
            onPressed: () => copyWithToast(context, label, value),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final secondsLeft = 30 - (DateTime.now().second % 30);
    return Scaffold(
      appBar: AppBar(
        title: Text(item.title),
        actions: [
          IconButton(
            icon: Icon(item.favorite ? Icons.star : Icons.star_border,
                color: item.favorite ? Colors.amber : null),
            onPressed: () async {
              item.favorite = !item.favorite;
              await widget.state.updateItem(item);
              setState(() {});
            },
          ),
          IconButton(
            icon: const Icon(Icons.edit),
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
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Move to trash?'),
                  content: const Text(
                      'It stays in trash for 30 days, then is deleted forever.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Move to trash'),
                    ),
                  ],
                ),
              );
              if (confirm == true && context.mounted) {
                await widget.state.trashItem(item);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      body: ListView(
        children: [
          ListTile(
            leading: Icon(iconForType(item.type)),
            title: Text(item.type.label),
            subtitle: Text(item.category),
          ),
          _row('Username', item.username),
          _row(item.type == ItemType.pin ? 'PIN' : 'Password', item.password,
              secret: true),
          if (item.password.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: StrengthMeter(password: item.password),
            ),
          _row('Website', item.url),
          _row('App package', item.packageName),
          for (final field in item.fields)
            _row(field.label, field.value, secret: field.secret),
          if (item.totpSecret.isNotEmpty)
            ListTile(
              title: const Text('2FA code'),
              subtitle: Text(
                _totp ?? '------',
                style: const TextStyle(fontSize: 24, letterSpacing: 3),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${secondsLeft}s'),
                  IconButton(
                    icon: const Icon(Icons.copy),
                    onPressed: _totp == null
                        ? null
                        : () => copyWithToast(context, '2FA code', _totp!),
                  ),
                ],
              ),
            ),
          if (item.notes.isNotEmpty)
            ListTile(
              title: const Text('Notes'),
              subtitle: Text(item.notes),
            ),
          if (item.history.isNotEmpty) ...[
            const Divider(),
            const ListTile(title: Text('Password history')),
            for (final entry in item.history.reversed)
              ListTile(
                title: Text(
                  _showPassword ? entry.password : '••••••••••',
                ),
                subtitle: Text(
                  DateTime.fromMillisecondsSinceEpoch(entry.changedAt)
                      .toLocal()
                      .toString()
                      .split('.')
                      .first,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () =>
                      copyWithToast(context, 'Old password', entry.password),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class ItemEditorScreen extends StatefulWidget {
  const ItemEditorScreen({super.key, required this.state, this.existing});

  final AppState state;
  final VaultItem? existing;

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
    _type = e?.type ?? ItemType.login;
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
      _fields.add((TextEditingController(text: label), TextEditingController(), secret));
    }
  }

  @override
  void dispose() {
    for (final c in [
      _title, _username, _password, _url, _packageName, _notes, _totp,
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
      builder: (_) => const GeneratorSheet(),
    );
    if (generated != null) {
      setState(() => _password.text = generated);
    }
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Give it a name first.')),
      );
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
      if (existing.password.isNotEmpty &&
          existing.password != _password.text) {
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
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final categories = {
      ...defaultCategories,
      ...widget.state.activeItems.map((i) => i.category),
      _category,
    }.toList()
      ..sort();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Add item' : 'Edit item'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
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
            value: _category,
            decoration: const InputDecoration(
              labelText: 'Category',
              border: OutlineInputBorder(),
            ),
            items: categories
                .map((c) => DropdownMenuItem(value: c, child: Text(c)))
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
              child: Row(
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
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
    );
  }
}

class GeneratorSheet extends StatefulWidget {
  const GeneratorSheet({super.key});

  @override
  State<GeneratorSheet> createState() => _GeneratorSheetState();
}

class _GeneratorSheetState extends State<GeneratorSheet> {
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
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Password generator',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                _generated,
                style: const TextStyle(fontSize: 18, fontFamily: 'monospace'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          StrengthMeter(password: _generated),
          SwitchListTile(
            title: const Text('Passphrase (easy to type)'),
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
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(_regenerate),
                icon: const Icon(Icons.refresh),
                label: const Text('New one'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, _generated),
                  child: const Text('Use this'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key, required this.state});

  final AppState state;

  Widget _section(
    BuildContext context,
    String title,
    String subtitle,
    List<VaultItem> items,
    IconData icon,
    Color color,
  ) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: ExpansionTile(
        leading: Icon(icon, color: color),
        title: Text('$title (${items.length})'),
        subtitle: Text(subtitle),
        children: items.isEmpty
            ? [
                const ListTile(
                  leading: Icon(Icons.check_circle, color: Colors.green),
                  title: Text('All good here'),
                ),
              ]
            : items
                .map((item) => ListTile(
                      title: Text(item.title),
                      subtitle: Text(item.subtitle),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Password health')),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Checked on this phone only. ChabiBook has no internet, '
              'so it cannot check if a password leaked online.',
            ),
          ),
          _section(context, 'Weak passwords', 'Easy to guess. Change these.',
              state.weakItems, Icons.warning_amber, Colors.orange),
          _section(
              context,
              'Reused passwords',
              'Same password in more than one place.',
              state.reusedItems,
              Icons.copy_all,
              Colors.red),
          _section(context, 'Old passwords', 'Not changed in over a year.',
              state.oldItems, Icons.history, Colors.blueGrey),
        ],
      ),
    );
  }
}

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final trashed = state.trashedItems;
    return Scaffold(
      appBar: AppBar(title: const Text('Trash')),
      body: trashed.isEmpty
          ? const Center(child: Text('Trash is empty.'))
          : ListView.builder(
              itemCount: trashed.length,
              itemBuilder: (context, index) {
                final item = trashed[index];
                return ListTile(
                  leading: Icon(iconForType(item.type)),
                  title: Text(item.title),
                  subtitle: const Text('Deleted items vanish after 30 days'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.restore),
                        tooltip: 'Restore',
                        onPressed: () => state.restoreItem(item),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_forever),
                        tooltip: 'Delete forever',
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Delete forever?'),
                              content: const Text(
                                  'This cannot be undone.'),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.pop(context, true),
                                  child: const Text('Delete forever'),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await state.deleteForever(item);
                          }
                        },
                      ),
                    ],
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
