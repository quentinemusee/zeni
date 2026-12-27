package io.github.quentinemusee.zeni.widget

import android.app.Application
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

/** What the phone keeps of the widget. */
@RunWith(RobolectricTestRunner::class)
class WidgetStoreTest {
    @get:Rule
    val keys = PhoneKeys()

    private val context: Application = RuntimeEnvironment.getApplication()
    private val file = File(context.noBackupFilesDir, "home_widget")

    private fun store() = WidgetStore(context)

    @Test
    fun givesBackWhatItKeeps() {
        assertNull(store().read())
        store().write("1 397 €")
        assertEquals("1 397 €", store().read())
        store().write("••••")
        assertEquals("••••", store().read())
        store().clear()
        assertNull(store().read())
        assertFalse(file.exists())
    }

    @Test
    fun cannotBeReadWithoutTheKey() {
        val secret = "Restaurants"
        store().write(secret)
        val first = file.readBytes()
        assertFalse(secret in String(first, Charsets.ISO_8859_1))
        // The same text is never written twice in the same way.
        store().write(secret)
        assertFalse(first.contentEquals(file.readBytes()))

        keys.lose()
        assertNull(store().read())
        store().write("Again")
        assertEquals("Again", store().read())
    }

    @Test
    fun ignoresADamagedFile() {
        store().write("1 397 €")
        val bytes = file.readBytes()
        for (damaged in listOf(bytes.copyOf(20), bytes.copyOf(4), byteArrayOf())) {
            file.writeBytes(damaged)
            assertNull(store().read())
        }
        file.writeBytes(bytes.apply { this[lastIndex] = (this[lastIndex] + 1).toByte() })
        assertNull(store().read())
    }

    @Test
    fun forgetsTheOldWhenItCannotKeepTheNew() {
        store().write("1 397 €")
        keys.refuse()
        store().write("Zeni is locked")
        assertFalse(file.exists())
        keys.accept()
        assertNull(store().read())
        assertTrue(file.parentFile!!.list()!!.isEmpty())
    }
}
