package io.github.quentinemusee.zeni

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import io.flutter.plugin.common.FlutterException
import io.github.quentinemusee.zeni.widget.Dart
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream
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

/** The files the user picks, saves, or opens with Zeni from another app. */
@RunWith(RobolectricTestRunner::class)
class DocumentsTest {
    private val dart = Dart()
    private lateinit var documents: Documents
    private val activity = Robolectric.buildActivity(ComponentActivity::class.java).run {
        // The bridge registers before the activity starts, as in the app.
        documents = Documents(get()) { it.run() }.apply { connect(dart) }
        setup().get()
    }
    private val context: Context get() = activity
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

    /** What came of the file the user chose. */
    private fun List<Result<Any?>>.file() = single().getOrThrow() as Map<*, *>

    private fun holds(text: String) = holds(text.toByteArray())

    private fun holds(bytes: ByteArray) =
        resolver.registerInputStream(file, ByteArrayInputStream(bytes))

    private fun archiveOf(vararg files: Pair<String, ByteArray>): ByteArray {
        val archive = ByteArrayOutputStream()
        ZipOutputStream(archive).use { output ->
            for ((name, bytes) in files) {
                output.putNextEntry(ZipEntry(name))
                output.write(bytes)
            }
        }
        return archive.toByteArray()
    }

    @Test
    fun theAppReadsTheFileThatIsPicked() {
        holds("Date;Montant")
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
        val read = answer.file()
        assertEquals("décembre.csv", read["name"])
        assertEquals("Date;Montant", String(read["bytes"] as ByteArray))
    }

    @Test
    fun aFileWithoutANameIsRead() {
        holds("abc")
        val read = ask("pick").also { choose(file) }.file()
        assertNull(read["name"])
        assertEquals("abc", String(read["bytes"] as ByteArray))
    }

    @Test
    fun theUserMayChangeTheirMind() {
        for (method in listOf("pick", "save")) {
            val answer = ask(method, mapOf("name" to "zeni.csv", "files" to listOf<Any>()))
            choose(null)
            assertNull(answer.single().getOrThrow())
        }
    }

    @Test
    fun aFileMayBeTooBigOrUnreadable() {
        val limit = Documents.MAX_SIZE
        resolver.registerInputStream(file, ByteArrayInputStream(ByteArray(limit)))
        val biggest = ask("pick").also { choose(file) }.file()
        assertEquals(limit, (biggest["bytes"] as ByteArray).size)

        resolver.registerInputStream(file, ByteArrayInputStream(ByteArray(limit + 1)))
        assertEquals(mapOf("error" to "too_big"), ask("pick").also { choose(file) }.file())

        val broken = object : InputStream() {
            override fun read(): Int = throw IOException("gone")
        }
        resolver.registerInputStream(file, broken)
        assertEquals(mapOf("error" to "failed"), ask("pick").also { choose(file) }.file())
    }

    @Test
    fun theFileOfABankMayBeInAnArchive() {
        holds(
            archiveOf(
                "Lisez-moi.txt" to "Bonjour".toByteArray(),
                "relevés/Operations.CSV" to "Date;Montant".toByteArray(),
                "comptes.csv" to "Compte".toByteArray(),
            ),
        )
        val read = ask("pick").also { choose(file) }.file()
        assertEquals("Date;Montant", String(read["bytes"] as ByteArray))
    }

    @Test
    fun anotherArchiveIsReadAsItIs() {
        // A spreadsheet is one.
        val spreadsheet = archiveOf("xl/workbook.xml" to "<workbook/>".toByteArray())
        for (bytes in listOf(spreadsheet, byteArrayOf(80, 75), ByteArray(0))) {
            holds(bytes)
            val read = ask("pick").also { choose(file) }.file()
            assertArrayEquals(bytes, read["bytes"] as ByteArray)
        }
    }

    @Test
    fun theFileOfAnArchiveMayBeTooBigOrDamaged() {
        val archive = archiveOf("a.csv" to ByteArray(Documents.MAX_SIZE + 1))
        assertTrue(archive.size < Documents.MAX_SIZE)
        holds(archive)
        assertEquals(mapOf("error" to "too_big"), ask("pick").also { choose(file) }.file())

        holds(archive.copyOf(archive.size / 2))
        assertEquals(mapOf("error" to "failed"), ask("pick").also { choose(file) }.file())
    }

    @Test
    fun aFileMayBeImpossibleToSave() {
        val full = object : OutputStream() {
            override fun write(byte: Int) = throw IOException("full")
        }
        resolver.registerOutputStream(file, full)
        val files = listOf(listOf("zeni.csv", byteArrayOf(1)))
        val answer = ask("save", mapOf("name" to "zeni.csv", "files" to files))
        choose(file)
        assertEquals("failed", (answer.single().exceptionOrNull() as FlutterException).code)
    }

    @Test
    fun aFileOfAnotherAppWaitsForTheApp() {
        holds("first")
        documents.open(Documents.open(context, file))
        assertTrue(dart.events.isEmpty())
        dart.call("zeni/documents/opened", "listen")
        assertEquals("first", String((dart.events.single() as Map<*, *>)["bytes"] as ByteArray))

        // Brought once.
        dart.call("zeni/documents/opened", "cancel")
        dart.call("zeni/documents/opened", "listen")
        assertEquals(1, dart.events.size)

        holds("second")
        documents.open(Documents.open(context, file))
        assertEquals("second", String((dart.events.last() as Map<*, *>)["bytes"] as ByteArray))
    }

