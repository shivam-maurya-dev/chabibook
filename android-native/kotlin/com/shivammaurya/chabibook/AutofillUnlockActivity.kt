package com.shivammaurya.chabibook

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.service.autofill.Dataset
import android.service.autofill.FillResponse
import android.view.Gravity
import android.view.WindowManager
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.fragment.app.FragmentActivity
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Unlock gate for autofill. Shows a BiometricPrompt CryptoObject prompt
 * that unwraps the biometric-wrapped vault key (blob from
 * SharedPreferences 'biometric_blob'), then either:
 *  - FILL: decrypts items matching the exact package name / web host and
 *    returns them as datasets for the user to choose (never silent fill),
 *  - SAVE: encrypts the captured login and appends/updates it in the
 *    vault file with an atomic write.
 * If biometric unlock was never set up, it tells the user to open the
 * ChabiBook app first (master password path lives only in the app).
 */
class AutofillUnlockActivity : FragmentActivity() {

    private lateinit var messageView: TextView
    private lateinit var unlockButton: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        buildUi()

        val blob = VaultStore.biometricBlob(this)
        if (blob == null) {
            messageView.text =
                "Biometric unlock is not set up yet.\n\n" +
                "Open the ChabiBook app, unlock with your master password " +
                "and enable biometric unlock. Then autofill will work here."
            unlockButton.text = "Open ChabiBook"
            unlockButton.setOnClickListener { openApp() }
            return
        }
        unlockButton.setOnClickListener { startUnlock(blob) }
        // Show the prompt immediately; the button is the retry path.
        startUnlock(blob)
    }

    private fun buildUi() {
        val padding = (24 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(padding, padding, padding, padding)
            setBackgroundColor(Color.WHITE)
        }
        val title = TextView(this).apply {
            text = "ChabiBook"
            textSize = 24f
            setTextColor(Color.rgb(13, 71, 84))
            gravity = Gravity.CENTER
        }
        messageView = TextView(this).apply {
            text = "Unlock with your fingerprint to continue."
            textSize = 16f
            setTextColor(Color.DKGRAY)
            gravity = Gravity.CENTER
            setPadding(0, padding / 2, 0, padding / 2)
        }
        unlockButton = Button(this).apply { text = "Unlock" }
        val cancelButton = Button(this).apply {
            text = "Cancel"
            setOnClickListener { finish() }
        }
        root.addView(title)
        root.addView(messageView)
        root.addView(unlockButton)
        root.addView(cancelButton)
        setContentView(root)
    }

    private fun openApp() {
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(it)
        }
        finish()
    }

    private fun startUnlock(blob: ByteArray) {
        if (blob.size <= BiometricKeyManager.IV_BYTES + 16) {
            messageView.text =
                "Biometric data is damaged. Open ChabiBook and set up " +
                "biometric unlock again."
            unlockButton.text = "Open ChabiBook"
            unlockButton.setOnClickListener { openApp() }
            return
        }
        val iv = blob.copyOfRange(0, BiometricKeyManager.IV_BYTES)
        val ciphertext = blob.copyOfRange(BiometricKeyManager.IV_BYTES, blob.size)
        val cipher = try {
            BiometricKeyManager.decryptCipher(iv)
        } catch (e: KeyPermanentlyInvalidatedException) {
            messageView.text =
                "A new fingerprint was added on this phone, so biometric " +
                "unlock was switched off for safety.\n\nOpen ChabiBook, " +
                "unlock with your master password and enable biometric " +
                "unlock again."
            unlockButton.text = "Open ChabiBook"
            unlockButton.setOnClickListener { openApp() }
            return
        } catch (e: Exception) {
            messageView.text = "Could not start biometric unlock: ${e.message}"
            return
        }
        BiometricKeyManager.authenticate(
            this, cipher,
            title = "ChabiBook",
            subtitle = "Confirm fingerprint to unlock your vault",
            onSuccess = { authenticated ->
                val vaultKey = try {
                    authenticated.doFinal(ciphertext)
                } catch (e: Exception) {
                    messageView.text = "Unlock failed. Please try again."
                    null
                }
                if (vaultKey != null) {
                    try {
                        when (intent.getStringExtra(AutofillExtras.MODE)) {
                            AutofillExtras.MODE_SAVE -> doSave(vaultKey)
                            else -> doFill(vaultKey)
                        }
                    } finally {
                        vaultKey.fill(0)
                    }
                }
            },
            onError = { message ->
                // User cancelled or prompt error: stay on screen so they
                // can retry or cancel; never fill anything.
                messageView.text = message
            }
        )
    }

    // ---------------------------------------------------------------- fill

    private fun doFill(vaultKey: ByteArray) {
        val targetPackage = intent.getStringExtra(AutofillExtras.TARGET_PACKAGE)
        val webDomain = intent.getStringExtra(AutofillExtras.WEB_DOMAIN)?.lowercase()
        val usernameId = intent.getParcelableExtra<AutofillId>(AutofillExtras.USERNAME_ID)
        val passwordId = intent.getParcelableExtra<AutofillId>(AutofillExtras.PASSWORD_ID)

        val vault = VaultStore.readVault(this)
        if (vault == null) {
            Toast.makeText(
                this, "ChabiBook vault not found. Open the app first.",
                Toast.LENGTH_LONG
            ).show()
            finish()
            return
        }

        val matches = mutableListOf<JSONObject>()
        val items = vault.items
        for (i in 0 until items.length()) {
            val entry = items.optJSONObject(i) ?: continue
            if (!entry.isNull("deletedAt")) continue
            val item = VaultStore.decryptItem(vault.vaultId, entry, vaultKey)
                ?: continue
            if (!item.isNull("deletedAt")) continue
            if (item.optString("type", "login") != "login") continue
            val itemPackage = item.optString("packageName")
            val itemHost = VaultStore.hostOf(item.optString("url"))
            val packageMatch = !targetPackage.isNullOrEmpty() &&
                itemPackage.isNotEmpty() && itemPackage == targetPackage
            val hostMatch = !webDomain.isNullOrEmpty() &&
                itemHost != null && itemHost == webDomain
            if (packageMatch || hostMatch) matches.add(item)
        }

        val responseBuilder = FillResponse.Builder()
        ChabiAutofillService.buildSaveInfo(usernameId, passwordId)?.let {
            responseBuilder.setSaveInfo(it)
        }

        if (matches.isEmpty()) {
            Toast.makeText(
                this, "No matching login in ChabiBook for this app/site.",
                Toast.LENGTH_LONG
            ).show()
            // Still return the SaveInfo so the login can be saved after
            // the user types it and signs in.
            val result = Intent().putExtra(
                AutofillManager.EXTRA_AUTHENTICATION_RESULT,
                responseBuilder.build()
            )
            setResult(RESULT_OK, result)
            finish()
            return
        }

        for (item in matches) {
            val presentation = android.widget.RemoteViews(
                packageName, R.layout.autofill_dataset
            ).apply {
                setTextViewText(
                    R.id.autofill_title,
                    item.optString("title").ifEmpty { "ChabiBook login" }
                )
                setTextViewText(R.id.autofill_subtitle, item.optString("username"))
            }
            val datasetBuilder = Dataset.Builder(presentation)
            usernameId?.let {
                datasetBuilder.setValue(
                    it, AutofillValue.forText(item.optString("username")), presentation
                )
            }
            passwordId?.let {
                datasetBuilder.setValue(
                    it, AutofillValue.forText(item.optString("password")), presentation
                )
            }
            responseBuilder.addDataset(datasetBuilder.build())
        }

        val result = Intent().putExtra(
            AutofillManager.EXTRA_AUTHENTICATION_RESULT,
            responseBuilder.build()
        )
        setResult(RESULT_OK, result)
        finish()
    }

    // ---------------------------------------------------------------- save

    private fun doSave(vaultKey: ByteArray) {
        val targetPackage = intent.getStringExtra(AutofillExtras.TARGET_PACKAGE) ?: ""
        val webDomain = intent.getStringExtra(AutofillExtras.WEB_DOMAIN)?.lowercase()
        val username = intent.getStringExtra(AutofillExtras.SAVE_USERNAME) ?: ""
        val password = intent.getStringExtra(AutofillExtras.SAVE_PASSWORD) ?: ""
        if (password.isEmpty()) {
            finish()
            return
        }
        val vault = VaultStore.readVault(this)
        if (vault == null) {
            Toast.makeText(
                this, "ChabiBook vault not found. Open the app first.",
                Toast.LENGTH_LONG
            ).show()
            finish()
            return
        }

        val now = System.currentTimeMillis()
        val items = vault.items
        var updated = false

        // Same app/site + same username -> update password, keep history.
        for (i in 0 until items.length()) {
            val entry = items.optJSONObject(i) ?: continue
            if (!entry.isNull("deletedAt")) continue
            val item = VaultStore.decryptItem(vault.vaultId, entry, vaultKey)
                ?: continue
            if (!item.isNull("deletedAt")) continue
            if (item.optString("type", "login") != "login") continue
            val sameTarget =
                (targetPackage.isNotEmpty() &&
                    item.optString("packageName") == targetPackage) ||
                    (!webDomain.isNullOrEmpty() &&
                        VaultStore.hostOf(item.optString("url")) == webDomain)
            if (!sameTarget) continue
            if (item.optString("username") != username) continue

            if (item.optString("password") != password) {
                val history = item.optJSONArray("history") ?: JSONArray()
                history.put(
                    JSONObject()
                        .put("password", item.optString("password"))
                        .put("changedAt", now)
                )
                item.put("history", history)
                item.put("password", password)
            }
            item.put("updatedAt", now)
            entry.put("updatedAt", now)
            entry.put("blob", VaultStore.encryptItem(vault.vaultId, item, vaultKey))
            items.put(i, entry)
            updated = true
            break
        }

        if (!updated) {
            val title = when {
                !webDomain.isNullOrEmpty() -> webDomain
                targetPackage.isNotEmpty() -> appLabel(targetPackage)
                else -> "Login"
            }
            val item = JSONObject()
                .put("id", UUID.randomUUID().toString())
                .put("type", "login")
                .put("title", title)
                .put("username", username)
                .put("password", password)
                .put("url", if (webDomain.isNullOrEmpty()) "" else "https://$webDomain")
                .put("packageName", if (webDomain.isNullOrEmpty()) targetPackage else "")
                .put("notes", "")
                .put("category", "General")
                .put("favorite", false)
                .put("fields", JSONArray())
                .put("totpSecret", "")
                .put("createdAt", now)
                .put("updatedAt", now)
                .put("deletedAt", JSONObject.NULL)
                .put("history", JSONArray())
            val entry = JSONObject()
                .put("id", item.getString("id"))
                .put("updatedAt", now)
                .put("deletedAt", JSONObject.NULL)
                .put("blob", VaultStore.encryptItem(vault.vaultId, item, vaultKey))
            items.put(entry)
        }

        try {
            VaultStore.writeVaultAtomic(vault)
            Toast.makeText(
                this,
                if (updated) "Login updated in ChabiBook" else "Login saved in ChabiBook",
                Toast.LENGTH_SHORT
            ).show()
        } catch (e: Exception) {
            Toast.makeText(
                this, "Could not save login: ${e.message}", Toast.LENGTH_LONG
            ).show()
        }
        finish()
    }

    private fun appLabel(targetPackage: String): String {
        return try {
            val info = packageManager.getApplicationInfo(targetPackage, 0)
            packageManager.getApplicationLabel(info).toString()
        } catch (e: Exception) {
            targetPackage
        }
    }
}
