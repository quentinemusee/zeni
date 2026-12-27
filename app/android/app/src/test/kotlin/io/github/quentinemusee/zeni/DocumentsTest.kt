package io.github.quentinemusee.zeni

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import io.flutter.plugin.common.FlutterException
import io.github.quentinemusee.zeni.widget.Dart
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.zip.ZipInputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.fakes.RoboCursor

/** The files the user picks and saves. */
@RunWith(RobolectricTestRunner::class)
class DocumentsTest {
    private val dart = Dart()
    private val activity = Robolectric.buildActivity(ComponentActivity::class.java).run {
        // The bridge registers before the activity starts, as in the app.
        Documents(get()) { it.run() }.connect(dart)
        setup().get()
    }
    private val file = Uri.parse("content://files/december")
    private val resolver = shadowOf(activity.contentResolver)

    private fun ask(method: String, arguments: Any? = null) =
        dart.ask("zeni/documents", method, arguments)

    /** The user chooses [uri] in the list of Android, or goes back. */
    private fun choose(uri: Uri?): Intent {
        val asked = shadowOf(activity).nextStartedActivityForResult.intent
        val result = if (uri == null) Activity.RESULT_CANCELED else Activity.RESULT_OK
        shadowOf(activity).receiveResult(asked, result, uri?.let { Intent().setData(it) })
        return asked
    }

    private fun codeOf(answer: List<Result<Any?>>) =
        (answer.single().exceptionOrNull() as FlutterException).code

    @Test
    fun theAppReadsTheFileThatIsPicked() {
        resolver.registerInputStream(file, ByteArrayInputStream("Date;Montant".toByteArray()))
        resolver.setCursor(
            file,
            RoboCursor().apply {
                setColumnNames(listOf(OpenableColumns.DISPLAY_NAME))
                setResults(arrayOf(arrayOf("décembre.csv")))
            },
        )
        val answer = ask("pick")
        assertTrue(answer.isEmpty())
        assertEquals(Intent.ACTION_OPEN_DOCUMENT, choose(file).action)
        val read = answer.single().getOrThrow() as Map<*, *>
        assertEquals("décembre.csv", read["name"])
        assertEquals("Date;Montant", String(read["bytes"] as ByteArray))
    }

    @Test
    fun aFileWithoutANameIsRead() {
        resolver.registerInputStream(file, ByteArrayInputStream(byteArrayOf(1, 2, 3)))
        val answer = ask("pick")
        choose(file)
        val read = answer.single().getOrThrow() as Map<*, *>
        assertNull(read["name"])
        assertArrayEquals(byteArrayOf(1, 2, 3), read["bytes"] as ByteArray)
    }

    @Test
    fun theUserMayChangeTheirMind() {
        for (method in listOf("pick", "save")) {
            val answer = ask(method, mapOf("name" to "zeni.csv", "files" to mapOf<String, Any>()))
            choose(null)
            assertNull(answer.single().getOrThrow())
        }
    }

    @Test
    fun aFileMayBeTooBigOrUnreadable() {
        val limit = Documents.MAX_SIZE
        resolver.registerInputStream(file, ByteArrayInputStream(ByteArray(limit)))
        val biggest = ask("pick").also { choose(file) }
        val read = biggest.single().getOrThrow() as Map<*, *>
        assertEquals(limit, (read["bytes"] as ByteArray).size)

        resolver.registerInputStream(file, ByteArrayInputStream(ByteArray(limit + 1)))
        assertEquals("too_big", codeOf(ask("pick").also { choose(file) }))

        val broken = object : InputStream() {
            override fun read(): Int = throw IOException("gone")
        }
        resolver.registerInputStream(file, broken)
        assertEquals("failed", codeOf(ask("pick").also { choose(file) }))
    }

    @Test
    fun aSingleFileIsSavedAsItIs() {
        val saved = ByteArrayOutputStream()
        resolver.registerOutputStream(file, saved)
        val content = "Date;Montant".toByteArray()
        val answer = ask(
            "save",
            mapOf("name" to "zeni.csv", "files" to mapOf("operations.csv" to content)),
        )
        val asked = choose(file)
        assertEquals(Intent.ACTION_CREATE_DOCUMENT, asked.action)
        assertEquals("zeni.csv", asked.getStringExtra(Intent.EXTRA_TITLE))
        assertEquals("text/csv", asked.type)
        assertEquals(true, answer.single().getOrThrow())
        assertArrayEquals(content, saved.toByteArray())
    }

    @Test
    fun severalFilesAreSavedInAnArchive() {
        val saved = ByteArrayOutputStream()
        resolver.registerOutputStream(file, saved)
        val files = mapOf("opérations.csv" to "a;b", "comptes.csv" to "c")
        val answer = ask(
            "save",
            mapOf("name" to "zeni.zip", "files" to files.mapValues { it.value.toByteArray() }),
        )
        assertEquals("application/zip", choose(file).type)
        assertEquals(true, answer.single().getOrThrow())
        val archive = ZipInputStream(ByteArrayInputStream(saved.toByteArray()))
        val read = generateSequence { archive.nextEntry }
            .associate { it.name to String(archive.readBytes()) }
        assertEquals(files, read)
    }

    @Test
    fun aSecondQuestionTakesThePlaceOfTheFirst() {
        val first = ask("pick")
        val second = ask("pick")
        assertNull(first.single().getOrThrow())
        assertTrue(second.isEmpty())
    }
}
