import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// ChabiBook vault cryptography.
///
/// Design (see research report 2026-12-31):
/// - Random 256-bit Vault Key encrypts every item.
/// - Master password -> Argon2id -> KEK -> wraps Vault Key.
/// - 128-bit Recovery Key -> HKDF -> wraps Vault Key separately.
/// - Android Keystore biometric key wraps Vault Key a third time (native).
/// - Per-item AES-256-GCM, AAD binds ciphertext to vault + item + version.
/// - Blob format everywhere: base64(nonce12 || ciphertext || tag16),
///   identical in Dart and Kotlin so native autofill can decrypt.
class KdfParams {
  const KdfParams({
    this.memoryKb = 32 * 1024,
    this.iterations = 3,
    this.parallelism = 1,
  });

  final int memoryKb;
  final int iterations;
  final int parallelism;

  Map<String, dynamic> toJson() => {
        'algorithm': 'argon2id',
        'memoryKb': memoryKb,
        'iterations': iterations,
        'parallelism': parallelism,
      };

  factory KdfParams.fromJson(Map<String, dynamic> json) => KdfParams(
        memoryKb: json['memoryKb'] as int? ?? 32 * 1024,
        iterations: json['iterations'] as int? ?? 3,
        parallelism: json['parallelism'] as int? ?? 1,
      );
}

final _random = Random.secure();

Uint8List secureRandomBytes(int length) =>
    Uint8List.fromList(List.generate(length, (_) => _random.nextInt(256)));

