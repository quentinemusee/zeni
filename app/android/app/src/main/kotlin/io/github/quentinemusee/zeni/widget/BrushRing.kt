package io.github.quentinemusee.zeni.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * The month as one brush stroke, as the app draws it
 * (lib/core/ui/brush_ring.dart): the stroke is what is spent, the notch is
 * today.
 *
 * Both are white: the layouts give their colors, which then follow the dark
 * theme. The ring under them is home_widget_track.xml, with the same [RADIUS].
 */
class BrushRing(
    /** The width and the height of the images, in pixels. */
    private val size: Int,
    density: Float,
) {
    private val radius = size * RADIUS
    private val width = size * 0.11f
    private val notch = max(2 * density, size * 0.022f)
    private val gap = 1.5f * density

    /** What is spent, with room for the notch at [elapsed]. */
    fun stroke(share: Float, elapsed: Float): Bitmap = image { canvas ->
        if (share <= 0) return@image
        val sweep = 2 * PI.toFloat() * min(share, 1f)
        val end = drawStroke(canvas, sweep)
        val erase = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OUT)
        }
        if (sweep >= PI / 3) {
            // The hairs of the brush part at the end of a long stroke.
            erase.strokeWidth = width * 0.064f
            for ((offset, length, alpha) in HAIRS) {
                erase.alpha = alpha
                val around = radius + offset * end
                val center = size / 2f
                canvas.drawArc(
                    center - around,
                    center - around,
                    center + around,
                    center + around,
                    degrees(sweep - length) - 90,
                    degrees(length - 0.05f),
                    false,
                    erase,
                )
            }
        }
        erase.alpha = 255
        erase.strokeWidth = notch + 2 * gap
        drawNotch(canvas, elapsed, erase)
    }

    /** Where the month stands, once [elapsed] of it is over. */
    fun today(elapsed: Float): Bitmap = image { canvas ->
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            strokeCap = Paint.Cap.ROUND
            strokeWidth = notch
        }
        drawNotch(canvas, elapsed, paint)
    }

    private fun image(draw: (Canvas) -> Unit): Bitmap =
        Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also { draw(Canvas(it)) }

    /** Full where it starts, drier where it stops. Returns its last width. */
    private fun drawStroke(canvas: Canvas, sweep: Float): Float {
        // One step every two degrees keeps the edges smooth.
        val steps = max(2, ceil(sweep / (PI / 90)).toInt())
        val halves = FloatArray(steps + 1) {
            val along = sweep * it / steps
            val grain = 1 + 0.035f * sin(along * 3.1f + 0.6f) + 0.02f * sin(along * 7.3f)
            width * (1 - 0.32f * along / (2 * PI.toFloat())) * grain / 2
        }
        val center = size / 2f
        val path = Path()
        fun point(step: Int, side: Int, move: Boolean = false) {
            val angle = sweep * step / steps - PI.toFloat() / 2
            val distance = radius + side * halves[step]
            val x = center + cos(angle) * distance
            val y = center + sin(angle) * distance
            if (move) path.moveTo(x, y) else path.lineTo(x, y)
        }
        for (step in 0..steps) point(step, side = 1, move = step == 0)
        for (step in steps downTo 0) point(step, side = -1)
        path.close()
        // The brush leaves a round mark at both ends.
        for (step in listOf(0, steps)) {
            val angle = sweep * step / steps - PI.toFloat() / 2
            path.addCircle(
                center + cos(angle) * radius,
                center + sin(angle) * radius,
                halves[step],
                Path.Direction.CW,
            )
        }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        canvas.drawPath(path, paint)
        return 2 * halves[steps]
    }

    private fun drawNotch(canvas: Canvas, elapsed: Float, paint: Paint) {
        val angle = 2 * PI.toFloat() * elapsed - PI.toFloat() / 2
        val center = size / 2f
        val half = width * 0.68f
        canvas.drawLine(
            center + cos(angle) * (radius - half),
            center + sin(angle) * (radius - half),
            center + cos(angle) * (radius + half),
            center + sin(angle) * (radius + half),
            paint,
        )
    }

    private companion object {
        /** Of the middle of the stroke, compared with the size of the image. */
        const val RADIUS = 0.41f

        /** Offset, length and strength of what the brush leaves bare. */
        val HAIRS = listOf(Triple(-0.22f, 0.34f, 128), Triple(0.16f, 0.24f, 153))

        fun degrees(angle: Float) = angle * 180 / PI.toFloat()
    }
}
