enum ItemType { login, pin, card, note, bank }

extension ItemTypeLabel on ItemType {
  String get label => switch (this) {
        ItemType.login => 'Login',
        ItemType.pin => 'PIN',
        ItemType.card => 'Card',
        ItemType.note => 'Secure note',
        ItemType.bank => 'Bank / UPI',
      };
}

class CustomField {
  CustomField({required this.label, required this.value, this.secret = false});

  String label;
  String value;
  bool secret;

  Map<String, dynamic> toJson() =>
      {'label': label, 'value': value, 'secret': secret};

  factory CustomField.fromJson(Map<String, dynamic> json) => CustomField(
        label: json['label'] as String? ?? '',
        value: json['value'] as String? ?? '',
        secret: json['secret'] as bool? ?? false,
      );
}

class PasswordHistoryEntry {
  PasswordHistoryEntry({required this.password, required this.changedAt});

  final String password;
  final int changedAt;

  Map<String, dynamic> toJson() =>
      {'password': password, 'changedAt': changedAt};

  factory PasswordHistoryEntry.fromJson(Map<String, dynamic> json) =>
      PasswordHistoryEntry(
        password: json['password'] as String? ?? '',
        changedAt: json['changedAt'] as int? ?? 0,
      );
}

/// One vault item. The whole JSON of this object is AES-256-GCM encrypted;
/// nothing here is stored in plaintext.
class VaultItem {
  VaultItem({
    required this.id,
    required this.type,
    required this.title,
    this.username = '',
    this.password = '',
    this.url = '',
    this.packageName = '',
    this.notes = '',
    this.category = 'General',
    this.favorite = false,
    List<CustomField>? fields,
    this.totpSecret = '',
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    List<PasswordHistoryEntry>? history,
  })  : fields = fields ?? [],
        history = history ?? [];

  final String id;
  ItemType type;
  String title;
  String username;
  String password;
  String url;
  String packageName;
  String notes;
  String category;
  bool favorite;
  List<CustomField> fields;
  String totpSecret;
  final int createdAt;
  int updatedAt;
  int? deletedAt;
  List<PasswordHistoryEntry> history;

  bool get isDeleted => deletedAt != null;

  String get subtitle {
    if (username.isNotEmpty) return username;
    if (url.isNotEmpty) return url;
    return type.label;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'username': username,
        'password': password,
        'url': url,
        'packageName': packageName,
        'notes': notes,
        'category': category,
        'favorite': favorite,
        'fields': fields.map((f) => f.toJson()).toList(),
        'totpSecret': totpSecret,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'deletedAt': deletedAt,
        'history': history.map((h) => h.toJson()).toList(),
      };

  factory VaultItem.fromJson(Map<String, dynamic> json) => VaultItem(
        id: json['id'] as String,
        type: ItemType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => ItemType.login,
        ),
        title: json['title'] as String? ?? '',
        username: json['username'] as String? ?? '',
        password: json['password'] as String? ?? '',
        url: json['url'] as String? ?? '',
        packageName: json['packageName'] as String? ?? '',
        notes: json['notes'] as String? ?? '',
        category: json['category'] as String? ?? 'General',
        favorite: json['favorite'] as bool? ?? false,
        fields: (json['fields'] as List<dynamic>? ?? [])
            .map((e) => CustomField.fromJson(e as Map<String, dynamic>))
            .toList(),
        totpSecret: json['totpSecret'] as String? ?? '',
        createdAt: json['createdAt'] as int? ?? 0,
        updatedAt: json['updatedAt'] as int? ?? 0,
        deletedAt: json['deletedAt'] as int?,
        history: (json['history'] as List<dynamic>? ?? [])
            .map((e) =>
                PasswordHistoryEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

const defaultCategories = <String>[
  'General',
  'Banking',
  'Social',
  'Email',
  'Shopping',
  'Work',
  'Government',
  'Entertainment',
];
