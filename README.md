# ChabiBook

Offline password manager for Android. Your passwords stay encrypted on your
phone — no account, no server, and the app does not even have internet
permission.

## Features

- Master password unlock (Argon2id key derivation)
- Recovery key for forgotten master passwords
- Fingerprint unlock backed by Android Keystore (CryptoObject, not a
  boolean check)
- Logins, PINs, cards, secure notes, bank/UPI templates
- Categories, search, favourites, custom fields, password history, trash
- Strong password and passphrase generator
- Password health: weak, reused and old password warnings (on-device)
- 2FA (TOTP) codes
- Autofill in other apps and websites (banking apps block autofill by
  design; copy from ChabiBook instead)
- Encrypted backup export/restore, Chrome CSV import
- Auto-lock, screenshot blocking, clipboard auto-clear
- KharchaBook-style UI (v1.1.0): animated sidebar, liquid-glass tab
  bar, top-right toasts, swipe actions, speed-dial Add, profile
  name/photo with crop, 6 colour themes and 5 fonts

## Security design

- A random 256-bit Vault Key encrypts every item with AES-256-GCM
  (per-item nonce, AAD binds ciphertext to vault + item).
- The master password derives a key-encryption key via Argon2id
  (32 MiB, 3 iterations) that wraps the Vault Key. Changing the master
  password only re-wraps.
- A 128-bit Recovery Key and an Android-Keystore biometric key each wrap
  the Vault Key separately.
- Titles, usernames, URLs and notes are encrypted too; search happens in
  memory after unlock.
- No `INTERNET` permission in release builds, `allowBackup=false`, and
  cloud/device-transfer backup excluded. The encrypted backup you export
  yourself is the only way data leaves the phone.

If you forget the master password **and** lose the recovery key, the vault
cannot be opened by anyone. That is by design.

## License

Proprietary. Copyright (c) 2026 Shivam Maurya. All Rights Reserved.
See [LICENSE](LICENSE).
