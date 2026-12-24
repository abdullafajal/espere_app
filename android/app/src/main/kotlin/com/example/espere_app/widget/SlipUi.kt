package com.example.espere_app.widget

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.animation.PathInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.min

/** Building blocks of the widget's slip, with the app's font, press feel and shapes. */
class SlipUi(val context: Context, val accent: Int) {
    private val density = context.resources.displayMetrics.density
    val easeOut = PathInterpolator(0.23f, 1f, 0.32f, 1f)

    fun dp(v: Float) = (v * density).toInt()
    fun dp(v: Int) = dp(v.toFloat())

    fun round(colour: Int, radius: Float) = GradientDrawable().apply {
        setColor(colour)
        cornerRadius = radius * density
    }

    fun label(s: String, size: Float, font: String, colour: Int) = TextView(context).apply {
        text = s
        textSize = size
        typeface = Look.font(context, font)
        setTextColor(colour)
        fontFeatureSettings = "tnum"
        includeFontPadding = false
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
    }

    fun picture(icon: Int, size: Float, colour: Int): Drawable = IconDrawable(context, icon, dp(size), colour)

    fun icon(icon: Int, size: Float, colour: Int) = ImageView(context).apply {
        scaleType = ImageView.ScaleType.CENTER
        setImageDrawable(picture(icon, size, colour))
    }

    /** The round icon that starts each line of the slip. */
    fun lineIcon(icon: Int) = icon(icon, 15f, android.graphics.Color.WHITE).apply { background = round(Look.CARD, 14f) }

    /** The app's press feel: a little smaller while held, then it springs back. No tint. */
    @SuppressLint("ClickableViewAccessibility")
    fun <T : View> press(v: T, sound: Int = HapticFeedbackConstants.KEYBOARD_TAP, small: Float = 0.95f, action: () -> Unit): T {
        v.setOnTouchListener { it, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> it.animate().scaleX(small).scaleY(small).setDuration(90).start()
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL ->
                    it.animate().scaleX(1f).scaleY(1f).setDuration(220).setInterpolator(easeOut).start()
            }
            false
        }
        v.setOnClickListener {
            v.performHapticFeedback(sound)
            action()
        }
        return v
    }

    fun row(build: LinearLayout.() -> Unit) = LinearLayout(context).apply {
        gravity = Gravity.CENTER_VERTICAL
        build()
    }

    fun column(build: LinearLayout.() -> Unit) = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        build()
    }

    fun size(w: Int, h: Int, weight: Float = 0f, start: Int = 0, top: Int = 0) = LinearLayout.LayoutParams(px(w), px(h), weight).apply {
        marginStart = dp(start)
        topMargin = dp(top)
    }

    private fun px(v: Int) = if (v < 0) v else dp(v)
}

/** Shows its one child in the middle, smaller when it doesn't fit (Flutter's FittedBox.scaleDown). */
class FitView(context: Context, child: View) : ViewGroup(context) {
    init {
        addView(child)
    }

    override fun onMeasure(w: Int, h: Int) {
        getChildAt(0).measure(MeasureSpec.UNSPECIFIED, MeasureSpec.UNSPECIFIED)
        setMeasuredDimension(MeasureSpec.getSize(w), MeasureSpec.getSize(h))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val v = getChildAt(0)
        val x = (r - l - v.measuredWidth) / 2
        val y = (b - t - v.measuredHeight) / 2
        v.layout(x, y, x + v.measuredWidth, y + v.measuredHeight)
        val fit = min(1f, min((r - l).toFloat() / v.measuredWidth.coerceAtLeast(1), (b - t).toFloat() / v.measuredHeight.coerceAtLeast(1)))
        v.pivotX = v.measuredWidth / 2f
        v.pivotY = v.measuredHeight / 2f
        v.scaleX = fit
        v.scaleY = fit
    }
}

/** The dotted line under the amount (SlipDots in the app). */
class DotsView(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Look.RAISED }

    override fun onDraw(canvas: Canvas) {
        val d = resources.displayMetrics.density
        var x = d
        while (x < width) {
            canvas.drawCircle(x, height / 2f, d, paint)
            x += 6 * d
        }
    }
}

/**
 * A sheet that takes the height it needs. When the screen is too low for it, only [scroller]
 * (the slip) gets lower and scrolls: the categories and keys always show.
 */
class SheetLayout(context: Context) : LinearLayout(context) {
    var scroller: LowScroll? = null

    override fun onMeasure(w: Int, h: Int) {
        val s = scroller
        s?.most = Int.MAX_VALUE
        super.onMeasure(w, MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
        val room = MeasureSpec.getSize(h)
        if (s != null && MeasureSpec.getMode(h) != MeasureSpec.UNSPECIFIED && measuredHeight > room) {
            s.most = (s.measuredHeight - (measuredHeight - room)).coerceAtLeast((80 * resources.displayMetrics.density).toInt())
            s.requestLayout()
            super.onMeasure(w, MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
        }
    }
}

class LowScroll(context: Context, child: View) : android.widget.ScrollView(context) {
    var most = Int.MAX_VALUE

    init {
        isVerticalScrollBarEnabled = false
        overScrollMode = OVER_SCROLL_NEVER
        addView(child, FrameLayout.LayoutParams(-1, -2))
    }

    override fun onMeasure(w: Int, h: Int) {
        super.onMeasure(w, MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
        if (measuredHeight > most) super.onMeasure(w, MeasureSpec.makeMeasureSpec(most, MeasureSpec.EXACTLY))
    }
}
