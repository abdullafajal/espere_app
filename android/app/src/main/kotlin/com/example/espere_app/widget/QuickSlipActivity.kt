package com.example.espere_app.widget

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.location.Location
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.InputType
import android.text.SpannableString
import android.text.Spanned
import android.text.TextUtils
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.animation.PathInterpolator
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.example.espere_app.QuickAddWidgetProvider
import com.example.espere_app.R
import com.example.espere_app.autocapture.PlaceFinder
import com.example.espere_app.autocapture.PlaceNames
import com.example.espere_app.autocapture.SavedPlaces
import kotlin.math.max

/**
 * The + on the widget: Quick Add's slip over the home screen. Amount, category, how it was paid
 * and a note; Save stamps the slip, which flies into the widget. Espere itself doesn't open.
 */
class QuickSlipActivity : Activity() {
    companion object {
        private const val LAST_PAYMENT = "qa_last_payment"
        private const val MAX_DIGITS = 8

        /** The server's keys, in Quick Add's words. */
        private val PAYMENTS = listOf(
            Triple("upi", "UPI", R.drawable.ic_pay_upi),
            Triple("cash", "Cash", R.drawable.ic_pay_cash),
            Triple("card", "Card", R.drawable.ic_pay_card),
            Triple("bank", "Bank", R.drawable.ic_pay_bank)
        )
    }

    private val easeOut = PathInterpolator(0.23f, 1f, 0.32f, 1f)
    private val glide = PathInterpolator(0.35f, 0.05f, 0.1f, 1f)
    private var accent = 0
    private var symbol = "₹"
    private var typed = ""
    private var busy = false
    private lateinit var categories: List<CategoryItem>
    private lateinit var category: CategoryItem
    private var payment = PAYMENTS[0]

