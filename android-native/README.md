# android-native

Native Android sources for ChabiBook. CI generates `android/` with
`flutter create`, then `tool/patch_android.py` copies this folder into
`android/app/src/main/` and patches the manifest/gradle. Edit native
code HERE, never in the generated `android/` folder.

- `kotlin/com/shivammaurya/chabibook/MainActivity.kt` — FlutterFragmentActivity, FLAG_SECURE on.
- `NativeChannelHandler.kt` — MethodChannel `chabibook/native` (biometric wrap/unwrap, sensitive clipboard, autofill settings, FLAG_SECURE toggle).
- `BiometricKeyManager.kt` — Keystore AES-256-GCM key `chabibook_biometric`, auth-per-use BIOMETRIC_STRONG CryptoObject, invalidated by new biometric enrollment, StrongBox with TEE fallback.
- `VaultStore.kt` — reads Dart's vault file + SharedPreferences (`vault_path`, `biometric_blob`), item AES-256-GCM decrypt/encrypt (AAD `vaultId|itemId|1`), atomic vault write.
- `ChabiAutofillService.kt` + `AutofillFieldFinder.kt` + `AutofillUnlockActivity.kt` — native AutofillService: locked dataset → fingerprint unlock → exact package/host matched datasets (user always chooses, never silent fill); SaveInfo save flow appends/updates items atomically. No accessibility service, ever.
- `res/xml/` — autofill service config, data extraction rules + backup rules (everything excluded from cloud backup and device transfer).
