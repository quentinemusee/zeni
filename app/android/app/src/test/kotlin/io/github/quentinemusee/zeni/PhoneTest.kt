package io.github.quentinemusee.zeni

import android.app.Application
import android.content.ClipDescription
import android.content.ClipboardManager
import android.os.SystemClock
import io.github.quentinemusee.zeni.widget.Dart
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.shadows.ShadowSystemClock

/** The small things only Android knows or does. */
@RunWith(RobolectricTestRunner::class)
class PhoneTest {
    private val context: Application = RuntimeEnvironment.getApplication()
    private val dart = Dart().also(Phone::connect)

    @Test
    fun itTellsHowLongThePhoneHasBeenOn() {
        val before = dart.call("zeni/uptime", "sinceBoot") as Long
        assertEquals(SystemClock.elapsedRealtime(), before)
        // Whatever the clock of the phone is set to.
        SystemClock.setCurrentTimeMillis(0)
        ShadowSystemClock.advanceBy(Duration.ofMinutes(5))
        val after = dart.call("zeni/uptime", "sinceBoot") as Long
        assertEquals(Duration.ofMinutes(5).toMillis(), after - before)
    }

    @Test
    fun aSecretIsCopiedOutOfSight() {
        Phone.copySecret(context, "https://zeni.test/invite?t=token")
        val clip = context.getSystemService(ClipboardManager::class.java).primaryClip!!
        assertEquals("https://zeni.test/invite?t=token", "${clip.getItemAt(0).text}")
        assertTrue(clip.description.extras.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE))
    }
}
