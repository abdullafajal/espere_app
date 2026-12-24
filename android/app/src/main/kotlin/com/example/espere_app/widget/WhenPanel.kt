package com.example.espere_app.widget

import android.annotation.SuppressLint
import android.app.DatePickerDialog
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.OverScroller
import android.widget.TextView
import com.example.espere_app.R
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/** "Now · 1:42 pm", "Yesterday · 8:30 pm", "Fri 18 Dec · 7:00 pm" (whenLabel in the app). */
fun whenLabel(at: Long?, now: Calendar = Calendar.getInstance()): String {
    val d = Calendar.getInstance().apply { timeInMillis = at ?: now.timeInMillis }
    val time = part("h:mm a", d).lowercase(Locale.ENGLISH)
    if (at == null) return "Now · $time"
    val day = when (daysBack(d, now)) {
        0 -> "Today"
        1 -> "Yesterday"
        else -> part(if (d.get(Calendar.YEAR) == now.get(Calendar.YEAR)) "EEE d MMM" else "d MMM yyyy", d)
    }
    return "$day · $time"
}

private fun part(pattern: String, c: Calendar) = SimpleDateFormat(pattern, Locale.ENGLISH).format(Date(c.timeInMillis))

/** Whole days from [d] to [now], by the calendar (a day can be 23 or 25 hours long). */
private fun daysBack(d: Calendar, now: Calendar): Int {
    fun noon(c: Calendar) = (c.clone() as Calendar).apply {
        set(Calendar.HOUR_OF_DAY, 12)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis
    return ((noon(now) - noon(d)) / 86_400_000.0).roundToInt()
}

/**
 * "When did you spend it?" (WhenSheet in the app): days to swipe through, one-tap times and three
 * wheels. [done] gets the time picked, or null for "now".
 */
@SuppressLint("ViewConstructor")
class WhenPanel(private val ui: SlipUi, current: Long?, private val done: (Long?) -> Unit) : LinearLayout(ui.context) {
    companion object {
        private const val DAYS = 60
        private val SLOTS = listOf(Triple("Morning", 9, 0), Triple("Lunch", 13, 30), Triple("Evening", 19, 0), Triple("Night", 22, 0))
    }

    private val now = Calendar.getInstance()
    private val day = Calendar.getInstance().apply { current?.let { timeInMillis = it } }
    private var hour = day.get(Calendar.HOUR_OF_DAY)
    private var minute = day.get(Calendar.MINUTE)

    private val tiles = ArrayList<Pair<Calendar, LinearLayout>>()
    private val slots = ArrayList<LinearLayout>()
    private val days = ui.row {}
    private val strip = HorizontalScrollView(ui.context).apply {
        isHorizontalScrollBarEnabled = false
        overScrollMode = View.OVER_SCROLL_NEVER
        addView(days)
    }
    private val use = ui.label("", 16f, "ExtraBold", ui.accent)
    private val hours = Wheel(ui, 12, true, "Hour", { "${it + 1}" }) {
        hour = (it + 1) % 12 + if (hour >= 12) 12 else 0
        refresh()
    }
    private val minutes = Wheel(ui, 60, true, "Minutes", { "%02d".format(Locale.ENGLISH, it) }) {
        minute = it
        refresh()
    }
    private val half = Wheel(ui, 2, false, "Morning or afternoon", { if (it == 0) "am" else "pm" }) {
        hour = hour % 12 + if (it == 1) 12 else 0
        refresh()
    }

    init {
        orientation = VERTICAL
        clipToPadding = false // the days run to the edge of the screen
        setPadding(ui.dp(16), ui.dp(14), ui.dp(16), ui.dp(16))
        addView(ui.row {
            addView(ui.label("When did you spend it?", 20f, "ExtraBold", Look.INK), ui.size(0, -2, 1f))
            addView(ui.press(ui.label("Just now", 12f, "ExtraBold", Look.INK).apply {
                gravity = Gravity.CENTER
                background = ui.round(Color.WHITE, 17f)
                setPadding(ui.dp(12), 0, ui.dp(12), 0)
            }) { done(null) }, ui.size(-2, 34, start = 8))
        })
        addView(caption("DAY"), ui.size(-1, -2, top = 14))
        for (i in 0 until DAYS) addDay((now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, -i) }, i)
        days.addView(ui.press(ui.column {
            gravity = Gravity.CENTER
            contentDescription = "Pick an earlier day"
            background = ui.round(Color.WHITE, 18f)
            addView(ui.icon(AppIcons.CALENDAR, 20f, Look.INK), ui.size(20, 20))
            addView(ui.label("Earlier", 11f, "Bold", Look.QUIET), ui.size(-2, -2, top = 3))
        }) { earlier() }, ui.size(72, 64, start = 8))
        strip.clipToPadding = false
        strip.setPadding(ui.dp(16), 0, ui.dp(16), 0)
        addView(strip, ui.size(-1, 64, top = 8).apply {
            marginStart = -ui.dp(16)
            marginEnd = -ui.dp(16)
        })
        addView(caption("TIME"), ui.size(-1, -2, top = 16))
        addView(ui.row {
            for ((i, s) in SLOTS.withIndex()) {
                val clock = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, s.second)
                    set(Calendar.MINUTE, s.third)
                }
                val tile = ui.column {
                    gravity = Gravity.CENTER
                    addView(ui.label(s.first, 12f, "ExtraBold", Look.INK), ui.size(-2, -2))
                    addView(ui.label(part("h:mm a", clock).lowercase(Locale.ENGLISH), 11f, "SemiBold", Look.QUIET), ui.size(-2, -2, top = 2))
                }
                slots += tile
                addView(ui.press(tile) {
                    hour = s.second
                    minute = s.third
                    turn(true)
                    refresh()
                }, ui.size(0, 52, 1f, start = if (i == 0) 0 else 6))
            }
        }, ui.size(-1, -2, top = 8))
        addView(FrameLayout(ui.context).apply {
            background = ui.round(Color.WHITE, 22f)
            setPadding(ui.dp(12), ui.dp(8), ui.dp(12), ui.dp(8))
            // The band the picked row sits in.
            addView(View(context).apply { background = ui.round(Look.SURFACE, 14f) },
                FrameLayout.LayoutParams(-1, ui.dp(44), Gravity.CENTER_VERTICAL))
            addView(ui.row {
                addView(hours, ui.size(0, -1, 1f))
                addView(ui.label(":", 26f, "ExtraBold", Look.FAINT))
                addView(minutes, ui.size(0, -1, 1f))
                addView(half, ui.size(0, -1, 1f))
            }, FrameLayout.LayoutParams(-1, -1))
        }, ui.size(-1, 148, top = 10))
        addView(ui.press(use.apply {
            gravity = Gravity.CENTER
            background = ui.round(Look.INK, 28f)
            setPadding(ui.dp(16), 0, ui.dp(16), 0)
        }, HapticFeedbackConstants.CONTEXT_CLICK) { done(if (later()) null else picked().timeInMillis) }, ui.size(-1, 56, top = 14))
        turn(false)
        refresh()
        strip.post { showDay(false) }
    }

    private fun caption(s: String) = ui.label(s, 12f, "Bold", Look.QUIET).apply { letterSpacing = 0.04f }

    private fun addDay(d: Calendar, i: Int) {
        val tile = ui.column {
            gravity = Gravity.CENTER
            minimumWidth = ui.dp(60)
            setPadding(ui.dp(10), 0, ui.dp(10), 0)
            contentDescription = part("EEEE d MMMM", d)
            val other = d.get(Calendar.MONTH) != now.get(Calendar.MONTH)
            addView(ui.label(if (i == 0) "Today" else if (i == 1) "Yesterday" else part("EEE", d), 11f, "Bold", Look.QUIET), ui.size(-2, -2))
            addView(ui.label(part(if (other) "d MMM" else "d", d), if (other) 15f else 20f, "ExtraBold", Look.INK), ui.size(-2, -2, top = 2))
        }
        tiles += d to tile
        days.addView(ui.press(tile) { pickDay(d) }, ui.size(-2, 64, start = if (i == 0) 0 else 8))
    }

    private fun pickDay(d: Calendar) {
        day.set(d.get(Calendar.YEAR), d.get(Calendar.MONTH), d.get(Calendar.DAY_OF_MONTH))
        refresh()
    }

    private fun earlier() {
        DatePickerDialog(ui.context, R.style.Theme_EspereDate, { _, y, m, d ->
            pickDay(Calendar.getInstance().apply { set(y, m, d) })
            showDay(true)
        }, day.get(Calendar.YEAR), day.get(Calendar.MONTH), day.get(Calendar.DAY_OF_MONTH)).apply {
            datePicker.maxDate = now.timeInMillis
            datePicker.minDate = Calendar.getInstance().apply { set(now.get(Calendar.YEAR) - 5, 0, 1) }.timeInMillis
        }.show()
    }

    private fun showDay(smooth: Boolean) {
        val tile = tiles[daysBack(day, now).coerceIn(0, DAYS - 1)].second
        val x = tile.left - ui.dp(120)
        if (smooth) strip.smoothScrollTo(x, 0) else strip.scrollTo(x, 0)
    }

    private fun turn(smooth: Boolean) {
        hours.show((hour + 11) % 12, smooth)
        minutes.show(minute, smooth)
        half.show(if (hour < 12) 0 else 1, smooth)
    }

    private fun picked() = (day.clone() as Calendar).apply {
        set(Calendar.HOUR_OF_DAY, hour)
        set(Calendar.MINUTE, minute)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }

    /** A time later today can't have been spent yet: it is used as now. */
    private fun later() = picked().after(now)

    private fun refresh() {
        val back = daysBack(day, now)
        tiles.forEachIndexed { i, (d, tile) ->
            // A day older than the strip, picked from the calendar, takes the last tile.
            val last = i == DAYS - 1
            val on = i == back || last && back >= DAYS
            if (last) {
                (tile.getChildAt(0) as TextView).text = part("EEE", if (on) day else d)
                (tile.getChildAt(1) as TextView).text = part("d MMM", if (on) day else d)
            }
            tile.isSelected = on
            tile.background = ui.round(if (on) Look.INK else Color.WHITE, 18f)
            (tile.getChildAt(0) as TextView).setTextColor(if (on) Look.FAINT else Look.QUIET)
            (tile.getChildAt(1) as TextView).setTextColor(if (on) ui.accent else Look.INK)
        }
        SLOTS.forEachIndexed { i, s ->
            val on = s.second == hour && s.third == minute
            slots[i].isSelected = on
            slots[i].background = ui.round(if (on) ui.accent else Color.WHITE, 16f)
            (slots[i].getChildAt(1) as TextView).setTextColor(if (on) Look.INK else Look.QUIET)
        }
        use.text = if (later()) "That is later today · use now" else "Use " + whenLabel(picked().timeInMillis, now).replaceFirst("Today", "today")
    }
}

