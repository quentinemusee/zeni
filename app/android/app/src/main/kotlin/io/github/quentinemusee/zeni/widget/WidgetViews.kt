package io.github.quentinemusee.zeni.widget

import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.view.View
import android.widget.RemoteViews
import io.github.quentinemusee.zeni.HomeWidget
import io.github.quentinemusee.zeni.R
import java.time.LocalDate
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The room that the home screen gives to a widget, in dp. */
data class WidgetRoom(val width: Int, val height: Int)

/** Draws a widget: the page of the day, with what its room allows. */
class WidgetViews(private val context: Context) {
    private val density = context.resources.displayMetrics.density

    /** The lines are that much higher for who reads larger letters. */
    private val fontScale = context.resources.configuration.fontScale

    /** A ring may be drawn for both ways to hold the phone. */
    private val rings = mutableMapOf<Any, Pair<Bitmap, Bitmap>>()

    /**
     * What the widget [widgetId] shows on [today]: [content], or the way to
     * the app without it. [spaceId] is the space its user chose there.
     */
    fun draw(
        widgetId: Int,
        content: WidgetContent?,
        spaceId: String?,
        today: LocalDate,
        room: WidgetRoom,
    ): RemoteViews = when (content) {
        null -> message(context.getString(R.string.home_widget_open))
        is WidgetContent.Message -> message(content.text)
        is WidgetContent.Figures -> {
            val space = content.space(spaceId)
            when (val day = space.on(today)) {
                null -> message(content.ended, space)
                else -> page(space, day, room, content.after(space)?.let { widgetId to it })
            }
        }
    }

    private fun message(text: String, space: WidgetSpace? = null) =
        layout(R.layout.home_widget_message).apply {
            setTextViewText(R.id.message, text)
            setOnClickPendingIntent(android.R.id.background, open(space))
        }

    /** [next] is the widget to change, and the space it can show instead. */
    private fun page(
        space: WidgetSpace,
        day: WidgetDay,
        room: WidgetRoom,
        next: Pair<Int, WidgetSpace>?,
    ): RemoteViews {
        // The way to another space must not take the place of the amount.
        val several = next != null && room.width >= 126
        val views = when {
            room.width >= 200 && room.height >= texts() + 28 -> full(space, day, room, several)
            room.width >= 200 -> strip(space, day, room, several)
            // Its texts have to stay within the ring.
            min(room.width, room.height) >= 130 * fontScale -> ring(day, room, several)
            else -> small(space, day, room, several)
        }
        val (shown, hidden) =
            if (day.isNegative) R.id.amount_negative to R.id.amount
            else R.id.amount to R.id.amount_negative
        views.setTextViewText(shown, day.amount)
        views.setViewVisibility(shown, View.VISIBLE)
        views.setViewVisibility(hidden, View.GONE)
        views.setTextViewText(R.id.space, space.name)
        views.show(R.id.switcher, several)
        next?.takeIf { several }?.let { (widgetId, other) ->
            views.setContentDescription(R.id.switcher, "${space.name}. ${other.show}")
            views.setOnClickPendingIntent(
                R.id.switcher,
                HomeWidgetProvider.show(context, widgetId, other.id),
            )
        }
        views.setOnClickPendingIntent(android.R.id.background, open(space))
        return views
    }

    private fun small(space: WidgetSpace, day: WidgetDay, room: WidgetRoom, several: Boolean) =
        layout(R.layout.home_widget_small).apply {
            // Beside the amount.
            val lines = ((room.height - 28) / (16 * fontScale)).toInt()
            // On one line, what the amount is goes without saying. Its age does
            // not, nor does whose it is.
            val label = day.asOf ?: if (several && lines < 2) space.name else day.label
            setLabel(label, day, lines > 0)
            show(R.id.space, several && lines > 1)
        }

    private fun ring(day: WidgetDay, room: WidgetRoom, several: Boolean) =
        layout(R.layout.home_widget_ring).apply {
            val size = min(room.width, room.height) - 2 * 8
            drawRing(day, size)
            setLabel(day.asOf ?: day.label, day)
            show(R.id.space, several)
            val side = px((room.width - 2 * 8 - size * 0.6f) / 2)
            setViewPadding(R.id.inside, side, 0, side, 0)
        }

