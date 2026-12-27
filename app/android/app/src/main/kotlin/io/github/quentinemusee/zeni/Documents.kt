package io.github.quentinemusee.zeni

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * The files the user picks and saves, for lib/core/platform/documents.dart.
 * Android shows its own list of them: Zeni needs no right on the files of the
 * phone, and only knows the one that is chosen.
 */
class Documents(
    private val activity: ComponentActivity,
    // The file may come from the network.
    private val background: Executor = Executors.newSingleThreadExecutor(),
) {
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
                    val files = call.argument<Map<String, ByteArray>>("files").orEmpty()
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(if (files.size == 1) "text/csv" else "application/zip")
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    ask(creating, intent, Question(result) { write(it, files) })
                }
                else -> result.notImplemented()
            }
        }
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
                answer.fold(asked.result::success) {
                    asked.result.error(if (it is TooBigException) TOO_BIG else FAILED, null, null)
                }
            }
        }
    }

    private fun read(uri: Uri): Any = mapOf(
        "name" to nameOf(uri),
        "bytes" to activity.contentResolver.openInputStream(uri)!!.use(::readAll),
    )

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

    /** One file as it is, several in an archive. */
    private fun write(uri: Uri, files: Map<String, ByteArray>): Any {
        // Without the "t", what is left of a longer file would follow.
        activity.contentResolver.openOutputStream(uri, "wt")!!.use { output ->
            if (files.size == 1) output.write(files.values.single()) else zip(files, output)
        }
        return true
    }

    private fun zip(files: Map<String, ByteArray>, output: OutputStream) {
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

        private const val TOO_BIG = "too_big"
        private const val FAILED = "failed"
    }
}
