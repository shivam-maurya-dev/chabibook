package com.shivammaurya.chabibook

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Hardware-backed AES-256-GCM key in the Android Keystore, usable only
 * after a fresh BIOMETRIC_STRONG authentication (auth-per-use, via
 * BiometricPrompt CryptoObject). There is no boolean-only gate: without
 * the fingerprint the key literally cannot encrypt/decrypt.
 *
 * Blob format produced/consumed here: iv(12) || ciphertext || tag(16).
 * The key is invalidated when a new biometric is enrolled
 * (setInvalidatedByBiometricEnrollment), so a stolen blob + newly added
 * fingerprint cannot unwrap the vault key.
 */
object BiometricKeyManager {

    private const val ALIAS = "chabibook_biometric"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val GCM_TAG_BITS = 128
    const val IV_BYTES = 12

    /** True only when BIOMETRIC_STRONG hardware exists AND is enrolled. */
    fun isAvailable(context: Context): Boolean {
        return BiometricManager.from(context)
            .canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS
    }

    private fun loadKey(): SecretKey? {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        return (keyStore.getEntry(ALIAS, null) as? KeyStore.SecretKeyEntry)?.secretKey
    }

    private fun deleteKey() {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (keyStore.containsAlias(ALIAS)) keyStore.deleteEntry(ALIAS)
    }

    private fun generateKey(strongBox: Boolean): SecretKey {
        val builder = KeyGenParameterSpec.Builder(
            ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Auth-per-use, BIOMETRIC_STRONG only (no device PIN fallback:
            // the vault key must never unwrap with just the phone PIN).
            builder.setUserAuthenticationParameters(
                0, KeyProperties.AUTH_BIOMETRIC_STRONG
            )
        } else {
            // Pre-API 30: -1 = authenticate for every single use.
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationValidityDurationSeconds(-1)
        }
        if (strongBox && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            builder.setIsStrongBoxBacked(true)
        }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore"
        )
        generator.init(builder.build())
        return generator.generateKey()
    }

    private fun getOrCreateKey(): SecretKey {
        loadKey()?.let { return it }
        return try {
            generateKey(strongBox = true)
        } catch (e: StrongBoxUnavailableException) {
            // No StrongBox secure element on this phone: TEE key instead.
            generateKey(strongBox = false)
        }
    }

    /**
     * Cipher ready for BiometricPrompt CryptoObject encryption.
     * If the old key was invalidated by a new biometric enrollment it is
     * replaced (wrapping is a fresh setup, so this is safe) and retried.
     */
    fun encryptCipher(): Cipher {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        try {
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        } catch (e: KeyPermanentlyInvalidatedException) {
            deleteKey()
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        }
        return cipher
    }

    /**
     * Cipher ready for BiometricPrompt CryptoObject decryption.
     * @throws KeyPermanentlyInvalidatedException when a new biometric was
     * enrolled after wrapping; caller maps this to 'key_invalidated'.
     */
    fun decryptCipher(iv: ByteArray): Cipher {
        val key = loadKey() ?: throw KeyPermanentlyInvalidatedException()
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
        return cipher
    }

    /**
     * Show the system biometric prompt bound to [cipher]. On success the
     * authenticated cipher is handed back; the caller must use THAT cipher
     * for doFinal (the key will not work through any other instance).
     */
    fun authenticate(
        activity: FragmentActivity,
        cipher: Cipher,
        title: String,
        subtitle: String,
        onSuccess: (Cipher) -> Unit,
        onError: (String) -> Unit
    ) {
        val executor = ContextCompat.getMainExecutor(activity)
        val prompt = BiometricPrompt(
            activity, executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(
                    result: BiometricPrompt.AuthenticationResult
                ) {
                    val authenticated = result.cryptoObject?.cipher
                    if (authenticated == null) {
                        onError("Biometric prompt returned no cipher")
                    } else {
                        onSuccess(authenticated)
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    // Covers user cancel, negative button, lockout, no hardware.
                    onError(errString.toString())
                }

                override fun onAuthenticationFailed() {
                    // Single bad read; prompt stays open, nothing to do.
                }
            }
        )
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .setNegativeButtonText("Cancel")
            .setConfirmationRequired(false)
            .build()
        prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }
}
