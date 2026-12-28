package io.github.quentinemusee.zeni

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** The files that other apps open with Zeni, or share with it. */
@RunWith(RobolectricTestRunner::class)
class OpenFileActivityTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val file = Uri.parse("content://downloads/statement.csv")

    /** What Zeni starts when another app sends it [intent]. */
    private fun startedBy(intent: Intent): Intent? {
        val activity: Activity =
            Robolectric.buildActivity(OpenFileActivity::class.java, intent).create().get()
        assertTrue(activity.isFinishing)
        return shadowOf(activity).nextStartedActivity
    }

    private fun isOffered(intent: Intent): Boolean = context.packageManager
        .queryIntentActivities(intent.setPackage(context.packageName), 0)
        .any { it.activityInfo.name == OpenFileActivity::class.java.name }

    @Test
    fun theFileReachesTheApp() {
        val sent = listOf(
            Intent(Intent.ACTION_VIEW).setDataAndType(file, "text/csv"),
            Intent(Intent.ACTION_SEND).setType("text/csv").putExtra(Intent.EXTRA_STREAM, file),
        )
        for (started in sent.map(::startedBy)) {
            assertEquals(MainActivity::class.java.name, started!!.component?.className)
            assertEquals(file, started.clipData?.getItemAt(0)?.uri)
            // Flutter follows the data of an intent as a link.
            assertNull(started.data)
            for (flag in listOf(
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
                Intent.FLAG_ACTIVITY_NEW_TASK,
                Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )) {
                assertEquals(flag, started.flags and flag)
            }
        }
    }

    @Test
    fun nothingStartsWithoutAFile() {
        assertNull(startedBy(Intent(Intent.ACTION_SEND).setType("text/csv")))
    }

    @Test
    fun zeniIsOnlyOfferedForTheFilesOfTheBanks() {
        fun view(uri: Uri, type: String) =
            isOffered(Intent(Intent.ACTION_VIEW).setDataAndType(uri, type))

        fun send(type: String) = isOffered(Intent(Intent.ACTION_SEND).setType(type))

        for (type in listOf(
            "text/csv",
            "text/comma-separated-values",
            "application/csv",
            "application/vnd.ms-excel",
            // The archive that some banks give, and the one Zeni exports.
            "application/zip",
            "application/x-zip-compressed",
        )) {
            assertTrue(type, view(file, type))
            assertTrue(type, send(type))
        }
        for (type in listOf("text/plain", "application/pdf", "image/png")) {
            assertTrue(type, !view(file, type))
            assertTrue(type, !send(type))
        }
        assertTrue(!view(Uri.parse("https://bank.example/statement.csv"), "text/csv"))
        assertTrue(!view(Uri.parse("file:///sdcard/statement.csv"), "text/csv"))
    }
}
