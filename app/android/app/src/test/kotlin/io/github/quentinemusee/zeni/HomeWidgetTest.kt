package io.github.quentinemusee.zeni

import android.app.Application
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.widget.TextView
import io.github.quentinemusee.zeni.widget.Dart
import io.github.quentinemusee.zeni.widget.Example
import io.github.quentinemusee.zeni.widget.HomeWidgetProvider
import io.github.quentinemusee.zeni.widget.PhoneKeys
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** What the widget and the app tell each other. */
@RunWith(RobolectricTestRunner::class)
class HomeWidgetTest {
    @get:Rule
    val keys = PhoneKeys()

    private val context: Application = RuntimeEnvironment.getApplication()
    private val phone = shadowOf(AppWidgetManager.getInstance(context))
    private val dart = Dart()
    private var isDone = false
    private val widget = HomeWidget(context) { isDone = true }.apply { connect(dart) }

    private fun call(method: String, arguments: Any? = null) =
        dart.call("zeni/home_widget", method, arguments)

    private fun intent(space: String?, budget: String?): Intent =
        shadowOf(HomeWidget.open(context, space, budget)).savedIntent

    @Test
    fun theAppGivesItWhatToShow() {
        assertEquals(false, call("isPlaced"))
        call("show", Example.message("Nobody sees it"))
        val id = phone.createWidget(HomeWidgetProvider::class.java, R.layout.home_widget_message)
        assertEquals(true, call("isPlaced"))
        call("show", Example.message("Zeni is locked."))
        val shown = phone.getViewFor(id).findViewById<TextView>(R.id.message)
        assertEquals("Zeni is locked.", "${shown.text}")
    }

    @Test
    fun theLauncherMayNotOfferIt() {
        phone.setRequestPinAppWidgetSupported(false)
        assertEquals(false, call("add"))
        phone.setRequestPinAppWidgetSupported(true)
        assertEquals(true, call("add"))
        assertEquals(true, call("isPlaced"))
    }

    @Test
    fun theAppTellsWhenItIsDone() {
        assertTrue(!isDone)
        call("done")
        assertTrue(isDone)
    }

    @Test
    fun newsAreOverWithOrWithoutTheApp() {
        var over = 0
        widget.refresh { over++ }
        assertEquals(1, over)
        HomeWidget(context).refresh { over++ }
        assertEquals(2, over)
    }

    @Test
    fun theFirstTouchWaitsForTheApp() {
        widget.open(Intent(Intent.ACTION_MAIN))
        widget.open(intent(Example.ME, "budget-restaurants"))
        assertTrue(dart.events.isEmpty())
        dart.call("zeni/home_widget/opened", "listen")
        val first = mapOf("space" to Example.ME, "budget" to "budget-restaurants")
        assertEquals(listOf<Any?>(first), dart.events)

        widget.open(intent(Example.HOME, null))
        assertEquals(mapOf("space" to Example.HOME, "budget" to null), dart.events.last())
        // Told once.
        dart.call("zeni/home_widget/opened", "cancel")
        dart.call("zeni/home_widget/opened", "listen")
        assertEquals(2, dart.events.size)
        widget.open(Intent(Intent.ACTION_MAIN))
        assertEquals(2, dart.events.size)
    }

    @Test
    fun eachTouchLeadsToItsOwnPlace() {
        val touches = listOf(
            null to null,
            Example.ME to null,
            Example.HOME to null,
            Example.ME to "budget-restaurants",
        ).map { (space, budget) -> HomeWidget.open(context, space, budget) }
        for ((i, one) in touches.withIndex()) {
            for (other in touches.drop(i + 1)) assertNotEquals(one, other)
            assertTrue(shadowOf(one).flags and PendingIntent.FLAG_IMMUTABLE != 0)
            val intent = shadowOf(one).savedIntent
            assertEquals(MainActivity::class.java.name, intent.component?.className)
            // Without a second Zeni above a list of files left open.
            for (flag in listOf(
                Intent.FLAG_ACTIVITY_NEW_TASK,
                Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )) {
                assertEquals(flag, intent.flags and flag)
            }
        }
    }
}
