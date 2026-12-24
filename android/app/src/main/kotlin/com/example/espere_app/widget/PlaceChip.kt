package com.example.espere_app.widget

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.animation.LinearInterpolator
import android.view.animation.PathInterpolator
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.example.espere_app.R

/**
 * The place on the slip's top line, as on Quick Add: a light in the app colour sweeps across while
 * it is looked for, then a pin, the name and ✕. [plain] shows instead once the place is taken off.
 */
@SuppressLint("ViewConstructor")
class PlaceChip(context: Context, accent: Int, private val plain: View, private val again: () -> Unit, off: () -> Unit) :
    LinearLayout(context) {
    private val density = resources.displayMetrics.density
    private fun dp(v: Int) = (v * density).toInt()

    private val clear = accent and 0x00FFFFFF
    private val light = Paint().apply {
        shader = LinearGradient(0f, 0f, 1f, 0f, intArrayOf(clear, clear or (0x73 shl 24), clear), null, Shader.TileMode.CLAMP)
    }
    private val place = Matrix()
    private val ease = PathInterpolator(0.77f, 0f, 0.175f, 1f)
    private var turn: ValueAnimator? = null

    private val icon = ImageView(context).apply { setColorFilter(Color.WHITE) }
    private val words = TextView(context).apply {
        textSize = 12.5f
        typeface = Look.font(context, "Bold")
        includeFontPadding = false
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }
    private val cross = ImageView(context).apply {
        setImageResource(R.drawable.ic_close)
        setColorFilter(Look.MUTED)
        contentDescription = "Leave the place out"
        setPadding(dp(9), dp(9), dp(11), dp(9))
        setOnClickListener {
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            off()
        }
    }

    init {
        gravity = Gravity.CENTER_VERTICAL
        background = GradientDrawable().apply {
            setColor(Look.RAISED)
            cornerRadius = 17 * density
        }
        clipToOutline = true
        visibility = GONE
        setPadding(dp(10), 0, 0, 0)
        addView(icon, LayoutParams(dp(16), dp(16)))
        addView(words, LayoutParams(-2, -2, 1f).apply { marginStart = dp(6) })
        addView(cross, LayoutParams(dp(36), dp(34)))
    }

    fun finding(text: String) {
        show(R.drawable.ic_compass, text, Look.MUTED, remove = false)
        if (turn != null) return
        turn = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 1600
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener {
                icon.rotation = 360f * it.animatedFraction
                invalidate()
            }
            start()
        }
    }

    fun found(name: String) {
        still()
        show(R.drawable.ic_place, name, Color.WHITE, remove = true)
        alpha = 0f
        translationY = 6 * density
        animate().alpha(1f).translationY(0f).setDuration(260).setInterpolator(PathInterpolator(0.23f, 1f, 0.32f, 1f)).start()
    }

    fun failed() {
        still()
        show(R.drawable.ic_place, "No place found · Try again", Look.MUTED, remove = true)
        setOnClickListener {
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            again()
        }
    }

    fun gone() {
        still()
        visibility = GONE
        plain.visibility = VISIBLE
    }

    /** No more moving. */
    fun still() {
        turn?.cancel()
        turn = null
        icon.rotation = 0f
        invalidate()
    }

    private fun show(image: Int, text: String, colour: Int, remove: Boolean) {
        plain.visibility = GONE
        visibility = VISIBLE
        icon.setImageResource(image)
        words.text = text
        words.setTextColor(colour)
        cross.visibility = if (remove) VISIBLE else GONE
        (words.layoutParams as LayoutParams).marginEnd = if (remove) 0 else dp(14)
        words.requestLayout()
        setOnClickListener(null)
        isClickable = false
    }

    override fun dispatchDraw(canvas: Canvas) {
        turn?.let {
            val w = width * 0.4f
            place.setScale(w, 1f)
            place.postTranslate(w * (-1 + 3.5f * ease.getInterpolation(it.animatedFraction)), 0f)
            light.shader.setLocalMatrix(place)
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), light)
        }
        super.dispatchDraw(canvas)
    }

    override fun onDetachedFromWindow() {
        still()
        super.onDetachedFromWindow()
    }
}
