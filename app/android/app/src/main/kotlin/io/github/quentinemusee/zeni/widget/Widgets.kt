package io.github.quentinemusee.zeni.widget

import android.app.AlarmManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import java.time.Clock
import java.time.Duration
import java.time.LocalDate

/** The widgets that are on the home screen, and what they show. */
class Widgets(private val context: Context, private val clock: Clock = Clock.systemDefaultZone()) {
    private val manager = AppWidgetManager.getInstance(context)
    private val provider = ComponentName(context, HomeWidgetProvider::class.java)
    private val store = WidgetStore(context)

    /** The space that the user chose on each widget. */
    private val spaces = context.getSharedPreferences("home_widget", Context.MODE_PRIVATE)

    fun ids(): IntArray = manager.getAppWidgetIds(provider)

    /** Has the launcher offer to add one. Returns whether it can. */
    fun add(): Boolean =
        manager.isRequestPinAppWidgetSupported && manager.requestPinAppWidget(provider, null, null)

    /** Shows what the app gives, until the next time. */
    fun show(json: String) {
        // The last one may just have gone.
        val ids = ids()
        if (ids.isEmpty()) return
        store.write(json)
        draw(ids, WidgetContent.of(json))
        // Android forgets it when the user stops the app in its settings.
        WidgetRefresh.everyFewHours(context)
    }

    /** Has the widget [id] show another space. */
    fun show(id: Int, space: String) {
        spaces.edit().putString(id.toString(), space).apply()
        draw(intArrayOf(id))
    }

    /** Draws again what is known: the day, the size or the phone changed. */
    fun draw(ids: IntArray = ids()) = draw(ids, WidgetContent.of(store.read()))

    /**
     * Whether the server may have something new to show. After a message, only
     * the app has: it is locked, or nobody is signed in.
     */
    fun awaitNews(): Boolean = WidgetContent.of(store.read()) !is WidgetContent.Message

    /** Whether there is nothing to show for today. */
    fun lackNews(): Boolean = when (val content = WidgetContent.of(store.read())) {
        null -> true
        is WidgetContent.Message -> false
        is WidgetContent.Figures -> content.spaces.any { it.on(today()) == null }
    }

    /** The widgets [ids] left the home screen. */
    fun forget(ids: IntArray) {
        val edit = spaces.edit()
        for (id in ids) edit.remove(id.toString())
        edit.apply()
    }

    /** None is left: nothing has to be kept for them. */
    fun forgetAll() {
        store.clear()
        spaces.edit().clear().apply()
        context.getSystemService(AlarmManager::class.java)
            .cancel(HomeWidgetProvider.newDay(context))
    }

    private fun draw(ids: IntArray, content: WidgetContent?) {
        if (ids.isEmpty()) return
        val views = WidgetViews(context)
        val today = today()
        for (id in ids) {
            val space = spaces.getString(id.toString(), null)
            val options = manager.getAppWidgetOptions(id)
            fun room(width: String, height: String) = WidgetRoom(
                options.getInt(width).takeIf { it > 0 } ?: 250,
                options.getInt(height).takeIf { it > 0 } ?: 110,
            )
            val landscape = room(
                AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,
                AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
            )
            val portrait = room(
                AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,
                AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
            )
            manager.updateAppWidget(
                id,
                RemoteViews(
                    views.draw(id, content, space, today, landscape),
                    views.draw(id, content, space, today, portrait),
                ),
            )
        }
        if (content is WidgetContent.Figures) awaitNewDay()
    }

    private fun today(): LocalDate = LocalDate.now(clock)

    /** Each day has its page. The phone is not woken up to turn it. */
    private fun awaitNewDay() {
        val midnight = today().plusDays(1).atStartOfDay(clock.zone).toInstant()
        context.getSystemService(AlarmManager::class.java).setWindow(
            AlarmManager.RTC,
            midnight.toEpochMilli(),
            Duration.ofMinutes(10).toMillis(),
            HomeWidgetProvider.newDay(context),
        )
    }
}
