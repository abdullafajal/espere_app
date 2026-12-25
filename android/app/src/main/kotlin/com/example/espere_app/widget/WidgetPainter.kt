package com.example.espere_app.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.text.TextPaint
import android.text.TextUtils
import com.example.espere_app.R
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Which of its looks the widget has at a size (rows × columns): 1×2, 1×3 or 4, 2×2, 2×3, 2×4. */
enum class WidgetShape(val layout: Int) {
    ONE(R.layout.espere_widget_side),
    ONE_WIDE(R.layout.espere_widget_side),
    TWO(R.layout.espere_widget_bottom),
    THREE(R.layout.espere_widget_top),
    FOUR(R.layout.espere_widget_top);

    companion object {
        // Launchers give about 70-85 dp a column and 80-105 dp a row.
        fun of(w: Float, h: Float) = when {
            h < 118f -> if (w < 215f) ONE else ONE_WIDE
            w < 200f -> TWO
            w < 285f -> THREE
            else -> FOUR
        }
    }
}

/** What is drawn on the card: ink on the wallpaper's light card, white on the ink card (Android 11 and older). */
private class CardInk(private val card: Int?, accent: Int, private val solid: Boolean) {
    private val light = card != null
    val main = if (light) Look.INK else Color.WHITE
    val muted = if (light) ink(0xAD) else Look.MUTED
    val faint = if (light) ink(0x80) else Look.FAINT
    val track = if (light) ink(0x26) else Look.TRACK
    val days = if (light) ink(0x3D) else Color.parseColor("#4A4D47")

    /** Today and what was spent: the accent is too pale on a light card, so it is ink there. */
    val used = if (light) Look.INK else accent

    /** See-through on the widget, so it suits a new wallpaper's card; [solid]: the colour that makes on this card. */
    private fun ink(alpha: Int): Int {
        if (!solid || card == null) return Look.INK and 0x00FFFFFF or (alpha shl 24)
        fun mix(part: (Int) -> Int) = (part(card) + (part(Look.INK) - part(card)) * alpha / 255f).toInt()
        return Color.rgb(mix(Color::red), mix(Color::green), mix(Color::blue))
    }
}

/** Words or an icon on the widget. [at] is where a character begins; null: it can't be split (an icon). */
class Piece(val key: String, val value: String, val box: RectF, val at: ((Int) -> Float)?, val draw: (Canvas) -> Unit)

/**
 * Draws the widget's numbers as one picture, at exactly the size the launcher gives it. A widget
 * can't use the app's own font in normal text views, and a drawn bar can have the time-gone tick.
 * The card behind it and the tap areas are real views (layout/espere_widget_*.xml).
 */
