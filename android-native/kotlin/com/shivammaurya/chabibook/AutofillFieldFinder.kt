package com.shivammaurya.chabibook

import android.app.assist.AssistStructure
import android.os.Build
import android.text.InputType
import android.view.View
import android.view.autofill.AutofillId

/**
 * Finds username/password fields in an AssistStructure.
 * autofillHints are trusted first; id/hint-text/inputType heuristics are
 * only a fallback for apps and websites that set no hints.
 * Note: banking apps often block autofill entirely (FLAG_SECURE /
 * importantForAutofill=no) — that is expected, not a bug. There is
 * deliberately NO accessibility service in ChabiBook.
 */
object AutofillFieldFinder {

    class Fields(
        val usernameId: AutofillId?,
        val passwordId: AutofillId?,
        val usernameNode: AssistStructure.ViewNode?,
        val passwordNode: AssistStructure.ViewNode?,
        val webDomain: String?
    ) {
        val hasAnyField: Boolean get() = usernameId != null || passwordId != null
    }

    fun find(structure: AssistStructure): Fields {
        val nodes = mutableListOf<AssistStructure.ViewNode>()
        for (i in 0 until structure.windowNodeCount) {
            collect(structure.getWindowNodeAt(i).rootViewNode, nodes)
        }

        var webDomain: String? = null
        for (node in nodes) {
            val domain = node.webDomain
            if (!domain.isNullOrBlank()) {
                webDomain = domain.lowercase()
                break
            }
        }

        val editable = nodes.filter { it.autofillId != null && isEditable(it) }

        // 1) Explicit autofillHints win.
        var username = editable.firstOrNull { node ->
            node.autofillHints?.any {
                it == View.AUTOFILL_HINT_USERNAME ||
                    it == View.AUTOFILL_HINT_EMAIL_ADDRESS
            } == true
        }
        var password = editable.firstOrNull { node ->
            node.autofillHints?.contains(View.AUTOFILL_HINT_PASSWORD) == true
        }

        // 2) Heuristic fallback.
        if (password == null) {
            password = editable.firstOrNull { isPasswordField(it) }
        }
        if (username == null) {
            username = editable.firstOrNull { node ->
                node !== password && isUsernameField(node)
            }
        }

        return Fields(
            usernameId = username?.autofillId,
            passwordId = password?.autofillId,
            usernameNode = username,
            passwordNode = password,
            webDomain = webDomain
        )
    }

    private fun collect(
        node: AssistStructure.ViewNode,
        out: MutableList<AssistStructure.ViewNode>
    ) {
        out.add(node)
        for (i in 0 until node.childCount) {
            collect(node.getChildAt(i), out)
        }
    }

    private fun isEditable(node: AssistStructure.ViewNode): Boolean {
        val className = node.className ?: return false
        if (className.contains("EditText") || className.contains("TextInput")) return true
        // WebView inputs report html info instead of an EditText class.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val html = node.htmlInfo
            if (html != null && html.tag.equals("input", ignoreCase = true)) {
                val type = html.attributes
                    ?.firstOrNull { it.first.equals("type", ignoreCase = true) }
                    ?.second?.lowercase()
                return type == null || type in setOf(
                    "text", "email", "password", "tel", "number", "search", ""
                )
            }
        }
        return false
    }

    private fun isPasswordField(node: AssistStructure.ViewNode): Boolean {
        val variation = node.inputType and InputType.TYPE_MASK_VARIATION
        if (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
            variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
            variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
            variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
        ) return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val type = node.htmlInfo?.attributes
                ?.firstOrNull { it.first.equals("type", ignoreCase = true) }
                ?.second?.lowercase()
            if (type == "password") return true
        }
        val label = labelOf(node)
        return label.contains("password") || label.contains("passwd") ||
            label.contains("pwd") || label.contains("passcode")
    }

    private fun isUsernameField(node: AssistStructure.ViewNode): Boolean {
        val variation = node.inputType and InputType.TYPE_MASK_VARIATION
        if (variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
            variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS
        ) return true
        val label = labelOf(node)
        return label.contains("username") || label.contains("user_name") ||
            label.contains("user name") || label.contains("email") ||
            label.contains("e-mail") || label.contains("login") ||
            label.contains("mobile") || label.contains("phone")
    }

    private fun labelOf(node: AssistStructure.ViewNode): String {
        val parts = listOfNotNull(
            node.idEntry,
            node.hint,
            node.contentDescription?.toString(),
            node.autofillHints?.joinToString(" ")
        )
        return parts.joinToString(" ").lowercase()
    }

    /** Text currently in a field (used only by the save flow). */
    fun textOf(node: AssistStructure.ViewNode?): String {
        if (node == null) return ""
        node.autofillValue?.let { value ->
            if (value.isText) return value.textValue?.toString() ?: ""
        }
        return node.text?.toString() ?: ""
    }
}
