package io.github.quentinemusee.zeni.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.github.quentinemusee.zeni.HomeWidget

/** What Android and the launcher tell of the widgets on the home screen. */
class HomeWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            SHOW -> {
                val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 0)
                intent.getStringExtra(SPACE)?.let { Widgets(context).show(id, it) }
            }
            NEW_DAY, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> {
                val widgets = Widgets(context)
                if (widgets.ids().isEmpty()) return
                widgets.draw()
                if (widgets.lackNews()) WidgetRefresh.soon(context)
            }
            else -> super.onReceive(context, intent)
        }
    }

    /** One was added, the phone started again, or there is a new Zeni. */
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val widgets = Widgets(context)
        widgets.draw(ids)
        WidgetRefresh.everyFewHours(context)
        val app = HomeWidget.app
        when {
            app != null -> app.refresh()
            widgets.lackNews() -> WidgetRefresh.soon(context)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = Widgets(context).draw(intArrayOf(id))

    override fun onDeleted(context: Context, ids: IntArray) = Widgets(context).forget(ids)

    override fun onDisabled(context: Context) {
        Widgets(context).forgetAll()
        WidgetRefresh.stop(context)
    }

    companion object {
        private const val SHOW = "io.github.quentinemusee.zeni.widget.SHOW"
        private const val NEW_DAY = "io.github.quentinemusee.zeni.widget.NEW_DAY"
        private const val SPACE = "space"

        /** Has the widget [id] show [space]. */
        fun show(context: Context, id: Int, space: String): PendingIntent = tell(
            context,
            id,
            intent(context, SHOW)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                .putExtra(SPACE, space),
        )

        /** Has the widgets turn their page. */
        fun newDay(context: Context): PendingIntent = tell(context, 0, intent(context, NEW_DAY))

        private fun intent(context: Context, action: String) =
            Intent(context, HomeWidgetProvider::class.java).setAction(action)

        private fun tell(context: Context, code: Int, intent: Intent): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                code,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
    }
}
