package com.shivammaurya.chabibook

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.provider.Settings
import android.view.WindowManager
import android.view.autofill.AutofillManager
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import android.security.keystore.KeyPermanentlyInvalidatedException

/**
 * MethodChannel 'chabibook/native' implementation.
 *
 * Methods (arguments are maps, matching lib/data/native_bridge.dart):
 *  - biometricAvailable() -> Boolean
 *  - biometricWrapKey({vaultKey: Uint8List}) -> Uint8List blob
 *  - biometricUnwrapKey({blob: Uint8List}) -> Uint8List vaultKey
 *  - clipboardCopySensitive({text: String, clearAfterSeconds: Int})
 *  - isAutofillEnabled() -> Boolean
 *  - openAutofillSettings()
 *  - setFlagSecure({enabled: Boolean})   (also accepts a bare Boolean)
 *
 * Errors: PlatformException code 'biometric_error' on cancel/failure,
 * 'key_invalidated' when a new biometric enrollment killed the key.
 */
class NativeChannelHandler(private val activity: FragmentActivity) :
    MethodChannel.MethodCallHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingClear: Runnable? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "biometricAvailable" ->
                result.success(BiometricKeyManager.isAvailable(activity))

            "biometricWrapKey" -> wrapKey(call, result)
            "biometricUnwrapKey" -> unwrapKey(call, result)

            "clipboardCopySensitive" -> {
                val text = call.argument<String>("text") ?: ""
                val seconds = (call.argument<Number>("clearAfterSeconds"))?.toLong() ?: 45L
                copySensitive(text, seconds)
                result.success(null)
            }

            "isAutofillEnabled" -> result.success(isAutofillEnabled())

            "openAutofillSettings" -> {
                openAutofillSettings()
                result.success(null)
            }

            "setFlagSecure" -> {
                val enabled = call.argument<Boolean>("enabled")
                    ?: (call.arguments as? Boolean)
                    ?: true
                setFlagSecure(enabled)
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    private fun wrapKey(call: MethodCall, result: MethodChannel.Result) {
        val vaultKey = call.argument<ByteArray>("vaultKey")
        if (vaultKey == null || vaultKey.isEmpty()) {
            result.error("biometric_error", "Missing vaultKey", null)
            return
        }
        val cipher = try {
            BiometricKeyManager.encryptCipher()
        } catch (e: Exception) {
            result.error("biometric_error", e.message, null)
            return
        }
        BiometricKeyManager.authenticate(
            activity, cipher,
            title = "ChabiBook",
            subtitle = "Confirm fingerprint to enable biometric unlock",
            onSuccess = { authenticated ->
                try {
                    val ciphertext = authenticated.doFinal(vaultKey)
                    val iv = authenticated.iv
                    if (iv == null || iv.size != BiometricKeyManager.IV_BYTES) {
                        result.error("biometric_error", "Unexpected IV", null)
                    } else {
                        result.success(iv + ciphertext)
                    }
                } catch (e: Exception) {
                    result.error("biometric_error", e.message, null)
                }
            },
            onError = { message -> result.error("biometric_error", message, null) }
        )
    }

    private fun unwrapKey(call: MethodCall, result: MethodChannel.Result) {
        val blob = call.argument<ByteArray>("blob")
        if (blob == null || blob.size <= BiometricKeyManager.IV_BYTES + 16) {
            result.error("biometric_error", "Missing or malformed blob", null)
            return
        }
        val iv = blob.copyOfRange(0, BiometricKeyManager.IV_BYTES)
        val ciphertext = blob.copyOfRange(BiometricKeyManager.IV_BYTES, blob.size)
        val cipher = try {
            BiometricKeyManager.decryptCipher(iv)
        } catch (e: KeyPermanentlyInvalidatedException) {
            result.error(
                "key_invalidated",
                "Biometric key invalidated by a new enrollment", null
            )
            return
        } catch (e: Exception) {
            result.error("biometric_error", e.message, null)
            return
        }
        BiometricKeyManager.authenticate(
            activity, cipher,
            title = "ChabiBook",
            subtitle = "Confirm fingerprint to unlock your vault",
            onSuccess = { authenticated ->
                try {
                    result.success(authenticated.doFinal(ciphertext))
                } catch (e: Exception) {
                    result.error("biometric_error", e.message, null)
                }
            },
            onError = { message -> result.error("biometric_error", message, null) }
        )
    }

    /**
     * Copy with the sensitive flag (Android 13+ hides it from the
     * clipboard preview) and auto-clear after [clearAfterSeconds] — but
     * only if the clipboard still holds exactly this value, so we never
     * wipe something the user copied afterwards.
     */
    private fun copySensitive(text: String, clearAfterSeconds: Long) {
        val clipboard =
            activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = ClipData.newPlainText("ChabiBook", text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val extras = PersistableBundle().apply {
                putBoolean(android.content.ClipDescription.EXTRA_IS_SENSITIVE, true)
            }
            clip.description.extras = extras
        }
        clipboard.setPrimaryClip(clip)

        pendingClear?.let { mainHandler.removeCallbacks(it) }
        if (clearAfterSeconds <= 0) return
        val clear = Runnable {
            try {
                val current = clipboard.primaryClip
                val currentText = if (current != null && current.itemCount > 0) {
                    current.getItemAt(0).coerceToText(activity)?.toString()
                } else {
                    null
                }
                if (currentText == text) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        clipboard.clearPrimaryClip()
                    } else {
                        clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
                    }
                }
            } catch (e: Exception) {
                // Clipboard unreadable (background restrictions): leave it.
            }
        }
        pendingClear = clear
        mainHandler.postDelayed(clear, clearAfterSeconds * 1000)
    }

    private fun isAutofillEnabled(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = activity.getSystemService(AutofillManager::class.java)
        return manager?.hasEnabledAutofillServices() == true
    }

    private fun openAutofillSettings() {
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).apply {
                    data = Uri.parse("package:" + activity.packageName)
                }
            } else {
                Intent(Settings.ACTION_SETTINGS)
            }
            activity.startActivity(intent)
        } catch (e: Exception) {
            try {
                activity.startActivity(Intent(Settings.ACTION_SETTINGS))
            } catch (ignored: Exception) {
                // No settings activity available; Dart UI explains manually.
            }
        }
    }

    private fun setFlagSecure(enabled: Boolean) {
        activity.runOnUiThread {
            if (enabled) {
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }
}
