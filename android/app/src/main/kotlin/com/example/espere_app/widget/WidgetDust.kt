package com.example.espere_app.widget

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.net.Uri
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.animation.LinearInterpolator
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.random.Random

/** Which widget the + belongs to, and the size (dp) its card is drawn at. */
class WidgetSpot(val id: Int, val width: Float, val height: Float, val shape: WidgetShape) {
    fun uri(): Uri = Uri.parse("espere-widget:/$id/$width/$height/${shape.name}")

    companion object {
        fun of(uri: Uri?): WidgetSpot? = try {
            val p = uri!!.pathSegments
            WidgetSpot(p[0].toInt(), p[1].toFloat(), p[2].toFloat(), WidgetShape.valueOf(p[3]))
        } catch (_: Exception) {
            null
        }
    }
}

/**
 * The app's edit animation (lib/widgets/morph_text.dart: the same times and drift) on the widget. A
 * widget can't move by itself, so the slip's screen draws the numbers over it, in the same place:
 * only the characters that change break into dust and the new ones gather; the bars grow.
 */
@SuppressLint("ViewConstructor")
class WidgetDust(
    context: Context,
    private val card: RectF,
    private val spot: WidgetSpot,
    private val old: WidgetNumbers,
    private val new: WidgetNumbers,
    saved: Double
) : View(context) {
    companion object {
        private const val OUT = 760L
        private const val IN = 720L
        private const val SPLIT = OUT / (OUT + IN).toFloat()
        private const val CELL = 2f

        /** Settings → Look → Edit animation. */
        fun wanted(context: Context) =
            context.getSharedPreferences(WidgetNumbers.FLUTTER_PREFS, Context.MODE_PRIVATE).getBoolean("flutter.enable_edit_anim", true)
    }

    private val sx = card.width() / spot.width
    private val sy = card.height() / spot.height
    private val bars = WidgetPainter(context, old, saved)
    private val was = pieces(WidgetPainter(context, old, null))
    private val now = pieces(WidgetPainter(context, new, saved))
    private val gone by lazy { grains(was, now, true) }
    private val come by lazy { grains(now, was, false) }
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val unused = ArrayList<Piece>()
    private var t = 0f
    private var lastTick = 0L
    private var run: ValueAnimator? = null

    /** Where today's amount is, in the slip's screen. */
    val amount: RectF = RectF(was.firstOrNull { it.key == "today" }?.box ?: RectF(0f, 0f, spot.width, spot.height)).apply {
        was.firstOrNull { it.key == "sign" }?.let { left = it.box.left }
        set(card.left + left * sx, card.top + top * sy, card.left + right * sx, card.top + bottom * sy)
    }

    private fun pieces(p: WidgetPainter) = ArrayList<Piece>().also {
        p.draw(Canvas(Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888)), spot.width, spot.height, spot.shape, it)
    }

    fun play(done: () -> Unit) {
        gone // cut before the first frame
        run = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = OUT + IN
            interpolator = LinearInterpolator()
            addUpdateListener {
                t = it.animatedValue as Float
                // Only while grains move, as in the app.
                if (t < SPLIT * 0.92f || (t > SPLIT && t < SPLIT + (1 - SPLIT) * 0.9f)) tick()
                invalidate()
            }
            addListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) = done()
            })
            start()
        }
    }

    /** To the end at once. Before [play] there is nothing to skip. */
    fun skip() {
        run?.end()
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        run?.removeAllListeners()
        run?.cancel()
    }

    private fun tick() {
        val at = SystemClock.uptimeMillis()
        if (at - lastTick < 50) return
        lastTick = at
        performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    override fun onDraw(canvas: Canvas) {
        canvas.save()
        canvas.translate(card.left, card.top)
        canvas.scale(sx, sy)
        val e = 1 - (1 - t) * (1 - t) * (1 - t)
        bars.n = between(e)
        unused.clear()
        bars.draw(canvas, spot.width, spot.height, spot.shape, unused)
        val out = t < SPLIT
        val from = if (out) was else now
        for (p in from) still(canvas, p, (if (out) now else was).firstOrNull { it.key == p.key }, if (out) e else e - 1)
        val part = if (out) t / SPLIT else (t - SPLIT) / (1 - SPLIT)
        for (g in if (out) gone else come) g.draw(canvas, part)
        canvas.restore()
    }

    private fun between(e: Float): WidgetNumbers {
        fun mix(a: Double, b: Double) = a + (b - a) * e
        return new.copy(
            today = mix(old.today, new.today),
            week = new.week.mapIndexed { i, d -> d.first to mix(old.week.getOrNull(i)?.second ?: d.second, d.second) }
        )
    }

    /** The part of a piece that stays: all of it when its words are the same (it may slide a little). */
    private fun still(canvas: Canvas, p: Piece, other: Piece?, moved: Float) {
        if (other?.value == p.value) {
            canvas.save()
            canvas.translate((other.box.left - p.box.left) * abs(moved), (other.box.top - p.box.top) * abs(moved))
            p.draw(canvas)
            canvas.restore()
            return
        }
        // Nothing has left yet: whole.
        if (t == 0f) return p.draw(canvas)
        val cut = changed(p, other)
        if (cut.left <= p.box.left && cut.right >= p.box.right) return
        for ((a, b) in listOf(p.box.left - 2f to cut.left, cut.right to p.box.right + 2f)) {
            if (b <= a) continue
            canvas.save()
            canvas.clipRect(a, p.box.top - 4f, b, p.box.bottom + 4f)
            p.draw(canvas)
            canvas.restore()
        }
    }

    /** Where the characters that differ are: between the common start and the common end. */
    private fun changed(p: Piece, other: Piece?): RectF {
        val all = RectF(p.box)
        val at = p.at
        if (other == null || at == null || abs(p.box.left - other.box.left) > 0.5f || abs(p.box.height() - other.box.height()) > 0.5f) return all
        val a = p.value
        val b = other.value
        var start = 0
        while (start < min(a.length, b.length) && a[start] == b[start]) start++
        var end = 0
        while (end < min(a.length, b.length) - start && a[a.length - 1 - end] == b[b.length - 1 - end]) end++
        all.left = at(start)
        all.right = at(a.length - end)
        return all
    }

    private fun grains(from: List<Piece>, to: List<Piece>, out: Boolean) = from.mapNotNull { p ->
        val other = to.firstOrNull { it.key == p.key }
        if (other?.value == p.value) null else changed(p, other).takeIf { it.width() > 0.1f }?.let { Grains(p, it, out) }
    }

    /** The changed part of one piece, cut into small squares that drift. */
    private inner class Grains(p: Piece, box: RectF, private val out: Boolean) {
        private val picture: Bitmap
        private val src = ArrayList<Rect>()
        private val move = ArrayList<FloatArray>() // x, y, away x, away y, delay, length, spin

        init {
            val area = RectF(box.left, box.top - 1, box.right, box.bottom + 1)
            val w = max(1, ceil(area.width() * sx).toInt())
            val h = max(1, ceil(area.height() * sy).toInt())
            picture = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            Canvas(picture).apply {
                scale(sx, sy)
                translate(-area.left, -area.top)
                p.draw(this)
            }
            val px = IntArray(w * h).also { picture.getPixels(it, 0, w, 0, 0, w, h) }
            val cols = ceil(area.width() / CELL).toInt()
            val rows = ceil(area.height() / CELL).toInt()
            fun r() = Random.nextFloat()
            for (row in 0 until rows) for (col in 0 until cols) {
                val c = Rect(
                    (col * CELL * sx).toInt(), (row * CELL * sy).toInt(),
                    min(w, ((col + 1) * CELL * sx).toInt()), min(h, ((row + 1) * CELL * sy).toInt())
                )
                if (c.isEmpty || (c.top until c.bottom).all { y -> (c.left until c.right).all { x -> Color.alpha(px[y * w + x]) == 0 } }) continue
                val x = area.left + c.left / sx
                val y = area.top + c.top / sy
                val f = col / max(1f, cols.toFloat())
                src.add(c)
                move.add(
                    if (out) floatArrayOf(x, y, 14 + r() * 30, -8 - r() * 26, f * .55f + r() * .12f, .3f + r() * .3f, (r() - .5f) * 6)
                    else floatArrayOf(x, y, -12 - r() * 28, 6 + r() * 22, f * .45f + r() * .12f, .35f + r() * .2f, (r() - .5f) * 6)
                )
            }
        }

        private val dst = RectF()

        fun draw(canvas: Canvas, t: Float) {
            for (i in src.indices) {
                val m = move[i]
                val k = ((t - m[4]) / m[5]).coerceIn(0f, 1f)
                if (if (out) k >= 1f else k <= 0f) continue
                val far = if (out) k * k else (1 - k) * (1 - k) * (1 - k)
                val size = if (out) 1 - k * .5f else .5f + k * .5f
                val w = src[i].width() / sx
                val h = src[i].height() / sy
                paint.alpha = ((if (out) 1 - k else k) * 255).toInt()
                dst.set(-w / 2, -h / 2, w / 2, h / 2)
                canvas.save()
                canvas.translate(m[0] + m[2] * far + w / 2, m[1] + m[3] * far + h / 2)
                canvas.rotate(Math.toDegrees((m[6] * (if (out) k else 1 - k)).toDouble()).toFloat())
                canvas.scale(size, size)
                canvas.drawBitmap(picture, src[i], dst, paint)
                canvas.restore()
            }
        }
    }
}
