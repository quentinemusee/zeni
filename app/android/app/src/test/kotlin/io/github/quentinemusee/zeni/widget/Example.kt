package io.github.quentinemusee.zeni.widget

import java.time.LocalDate
import org.json.JSONObject

/**
 * What the app gives for the demo household, written by
 * test/contract/home_widget_contract_test.dart.
 */
object Example {
    /** The day it was written for. */
    val DAY: LocalDate = LocalDate.of(2026, 12, 16)

    const val ME = "space-me"
    const val HOME = "space-home"

    /** The same household, had it opened the app on [day]. */
    fun json(day: LocalDate = DAY): String {
        val json = JSONObject(javaClass.getResource("/home_widget.json")!!.readText())
        val spaces = json.getJSONArray("spaces")
        for (i in 0 until spaces.length()) {
            val days = spaces.getJSONObject(i).getJSONArray("days")
            for (j in 0 until days.length()) {
                days.getJSONObject(j).put("date", "${day.plusDays(j.toLong())}")
            }
        }
        return "$json"
    }

    val figures: WidgetContent.Figures by lazy {
        WidgetContent.of(json()) as WidgetContent.Figures
    }

    fun message(text: String): String = "${JSONObject().put("message", text)}"
}
