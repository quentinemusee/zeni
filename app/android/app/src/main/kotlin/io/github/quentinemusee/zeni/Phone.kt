package io.github.quentinemusee.zeni

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle

/** Small things only Android knows or does. */
object Phone {
    /**
     * `ClipDescription.EXTRA_IS_SENSITIVE`, by its value: Android 13 named it,
     * and the keyboards of the versions before already read it.
     */
    private const val IS_SENSITIVE = "android.content.extra.IS_SENSITIVE"

    /**
     * Puts [text] on the clipboard without Android showing it in the preview of
     * what was copied, nor the keyboards in their suggestions.
     */
    fun copySecret(context: Context, text: String) {
        val clip = ClipData.newPlainText("Zeni", text)
        clip.description.extras = PersistableBundle().apply { putBoolean(IS_SENSITIVE, true) }
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }
}
