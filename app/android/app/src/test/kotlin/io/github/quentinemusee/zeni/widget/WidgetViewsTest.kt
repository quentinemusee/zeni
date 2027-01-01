package io.github.quentinemusee.zeni.widget

import android.app.Application
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.TextView
import io.github.quentinemusee.zeni.R
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What the widget says in each size, and where each part of it leads. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [26, 36], qualifiers = "fr-w411dp-h891dp-420dpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class WidgetViewsTest {
    private val context: Application = RuntimeEnvironment.getApplication()
    private val me = Example.figures.spaces.first()
    private val alone = Example.figures.copy(spaces = listOf(me))
    private val tomorrow = Example.DAY.plusDays(1)

    private fun show(
        width: Int,
        height: Int,
        content: WidgetContent? = Example.figures,
        space: String? = null,
        today: LocalDate = Example.DAY,
    ): View {
        val room = WidgetRoom(width, height)
        val views = WidgetViews(context).draw(7, content, space, today, room)
        val parent = FrameLayout(context)
        val view = views.apply(context, parent)
        parent.addView(view)
        val density = context.resources.displayMetrics.density
        fun exactly(dp: Int) =
            View.MeasureSpec.makeMeasureSpec((dp * density).toInt(), View.MeasureSpec.EXACTLY)
        parent.measure(exactly(width), exactly(height))
        parent.layout(0, 0, parent.measuredWidth, parent.measuredHeight)
        return view
    }

    private fun View.shown(): List<View> = when {
        visibility != View.VISIBLE -> emptyList()
        this is ViewGroup -> listOf(this) + (0 until childCount).flatMap { getChildAt(it).shown() }
        else -> listOf(this)
    }

    private fun View.texts(): List<String> =
        shown().filterIsInstance<TextView>().map { plain(it.text) }

    /** Without the spaces that hold a number together. */
    private fun plain(text: CharSequence) = "$text".replace(Regex("[\\u202f\\u00a0]"), " ")

    /** The label that a screen reader reads on what is shown. */
    private fun View.described(): List<String> =
        shown().mapNotNull { it.contentDescription }.map(::plain)

    /** Where a touch on [view] leads. */
    private fun touch(view: View): Pair<String?, String?> {
        assertTrue(view.performClick())
        val intent = shadowOf(context).nextStartedActivity
        return intent.getStringExtra("space") to intent.getStringExtra("budget")
    }

    @Test
    fun hasRoomForTheBudgetsToWatch() {
        val view = show(328, 190)
        assertEquals(
            listOf(
                "Disponible", "1 397,36 €", "Personnel", "≈ 29 € par jour pour tenir le budget",
                "Restaurants", "Dépassé de 5 €", "Transport", "Reste 50 €",
            ),
            view.texts(),
        )
        assertEquals(
            listOf("Plus vite que le mois", "Personnel. Montrer Maison"),
            view.described(),
        )
        val (restaurants, transport) = view.shown().filterIsInstance<ProgressBar>()
        assertEquals(R.id.bar_over, restaurants.id)
        assertEquals(1000, restaurants.secondaryProgress)
        assertEquals(R.id.bar_ahead, transport.id)
        assertEquals(724, transport.secondaryProgress)
        assertEquals(516, transport.progress)
    }

    @Test
    fun saysLessInLessRoom() {
        assertEquals(
            listOf("Disponible", "1 397,36 €", "Personnel", "≈ 29 € par jour pour tenir le budget"),
            show(328, 110).texts(),
        )
        assertEquals(listOf("Disponible", "1 397,36 €", "Personnel"), show(328, 60).texts())
        assertEquals(listOf("Personnel · Disponible", "1 397,36 €"), show(230, 60).texts())
        assertEquals(listOf("Disponible", "1 397,36 €", "Personnel"), show(156, 190).texts())
        assertEquals(listOf("Disponible", "1 397,36 €", "Personnel"), show(156, 80).texts())
        assertEquals(listOf("Personnel", "1 397,36 €"), show(130, 50).texts())
    }

    @Test
    fun saysHowOldItIs() {
        assertTrue("Disponible au 16 déc." in show(328, 190, today = tomorrow).texts())
        assertTrue("Au 16 déc." in show(156, 190, today = tomorrow).texts())
        assertEquals(listOf("Au 16 déc.", "1 397,36 €"), show(130, 50, today = tomorrow).texts())
    }

    @Test
    fun offersNoOtherSpaceToWhoHasOne() {
        for ((width, height) in SIZES) {
            val view = show(width, height, alone)
            assertEquals(View.GONE, view.findViewById<View>(R.id.switcher).visibility)
            assertTrue("Personnel" !in "${view.texts()}")
            assertTrue("Disponible" in "${view.texts()}${view.described()}")
        }
    }

    @Test
    fun tellsThatTheBudgetsAreFine() {
        val fine = me.copy(
            days = me.days.map { it.copy(budgets = emptyList(), note = "Vos budgets tiennent") },
        )
        val content = alone.copy(spaces = listOf(fine))
        assertEquals("Vos budgets tiennent", show(328, 190, content).texts().last())
        assertTrue("Vos budgets tiennent" !in show(328, 100, content).texts())
    }

    @Test
    fun showsADebtInRed() {
        val debt = me.copy(days = me.days.map { it.copy(amount = "-12 €", isNegative = true) })
        for ((width, height) in SIZES) {
            val view = show(width, height, alone.copy(spaces = listOf(debt)))
            val red = view.findViewById<TextView>(R.id.amount_negative)
            assertEquals("-12 €", "${red.text}")
            assertEquals(context.getColor(R.color.error), red.currentTextColor)
            assertTrue(view.findViewById<View>(R.id.amount) !in view.shown())
        }
    }

    @Test
    fun cutsNothingOfWhatItSays() {
        val far = tomorrow.plusDays(4)
        val cut = mutableListOf<String>()
        for (font in listOf(1f, 1.3f, 2f)) {
            RuntimeEnvironment.setFontScale(font)
            for ((width, height) in SIZES) for (space in listOf(Example.ME, Example.HOME)) {
                val view = show(width, height, space = space, today = far)
                val place = "${width}x$height at $font"
                for (shown in view.shown().filterIsInstance<TextView>()) {
                    val isWhole = shown.width > 0 && shown.layout.height <= shown.height &&
                        shown.isInside(view)
                    if (!isWhole) cut += "$place: ${shown.text}"
                }
                val amount = view.findViewById<TextView>(R.id.amount)
                if (amount.lineCount != 1) cut += "$place: ${amount.text} on several lines"
            }
        }
        assertEquals(emptyList<String>(), cut)
    }

    @Test
    fun endsALongSentenceWhenThereIsRoom() {
        fun lines(width: Int, height: Int): List<Int> {
            val text = show(width, height).findViewById<TextView>(R.id.pace).layout
            return (0 until text.lineCount).map(text::getEllipsisCount)
        }
        assertEquals(listOf(0), lines(328, 110))
        assertEquals(listOf(0, 0), lines(230, 110))
        // The budgets to watch come first.
        val (cut) = lines(230, 190)
        assertTrue(cut > 0)
        assertTrue("Transport" in show(230, 190).texts())
    }

    @Test
    fun tellsAloudWhatItHasNoRoomToWrite() {
        for ((width, height) in listOf(328 to 40, 156 to 40)) {
            val view = show(width, height, alone)
            assertEquals(listOf("1 397,36 €"), view.texts())
            assertEquals("Disponible. 1 397,36 €", view.described().first())
        }
    }

    private fun View.isInside(root: View): Boolean {
        var top = 0
        var view = this
        while (view != root) {
            top += view.top
            view = view.parent as View
        }
        return top >= 0 && top + height <= root.height
    }

    @Test
    fun saysOneSentenceWithoutFigures() {
        for ((width, height) in SIZES) {
            assertEquals(listOf("Touchez pour ouvrir Zeni"), show(width, height, null).texts())
            val locked = show(width, height, WidgetContent.Message("Zeni est verrouillé."))
            assertEquals(listOf("Zeni est verrouillé."), locked.texts())
            assertEquals(null to null, touch(locked))
        }
        val over = show(328, 190, today = LocalDate.of(2027, 1, 1))
        assertEquals(listOf(plain(Example.figures.ended)), over.texts())
        assertEquals(Example.ME to null, touch(over))
    }

    @Test
    fun leadsToWhatIsTouched() {
        val view = show(328, 190)
        assertEquals(Example.ME to null, touch(view))
        val rows = view.findViewById<ViewGroup>(R.id.budgets)
        assertEquals(Example.ME to "budget-restaurants", touch(rows.getChildAt(0)))
        assertEquals(Example.ME to "budget-transport", touch(rows.getChildAt(1)))
        val home = show(328, 190, space = Example.HOME)
        assertEquals(Example.HOME to null, touch(home))
        assertNull(shadowOf(context).nextStartedActivity)
        // The first one still leads to its own space.
        assertEquals(Example.ME to null, touch(view))
    }

    private companion object {
        val SIZES = listOf(
            328 to 190, 328 to 110, 328 to 92, 328 to 60, 230 to 110, 200 to 200, 200 to 40,
            156 to 190, 130 to 130, 156 to 80, 110 to 190, 110 to 40,
        )
    }
}