String newId() {
  final b = secureRandomBytes(16);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String hex(int start, int end) => b
      .sublist(start, end)
      .map((e) => e.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

final _aesGcm = AesGcm.with256bits();

/// Encrypt [plaintext] under [key]; returns base64(nonce||ct||tag).
Future<String> encryptBlob(
  List<int> plaintext,
  List<int> key, {
  required List<int> aad,
}) async {
  final nonce = secureRandomBytes(12);
  final box = await _aesGcm.encrypt(
    plaintext,
    secretKey: SecretKey(key),
    nonce: nonce,
    aad: aad,
  );
  final out = Uint8List(12 + box.cipherText.length + box.mac.bytes.length)
    ..setAll(0, nonce)
    ..setAll(12, box.cipherText)
    ..setAll(12 + box.cipherText.length, box.mac.bytes);
  return base64Encode(out);
}

/// Decrypt a blob made by [encryptBlob]. Throws [SecretBoxAuthenticationError]
/// on wrong key or tampered data — that failure IS the password check.
Future<Uint8List> decryptBlob(
  String blob,
  List<int> key, {
  required List<int> aad,
}) async {
  final raw = base64Decode(blob);
  if (raw.length < 12 + 16) {
    throw const FormatException('Blob too short');
  }
  final nonce = raw.sublist(0, 12);
  final mac = raw.sublist(raw.length - 16);
  final cipherText = raw.sublist(12, raw.length - 16);
  final clear = await _aesGcm.decrypt(
    SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
    secretKey: SecretKey(key),
    aad: aad,
  );
  return Uint8List.fromList(clear);
}

List<int> aadFor(String vaultId, String itemId) =>
    utf8.encode('$vaultId|$itemId|1');

/// Master password -> KEK via Argon2id. Password is NFKC-normalised by the
/// caller policy: we use raw UTF-8 of the trimmed-unchanged input so Hindi /
/// emoji passwords behave identically after restore.
Future<Uint8List> deriveKek(
  String masterPassword,
  List<int> salt,
  KdfParams params,
) async {
  final argon = Argon2id(
    parallelism: params.parallelism,
    memory: params.memoryKb,
    iterations: params.iterations,
    hashLength: 32,
  );
  final key = await argon.deriveKey(
    secretKey: SecretKey(utf8.encode(masterPassword)),
    nonce: salt,
  );
  return Uint8List.fromList(await key.extractBytes());
}

Future<Uint8List> hkdfKey(List<int> input, String info, List<int> salt) async {
  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final key = await hkdf.deriveKey(
    secretKey: SecretKey(input),
    nonce: salt,
    info: utf8.encode(info),
  );
  return Uint8List.fromList(await key.extractBytes());
}

// ---------------------------------------------------------------------------
// Recovery Key: 128-bit, shown as grouped base32 (RFC 4648, no padding).
// ---------------------------------------------------------------------------

const _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

String encodeRecoveryKey(List<int> bytes) {
  var bits = 0;
  var value = 0;
  final out = StringBuffer();
  for (final byte in bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      out.write(_base32Alphabet[(value >> (bits - 5)) & 31]);
      bits -= 5;
    }
  }
  if (bits > 0) {
    out.write(_base32Alphabet[(value << (5 - bits)) & 31]);
  }
  final raw = out.toString();
  final groups = <String>[];
  for (var i = 0; i < raw.length; i += 4) {
    groups.add(raw.substring(i, min(i + 4, raw.length)));
  }
  return groups.join('-');
}

Uint8List? decodeRecoveryKey(String input) {
  final clean = input.toUpperCase().replaceAll(RegExp(r'[^A-Z2-7]'), '');
  if (clean.length != 26) return null; // 128 bits -> 26 base32 chars
  var bits = 0;
  var value = 0;
  final out = <int>[];
  for (final ch in clean.split('')) {
    final idx = _base32Alphabet.indexOf(ch);
    if (idx < 0) return null;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      out.add((value >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  if (out.length != 16) return null;
  return Uint8List.fromList(out);
}

// ---------------------------------------------------------------------------
// Password strength (local scoring, zxcvbn-style heuristics) + blocklist.
// ---------------------------------------------------------------------------

const commonPasswords = <String>{
  'password', 'password1', 'password123', '123456', '12345678', '123456789',
  '12345', '123123', '111111', 'qwerty', 'abc123', 'iloveyou', 'admin',
  'welcome', 'monkey', 'dragon', 'football', 'sunshine', 'master', 'shadow',
  'superman', 'trustno1', 'india123', 'india@123', 'shivam', 'krishna',
  'ganesh', 'mahadev', 'jaiho', 'bharat', 'delhi123', 'mumbai123',
  'password@123', 'pass@123', 'admin@123', 'user@123', 'test@123',
  'welcome123', 'hello123', 'love123', 'secret', 'letmein', 'changeme',
  'qwerty123', 'zxcvbnm', 'asdfghjkl', '1q2w3e4r', 'p@ssw0rd', 'passw0rd',
};

/// Returns 0 (very weak) .. 4 (very strong).
int passwordStrengthScore(String password) {
  if (password.isEmpty) return 0;
  final lower = password.toLowerCase();
  if (commonPasswords.contains(lower)) return 0;
  var pool = 0;
  if (RegExp(r'[a-z]').hasMatch(password)) pool += 26;
  if (RegExp(r'[A-Z]').hasMatch(password)) pool += 26;
  if (RegExp(r'[0-9]').hasMatch(password)) pool += 10;
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) pool += 33;
  if (pool == 0) pool = 26;
  var entropy = password.length * (log(pool) / ln2);
  // Penalties: repeats, sequences, single repeated char.
  if (RegExp(r'(.)\1{2,}').hasMatch(password)) entropy -= 12;
  if (RegExp(r'(012|123|234|345|456|567|678|789|abc|bcd|cde|qwe|wer|asd|zxc)',
          caseSensitive: false)
      .hasMatch(password)) {
    entropy -= 10;
  }
  if (RegExp(r'^(.)\1+$').hasMatch(password)) entropy = 4;
  if (entropy < 28) return 0;
  if (entropy < 40) return 1;
  if (entropy < 60) return 2;
  if (entropy < 80) return 3;
  return 4;
}

String strengthLabel(int score) => switch (score) {
      0 => 'Very weak',
      1 => 'Weak',
      2 => 'Okay',
      3 => 'Strong',
      _ => 'Very strong',
    };

// ---------------------------------------------------------------------------
// Generator (CSPRNG only).
// ---------------------------------------------------------------------------

String generatePassword({
  int length = 16,
  bool lower = true,
  bool upper = true,
  bool digits = true,
  bool symbols = true,
  bool avoidAmbiguous = true,
}) {
  var sets = <String>[
    if (lower) 'abcdefghjkmnpqrstuvwxyz',
    if (upper) 'ABCDEFGHJKMNPQRSTUVWXYZ',
    if (digits) '23456789',
    if (symbols) '!@#\$%^&*()-_=+[]{};:,.?',
  ];
  if (!avoidAmbiguous) {
    sets = <String>[
      if (lower) 'abcdefghijklmnopqrstuvwxyz',
      if (upper) 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
      if (digits) '0123456789',
      if (symbols) '!@#\$%^&*()-_=+[]{};:,.?',
    ];
  }
  if (sets.isEmpty) sets = ['abcdefghjkmnpqrstuvwxyz'];
  final all = sets.join();
  final chars = <String>[];
  // Guarantee one char from each selected set.
  for (final set in sets) {
    chars.add(set[_random.nextInt(set.length)]);
  }
  while (chars.length < length) {
    chars.add(all[_random.nextInt(all.length)]);
  }
  chars.shuffle(_random);
  return chars.take(length).join();
}

const _passphraseWords = <String>[
  'river', 'tiger', 'mango', 'cloud', 'stone', 'lamp', 'bridge', 'garden',
  'silver', 'ocean', 'forest', 'window', 'market', 'temple', 'village',
  'morning', 'evening', 'winter', 'summer', 'monsoon', 'peacock', 'lotus',
  'banyan', 'marble', 'copper', 'velvet', 'harbor', 'meadow', 'candle',
  'mirror', 'pocket', 'saddle', 'basket', 'needle', 'button', 'ladder',
  'ribbon', 'walnut', 'almond', 'ginger', 'turmeric', 'saffron', 'cardamom',
  'jasmine', 'marigold', 'hibiscus', 'neem', 'peepal', 'sandal', 'ivory',
  'amber', 'coral', 'pearl', 'ruby', 'topaz', 'quartz', 'granite', 'basalt',
  'falcon', 'sparrow', 'heron', 'cobra', 'buffalo', 'camel', 'donkey',
  'goat', 'sheep', 'horse', 'elephant', 'monkey', 'deer', 'rabbit', 'turtle',
];

String generatePassphrase({int words = 4, String separator = '-'}) {
  final picked = List.generate(
    words,
    (_) => _passphraseWords[_random.nextInt(_passphraseWords.length)],
  );
  final number = _random.nextInt(90) + 10;
  return '${picked.join(separator)}$separator$number';
}

// ---------------------------------------------------------------------------
// TOTP (RFC 6238, HMAC-SHA1 default).
// ---------------------------------------------------------------------------

Uint8List? decodeBase32Secret(String input) {
  final clean = input.toUpperCase().replaceAll(RegExp(r'[^A-Z2-7]'), '');
  if (clean.isEmpty) return null;
  var bits = 0;
  var value = 0;
  final out = <int>[];
  for (final ch in clean.split('')) {
    final idx = _base32Alphabet.indexOf(ch);
    if (idx < 0) return null;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      out.add((value >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return out.isEmpty ? null : Uint8List.fromList(out);
}

Future<String?> totpCode(
  String secretBase32, {
  int digits = 6,
  int periodSeconds = 30,
  DateTime? at,
}) async {
  final secret = decodeBase32Secret(secretBase32);
  if (secret == null) return null;
  final counter =
      ((at ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000) ~/ periodSeconds;
  final counterBytes = ByteData(8)..setUint64(0, counter);
  final hmac = Hmac.sha1();
  final mac = await hmac.calculateMac(
    counterBytes.buffer.asUint8List(),
    secretKey: SecretKey(secret),
  );
  final hash = mac.bytes;
  final offset = hash[hash.length - 1] & 0x0f;
  final binary = ((hash[offset] & 0x7f) << 24) |
      ((hash[offset + 1] & 0xff) << 16) |
      ((hash[offset + 2] & 0xff) << 8) |
      (hash[offset + 3] & 0xff);
  final code = binary % pow(10, digits).toInt();
  return code.toString().padLeft(digits, '0');
}
