package io.github.quentinemusee.zeni.widget

import java.time.LocalDate
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the widget understands of what the app gives it. */
@RunWith(RobolectricTestRunner::class)
class WidgetContentTest {
    private val content = Example.figures

    @Test
    fun readsWhatTheAppWrites() {
        assertEquals(listOf(Example.ME, Example.HOME), content.spaces.map { it.id })
        assertEquals(Example.ME, content.shown)
        val day = content.spaces.first().on(Example.DAY)!!
        assertEquals("Disponible", day.label)
        assertEquals(WidgetStatus.AHEAD, day.status)
        assertTrue(day.amount, day.amount.endsWith("€"))
        assertTrue(day.share > day.elapsed)
        assertEquals(listOf("Restaurants", "Transport"), day.budgets.map { it.name })
        assertEquals(WidgetStatus.OVER, day.budgets.first().status)
        assertNull(day.note)
    }

    @Test
    fun hasAPageForEachDay() {
        val space = content.spaces.first()
        val last = space.days.last().date
        assertEquals(LocalDate.of(2026, 12, 31), last)
        assertEquals(last, space.on(last)?.date)
        assertNull(space.on(last.plusDays(1)))
        // The clock of the phone may go back.
        assertEquals(Example.DAY, space.on(Example.DAY.minusDays(3))?.date)
    }

    @Test
    fun showsASpaceOfItsUser() {
        val (me, home) = content.spaces
        assertEquals(home, content.space(Example.HOME))
        assertEquals(me, content.space(null))
        assertEquals(me, content.space("space-left"))
        assertEquals(home, content.after(me))
        assertEquals(me, content.after(home))
        assertNull(content.copy(spaces = listOf(me)).after(me))
    }

    @Test
    fun ignoresWhatItCannotRead() {
        assertEquals(WidgetContent.Message("Zeni"), WidgetContent.of(Example.message("Zeni")))
        val unknown = JSONObject(Example.json()).apply { remove("spaces") }
        for (text in listOf(null, "", "{}", "[]", "$unknown")) assertNull(WidgetContent.of(text))
        assertNull(WidgetContent.of(Example.json().replace("\"ahead\"", "\"unknown\"")))
    }
}
