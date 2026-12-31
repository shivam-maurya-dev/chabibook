import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bridge to native Kotlin: biometric CryptoObject wrap/unwrap, sensitive
/// clipboard, autofill settings. No boolean-only biometric gate anywhere.
class NativeBridge {
  static const _channel = MethodChannel('chabibook/native');

  static Future<bool> biometricAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('biometricAvailable') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Wrap the vault key with the Keystore biometric key (prompt shown).
  /// Returns blob bytes, or null if the user cancelled / it failed.
  static Future<Uint8List?> biometricWrapKey(Uint8List vaultKey) async {
    try {
      return await _channel.invokeMethod<Uint8List>(
        'biometricWrapKey',
        {'vaultKey': vaultKey},
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Unwrap with biometric prompt. Throws [BiometricKeyInvalidated] when a
  /// new fingerprint was enrolled and the Keystore key died.
  static Future<Uint8List?> biometricUnwrapKey(Uint8List blob) async {
    try {
      return await _channel.invokeMethod<Uint8List>(
        'biometricUnwrapKey',
        {'blob': blob},
      );
    } on PlatformException catch (e) {
      if (e.code == 'key_invalidated') throw const BiometricKeyInvalidated();
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<void> copySensitive(String text, {int clearAfterSeconds = 45}) async {
    try {
      await _channel.invokeMethod('clipboardCopySensitive', {
        'text': text,
        'clearAfterSeconds': clearAfterSeconds,
      });
    } on PlatformException {
      await Clipboard.setData(ClipboardData(text: text));
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  static Future<bool> isAutofillEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('isAutofillEnabled') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> openAutofillSettings() async {
    try {
      await _channel.invokeMethod('openAutofillSettings');
    } on PlatformException {
      // Nothing sensible to do; the setup screen explains manual steps.
    } on MissingPluginException {
      // Same as above.
    }
  }

  // Biometric blob lives in SharedPreferences (base64). It is useless
  // without the hardware Keystore key + a live fingerprint, and the
  // native autofill service reads the same key.
  static Future<void> saveBiometricBlob(Uint8List? blob) async {
    final prefs = await SharedPreferences.getInstance();
    if (blob == null) {
      await prefs.remove('biometric_blob');
    } else {
      await prefs.setString('biometric_blob', _b64(blob));
    }
  }

  static Future<Uint8List?> loadBiometricBlob() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString('biometric_blob');
    if (value == null || value.isEmpty) return null;
    return _unb64(value);
  }

  static String _b64(Uint8List bytes) => base64Encode(bytes);

  static Uint8List _unb64(String value) => base64Decode(value);
}

class BiometricKeyInvalidated implements Exception {
  const BiometricKeyInvalidated();
}
