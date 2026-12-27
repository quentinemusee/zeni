package io.github.quentinemusee.zeni.widget

import android.app.Application
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.view.View
import android.widget.FrameLayout
import io.github.quentinemusee.zeni.R
import java.io.File
import java.time.LocalDate
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * What the widget looks like, compared with images. After a change that is
 * wanted, take them again and look at them:
 * `UPDATE_PICTURES=1 ./gradlew :app:testDevDebugUnitTest --rerun --tests '*Pictures*'`.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class WidgetPicturesTest {
    private val context: Application = RuntimeEnvironment.getApplication()
    private val density = context.resources.displayMetrics.density

    private fun px(dp: Int) = (dp * density).toInt()

    @Test
    @Config(qualifiers = "fr-w411dp-h891dp-xhdpi")
    fun light() = compare(sheet(background = 0xff7a8fa6), "$PICTURES/home_widget_light.png")

    @Test
    @Config(qualifiers = "fr-w411dp-h891dp-night-xhdpi")
    fun dark() = compare(sheet(background = 0xff202830), "$PICTURES/home_widget_dark.png")

    /** What the list of widgets shows before Android 12, that draws a layout. */
    @Test
    @Config(qualifiers = "en-w411dp-h891dp-xhdpi")
    fun preview() = compare(example(), "$DRAWABLES-xhdpi/home_widget_preview.png")

    @Test
    @Config(qualifiers = "fr-w411dp-h891dp-xhdpi")
    fun frenchPreview() = compare(example(), "$DRAWABLES-fr-xhdpi/home_widget_preview.png")

    private fun example() = image(328, 190) { canvas ->
        val parent = FrameLayout(context)
        View.inflate(context, R.layout.home_widget_preview, parent)
        canvas.draw(parent, 328, 190)
    }

    /** Every size, for both spaces, on a day without news for the second. */
    private fun sheet(background: Long) = image(2 * 360, 1102) { canvas ->
        canvas.drawColor(background.toInt())
        for ((i, space) in Example.figures.spaces.withIndex()) {
            val day = Example.DAY.plusDays(i.toLong())
            for ((width, height, x, y) in PLACES) {
                canvas.save()
                canvas.translate(px(i * 360 + x).toFloat(), px(y).toFloat())
                canvas.draw(widget(space.id, day, WidgetRoom(width, height)), width, height)
                canvas.restore()
            }
        }
    }

    private fun widget(space: String, day: LocalDate, room: WidgetRoom): View {
        val views = WidgetViews(context).draw(1, Example.figures, space, day, room)
        val parent = FrameLayout(context)
        parent.addView(views.apply(context, parent))
        return parent
    }

    private fun image(width: Int, height: Int, draw: (Canvas) -> Unit): Bitmap =
        Bitmap.createBitmap(px(width), px(height), Bitmap.Config.ARGB_8888)
            .also { draw(Canvas(it)) }

    private fun Canvas.draw(view: View, width: Int, height: Int) {
        view.measure(
            View.MeasureSpec.makeMeasureSpec(px(width), View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(px(height), View.MeasureSpec.EXACTLY),
        )
        view.layout(0, 0, view.measuredWidth, view.measuredHeight)
        view.draw(this)
    }

    private fun compare(image: Bitmap, path: String) {
        if (System.getenv("UPDATE_PICTURES") != null) return image.save(File(path))
        val expected = BitmapFactory.decodeFile(
            path,
            BitmapFactory.Options().apply { inScaled = false },
        )
        assertEquals(expected.width to expected.height, image.width to image.height)
        val different = expected.pixels().zip(image.pixels()).count { (a, b) -> !alike(a, b) }
        // The edges of a letter may change from one computer to the next.
        val share = different.toDouble() / (image.width * image.height)
        if (share < 0.005) return
        val actual = File("../../build/widget", File(path).name)
        image.save(actual)
        fail("$path differs by ${share * 100} %: see ${actual.canonicalPath}")
    }

    private fun Bitmap.save(file: File) {
        file.parentFile!!.mkdirs()
        file.outputStream().use { compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    private fun Bitmap.pixels(): List<Int> =
        IntArray(width * height).also { getPixels(it, 0, width, 0, 0, width, height) }.asList()

    private fun alike(a: Int, b: Int) = listOf(Color::alpha, Color::red, Color::green, Color::blue)
        .all { abs(it(a) - it(b)) <= 24 }

    private data class Place(val width: Int, val height: Int, val x: Int, val y: Int)

    private companion object {
        const val PICTURES = "src/test/pictures"
        const val DRAWABLES = "src/main/res/drawable"

        val PLACES = listOf(
            Place(328, 190, 16, 16),
            Place(328, 240, 16, 222),
            Place(328, 110, 16, 478),
            Place(328, 80, 16, 604),
            Place(328, 60, 16, 700),
            Place(156, 190, 16, 776),
            Place(156, 80, 188, 776),
            Place(130, 50, 188, 872),
            Place(230, 104, 16, 982),
        )
    }
}
