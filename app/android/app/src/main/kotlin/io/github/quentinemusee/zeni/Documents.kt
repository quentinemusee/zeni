package io.github.quentinemusee.zeni

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * The files the user picks, saves, or opens with Zeni from another app, for
 * lib/core/platform/documents.dart. Android shows its own list of them: Zeni
 * needs no right on the files of the phone, and only knows the one that is
 * chosen.
 */
class Documents(
    private val activity: ComponentActivity,
    // The file may come from the network, or from an app that never answers:
    // each one waits on its own, and holds back no other.
    private val background: Executor = Executors.newCachedThreadPool(),
) : EventChannel.StreamHandler {
    // Both have to be there before the activity starts.
    private val opening = activity.registerForActivityResult(StartActivityForResult()) {
        finish(it.data?.data.takeIf { _ -> it.resultCode == Activity.RESULT_OK })
    }
    private val creating = activity.registerForActivityResult(StartActivityForResult()) {
        finish(it.data?.data.takeIf { _ -> it.resultCode == Activity.RESULT_OK })
    }

    /** What to do with the file the user chooses, and who waits for it. */
    private class Question(val result: MethodChannel.Result, val use: (Uri) -> Any)

    private var question: Question? = null

    /** Where to bring the files of the other apps. */
    private var files: EventChannel.EventSink? = null

    /** The one that opened the app, until it can be brought. */
    private var opened: Any? = null

    fun connect(messenger: BinaryMessenger) {
        MethodChannel(messenger, "zeni/documents").setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        // Banks and apps give a CSV file too many types to name them.
                        .setType("*/*")
                    ask(opening, intent, Question(result, ::read))
                }
                "save" -> {
                    // A list: the map of the channel would forget their order.
                    val files = call.argument<List<List<Any>>>("files").orEmpty()
                        .map { (name, bytes) -> name as String to bytes as ByteArray }
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(if (files.size == 1) "text/csv" else "application/zip")
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    ask(creating, intent, Question(result) { write(it, files) })
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "zeni/documents/opened").setStreamHandler(this)
    }

    /** Brings the file that [intent] comes with, if it does (OpenFileActivity.kt). */
    fun open(intent: Intent) {
        // Any app can send this action to the activity: only Zeni knows the
        // word of this run.
        if (intent.action != OPEN || intent.getStringExtra(SENDER) != sender) return
        val uri = intent.clipData?.getItemAt(0)?.uri ?: return
        background.execute {
            val file = read(uri)
            activity.runOnUiThread {
                val files = files
                if (files == null) opened = file else files.success(file)
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        files = events
        opened?.let(events::success)
        opened = null
    }

    override fun onCancel(arguments: Any?) {
        files = null
    }

    private fun ask(launcher: ActivityResultLauncher<Intent>, intent: Intent, asked: Question) {
        // Whoever waited for another file waits no more.
        question?.result?.success(null)
        question = asked
        try {
            launcher.launch(intent)
        } catch (_: ActivityNotFoundException) {
            question = null
            asked.result.error(FAILED, null, null)
        }
    }

    /** Uses the file at [uri]; without one, the user changed their mind. */
    private fun finish(uri: Uri?) {
        val asked = question ?: return
        question = null
        if (uri == null) return asked.result.success(null)
        background.execute {
            val answer = runCatching { asked.use(uri) }
            activity.runOnUiThread {
                answer.fold(asked.result::success) { asked.result.error(FAILED, null, null) }
            }
        }
    }

    /** What the file at [uri] holds, or why nobody can tell. */
    private fun read(uri: Uri): Map<String, Any?> = try {
        // A path could lead to the files that only Zeni reads.
        require(uri.scheme == ContentResolver.SCHEME_CONTENT)
        val bytes = activity.contentResolver.openInputStream(uri)!!.use(::readAll)
        mapOf("name" to nameOf(uri), "bytes" to (csvIn(bytes) ?: bytes))
    } catch (e: Exception) {
        mapOf("error" to if (e is TooBigException) TOO_BIG else FAILED)
    }

    /**
     * The first CSV file of an archive: some banks give nothing else, and Zeni
     * exports one that starts with the operations. `null` when [bytes] are
     * something else.
     *
     * The files before it have to be inflated to reach it, and a small archive
     * may hold gigabytes: past [MAX_SKIPPED] bytes or [MAX_FILES] files, it is
     * too big.
     */
    private fun csvIn(bytes: ByteArray): ByteArray? {
        if (!ARCHIVE.indices.all { bytes.getOrNull(it) == ARCHIVE[it] }) return null
        // Any byte is a letter of this alphabet: no name stops the reading.
        return ZipInputStream(bytes.inputStream(), Charsets.ISO_8859_1).use { files ->
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            var skipped = 0L
            repeat(MAX_FILES) {
                val entry = files.nextEntry ?: return null
                if (entry.name.endsWith(".csv", ignoreCase = true)) return readAll(files)
                // Asking for the next file would inflate the rest of this one.
                do {
                    val count = files.read(buffer)
                    skipped += maxOf(count, 0)
                    if (skipped > MAX_SKIPPED) throw TooBigException()
                } while (count >= 0)
            }
            if (files.nextEntry != null) throw TooBigException()
            null
        }
    }

    private fun nameOf(uri: Uri): String? = activity.contentResolver
        .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
        ?.use { if (it.moveToFirst()) it.getString(0) else null }

    private fun readAll(input: InputStream): ByteArray {
        val bytes = ByteArrayOutputStream()
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) return bytes.toByteArray()
            bytes.write(buffer, 0, count)
            if (bytes.size() > MAX_SIZE) throw TooBigException()
        }
    }

    /** One file as it is, several in an archive, in their order. */
    private fun write(uri: Uri, files: List<Pair<String, ByteArray>>): Any {
        // Without the "t", what is left of a longer file would follow.
        activity.contentResolver.openOutputStream(uri, "wt")!!.use { output ->
            if (files.size == 1) output.write(files.single().second) else zip(files, output)
        }
        return true
    }

    private fun zip(files: List<Pair<String, ByteArray>>, output: OutputStream) {
        val archive = ZipOutputStream(output)
        for ((name, bytes) in files) {
            archive.putNextEntry(ZipEntry(name))
            archive.write(bytes)
            archive.closeEntry()
        }
        archive.finish()
    }

    private class TooBigException : IOException()

    companion object {
        /** Ten thousand operations take less than half of it. */
        const val MAX_SIZE = 5 * 1024 * 1024

        /** What an archive may hold before its CSV file, once inflated. */
        const val MAX_SKIPPED = 4L * MAX_SIZE

        /** How many files of an archive are looked at. */
        const val MAX_FILES = 1000

        /** How an archive starts. */
        private val ARCHIVE = byteArrayOf('P'.code.toByte(), 'K'.code.toByte(), 3, 4)

        private const val TOO_BIG = "too_big"
        private const val FAILED = "failed"
        private const val OPEN = "io.github.quentinemusee.zeni.OPEN_FILE"
        private const val SENDER = "io.github.quentinemusee.zeni.SENDER"

        /** Tells the intents of this run of Zeni from those of the other apps. */
        private val sender = UUID.randomUUID().toString()

        /** Opens the app on the file at [uri]. */
        fun open(context: Context, uri: Uri): Intent =
            Intent(OPEN, null, context, MainActivity::class.java)
                // What the app may have opened above its pages goes away.
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .putExtra(SENDER, sender)
                // As its data, Flutter would take the file for a page of the app.
                .apply { clipData = ClipData.newRawUri(null, uri) }
    }
}
