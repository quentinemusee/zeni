package io.github.quentinemusee.zeni

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.core.content.IntentCompat

/**
 * Where the files land that other apps open with Zeni, or share with it. It
 * shows nothing and leads to the app: Android starts it among the pages of the
 * other one, where a second Zeni would run beside the first.
 */
class OpenFileActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val file = intent.data
            ?: IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
        if (file != null) open(Documents.open(this, file))
        finish()
    }

    private fun open(app: Intent) = try {
        startActivity(app)
    } catch (_: SecurityException) {
        // The other app did not let Zeni read the file: the page tells it.
        startActivity(app.setFlags(app.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION.inv()))
    }
}
