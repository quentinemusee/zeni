package io.github.quentinemusee.zeni

import android.app.Application
import android.content.ClipDescription
import android.content.ClipboardManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

/** The small things only Android knows or does. */
@RunWith(RobolectricTestRunner::class)
class PhoneTest {
    private val context: Application = RuntimeEnvironment.getApplication()

    @Test
    fun aSecretIsCopiedOutOfSight() {
        Phone.copySecret(context, "https://zeni.test/invite?t=token")
        val clip = context.getSystemService(ClipboardManager::class.java).primaryClip!!
        assertEquals("https://zeni.test/invite?t=token", "${clip.getItemAt(0).text}")
        assertTrue(clip.description.extras.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE))
    }
}