    @Test
    fun anotherAppOnlyBringsItsOwnFiles() {
        dart.call("zeni/documents/opened", "listen")
        documents.open(Intent(Intent.ACTION_MAIN))
        documents.open(Intent(Intent.ACTION_VIEW, file))
        // The word of Zeni is missing: any app can name its action.
        val forged = Documents.open(context, file).apply { removeExtra("io.github.quentinemusee.zeni.SENDER") }
        documents.open(forged)
        assertTrue(dart.events.isEmpty())

        // What only Zeni reads stays out of reach.
        val own = File(context.filesDir, "zeni.csv").apply { writeText("Date;Montant") }
        documents.open(Documents.open(context, Uri.fromFile(own)))
        assertEquals(mapOf("error" to "failed"), dart.events.single())
    }

    @Test
    fun aSingleFileIsSavedAsItIs() {
        val saved = ByteArrayOutputStream()
        resolver.registerOutputStream(file, saved)
        val content = "Date;Montant".toByteArray()
        val answer = ask(
            "save",
            mapOf("name" to "zeni.csv", "files" to listOf(listOf("operations.csv", content))),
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
        val files = listOf("opérations.csv" to "a;b", "comptes.csv" to "c")
        val answer = ask(
            "save",
            mapOf("name" to "zeni.zip", "files" to files.map { listOf(it.first, it.second.toByteArray()) }),
        )
        assertEquals("application/zip", choose(file).type)
        assertEquals(true, answer.single().getOrThrow())
        val archive = ZipInputStream(ByteArrayInputStream(saved.toByteArray()))
        val read = generateSequence { archive.nextEntry }
            .map { it.name to String(archive.readBytes()) }
            .toList()
        assertEquals(files, read)
    }

    @Test
    fun anArchiveKeepsTheOrderOfItsFiles() {
        // What Zeni exports, in English and in French (exportFiles): whoever
        // reads the archive takes its first file, the operations.
        val exports = listOf(
            "transactions, accounts, budgets, goals, regular-payments, rules, settlements",
            "operations, comptes, budgets, objectifs, paiements-reguliers, regles, remboursements",
        )
        for (export in exports) {
            val names = export.split(", ").map { "$it.csv" }
            val saved = ByteArrayOutputStream()
            resolver.registerOutputStream(file, saved)
            // Through the channel, where a map would come out in another order.
            val files = names.map { listOf(it, it.toByteArray()) }
            ask("save", mapOf("name" to "zeni.zip", "files" to files))
            choose(file)
            val archive = ZipInputStream(ByteArrayInputStream(saved.toByteArray()))
            assertEquals(names, generateSequence { archive.nextEntry }.map { it.name }.toList())

            // And Zeni reads the operations out of it.
            holds(saved.toByteArray())
            val read = ask("pick").also { choose(file) }.file()
            assertEquals(names.first(), String(read["bytes"] as ByteArray))
        }
    }

    @Test
    fun whatAnArchiveHoldsBeforeItsFileIsBounded() {
        val csv = "Date;Montant".toByteArray()
        // Nothing but zeros: a few kilobytes in the archive.
        val most = Documents.MAX_SKIPPED.toInt()
        val allowed = archiveOf("a.bin" to ByteArray(most - 1), "b.bin" to ByteArray(1), "c.csv" to csv)
        assertTrue(allowed.size < Documents.MAX_SIZE / 10)
        holds(allowed)
        assertEquals("Date;Montant", String(ask("pick").also { choose(file) }.file()["bytes"] as ByteArray))

        holds(archiveOf("a.bin" to ByteArray(most), "b.bin" to ByteArray(1), "c.csv" to csv))
        assertEquals(mapOf("error" to "too_big"), ask("pick").also { choose(file) }.file())
        // Without a CSV file too: nobody inflates the rest to tell.
        holds(archiveOf("a.bin" to ByteArray(most + 1)))
        assertEquals(mapOf("error" to "too_big"), ask("pick").also { choose(file) }.file())
    }

    @Test
    fun theFilesOfAnArchiveAreCounted() {
        val csv = "Date;Montant".toByteArray()
        fun archiveWith(before: Int) = archiveOf(
            *Array(before) { "$it.txt" to ByteArray(0) },
            "operations.csv" to csv,
        )
        holds(archiveWith(Documents.MAX_FILES - 1))
        assertEquals("Date;Montant", String(ask("pick").also { choose(file) }.file()["bytes"] as ByteArray))

        holds(archiveWith(Documents.MAX_FILES))
        assertEquals(mapOf("error" to "too_big"), ask("pick").also { choose(file) }.file())

        // As many files and nothing after them: another archive, read as it is.
        val full = archiveOf(*Array(Documents.MAX_FILES) { "$it.txt" to ByteArray(0) })
        holds(full)
        assertArrayEquals(full, ask("pick").also { choose(file) }.file()["bytes"] as ByteArray)
    }

    @Test
    fun aSecondQuestionTakesThePlaceOfTheFirst() {
        val first = ask("pick")
        val second = ask("pick")
        assertNull(first.single().getOrThrow())
        assertTrue(second.isEmpty())
    }
}