class WidgetPainter(
    private val context: Context,
    var n: WidgetNumbers,
    /** Just added from the widget: its words and the undo arrow show for a few seconds. */
    private val saved: Double?,
    /** No see-through colours: drawn over the widget itself ([WidgetDust]), those would show twice as dark. */
    solid: Boolean = false
) {
    private val accent = Look.accent(context)
    private val card = Look.card(context)
    private val ink = CardInk(card, accent, solid)
    private lateinit var c: Canvas

    /** Set: words and icons are put here instead of drawn, for [WidgetDust]. */
    private var pieces: MutableList<Piece>? = null
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val words = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)

    /** Bigger text in the phone's settings: a little here too, as far as it fits. */
    private val zoom = context.resources.configuration.fontScale.coerceIn(0.9f, 1.15f)

    fun picture(w: Float, h: Float, shape: WidgetShape = WidgetShape.of(w, h)): Bitmap {
        val density = context.resources.displayMetrics.density
        // A widget's pictures have a memory limit; very big widgets are drawn a little coarser.
        val scale = min(density, sqrt(1_600_000f / (w * h)))
        val bmp = Bitmap.createBitmap(max(1, (w * scale).toInt()), max(1, (h * scale).toInt()), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.scale(bmp.width / w, bmp.height / h)
        draw(canvas, w, h, shape)
        return bmp
    }

    /** With [apart], only the bars and circles are drawn; the words and icons are put in the list. */
    fun draw(canvas: Canvas, w: Float, h: Float, shape: WidgetShape, apart: MutableList<Piece>? = null) {
        c = canvas
        pieces = apart
        if (!n.signedIn) signIn(w, h) else when (shape) {
            WidgetShape.ONE -> one(w, h, false)
            WidgetShape.ONE_WIDE -> one(w, h, true)
            WidgetShape.TWO -> two(w, h)
            WidgetShape.THREE -> three(w, h)
            WidgetShape.FOUR -> four(w, h)
        }
    }

    /** The same in words, for screen readers. */
    fun spoken(): String = when {
        !n.signedIn -> "Espere. Sign in to see your spending."
        else -> listOfNotNull(
            saved?.let { "${money(it, true)} saved" },
            "Spent today ${money(n.today)}",
            if (n.share > 0) "${money(abs(n.share - n.today))} ${if (n.today > n.share) "over" else "left"} of ${money(n.share)}" else null,
            "This month ${money(n.month)}"
        ).joinToString(". ")
    }

    // ─── The sizes ───────────────────────────────────────────────────────────

    private fun one(w: Float, h: Float, wide: Boolean) {
        val r = min(23f, (h - 18f) / 2)
        val px = w - 12f - r
        plus(px, h / 2, r)
        val room = px - r - 8f - 16f
        val mine = if (wide) room * 0.42f else room
        val top = (h - 44f) / 2
        head(16f, top, mine, 23f)
        if (wide) left(16f + mine + 12f, h / 2 - 17f, room - mine - 20f, 2)
    }

    /** The last 7 days fill the middle; on a low widget everything gets a little tighter first. */
    private fun two(w: Float, h: Float) {
        val low = h < 164f
        val edge = if (low) 13f else 16f
        val r = if (low) 20f else 23f
        head(edge, edge - 1f, w - 2 * edge, if (low) 28f else 32f)
        plus(w - edge + 2f - r, h - edge + 2f - r, r)
        left(edge, h - edge - 34f, w - 2 * edge + 2f - 2 * r - 10f, 3)
        val top = if (low) 62f else 72f
        val room = h - edge - 2 * r - 8f - top
        if (room >= 16f) week(edge, top, w - 2 * edge, room, letters = room >= 40f)
    }

    private fun three(w: Float, h: Float) {
        plus(w - 14f - 23f, 15f + 23f, 23f)
        head(16f, 15f, w - 32f - 56f, 34f)
        if (h < 148f) {
            left(16f, h - 16f - 34f, w - 32f, 2)
            return
        }
        val line = h - 43f
        left(16f, (72f + line - 34f) / 2, w - 32f, 2)
        lastEntry(16f, line, w - 32f)
    }

    private fun four(w: Float, h: Float) {
        plus(w - 14f - 23f, 15f + 23f, 23f)
        val tall = h >= 235f
        val room = w - 32f
        val mine = (room - 56f) * 0.54f
        head(16f, 15f, mine - 8f, 34f)
        text("month", "This month", 16f + mine, 28f, 12.5f, "Medium", ink.muted, room - 56f - mine)
        text("monthSum", "−" + money(n.month), 16f + mine, 54f, 20f, "ExtraBold", ink.main, room - 56f - mine)
        val bottom = if (tall) h - 43f - 12f else h - 16f
        val leftW = room * 0.52f
        left(16f, bottom - 34f, leftW, 3)
        week(16f + leftW + 18f, 74f, room - leftW - 18f, bottom - 74f)
        if (tall) lastEntry(16f, h - 43f, room)
    }

    private fun signIn(w: Float, h: Float) {
        text("name", "Espere", 16f, h / 2 - 5f, 18f, "ExtraBold", ink.main, w - 32f)
        text("signIn", "Sign in to start", 16f, h / 2 + 15f, 12.5f, "Medium", ink.muted, w - 32f)
    }

    // ─── The parts ───────────────────────────────────────────────────────────

    /** "Spent today" (or "₹60 saved") over the day's total. */
    private fun head(x: Float, top: Float, w: Float, size: Float) {
        val label = if (measure("Spent today", 12.5f, "Medium") <= w) "Spent today" else "Today"
        if (saved == null) text("label", label, x, top + 13f, 12.5f, "Medium", ink.muted, w)
        else text("label", (money(saved, true) + " saved").let { if (measure(it, 11f, "Bold") <= w) it else "Saved" }, x, top + 13f, 12.5f, "Bold", ink.main, w)
        val sign = "−" + n.symbol
        val value = WidgetNumbers.grouped(n.today)
        var s = size * (if (size > 30f) 1f else min(zoom, 1.05f))
        fun width(): Float = measure(sign, s * 0.62f, "ExtraBold") + 1.5f + measure(value, s, "ExtraBold", -0.03f)
        while (width() > w && s > 12f) s -= 0.5f
        val base = top + 18f + size * 0.88f
        text("sign", sign, x, base, s * 0.62f, "ExtraBold", ink.faint, w, zooms = false)
        text("today", value, x + measure(sign, s * 0.62f, "ExtraBold") + 1.5f, base, s, "ExtraBold", ink.main, w * 2, -0.03f, false)
    }

    /** "₹1,043 left of ₹1,355" and the day's bar, 34 high. No income: says so ([lines] at most). */
    private fun left(x: Float, top: Float, w: Float, lines: Int) {
        if (n.share <= 0) {
            val all = when {
                w > 150f -> "Add ${n.monthName}'s income to see what's left"
                w >= 74f -> "Add income to see what's left"
                else -> "Add your income"
            }
            val rows = wrap(all, w, lines)
            rows.forEachIndexed { i, r ->
                text("line$i", r, x, top + 32f - (rows.size - 1 - i) * 15.5f, 12.5f, "Medium", ink.muted, w, zooms = false)
            }
            return
        }
        val over = n.today > n.share
        val sum = money(abs(n.share - n.today))
        val word = if (over) "over" else "left"
        // Beside the + on a narrow widget: the word goes under the amount, never cut off.
        val narrow = lines > 2 && measure("$sum $word", 12.5f * 0.9f, "Bold") > w - 2f
        if (narrow) text("left", sum, x, top - 1f, 12.5f, "Bold", ink.main, w)
        val used = text(if (narrow) "word" else "left", if (narrow) word else "$sum $word", x, top + 14f, 12.5f, "Bold", if (narrow) ink.muted else ink.main, w)
        val rest = " of " + money(n.share)
        if (!narrow && used + measure(rest, 12.5f * zoom, "Medium") <= w) text("of", rest, x + used, top + 14f, 12.5f, "Medium", ink.muted, w)
        // The app's bar: round ends, the exact share, and the tick of how much of the day has gone.
        // On the ink card it is the accent within the limit and white over it.
        val y = top + 22f
        pill(x, y, w, 10f, ink.track)
        val part = (n.today / n.share).coerceIn(0.0, 1.0).toFloat()
        if (part > 0f) pill(x, y, max(10f, w * part), 10f, if (over) ink.main else ink.used)
        val at = (x + w * n.dayGone - 1f).coerceIn(x, x + w - 2f)
        pill(at, y - 3f, 2f, 16f, if (over && card == null) Look.QUIET else ink.muted)
        // On the ink part of the bar the tick is white, or it couldn't be seen.
        if (card != null && part > n.dayGone) pill(at, y, 2f, 10f, Color.WHITE)
    }

    private fun week(x: Float, top: Float, w: Float, h: Float, letters: Boolean = true) {
        val under = if (letters) 16f else 0f
        val most = max(n.week.maxOf { it.second }, 1.0)
        val step = (w - 11f) / 6
        val room = min(h - under - 1f, 90f)
        n.week.forEachIndexed { i, (day, spent) ->
            val mid = x + 5.5f + step * i
            val tall = max(6f, room * (spent / most).toFloat())
            pill(mid - 5.5f, top + h - under - tall, 11f, tall, if (i == 6) ink.used else ink.days)
            if (!letters) return@forEachIndexed
            val tw = measure(day, 11f, "Bold")
            text("day$i", day, mid - tw / 2, top + h - 1f, 11f, "Bold", if (i == 6) ink.main else ink.muted, 20f, zooms = false)
        }
    }

    /** A dotted line, then the entry added last. */
    private fun lastEntry(x: Float, y: Float, w: Float) {
        fill.color = ink.track
        var d = x + 1f
        while (d < x + w) {
            c.drawCircle(d, y, 1f, fill)
            d += 6f
        }
        val base = y + 24f
        val l = n.last ?: run {
            text("title", "Nothing added yet", x, base, 12.5f, "Medium", ink.muted, w)
            return
        }
        val amount = "−" + money(l.amount, true)
        val aw = measure(amount, 12.5f * zoom, "Bold")
        text("amount", amount, x + w - aw, base, 12.5f, "Bold", ink.main, aw + 2f)
        val glyph = TextPaint(words).apply {
            typeface = AppIcons.font(context)
            textSize = 16f
            letterSpacing = 0f
            color = ink.main
        }
        piece(Piece("icon", l.icon.toString(), RectF(x, base - 13f, x + 16f, base + 3f), null) {
            it.drawText(AppIcons.text(l.icon), x, base + 3f, glyph)
        })
        val room = w - aw - 10f - 23f
        val time = " · " + l.time
        val tw = measure(time, 12.5f * zoom, "Medium")
        val used = text("title", l.title, x + 23f, base, 12.5f, "Bold", ink.main, max(room - tw, room * 0.5f))
        if (used + tw <= room) text("time", time, x + 23f + used, base, 12.5f, "Medium", ink.muted, tw + 2f)
    }

    private fun plus(x: Float, y: Float, r: Float) {
        // The picked colour, unless the wallpaper's card is nearly the same: then ink, with the colour on it.
        val same = card != null && near(card, accent)
        fill.color = if (same) Look.INK else accent
        c.drawCircle(x, y, r, fill)
        val s = r * 1.1f
        icon("plus", if (saved != null) R.drawable.ic_undo else R.drawable.ic_plus, x - s / 2, y - s / 2, s, if (same) accent else Look.INK)
    }

    private fun near(a: Int, b: Int): Boolean {
        val r = Color.red(a) - Color.red(b)
        val g = Color.green(a) - Color.green(b)
        val l = Color.blue(a) - Color.blue(b)
        return r * r + g * g + l * l < 50 * 50
    }

    // ─── Drawing ─────────────────────────────────────────────────────────────

    private fun money(v: Double, exact: Boolean = false) = n.symbol + WidgetNumbers.grouped(v, exact)

    private fun pill(x: Float, y: Float, w: Float, h: Float, colour: Int) {
        fill.color = colour
        val r = min(w, h) / 2
        c.drawRoundRect(RectF(x, y, x + w, y + h), r, r, fill)
    }

    private fun piece(p: Piece) {
        pieces?.add(p) ?: p.draw(c)
    }

    private fun icon(key: String, id: Int, x: Float, y: Float, s: Float, colour: Int) {
        val d = context.getDrawable(id)?.mutate() ?: return
        d.setBounds(0, 0, 24, 24)
        d.setTint(colour)
        piece(Piece(key, id.toString(), RectF(x, y, x + s, y + s), null) {
            it.save()
            it.translate(x, y)
            // Bounds are whole numbers: draw it at 24 and scale, so it is never off by a part.
            it.scale(s / 24f, s / 24f)
            d.draw(it)
            it.restore()
        })
    }

    private fun pen(size: Float, font: String, spacing: Float) {
        words.typeface = Look.font(context, font)
        words.textSize = size
        words.letterSpacing = spacing
        words.fontFeatureSettings = "tnum"
    }

    private fun measure(s: String, size: Float, font: String, spacing: Float = 0f): Float {
        pen(size, font, spacing)
        return words.measureText(s)
    }

    /** One line, cut with … when it doesn't fit; gives back its width. */
    private fun text(
        key: String, s: String, x: Float, base: Float, size: Float, font: String, colour: Int, w: Float,
        spacing: Float = 0f, zooms: Boolean = true
    ): Float {
        val z = if (zooms) zoom else 1f
        pen(size * z, font, spacing)
        // A little smaller first, then the dots.
        if (words.measureText(s) > w) words.textSize = max(size * 0.88f, size * z * w / words.measureText(s) * 0.98f)
        val shown = if (words.measureText(s) <= w + 0.5f) s else TextUtils.ellipsize(s, words, w, TextUtils.TruncateAt.END).toString()
        words.color = colour
        val width = words.measureText(shown)
        if (pieces == null) c.drawText(shown, x, base, words) else {
            val pen = TextPaint(words)
            val box = RectF(x, base + pen.fontMetrics.ascent * 0.9f, x + width, base + pen.fontMetrics.descent)
            piece(Piece(key, shown, box, { x + pen.measureText(shown, 0, it) }) { it.drawText(shown, x, base, pen) })
        }
        return width
    }

    private fun wrap(s: String, w: Float, lines: Int): List<String> {
        val out = mutableListOf("")
        for (word in s.split(" ")) {
            val next = if (out.last().isEmpty()) word else out.last() + " " + word
            if (measure(next, 12.5f, "Medium") <= w || out.last().isEmpty() || out.size == lines) out[out.size - 1] = next
            else out.add(word)
        }
        return out
    }
}