    private fun strip(space: WidgetSpace, day: WidgetDay, room: WidgetRoom, several: Boolean) =
        layout(R.layout.home_widget_strip).apply {
            drawRing(day, 44)
            setTexts(space, day, room, several, labelled = room.height >= 32 + 16 * fontScale)
            show(R.id.pace, room.height >= texts() + 12)
        }

    private fun full(space: WidgetSpace, day: WidgetDay, room: WidgetRoom, several: Boolean) =
        layout(R.layout.home_widget_full).apply {
            drawRing(day, 64)
            setTexts(space, day, room, several)
            val left = room.height - 12 - max(64f, texts()) - 12
            val row = max(48f, 28 + 18 * fontScale)
            val budgets = day.budgets.take((left / row).toInt())
            removeAllViews(R.id.budgets)
            budgets.forEach { addView(R.id.budgets, budget(space, day, it)) }
            show(R.id.budgets, budgets.isNotEmpty())
            setTextViewText(R.id.note_text, day.note)
            val noted = day.note != null && left >= 16 * fontScale
            show(R.id.note, noted)
            // The end of a long sentence comes after the rest.
            val rest = left - budgets.size * row - if (noted) 16 * fontScale else 0f
            setInt(R.id.pace, "setMaxLines", if (rest >= 16 * fontScale) 2 else 1)
            val side = px(14f)
            val bottom = if (budgets.isEmpty() && !noted) px(12f) else 0
            setViewPadding(android.R.id.background, side, px(12f), side, bottom)
        }

    /** What stands beside a ring. */
    private fun RemoteViews.setTexts(
        space: WidgetSpace,
        day: WidgetDay,
        room: WidgetRoom,
        several: Boolean,
        labelled: Boolean = true,
    ) {
        // Nor must its name.
        val named = room.width >= 290 * fontScale
        show(R.id.space, named)
        val label =
            if (several && !named) "${space.name} · ${day.asOf ?: day.label}" else day.label
        setLabel(label, day, labelled)
        setTextViewText(R.id.pace, day.pace)
    }

    /** Says what the amount is: aloud only, when there is no room to write it. */
    private fun RemoteViews.setLabel(label: String, day: WidgetDay, visible: Boolean = true) {
        setTextViewText(R.id.label, label)
        show(R.id.label, visible)
        if (!visible) setContentDescription(android.R.id.background, "$label. ${day.amount}")
    }

    /** The height of these texts: the amount between two lines. */
    private fun texts() = 32 + 2 * 16 * fontScale

    private fun budget(space: WidgetSpace, day: WidgetDay, budget: WidgetBudget) =
        layout(R.layout.home_widget_budget).apply {
            setTextViewText(R.id.name, budget.name)
            setTextViewText(R.id.left, budget.left)
            val bar = if (budget.status == WidgetStatus.OVER) R.id.bar_over else R.id.bar_ahead
            setViewVisibility(bar, View.VISIBLE)
            setInt(bar, "setSecondaryProgress", (budget.share * 1000).roundToInt())
            setInt(bar, "setProgress", (day.elapsed * 1000).roundToInt())
            setOnClickPendingIntent(R.id.budget, open(space, budget))
        }

    /** [size] in dp. */
    private fun RemoteViews.drawRing(day: WidgetDay, size: Int) {
        val (stroke, today) = rings.getOrPut(Triple(day.share, day.elapsed, size)) {
            val ring = BrushRing(px(size.toFloat()), density)
            ring.stroke(day.share, day.elapsed) to ring.today(day.elapsed)
        }
        val shown = when (day.status) {
            WidgetStatus.ON_TRACK -> R.id.on_track
            WidgetStatus.AHEAD -> R.id.ahead
            WidgetStatus.OVER -> R.id.over
        }
        for (id in listOf(R.id.on_track, R.id.ahead, R.id.over)) show(id, id == shown)
        setImageViewBitmap(shown, stroke)
        setContentDescription(shown, day.statusLabel)
        setImageViewBitmap(R.id.today, today)
    }

    private fun open(space: WidgetSpace?, budget: WidgetBudget? = null): PendingIntent =
        HomeWidget.open(context, space?.id, budget?.id)

    private fun layout(id: Int) = RemoteViews(context.packageName, id)

    private fun RemoteViews.show(id: Int, visible: Boolean) =
        setViewVisibility(id, if (visible) View.VISIBLE else View.GONE)

    private fun px(dp: Float) = (dp * density).roundToInt()
}
