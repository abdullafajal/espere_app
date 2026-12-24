package com.example.espere_app.widget

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.view.animation.LinearInterpolator
import android.view.animation.PathInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout

/**
 * Where it was spent: a line of its own under When, as on Quick Add (`_whereLine`). While it is
 * looked for a light in the app colour sweeps across a chip; then the area, its city small under
 * it, and ✕. Without a place: "Add current location".
 */
@SuppressLint("ViewConstructor")
class PlaceLine(ui: SlipUi, private val add: () -> Unit, off: () -> Unit) : FrameLayout(ui.context) {
    private val rise = 6 * resources.displayMetrics.density
    private val ease = ui.easeOut
    private val pin = ui.picture(AppIcons.PLACE, 15f, Color.WHITE)
    private val here = ui.picture(AppIcons.MY_LOCATION, 15f, Color.WHITE)

    private val chip = FindingChip(ui)
    private val icon = ui.lineIcon(AppIcons.MY_LOCATION)
    private val area = ui.label("", 14f, "ExtraBold", Color.WHITE)
    private val city = ui.label("", 11f, "SemiBold", Look.MUTED)
    private val cross = ui.press(FrameLayout(ui.context).apply {
        contentDescription = "Don't save the place"
        addView(ui.icon(AppIcons.CLOSE, 14f, Color.WHITE).apply { background = ui.round(Look.CARD, 14f) },
            LayoutParams(ui.dp(28), ui.dp(28), Gravity.CENTER))
    }) { off() }
    private val words = ui.press(ui.row {
        addView(icon, ui.size(28, 28))
        addView(ui.column {
            gravity = Gravity.CENTER_VERTICAL
            addView(area)
            addView(city, ui.size(-2, -2, top = 1))
        }, ui.size(0, -1, 1f, start = 10))
    }, small = 0.98f) { if (cross.visibility != VISIBLE) add() }
    private val line = ui.row {
        addView(words, ui.size(0, -1, 1f))
        addView(cross, ui.size(40, -1))
    }

    init {
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        (cross.layoutParams as LinearLayout.LayoutParams).marginEnd = -ui.dp(6)
        addView(line, LayoutParams(-1, -1))
        addView(chip, LayoutParams(-2, ui.dp(32), Gravity.CENTER_VERTICAL))
        empty()
    }

    fun finding(text: String) {
        line.visibility = INVISIBLE
        chip.visibility = VISIBLE
        chip.start(text)
    }

    /** [name] is "Area, City": the city goes small under the area, so a long name fits. */
    fun found(name: String, near: Boolean = false) {
        val cut = name.lastIndexOf(", ")
        show(if (cut < 0) name else name.substring(0, cut), if (cut < 0) "" else name.substring(cut + 2), near, true)
    }

    fun failed() = show("Not found · Try again", "", near = false, place = false)

    fun empty() = show("Add current location", "", near = false, place = false)

    /** No more moving. */
    fun still() = chip.stop()

    private fun show(title: String, under: String, near: Boolean, place: Boolean) {
        val was = chip.visibility == VISIBLE
        chip.stop()
        chip.visibility = GONE
        line.visibility = VISIBLE
        icon.setImageDrawable(if (place) pin else here)
        area.text = if (near) "Near $title" else title
        city.text = under
        city.visibility = if (under.isEmpty()) GONE else VISIBLE
        cross.visibility = if (place) VISIBLE else GONE
        if (!was) return
        line.alpha = 0f
        line.translationY = rise
        line.animate().alpha(1f).translationY(0f).setDuration(260).setInterpolator(ease).start()
    }

    private class FindingChip(ui: SlipUi) : LinearLayout(ui.context) {
        private val clear = ui.accent and 0x00FFFFFF
        private val light = Paint().apply {
            shader = LinearGradient(0f, 0f, 1f, 0f, intArrayOf(clear, clear or (0x73 shl 24), clear), null, Shader.TileMode.CLAMP)
        }
        private val at = Matrix()
        private val ease = PathInterpolator(0.77f, 0f, 0.175f, 1f)
        private var turn: ValueAnimator? = null
        private val compass = ui.icon(AppIcons.EXPLORE, 15f, Color.WHITE)
        private val words = ui.label("", 12f, "Bold", Look.MUTED)

        init {
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(Look.CARD)
                cornerRadius = ui.dp(16).toFloat()
            }
            clipToOutline = true
            setPadding(ui.dp(10), 0, ui.dp(12), 0)
            addView(compass, ui.size(15, 15))
            addView(words, ui.size(-2, -2, start = 6))
        }

        fun start(text: String) {
            words.text = text
            if (turn != null) return
            turn = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = 1300
                repeatCount = ValueAnimator.INFINITE
                interpolator = LinearInterpolator()
                addUpdateListener {
                    compass.rotation = 360f * it.animatedFraction
                    invalidate()
                }
                start()
            }
        }

        fun stop() {
            turn?.cancel()
            turn = null
            compass.rotation = 0f
            invalidate()
        }

        override fun dispatchDraw(canvas: Canvas) {
            turn?.let {
                val w = width * 0.4f
                at.setScale(w, 1f)
                at.postTranslate(w * (-1 + 3.5f * ease.getInterpolation(it.animatedFraction)), 0f)
                light.shader.setLocalMatrix(at)
                canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), light)
            }
            super.dispatchDraw(canvas)
        }

        override fun onDetachedFromWindow() {
            stop()
            super.onDetachedFromWindow()
        }
    }
}
