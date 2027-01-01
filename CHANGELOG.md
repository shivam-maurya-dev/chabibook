# Changelog

## 1.1.1

- New professional app icon (teal padlock, chosen by Shivam from 4 options).

## 1.1.0

- New KharchaBook-style UI: animated hamburger sidebar, liquid-glass
  bottom tab bar (Vault, Generator, Health, Settings), top-right
  animated toasts with progress bar instead of bottom SnackBars,
  partial-swipe View/Edit/Delete on item cards, speed-dial Add
  button, animated cards and skeleton loading.
- Profile name and photo (with round crop) on the home header and
  sidebar, changed from Settings. Nothing hardcoded.
- Appearance: light/dark/phone theme, 6 colour themes, 5 fonts.
- Animated lock screen: shield badge with domino tiles that fill
  as you type and shake on a wrong password.
- Text-hide fixes across every screen: long values wrap fully,
  settings choices are wrap-safe chips instead of squeezed
  dropdowns, sheets and dialogs scroll, labels scale instead of
  disappearing on small screens and large font sizes.
- New app icon: gold shield with a key on deep teal, with a proper
  adaptive-icon foreground; splash matches.
- Security core unchanged: Argon2id, recovery key, Keystore
  biometric, per-item AES-256-GCM, no internet permission.

## 1.0.0

- First release: offline encrypted vault (Argon2id + AES-256-GCM),
  master password, recovery key, fingerprint unlock via Android
  Keystore, autofill service, generator, password health, TOTP codes,
  encrypted backup/restore, Chrome CSV import, auto-lock, screenshot
  blocking, clipboard auto-clear. No internet permission.
