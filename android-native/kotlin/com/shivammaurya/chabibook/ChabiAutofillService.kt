package com.shivammaurya.chabibook

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import android.widget.RemoteViews

/** Intent extra keys shared between the service and the unlock activity. */
object AutofillExtras {
    const val MODE = "chabibook.mode"
    const val MODE_FILL = "fill"
    const val MODE_SAVE = "save"
    const val TARGET_PACKAGE = "chabibook.targetPackage"
    const val WEB_DOMAIN = "chabibook.webDomain"
    const val USERNAME_ID = "chabibook.usernameId"
    const val PASSWORD_ID = "chabibook.passwordId"
    const val SAVE_USERNAME = "chabibook.saveUsername"
    const val SAVE_PASSWORD = "chabibook.savePassword"
}

/**
 * Native Android AutofillService (API 26+). The vault is always locked
 * here: the fill response contains a single "locked" dataset whose
 * authentication intent opens AutofillUnlockActivity. Only after a
 * biometric unwrap are matching items decrypted and offered as datasets.
 * Nothing is ever filled silently — the user always picks a dataset.
 */
class ChabiAutofillService : AutofillService() {

    override fun onFillRequest(
        request: FillRequest,
        cancellationSignal: CancellationSignal,
        callback: FillCallback
    ) {
        val structure = request.fillContexts.lastOrNull()?.structure
        if (structure == null) {
            callback.onSuccess(null)
            return
        }
        val targetPackage = structure.activityComponent?.packageName
        if (targetPackage == null || targetPackage == packageName) {
            callback.onSuccess(null)
            return
        }
        val fields = AutofillFieldFinder.find(structure)
        if (!fields.hasAnyField) {
            callback.onSuccess(null)
            return
        }

        val presentation = RemoteViews(packageName, R.layout.autofill_dataset).apply {
            setTextViewText(R.id.autofill_title, "ChabiBook")
            setTextViewText(R.id.autofill_subtitle, "Tap to unlock and fill")
        }

        val authIntent = Intent(this, AutofillUnlockActivity::class.java).apply {
            putExtra(AutofillExtras.MODE, AutofillExtras.MODE_FILL)
            putExtra(AutofillExtras.TARGET_PACKAGE, targetPackage)
            putExtra(AutofillExtras.WEB_DOMAIN, fields.webDomain)
            putExtra(AutofillExtras.USERNAME_ID, fields.usernameId)
            putExtra(AutofillExtras.PASSWORD_ID, fields.passwordId)
        }
        val sender = PendingIntent.getActivity(
            this,
            (targetPackage + fields.webDomain).hashCode(),
            authIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        ).intentSender

        val datasetBuilder = Dataset.Builder(presentation)
            .setAuthentication(sender)
        // An authentication dataset must declare values for the fields it
        // will eventually fill; real values come after unlock.
        fields.usernameId?.let {
            datasetBuilder.setValue(it, AutofillValue.forText(""), presentation)
        }
        fields.passwordId?.let {
            datasetBuilder.setValue(it, AutofillValue.forText(""), presentation)
        }

        val responseBuilder = FillResponse.Builder()
            .addDataset(datasetBuilder.build())
        buildSaveInfo(fields.usernameId, fields.passwordId)?.let {
            responseBuilder.setSaveInfo(it)
        }
        callback.onSuccess(responseBuilder.build())
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        val structure = request.fillContexts.lastOrNull()?.structure
        if (structure == null) {
            callback.onSuccess()
            return
        }
        val targetPackage = structure.activityComponent?.packageName
        if (targetPackage == null || targetPackage == packageName) {
            callback.onSuccess()
            return
        }
        val fields = AutofillFieldFinder.find(structure)
        val username = AutofillFieldFinder.textOf(fields.usernameNode)
        val password = AutofillFieldFinder.textOf(fields.passwordNode)
        if (password.isEmpty()) {
            callback.onSuccess()
            return
        }
        // Saving needs the vault key, so hand off to the unlock activity
        // (biometric unwrap, then encrypt + atomic append to the vault).
        val intent = Intent(this, AutofillUnlockActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(AutofillExtras.MODE, AutofillExtras.MODE_SAVE)
            putExtra(AutofillExtras.TARGET_PACKAGE, targetPackage)
            putExtra(AutofillExtras.WEB_DOMAIN, fields.webDomain)
            putExtra(AutofillExtras.SAVE_USERNAME, username)
            putExtra(AutofillExtras.SAVE_PASSWORD, password)
        }
        startActivity(intent)
        callback.onSuccess()
    }

    companion object {
        /** SaveInfo shared by the locked response and the unlocked one. */
        fun buildSaveInfo(usernameId: AutofillId?, passwordId: AutofillId?): SaveInfo? {
            if (passwordId == null && usernameId == null) return null
            var types = 0
            if (usernameId != null) types = types or SaveInfo.SAVE_DATA_TYPE_USERNAME
            if (passwordId != null) types = types or SaveInfo.SAVE_DATA_TYPE_PASSWORD
            // Password field is the required trigger; username is read
            // from the save structure even when it is not required.
            val required = arrayOf(passwordId ?: usernameId!!)
            val builder = SaveInfo.Builder(types, required)
                .setFlags(SaveInfo.FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE)
            if (usernameId != null && passwordId != null &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
            ) {
                builder.setOptionalIds(arrayOf(usernameId))
            }
            return builder.build()
        }
    }
}