    private lateinit var root: FrameLayout
    private lateinit var shade: View
    private lateinit var sheet: ScrollView
    private lateinit var slip: FrameLayout
    private lateinit var amountView: TextView
    private lateinit var payView: TextView
    private lateinit var note: EditText
    private lateinit var saveView: TextView
    private var chip: PlaceChip? = null
    private var finder: PlaceFinder? = null
    private var spot: Location? = null
    private var placeName = ""
    private var placeOff = false // taken off with ✕
    private var savedId = 0L
    private val circles = HashMap<Int, Pair<ImageView, TextView>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        categories = WidgetEntries.categories(this)
        if (!WidgetNumbers.signedIn(this) || categories.isEmpty()) {
            // Nothing to add to yet: Espere itself comes first.
            packageManager.getLaunchIntentForPackage(packageName)?.let { startActivity(it) }
            finish()
            return
        }
        accent = Look.accent(this)
        symbol = WidgetNumbers.symbol(this)
        val used = getSharedPreferences(WidgetEntries.PREFS, MODE_PRIVATE).getString(LAST_PAYMENT, null)
        payment = PAYMENTS.firstOrNull { it.first == used } ?: PAYMENTS[0]
        category = categories.firstOrNull { it.id == savedInstanceState?.getInt("category") } ?: categories.first()
        typed = savedInstanceState?.getString("typed") ?: ""
        placeOff = savedInstanceState?.getBoolean("placeOff") ?: false
        if (SavedPlaces.canAsk(this)) finder = PlaceFinder(this)
        build()
        savedInstanceState?.getString("payment")?.let { key -> payment = PAYMENTS.first { it.first == key } }
        refresh()
        if (savedInstanceState == null) enter()
    }

    override fun onSaveInstanceState(out: Bundle) {
        super.onSaveInstanceState(out)
        if (!::category.isInitialized) return
        out.putString("typed", typed)
        out.putInt("category", category.id)
        out.putString("payment", payment.first)
        out.putBoolean("placeOff", placeOff)
    }

    // ─── Screen ──────────────────────────────────────────────────────────────

    private fun dp(v: Float) = (v * resources.displayMetrics.density).toInt()
    private fun dp(v: Int) = dp(v.toFloat())

    private fun round(colour: Int, radius: Float) = GradientDrawable().apply {
        setColor(colour)
        cornerRadius = radius * resources.displayMetrics.density
    }

    private fun label(s: String, size: Float, font: String, colour: Int) = TextView(this).apply {
        text = s
        textSize = size
        typeface = Look.font(this@QuickSlipActivity, font)
        setTextColor(colour)
        includeFontPadding = false
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun <T : View> T.tap(sound: Int = HapticFeedbackConstants.KEYBOARD_TAP, action: () -> Unit): T {
        // The app's press feel: a little smaller while held, then it springs back. No tint.
        setOnTouchListener { v, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> v.animate().scaleX(0.95f).scaleY(0.95f).setDuration(90).start()
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL ->
                    v.animate().scaleX(1f).scaleY(1f).setDuration(220).setInterpolator(easeOut).start()
            }
            false
        }
        setOnClickListener {
            if (busy) return@setOnClickListener
            performHapticFeedback(sound)
            action()
        }
        return this
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun build() {
        // Short screens get lower keys and circles first; what still doesn't fit scrolls.
        val height = resources.configuration.screenHeightDp
        val key = if (height >= 700) 54 else if (height >= 620) 48 else 44
        val circle = if (height >= 660) 50 else 44

        slip = FrameLayout(this).apply {
            background = Paper(resources.displayMetrics.density)
            addView(slipContent(), FrameLayout.LayoutParams(-1, -2))
        }
        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(14), dp(14), dp(14))
            addView(slip, LinearLayout.LayoutParams(-1, -2))
            addView(categoryRow(circle), LinearLayout.LayoutParams(-1, -2).apply {
                topMargin = dp(12)
                marginStart = -dp(14)
                marginEnd = -dp(14)
            })
            clipToPadding = false
            clipChildren = false
            for (row in listOf("123", "456", "789", ".0<")) addView(keys(row, key), LinearLayout.LayoutParams(-1, dp(key)).apply {
                topMargin = dp(7)
            })
        }
        saveView = label("", 16f, "Bold", Look.INK).apply {
            gravity = Gravity.CENTER
            setPadding(dp(16), 0, dp(16), 0)
            ellipsize = TextUtils.TruncateAt.MIDDLE
        }.tap(HapticFeedbackConstants.CONTEXT_CLICK) { save() }
        body.addView(saveView, LinearLayout.LayoutParams(-1, dp(54)).apply { topMargin = dp(12) })

        sheet = ScrollView(this).apply {
            background = GradientDrawable().apply {
                setColor(Look.GROUND)
                val r = dp(30).toFloat()
                cornerRadii = floatArrayOf(r, r, r, r, 0f, 0f, 0f, 0f)
            }
            clipToOutline = false
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            isClickable = true
            addView(body, FrameLayout.LayoutParams(-1, -2))
        }
        shade = View(this).apply {
            setBackgroundColor(Color.parseColor("#7A000000"))
            contentDescription = "Close"
            setOnClickListener { close() }
        }
        root = FrameLayout(this).apply {
            clipChildren = false
            addView(shade, FrameLayout.LayoutParams(-1, -1))
            addView(sheet, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))
        }
        // The phone's keyboard (for the note) just covers the keys; nothing jumps.
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING)
        @Suppress("DEPRECATION")
        root.setOnApplyWindowInsetsListener { _, i ->
            body.setPadding(dp(14), dp(14), dp(14), dp(14) + i.systemWindowInsetBottom)
            (sheet.layoutParams as FrameLayout.LayoutParams).topMargin = i.systemWindowInsetTop + dp(8)
            sheet.requestLayout()
            i
        }
        @Suppress("DEPRECATION")
        root.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR else 0)
        setContentView(root, ViewGroup.LayoutParams(-1, -1))
    }

    private fun slipContent(): View {
        val top = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(FrameLayout(this@QuickSlipActivity).apply {
                val plain = label("ESPERE · NEW ENTRY", 11f, "Bold", Look.MUTED).apply { letterSpacing = 0.09f }
                addView(plain, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_VERTICAL))
                if (finder != null) {
                    chip = PlaceChip(this@QuickSlipActivity, accent, plain, again = { findPlace() }, off = { takeOffPlace() })
                    addView(chip, FrameLayout.LayoutParams(-2, dp(34), Gravity.CENTER_VERTICAL))
                }
            }, LinearLayout.LayoutParams(0, -1, 1f).apply { marginEnd = dp(8) })
            addView(ImageView(this@QuickSlipActivity).apply {
                setImageResource(R.drawable.ic_close)
                setColorFilter(Color.WHITE)
                contentDescription = "Close"
                setPadding(dp(12), dp(12), dp(12), dp(12))
            }.tap { close() }, LinearLayout.LayoutParams(dp(44), dp(44)))
        }
        amountView = label("", 46f, "ExtraBold", Color.WHITE).apply {
            letterSpacing = -0.03f
            fontFeatureSettings = "tnum"
            gravity = Gravity.CENTER_VERTICAL
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                setAutoSizeTextTypeUniformWithConfiguration(24, 46, 1, android.util.TypedValue.COMPLEX_UNIT_SP)
            }
        }
        payView = label("", 13.5f, "Bold", Color.WHITE).apply {
            gravity = Gravity.CENTER_VERTICAL
            background = round(Look.RAISED, 20f)
            setPadding(dp(12), 0, dp(14), 0)
            compoundDrawablePadding = dp(7)
        }.tap {
            payment = PAYMENTS[(PAYMENTS.indexOf(payment) + 1) % PAYMENTS.size]
            refresh()
        }
        note = EditText(this).apply {
            id = View.generateViewId()
            hint = "+ Note"
            setHintTextColor(Look.MUTED)
            setTextColor(Color.WHITE)
            textSize = 14f
            typeface = Look.font(this@QuickSlipActivity, "Medium")
            background = round(Look.RAISED, 20f)
            setPadding(dp(14), 0, dp(14), 0)
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            filters = arrayOf(android.text.InputFilter.LengthFilter(200))
            setOnEditorActionListener { _, _, _ ->
                hideKeyboard()
                true
            }
        }
        val chips = LinearLayout(this).apply {
            addView(payView, LinearLayout.LayoutParams(-2, dp(40)))
            addView(note, LinearLayout.LayoutParams(0, dp(40), 1f).apply { marginStart = dp(8) })
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            isFocusableInTouchMode = true // so the note doesn't take the focus by itself
            setPadding(dp(18), dp(4), dp(18), dp(26))
            addView(top, LinearLayout.LayoutParams(-1, dp(44)).apply { marginEnd = -dp(12) })
            addView(amountView, LinearLayout.LayoutParams(-1, dp(56)))
            addView(chips, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(12) })
        }
    }

    private fun categoryRow(size: Int): View {
        val row = LinearLayout(this).apply { setPadding(dp(10), 0, dp(10), 0) }
        for (cat in categories) {
            val icon = ImageView(this).apply {
                setImageResource(CategoryIcons.of(cat.icon, cat.name))
                setColorFilter(Look.INK)
                val p = dp(size * 0.27f)
                setPadding(p, p, p, p)
                background = round(Color.WHITE, size / 2f)
            }
            val name = label(cat.name, 12f, "Bold", Look.INK).apply { gravity = Gravity.CENTER }
            circles[cat.id] = icon to name
            row.addView(LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                contentDescription = cat.name
                addView(icon, LinearLayout.LayoutParams(dp(size), dp(size)))
                addView(name, LinearLayout.LayoutParams(-1, dp(18)).apply { topMargin = dp(4) })
            }.tap {
                category = cat
                refresh()
            }, LinearLayout.LayoutParams(dp(76), -2))
        }
        return HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            clipToPadding = false
            addView(row)
        }
    }

    private fun keys(row: String, height: Int) = LinearLayout(this).apply {
        row.forEachIndexed { i, k ->
            val v: View = if (k == '<') ImageView(this@QuickSlipActivity).apply {
                setImageResource(R.drawable.ic_backspace)
                setColorFilter(Look.INK)
                scaleType = ImageView.ScaleType.CENTER
                contentDescription = "Delete"
                setOnLongClickListener {
                    typed = ""
                    refresh()
                    true
                }
            } else label(k.toString(), 23f, "Bold", Look.INK).apply { gravity = Gravity.CENTER }
            v.background = round(Color.WHITE, 18f)
            addView(v.tap { type(k) }, LinearLayout.LayoutParams(0, dp(height), 1f).apply { if (i > 0) marginStart = dp(7) })
        }
    }

    private fun type(k: Char) {
        hideKeyboard()
        when {
            k == '<' -> typed = typed.dropLast(1)
            k == '.' -> if ('.' !in typed) typed = typed.ifEmpty { "0" } + "."
            '.' in typed -> if (typed.substringAfter('.').length < 2) typed += k
            typed == "0" -> typed = k.toString()
            typed.length < MAX_DIGITS -> typed += k
        }
        refresh()
    }

    private val amount get() = typed.toDoubleOrNull() ?: 0.0

    private fun shown(): String {
        val whole = WidgetNumbers.grouped(typed.substringBefore('.').toDoubleOrNull() ?: 0.0)
        return if ('.' in typed) whole + "." + typed.substringAfter('.') else whole
    }

    private fun refresh() {
        val sign = "−$symbol"
        amountView.text = SpannableString(sign + shown()).apply {
            setSpan(RelativeSizeSpan(0.58f), 0, sign.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            setSpan(ForegroundColorSpan(Look.FAINT), 0, sign.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            if (typed.isEmpty()) setSpan(ForegroundColorSpan(Look.FAINT), sign.length, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        payView.text = payment.second
        payView.contentDescription = "Paid with ${payment.second}. Tap to change"
        payView.setCompoundDrawablesRelative(getDrawable(payment.third)?.mutate()?.apply {
            setBounds(0, 0, dp(17), dp(17))
            setTint(Color.WHITE)
        }, null, null, null)
        for ((id, views) in circles) {
            val on = id == category.id
            views.first.backgroundTintList = ColorStateList.valueOf(if (on) accent else Color.WHITE)
            (views.first.parent as View).isSelected = on
        }
        val ready = amount > 0
        saveView.text = if (ready) "Save −$symbol${shown()} · ${category.name}" else "Type the amount"
        saveView.setTextColor(if (ready) Look.INK else Look.QUIET)
        saveView.background = round(if (ready) accent else Look.OFF, 27f)
    }

    private fun hideKeyboard() {
        if (!note.hasFocus()) return
        (getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager)?.hideSoftInputFromWindow(note.windowToken, 0)
        note.clearFocus()
    }

    // ─── Place ───────────────────────────────────────────────────────────────

    // Looked for only while the slip is on the screen.
    override fun onStart() {
        super.onStart()
        // Come back to later: the phone may be somewhere else by now.
        val old = spot?.let { SystemClock.elapsedRealtimeNanos() - it.elapsedRealtimeNanos > 5 * 60_000_000_000L } ?: true
        if (old && !placeOff && !busy && !isFinishing) findPlace()
    }

    private fun findPlace() {
        val f = finder ?: return
        if (busy) return
        spot = null
        placeName = ""
        if (!f.isLocationOn) {
            chip?.failed()
            return
        }
        chip?.finding("Finding location…")
        f.start(found = { gotPlace(it) }, nothing = { chip?.failed() })
    }

    private fun gotPlace(p: Location) {
        spot = p
        val app = applicationContext
        val at = SpentAt.of(p)
        if (savedId != 0L) WidgetEntries.setPlace(app, savedId, at)
        val mine = PlaceNames.remembered(app, at.latitude, at.longitude)
        if (mine != null) return named(p, mine)
        chip?.finding("Finding the name…")
        // The name can take long, or never come offline: the entry doesn't wait, the app names it later.
        chip?.postDelayed({ if (spot === p && placeName.isEmpty()) chip?.found("Pinned place") }, 8_000)
        Thread {
            val name = PlaceNames.of(app, at.latitude, at.longitude)
            Handler(Looper.getMainLooper()).post { named(p, name) }
        }.start()
    }

    private fun named(p: Location, name: String) {
        if (spot !== p) return // taken off, or looked for again
        placeName = name
        if (savedId != 0L && name.isNotEmpty()) WidgetEntries.setPlace(applicationContext, savedId, SpentAt.of(p, name))
        if (isDestroyed) return
        chip?.found(if (name.isEmpty()) "Pinned place" else if (SavedPlaces.isPrecise(this)) name else "Near $name")
    }

    private fun takeOffPlace() {
        placeOff = true
        spot = null
        finder?.stop()
        chip?.gone()
    }

    /** Leaving: the closest fix so far is used if the slip was saved before a good one came. */
    private fun endPlace() {
        val f = finder ?: return
        f.stop()
        if (savedId != 0L && spot == null && !placeOff) f.usable?.let { gotPlace(it) }
        chip?.still()
    }

    // ─── In, out, saved ──────────────────────────────────────────────────────

    private fun enter() {
        shade.alpha = 0f
        sheet.visibility = View.INVISIBLE
        sheet.post {
            sheet.visibility = View.VISIBLE
            sheet.translationY = sheet.height.toFloat()
            shade.animate().alpha(1f).setDuration(260).start()
            sheet.animate().translationY(0f).setDuration(380).setInterpolator(easeOut).start()
        }
    }

    private fun close() {
        if (busy) return
        busy = true
        hideKeyboard()
        leave(220) { finish() }
    }

    private fun leave(ms: Long, then: () -> Unit) {
        shade.animate().alpha(0f).setDuration(ms).start()
        sheet.animate().translationY(sheet.height.toFloat()).setDuration(ms).setInterpolator(easeOut).withEndAction(then).start()
    }

    private fun save() {
        if (amount <= 0) return
        busy = true
        hideKeyboard()
        savedId = WidgetEntries.save(
            this, amount, category, payment.first, payment.second, note.text.toString().trim(),
            spot?.let { SpentAt.of(it, placeName) }
        )
        getSharedPreferences(WidgetEntries.PREFS, MODE_PRIVATE).edit().putString(LAST_PAYMENT, payment.first).apply()
        stamp()
        slip.postDelayed({ fly() }, 420)
    }

    /** "SAVED" on the slip, as on Quick Add. */
    private fun stamp() {
        val s = label("SAVED", 18f, "ExtraBold", Look.INK).apply {
            letterSpacing = 0.1f
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = round(accent, 12f)
            rotation = -13f
            scaleX = 1.3f
            scaleY = 1.3f
            alpha = 0f
        }
        slip.addView(s, FrameLayout.LayoutParams(-2, -2, Gravity.END or Gravity.TOP).apply {
            topMargin = dp(56)
            marginEnd = dp(18)
        })
        s.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(190).setInterpolator(easeOut).withEndAction {
            slip.performHapticFeedback(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.LONG_PRESS
            )
        }.start()
    }

    /** The slip lifts off the sheet and goes into the widget's +, which then shows Undo. */
    private fun fly() {
        if (isFinishing || isDestroyed) return
        val to = intent.sourceBounds
        val moves = Build.VERSION.SDK_INT < Build.VERSION_CODES.O || ValueAnimator.areAnimatorsEnabled()
        if (to == null || !moves) {
            QuickAddWidgetProvider.showSaved(this)
            leave(260) { finish() }
            return
        }
        val picture = Bitmap.createBitmap(max(1, slip.width), max(1, slip.height), Bitmap.Config.ARGB_8888)
        slip.draw(Canvas(picture))
        val at = IntArray(2).also { slip.getLocationOnScreen(it) }
        val mine = IntArray(2).also { root.getLocationOnScreen(it) }
        val flying = ImageView(this).apply {
            setImageBitmap(picture)
            pivotX = 0f
            pivotY = 0f
            translationX = (at[0] - mine[0]).toFloat()
            translationY = (at[1] - mine[1]).toFloat()
        }
        root.addView(flying, FrameLayout.LayoutParams(slip.width, slip.height))
        slip.visibility = View.INVISIBLE
        leave(300) {}
        val scale = to.width() * 0.5f / slip.width
        flying.animate()
            .translationX(to.exactCenterX() - mine[0] - slip.width * scale / 2)
            .translationY(to.exactCenterY() - mine[1] - slip.height * scale / 2)
            .scaleX(scale).scaleY(scale).setDuration(560).setInterpolator(glide)
            .withEndAction {
                QuickAddWidgetProvider.showSaved(this)
                flying.animate().alpha(0f).setDuration(120).withEndAction { finish() }.start()
            }.start()
    }

    // Left while saving (home pressed): the entry is saved, so the widget says so.
    override fun onStop() {
        super.onStop()
        endPlace()
        if (busy && !isFinishing) {
            QuickAddWidgetProvider.showSaved(this)
            finish()
        }
    }

    override fun finish() {
        endPlace()
        super.finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() = close()

    /** The slip's paper: ink, round on top, torn in scallops below (SlipEdge in the app). */
    private class Paper(private val density: Float) : Drawable() {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Look.INK }
        private val path = Path()

        override fun onBoundsChange(b: android.graphics.Rect) {
            val r = 22f * density
            val n = max(1, (b.width() / (16f * density)).toInt())
            val step = b.width().toFloat() / n
            val edge = b.bottom - step / 2
            path.reset()
            path.moveTo(b.left.toFloat(), b.top + r)
            path.arcTo(RectF(b.left.toFloat(), b.top.toFloat(), b.left + 2 * r, b.top + 2 * r), 180f, 90f)
            path.arcTo(RectF(b.right - 2 * r, b.top.toFloat(), b.right.toFloat(), b.top + 2 * r), 270f, 90f)
            path.lineTo(b.right.toFloat(), edge)
            for (i in n - 1 downTo 0) {
                val x = b.left + i * step
                path.arcTo(RectF(x, edge - step / 2, x + step, edge + step / 2), 0f, 180f)
            }
            path.close()
        }

        override fun draw(canvas: Canvas) = canvas.drawPath(path, paint)
        override fun setAlpha(alpha: Int) { paint.alpha = alpha }
        override fun setColorFilter(f: ColorFilter?) { paint.colorFilter = f }

        @Deprecated("Deprecated in Java")
        override fun getOpacity() = PixelFormat.TRANSLUCENT
    }
}
