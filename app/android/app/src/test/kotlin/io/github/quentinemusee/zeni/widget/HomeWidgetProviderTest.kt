package io.github.quentinemusee.zeni.widget

import android.app.AlarmManager
import android.app.Application
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.widget.RemoteViews
import android.widget.TextView
import io.github.quentinemusee.zeni.HomeWidget
import io.github.quentinemusee.zeni.R
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadow.api.Shadow
import org.robolectric.shadows.ShadowLooper.idleMainLooper

/** The widget on the home screen, from the day it comes to the day it goes. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [26, 36])
class HomeWidgetProviderTest {
    @get:Rule
    val keys = PhoneKeys()

    private val context: Application = RuntimeEnvironment.getApplication()
    private val manager = AppWidgetManager.getInstance(context)
    private val phone = shadowOf(manager)
    private val alarms = shadowOf(context.getSystemService(AlarmManager::class.java))
    private val jobs = context.getSystemService(JobScheduler::class.java)
    private val widgets = Widgets(context)
    private val today = LocalDate.now()

    @After
    fun closeTheApp() {
        HomeWidget.app = null
    }

    private fun place(): Int =
        phone.createWidget(HomeWidgetProvider::class.java, R.layout.home_widget_message)
            .also { resize(it, 328, 110) }

    private fun resize(widget: Int, width: Int, height: Int) {
        val options = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, width)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, width)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, height)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height)
        }
        manager.updateAppWidgetOptions(widget, options)
        tell(AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED) {
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widget)
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_OPTIONS, options)
        }
    }

    private fun textOf(widget: Int, id: Int): String? =
        phone.getViewFor(widget).findViewById<TextView>(id)?.text?.toString()

    private fun erase(widget: Int) = manager.updateAppWidget(
        widget,
        RemoteViews(context.packageName, R.layout.home_widget_message),
    )

    /** Android or the launcher tells it [action]. */
    private fun tell(action: String, extras: Intent.() -> Unit = {}) {
        val intent = Intent(context, HomeWidgetProvider::class.java).setAction(action)
        HomeWidgetProvider().onReceive(context, intent.apply(extras))
    }

    @Test
    fun offersTheAppUntilThereIsSomethingToShow() {
        val widget = place()
        assertEquals("Tap to open Zeni", textOf(widget, R.id.message))
        // One looks for news now, the other every few hours.
        val (every, now) = jobs.allPendingJobs.sortedBy { it.id }
        assertTrue(every.isPeriodic)
        assertTrue(every.isRequireBatteryNotLow)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) assertTrue(now.isExpedited)
        for (job in listOf(every, now)) {
            assertEquals(JobInfo.NETWORK_TYPE_ANY, job.networkType)
        }

        widgets.show(Example.json(today))
        assertEquals("Disponible", textOf(widget, R.id.label))
        assertFalse(widgets.lackNews())
    }

    @Test
    fun keepsWhatItShowsWhenThePhoneStartsAgain() {
        val widget = place()
        widgets.show(Example.json(today))
        val amount = textOf(widget, R.id.amount)
        jobs.cancelAll()
        erase(widget)
        tell(AppWidgetManager.ACTION_APPWIDGET_UPDATE) {
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, intArrayOf(widget))
        }
        assertEquals(amount, textOf(widget, R.id.amount))
        // Nothing is missing: the next news can wait.
        assertTrue(jobs.allPendingJobs.single().isPeriodic)
    }

    @Test
    fun asksTheAppThatRuns() {
        var asked = 0
        val dart = Dart { method -> if (method == "refresh") asked++ }
        HomeWidget.app = HomeWidget(context).apply { connect(dart) }
        place()
        assertEquals(1, asked)
        assertTrue(jobs.allPendingJobs.single().isPeriodic)
    }

    @Test
    fun eachOneShowsItsOwnSpace() {
        val (first, second) = place() to place()
        widgets.show(Example.json(today))
        phone.getViewFor(first).findViewById<View>(R.id.switcher).performClick()
        idleMainLooper()
        assertEquals("Maison", textOf(first, R.id.space))
        assertEquals("Personnel", textOf(second, R.id.space))
        // It stays there when the app has something new.
        widgets.show(Example.json(today))
        assertEquals("Maison", textOf(first, R.id.space))
        phone.getViewFor(first).findViewById<View>(R.id.switcher).performClick()
        idleMainLooper()
        assertEquals("Personnel", textOf(first, R.id.space))
    }

    @Test
    fun turnsItsPageEachDay() {
        val widget = place()
        // Yesterday, the app gave the pages of the month.
        widgets.show(Example.json(today.minusDays(1)))
        assertEquals("Disponible au 16 déc.", textOf(widget, R.id.label))
        val alarm = alarms.scheduledAlarms.single()
        val midnight = today.plusDays(1).atStartOfDay(ZoneId.systemDefault())
        assertEquals(midnight.toInstant().toEpochMilli(), alarm.triggerAtMs)
        assertEquals(AlarmManager.RTC, alarm.type)

        // The night comes: it draws, and asks for the next one.
        jobs.cancelAll()
        erase(widget)
        alarm.operation!!.send()
        idleMainLooper()
        assertEquals("Disponible au 16 déc.", textOf(widget, R.id.label))
        assertEquals(1, alarms.scheduledAlarms.size)
        assertTrue(jobs.allPendingJobs.isEmpty())
    }

    @Test
    fun asksForNewsOnceTheMonthIsOver() {
        val widget = place()
        widgets.show(Example.json(today.minusDays(40)))
        assertEquals(Example.figures.ended, textOf(widget, R.id.message))
        for (action in listOf(Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED)) {
            jobs.cancelAll()
            tell(action)
            assertFalse(jobs.allPendingJobs.single().isPeriodic)
        }
    }

    @Test
    fun fitsItsNewSize() {
        val widget = place()
        widgets.show(Example.json(today))
        val rows = { phone.getViewFor(widget).findViewById<ViewGroup>(R.id.budgets) }
        assertEquals(0, rows().childCount)
        resize(widget, 328, 190)
        assertEquals(2, rows().childCount)
    }

    @Test
    fun saysNothingThatTheAppHides() {
        val widget = place()
        widgets.show(Example.json(today))
        widgets.show(Example.message("Zeni is locked."))
        assertEquals("Zeni is locked.", textOf(widget, R.id.message))
        assertNull(textOf(widget, R.id.amount))
        // Only the app can change that: nothing looks for news.
        assertFalse(widgets.awaitNews())
        assertFalse(widgets.lackNews())
        widgets.draw()
        assertEquals("Zeni is locked.", textOf(widget, R.id.message))
    }

    @Test
    fun leavesNothingBehind() {
        val widget = place()
        widgets.show(Example.json(today))
        widgets.show(widget, Example.HOME)
        val kept = File(context.noBackupFilesDir, "home_widget")
        assertTrue(kept.exists())
        tell(AppWidgetManager.ACTION_APPWIDGET_DELETED) {
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widget)
        }
        val spaces = context.getSharedPreferences("home_widget", 0)
        assertTrue(spaces.all.isEmpty())
        tell(AppWidgetManager.ACTION_APPWIDGET_DISABLED)
        assertFalse(kept.exists())
        assertTrue(jobs.allPendingJobs.isEmpty())
        assertTrue(alarms.scheduledAlarms.isEmpty())
    }

    @Test
    fun givesNothingToKeepWithoutAWidget() {
        widgets.show(Example.json(today))
        assertFalse(File(context.noBackupFilesDir, "home_widget").exists())
        tell(Intent.ACTION_TIME_CHANGED)
        assertTrue(jobs.allPendingJobs.isEmpty())
        assertTrue(alarms.scheduledAlarms.isEmpty())
    }

    @Test
    fun hasTheAppThatRunsBringTheNews() {
        fun run(): WidgetRefresh = Robolectric.setupService(WidgetRefresh::class.java)
        val job = Shadow.newInstanceOf(JobParameters::class.java)
        var asked = 0
        var answers = true
        val dart = Dart(answers = { answers }) { asked++ }
        HomeWidget.app = HomeWidget(context).apply { connect(dart) }
        place()
        asked = 0

        val service = run()
        assertTrue(service.onStartJob(job))
        assertEquals(1, asked)
        assertTrue(shadowOf(service).isJobFinished)
        assertFalse(shadowOf(service).isRescheduleNeeded)

        // Android waits for the app.
        answers = false
        val slow = run()
        assertTrue(slow.onStartJob(job))
        assertFalse(shadowOf(slow).isJobFinished)
        assertFalse(slow.onStopJob(job))

        // Nobody asks the server for what would stay hidden.
        widgets.show(Example.message("Zeni is locked."))
        asked = 0
        assertFalse(run().onStartJob(job))
        assertEquals(0, asked)
    }
}
