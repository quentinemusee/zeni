package io.github.quentinemusee.zeni

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.os.ProfilingManager
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import com.google.firebase.FirebaseApp
import com.google.firebase.crashlytics.FirebaseCrashlytics
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

/**
 * Tells Crashlytics what stops Zeni, or goes wrong in it, for
 * lib/core/platform/crash_reports.dart. The reports stay on the phone until its
 * user agrees to send them.
 *
 * They say what kind of error it was and where in the code, never its text,
 * which may quote a label or an amount. For the same reason, no copy of the
 * memory is made: neither when it runs out ([refuseMemoryCopies]), nor when a
 * native library crashes (firebase-crashlytics-ndk stays out of the app, that
 * only tells it happened).
 */
class CrashReports(private val context: Context) {
    private val memory by lazy {
        context.getSharedPreferences("crash_reports", Context.MODE_PRIVATE)
    }

    /** What must be done before anything can go wrong, whatever starts Zeni. */
    fun keepDataHome() {
        hideTexts()
        if (crashlytics() != null) refuseMemoryCopies()
    }

    fun connect(messenger: BinaryMessenger) {
        crashlytics()?.let {
            if (refused()) it.deleteUnsentReports() else recordNativeCrash(it)
        }
        MethodChannel(messenger, "zeni/crash_reports").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> status(result)
                "turn" -> {
                    turn(call.arguments as Boolean)
                    status(result)
                }
                "record" -> {
                    record(call)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Null when the flavor has no Firebase app (values/firebase.xml). */
    private fun crashlytics(): FirebaseCrashlytics? =
        if (FirebaseApp.getApps(context).isEmpty()) null else FirebaseCrashlytics.getInstance()

    private fun refused() = memory.getBoolean(REFUSED, false)

    /**
     * From Android 17 on, Crashlytics has Android copy the memory of the app
     * when it runs out, and sends the copy if its server says so.
     */
    private fun refuseMemoryCopies() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return
        context.getSystemService(ProfilingManager::class.java)?.clearProfilingTriggers()
    }

    private fun status(result: MethodChannel.Result) {
        val crashlytics = crashlytics() ?: return result.success("unavailable")
        if (crashlytics.isCrashlyticsCollectionEnabled) return result.success("on")
        if (refused()) return result.success("off")
        val waiting = waiting ?: crashlytics.checkForUnsentReports().also { waiting = it }
        // Crashlytics never answers when its server told it to stop.
        Tasks.withTimeout(waiting, 5, TimeUnit.SECONDS).addOnCompleteListener {
            result.success(if (it.isSuccessful && it.result) "waiting" else "off")
        }
    }

    private fun turn(on: Boolean) {
        val crashlytics = crashlytics() ?: return
        memory.edit().putBoolean(REFUSED, !on).apply()
        crashlytics.setCrashlyticsCollectionEnabled(on)
        if (!on) crashlytics.deleteUnsentReports()
    }

    /** An error of the Dart code that nothing caught. */
    private fun record(call: MethodCall) {
        if (refused()) return
        val trace = call.argument<List<Map<String, Any>>>("trace").orEmpty().map {
            StackTraceElement(
                it["class"] as String,
                it["method"] as String,
                it["file"] as String,
                it["line"] as Int,
            )
        }
        crashlytics()?.recordException(
            ReportedError(call.argument("type"), trace.toTypedArray()),
        )
    }

    /** Android remembers that a native library stopped Zeni, and by which signal. */
    private fun recordNativeCrash(crashlytics: FirebaseCrashlytics) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val last = context.getSystemService(ActivityManager::class.java)
            .getHistoricalProcessExitReasons(null, 0, 1)
            .firstOrNull() ?: return
        if (last.reason != ApplicationExitInfo.REASON_CRASH_NATIVE) return
        if (last.timestamp == memory.getLong(NATIVE_CRASH, 0)) return
        memory.edit().putLong(NATIVE_CRASH, last.timestamp).apply()
        crashlytics.recordException(ReportedError("native crash, signal ${last.status}"))
    }

    companion object {
        private const val REFUSED = "refused"
        private const val NATIVE_CRASH = "native_crash"

        /** Crashlytics only answers once, however often the activity starts. */
        private var waiting: Task<Boolean>? = null

        /**
         * Takes the text out of the errors of the Kotlin and Java code before
         * Crashlytics and Android report them. The log of the phone keeps it.
         */
        fun hideTexts() {
            val next = Thread.getDefaultUncaughtExceptionHandler() ?: return
            Thread.setDefaultUncaughtExceptionHandler(WithoutText(next))
        }
    }

    private class WithoutText(
        private val next: Thread.UncaughtExceptionHandler,
    ) : Thread.UncaughtExceptionHandler {
        override fun uncaughtException(thread: Thread, error: Throwable) =
            next.uncaughtException(thread, withoutText(error, causes = 8))

        private fun withoutText(error: Throwable, causes: Int): Throwable = ReportedError(
            error.javaClass.name,
            error.stackTrace,
            error.cause?.takeIf { causes > 0 }?.let { withoutText(it, causes - 1) },
        )
    }
}

/** What a report says of an error: its [type], its place, and what caused it. */
class ReportedError(
    type: String?,
    trace: Array<StackTraceElement>? = null,
    cause: Throwable? = null,
) : Throwable(type, cause) {
    init {
        trace?.let { stackTrace = it }
    }
}