/** A wheel of numbers you spin; the one in the middle is picked. A tick for each that passes. */
@SuppressLint("ViewConstructor")
private class Wheel(
    ui: SlipUi, private val count: Int, private val looping: Boolean, private val what: String,
    private val text: (Int) -> String, private val picked: (Int) -> Unit
) : View(ui.context) {
    private val row = ui.dp(44).toFloat()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Look.font(ui.context, "ExtraBold")
        textSize = 26 * resources.displayMetrics.scaledDensity.coerceAtMost(resources.displayMetrics.density * 1.2f)
        textAlign = Paint.Align.CENTER
        fontFeatureSettings = "tnum"
        color = Look.INK
    }
    private val roll = OverScroller(ui.context)
    private var speed: VelocityTracker? = null
    private var at = 0f // pixels from the first row; loops when [looping]
    private var from = 0f
    private var value = 0
    private var byHand = false

    init {
        isFocusable = true
    }

    private fun wrap(i: Int) = ((i % count) + count) % count

    fun show(i: Int, smooth: Boolean) {
        roll.forceFinished(true)
        byHand = false
        value = i
        if (!smooth) at = i * row
        else {
            // The short way round.
            val cur = (at / row).roundToInt()
            var by = if (looping) wrap(i - cur) else i - cur
            if (looping && by > count / 2) by -= count
            roll.startScroll(0, at.toInt(), 0, ((cur + by) * row - at).toInt(), 300)
        }
        say()
        invalidate()
    }

    private fun say() {
        contentDescription = "$what: ${text(value)}"
    }

    private fun settle(v: Int) {
        if (looping) at = wrap(v) * row + (at - v * row)
    }

    private fun moved() {
        val i = (at / row).roundToInt().let { if (looping) wrap(it) else it.coerceIn(0, count - 1) }
        if (byHand && i != value) {
            value = i
            performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            say()
            picked(i)
        }
        invalidate()
    }

    private fun go(to: Float) = roll.startScroll(0, at.toInt(), 0, (to - at).toInt(), 260)

    private fun nearest(y: Float): Float {
        val r = (y / row).roundToInt()
        return (if (looping) r else r.coerceIn(0, count - 1)) * row
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val v = speed ?: VelocityTracker.obtain().also { speed = it }
        v.addMovement(e)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                parent.requestDisallowInterceptTouchEvent(true)
                roll.forceFinished(true)
                byHand = true
                from = e.y
            }
            MotionEvent.ACTION_MOVE -> {
                at += from - e.y
                from = e.y
                if (!looping) at = at.coerceIn(-row / 2, (count - 1) * row + row / 2)
                moved()
            }
            MotionEvent.ACTION_UP -> {
                v.computeCurrentVelocity(1000)
                val fast = -v.yVelocity
                val still = e.eventTime - e.downTime < 200 && abs(fast) < row * 2
                // A tap above or below goes one that way; a flick rolls on and stops on a number.
                val to = if (still && abs(e.y - height / 2f) > row / 2) at + if (e.y < height / 2f) -row else row else at + fast * 0.18f
                go(nearest(to))
                invalidate()
                release()
            }
            MotionEvent.ACTION_CANCEL -> {
                go(nearest(at))
                invalidate()
                release()
            }
        }
        return true
    }

    private fun release() {
        speed?.recycle()
        speed = null
    }

    override fun computeScroll() {
        if (!roll.computeScrollOffset()) return
        at = roll.currY.toFloat()
        if (roll.isFinished) {
            at = nearest(at)
            settle((at / row).roundToInt())
        }
        moved()
    }

    override fun onDraw(canvas: Canvas) {
        val mid = height / 2f
        val first = (at / row).roundToInt()
        for (i in first - 2..first + 2) {
            if (!looping && i !in 0 until count) continue
            val off = i * row - at
            val far = abs(off) / row
            if (far > 2f) continue
            paint.alpha = (255 * (1f - 0.65f * far.coerceAtMost(1f))).toInt()
            val s = 1f - 0.12f * far
            canvas.save()
            canvas.translate(width / 2f, mid + off * (1f - 0.04f * far))
            canvas.scale(s, s)
            canvas.drawText(text(if (looping) wrap(i) else i), 0f, -(paint.ascent() + paint.descent()) / 2, paint)
            canvas.restore()
        }
    }
}
