package io.github.quentinemusee.zeni.widget

import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

/**
 * What the app gives the widget, ready to draw
 * (lib/features/home_widget/presentation/home_widget_reader.dart).
 */
sealed interface WidgetContent {
    /** One sentence: there is no figure, or none that may be seen. */
    data class Message(val text: String) : WidgetContent

    data class Figures(
        /** The space a new widget shows. */
        val shown: String,
        /** What to say once the month is over. */
        val ended: String,
        val spaces: List<WidgetSpace>,
    ) : WidgetContent {
        /** The one a widget shows, as long as its user belongs to it. */
        fun space(id: String?): WidgetSpace =
            spaces.find { it.id == id } ?: spaces.find { it.id == shown } ?: spaces.first()

        /** The one that comes after [space], null when it is alone. */
        fun after(space: WidgetSpace): WidgetSpace? =
            spaces[(spaces.indexOf(space) + 1) % spaces.size].takeIf { it != space }
    }

    companion object {
        /** Null when [json] is not what this version of the widget reads. */
        fun of(json: String?): WidgetContent? = try {
            json?.let { read(JSONObject(it)) }
        } catch (e: Exception) {
            null
        }

        private fun read(json: JSONObject): WidgetContent {
            if (json.has("message")) return Message(json.getString("message"))
            val spaces = json.getJSONArray("spaces").map(::space)
            require(spaces.isNotEmpty())
            return Figures(json.getString("shown"), json.getString("ended"), spaces)
        }

        private fun space(json: JSONObject): WidgetSpace {
            val days = json.getJSONArray("days").map(::day)
            require(days.isNotEmpty())
            return WidgetSpace(
                id = json.getString("id"),
                name = json.getString("name"),
                show = json.getString("show"),
                days = days,
            )
        }

        private fun day(json: JSONObject) = WidgetDay(
            date = LocalDate.parse(json.getString("date")),
            label = json.getString("label"),
            asOf = json.text("asOf"),
            amount = json.getString("amount"),
            isNegative = json.getBoolean("negative"),
            pace = json.getString("pace"),
            share = json.getDouble("share").toFloat(),
            elapsed = json.getDouble("elapsed").toFloat(),
            status = WidgetStatus.of(json.getString("status")),
            statusLabel = json.getString("statusLabel"),
            budgets = json.getJSONArray("budgets").map(::budget),
            note = json.text("note"),
        )

        private fun budget(json: JSONObject) = WidgetBudget(
            id = json.getString("id"),
            name = json.getString("name"),
            left = json.getString("left"),
            share = json.getDouble("share").toFloat(),
            status = WidgetStatus.of(json.getString("status")),
        )

        private fun JSONObject.text(name: String): String? =
            if (isNull(name)) null else getString(name)

        private fun <T> JSONArray.map(read: (JSONObject) -> T): List<T> =
            List(length()) { read(getJSONObject(it)) }
    }
}

/** The month of a space, one page for each day left in it. */
data class WidgetSpace(
    val id: String,
    val name: String,
    /** What the button that leads to it says. */
    val show: String,
    val days: List<WidgetDay>,
) {
    /** The page of [today], null once the month is over. */
    fun on(today: LocalDate): WidgetDay? =
        if (today > days.last().date) null
        else days.lastOrNull { it.date <= today } ?: days.first()
}

/** What the widget says on one day. */
data class WidgetDay(
    val date: LocalDate,
    val label: String,
    /** The day of [amount], when it is not [date]. */
    val asOf: String?,
    val amount: String,
    val isNegative: Boolean,
    val pace: String,
    /** How much of the money of the month is spent, from 0 to 1. */
    val share: Float,
    /** How much of the month is over, from 0 to 1. */
    val elapsed: Float,
    val status: WidgetStatus,
    val statusLabel: String,
    /** Those to watch, the most pressing first. */
    val budgets: List<WidgetBudget>,
    /** What to say when there is none to watch. */
    val note: String?,
)

data class WidgetBudget(
    val id: String,
    val name: String,
    val left: String,
    val share: Float,
    val status: WidgetStatus,
)

/** How the money goes, compared with the month. */
enum class WidgetStatus {
    ON_TRACK,
    AHEAD,
    OVER;

    companion object {
        fun of(name: String): WidgetStatus = when (name) {
            "onTrack" -> ON_TRACK
            "ahead" -> AHEAD
            "over" -> OVER
            else -> throw IllegalArgumentException(name)
        }
    }
}
