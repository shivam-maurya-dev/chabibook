package com.shivammaurya.chabibook

import android.content.Context
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.URI
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Native access to the vault file that the Dart side owns.
 *
 * Vault file JSON:
 * {"version":1,"vaultId":"...","kdf":{...},"wrappedByPassword":"base64",
 *  "wrappedByRecovery":"base64",
 *  "items":[{"id":"...","updatedAt":123,"deletedAt":null,"blob":"base64"}]}
 *
 * Item blob: base64( nonce12 || AES-256-GCM ciphertext || tag16 ),
 * key = 32-byte Vault Key, AAD = UTF8 "$vaultId|$itemId|1".
 *
 * Dart stores the vault path and the biometric blob via the
 * shared_preferences plugin, which on Android writes to the
 * "FlutterSharedPreferences" file with a "flutter." key prefix. Both the
 * prefixed and plain key forms are checked so this stays correct even if
 * the Dart storage layer changes.
 */
object VaultStore {

    private const val FLUTTER_PREFS = "FlutterSharedPreferences"
    private const val GCM_TAG_BITS = 128
    private const val NONCE_BYTES = 12

    private fun readPref(context: Context, key: String): String? {
        val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        flutterPrefs.getString("flutter.$key", null)?.let { return it }
        flutterPrefs.getString(key, null)?.let { return it }
        val defaultPrefs = context.getSharedPreferences(
            context.packageName + "_preferences", Context.MODE_PRIVATE
        )
        return defaultPrefs.getString(key, null)
    }

    fun vaultPath(context: Context): String? = readPref(context, "vault_path")

    /** Biometric-wrapped vault key blob (iv||ct||tag), or null if not set up. */
    fun biometricBlob(context: Context): ByteArray? {
        val encoded = readPref(context, "biometric_blob") ?: return null
        if (encoded.isEmpty()) return null
        return try {
            Base64.decode(encoded, Base64.DEFAULT)
        } catch (e: IllegalArgumentException) {
            null
        }
    }

    class Vault(val file: File, val root: JSONObject) {
        val vaultId: String get() = root.optString("vaultId")
        val items: JSONArray
            get() = root.optJSONArray("items") ?: JSONArray().also { root.put("items", it) }
    }

    fun readVault(context: Context): Vault? {
        val path = vaultPath(context) ?: return null
        val file = File(path)
        if (!file.isFile) return null
        return try {
            Vault(file, JSONObject(file.readText(Charsets.UTF_8)))
        } catch (e: Exception) {
            null
        }
    }

    /** Decrypt one item entry; returns plaintext item JSON or null. */
    fun decryptItem(vaultId: String, entry: JSONObject, vaultKey: ByteArray): JSONObject? {
        val itemId = entry.optString("id")
        val blobEncoded = entry.optString("blob")
        if (itemId.isEmpty() || blobEncoded.isEmpty()) return null
        return try {
            val blob = Base64.decode(blobEncoded, Base64.DEFAULT)
            if (blob.size <= NONCE_BYTES + 16) return null
            val nonce = blob.copyOfRange(0, NONCE_BYTES)
            val ciphertext = blob.copyOfRange(NONCE_BYTES, blob.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.DECRYPT_MODE,
                SecretKeySpec(vaultKey, "AES"),
                GCMParameterSpec(GCM_TAG_BITS, nonce)
            )
            cipher.updateAAD("$vaultId|$itemId|1".toByteArray(Charsets.UTF_8))
            JSONObject(String(cipher.doFinal(ciphertext), Charsets.UTF_8))
        } catch (e: Exception) {
            null
        }
    }

    /** Encrypt a plaintext item; returns the base64 blob for the vault file. */
    fun encryptItem(vaultId: String, item: JSONObject, vaultKey: ByteArray): String {
        val itemId = item.getString("id")
        val nonce = ByteArray(NONCE_BYTES).also { SecureRandom().nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.ENCRYPT_MODE,
            SecretKeySpec(vaultKey, "AES"),
            GCMParameterSpec(GCM_TAG_BITS, nonce)
        )
        cipher.updateAAD("$vaultId|$itemId|1".toByteArray(Charsets.UTF_8))
        val ciphertext = cipher.doFinal(item.toString().toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(nonce + ciphertext, Base64.NO_WRAP)
    }

    /**
     * Atomic vault write: temp file in the same directory, fsync, rename
     * over the original. A crash mid-write can never corrupt the vault.
     */
    fun writeVaultAtomic(vault: Vault) {
        val dir = vault.file.parentFile
            ?: throw IllegalStateException("Vault file has no parent directory")
        val temp = File(dir, vault.file.name + ".tmp." + android.os.Process.myPid())
        FileOutputStream(temp).use { out ->
            out.write(vault.root.toString().toByteArray(Charsets.UTF_8))
            out.flush()
            out.fd.sync()
        }
        if (!temp.renameTo(vault.file)) {
            temp.delete()
            throw IllegalStateException("Could not replace vault file")
        }
    }

    /** Host of an item URL ("https://www.example.com/x" -> "www.example.com"). */
    fun hostOf(url: String): String? {
        if (url.isBlank()) return null
        val withScheme = if (url.contains("://")) url else "https://$url"
        return try {
            URI(withScheme).host?.lowercase()
        } catch (e: Exception) {
            null
        }
    }
}
