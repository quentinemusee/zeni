package io.github.quentinemusee.zeni.widget

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint
import io.github.quentinemusee.zeni.CrashReports
import io.github.quentinemusee.zeni.HomeWidget
import java.time.Duration

/** Brings news to the widget while nobody looks at the app. */
class WidgetRefresh : JobService() {
    override fun onStartJob(job: JobParameters): Boolean {
        if (!Widgets(this).awaitNews()) return false
        val app = HomeWidget.app
        val finish = { jobFinished(job, false) }
        if (app != null) app.refresh(finish) else ClosedApp.refresh(applicationContext, finish)
        return true
    }

    override fun onStopJob(job: JobParameters): Boolean {
        ClosedApp.stop()
        return false
    }

    companion object {
        private const val EVERY_FEW_HOURS = 20261227
        private const val SOON = 20261228

        fun everyFewHours(context: Context) {
            val jobs = jobs(context)
            // Asked again, it would wait from the start.
            if (jobs.getPendingJob(EVERY_FEW_HOURS) != null) return
            jobs.schedule(
                job(context, EVERY_FEW_HOURS)
                    .setPeriodic(Duration.ofHours(4).toMillis(), Duration.ofHours(1).toMillis())
                    .setRequiresBatteryNotLow(true)
                    .build(),
            )
        }

        /** As soon as the phone has a network. */
        fun soon(context: Context) {
            val job = job(context, SOON)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) job.setExpedited(true)
            jobs(context).schedule(job.build())
        }

        fun stop(context: Context) {
            jobs(context).cancel(EVERY_FEW_HOURS)
            jobs(context).cancel(SOON)
        }

        private fun jobs(context: Context) = context.getSystemService(JobScheduler::class.java)

        private fun job(context: Context, id: Int) =
            JobInfo.Builder(id, ComponentName(context, WidgetRefresh::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
    }
}

/** The app without its screens: `refreshHomeWidget` of lib/main.dart. */
object ClosedApp {
    private val main = Handler(Looper.getMainLooper())
    private val end = Runnable { stop() }

    /** Who waits for the end. */
    private val waiting = mutableListOf<() -> Unit>()

    private var engine: FlutterEngine? = null

    /** Runs it, and tells [done] once it is over or has taken too long. */
    fun refresh(context: Context, done: () -> Unit) {
        waiting += done
        if (waiting.size > 1) return
        main.postDelayed(end, Duration.ofMinutes(1).toMillis())
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context)
        loader.ensureInitializationCompleteAsync(context, null, main) {
            if (waiting.isEmpty() || engine != null) return@ensureInitializationCompleteAsync
            val engine = FlutterEngine(context).also { engine = it }
            val messenger = engine.dartExecutor.binaryMessenger
            // The engine still has to answer Dart.
            HomeWidget(context) { main.post(end) }.connect(messenger)
            CrashReports(context).connect(messenger)
            engine.dartExecutor.executeDartEntrypoint(
                DartEntrypoint(loader.findAppBundlePath(), "refreshHomeWidget"),
            )
        }
    }

    /** Leaves the place to the app: both would hold the same session. */
    fun stop() {
        main.removeCallbacks(end)
        engine?.destroy()
        engine = null
        val done = waiting.toList()
        waiting.clear()
        done.forEach { it() }
    }
}
