package com.example.espere_app.widget

import android.animation.ObjectAnimator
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
import android.text.TextUtils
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
import android.widget.TextView
import com.example.espere_app.QuickAddWidgetProvider
import com.example.espere_app.autocapture.PlaceFinder
import com.example.espere_app.autocapture.PlaceNames
import com.example.espere_app.autocapture.SavedPlaces
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.hypot
import kotlin.math.max

/**
 * The + on the widget: the app's Quick Add over the home screen, without its top row (Expense /
 * Income, Scan). The same slip, lines, categories and keys (quick_add_screen.dart: change both).
 * Save stamps the slip, which flies into the widget. Espere itself doesn't open.
 */
class QuickSlipActivity : Activity() {
    companion object {
        private const val LAST_PAYMENT = "qa_last_payment"
        private const val MAX_DIGITS = 8

        /** The server's keys, in Quick Add's words. */
        private val PAYMENTS = listOf(
            Triple("upi", "UPI", AppIcons.UPI),
            Triple("cash", "Cash", AppIcons.CASH),
            Triple("card", "Card", AppIcons.CARD),
            Triple("bank", "Bank", AppIcons.BANK),
            Triple("other", "Other", AppIcons.OTHER)
        )
    }

    private val glide = PathInterpolator(0.35f, 0.05f, 0.1f, 1f)
    private lateinit var ui: SlipUi
    private val accent get() = ui.accent
    private val easeOut get() = ui.easeOut
    private var symbol = "₹"
    private var typed = ""
    private var busy = false
    private lateinit var categories: List<CategoryItem>
    private lateinit var category: CategoryItem
    private var payment = PAYMENTS[0]
    private var date: Long? = null // null: now
    private var budgets = emptyMap<Int, Budget>()

    private lateinit var root: FrameLayout
    private lateinit var shade: View
    private lateinit var sheet: SheetLayout
    private lateinit var slip: FrameLayout
    private lateinit var dayView: TextView
    private lateinit var amountView: TextView
    private lateinit var signView: TextView
    private lateinit var categoryIcon: ImageView
    private lateinit var categoryView: TextView
    private lateinit var budgetView: TextView
    private lateinit var whenView: TextView
    private lateinit var chips: LinearLayout
    private lateinit var payView: TextView
    private lateinit var noteView: TextView
    private lateinit var noteRow: LinearLayout
    private lateinit var note: EditText
    private lateinit var countView: TextView
    private lateinit var strip: HorizontalScrollView
    private lateinit var saveView: TextView
    private var panel: View? = null
    private var bottomInset = 0
    private var place: PlaceLine? = null
    private var finder: PlaceFinder? = null
    private var spot: Location? = null
    private var placeName = ""
    private var placeOff = false // taken off with ✕
    private var savedId = 0L
    private var before: WidgetNumbers? = null // what the widget showed when the entry was saved
    private var changing = false // the numbers on the widget are turning to dust
    private var undoAt: Pair<Float, Float>? = null // the widget's Undo on the screen, while its numbers change
    private var turned = 0
    private val circles = HashMap<Int, Pair<View, TextView>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        categories = WidgetEntries.categories(this)
        if (!WidgetNumbers.signedIn(this) || categories.isEmpty()) {
            // Nothing to add to yet: Espere itself comes first.
            packageManager.getLaunchIntentForPackage(packageName)?.let { startActivity(it) }
            finish()
            return
        }
        ui = SlipUi(this, Look.accent(this))
        turned = resources.configuration.orientation
        budgets = WidgetNumbers.budgets(this)
        symbol = WidgetNumbers.symbol(this)
        val used = getSharedPreferences(WidgetEntries.PREFS, MODE_PRIVATE).getString(LAST_PAYMENT, null)
        payment = PAYMENTS.firstOrNull { it.first == used } ?: PAYMENTS[0]
        category = categories.firstOrNull { it.id == savedInstanceState?.getInt("category") } ?: categories.first()
        typed = savedInstanceState?.getString("typed") ?: ""
        placeOff = savedInstanceState?.getBoolean("placeOff") ?: false
        date = savedInstanceState?.getLong("date")?.takeIf { it > 0 }
        if (SavedPlaces.canAsk(this)) finder = PlaceFinder(this)
        build()
        savedInstanceState?.getString("payment")?.let { key -> payment = PAYMENTS.first { it.first == key } }
        refresh()
        strip.post { reveal(false) }
        if (savedInstanceState == null) enter()
    }

    override fun onRestoreInstanceState(state: Bundle) {
        super.onRestoreInstanceState(state)
        if (::note.isInitialized) refresh() // the note is back in its field now
    }

    override fun onSaveInstanceState(out: Bundle) {
        super.onSaveInstanceState(out)
        if (!::category.isInitialized) return
        out.putString("typed", typed)
        out.putInt("category", category.id)
        out.putString("payment", payment.first)
        out.putBoolean("placeOff", placeOff)
        out.putLong("date", date ?: 0)
    }

    // ─── Screen ──────────────────────────────────────────────────────────────

    private fun dp(v: Int) = ui.dp(v)

    /** Pressable, unless the slip is being saved or is leaving. */
    private fun <T : View> T.tap(sound: Int = HapticFeedbackConstants.KEYBOARD_TAP, small: Float = 0.95f, action: () -> Unit): T =
        ui.press(this, sound, small) { if (!busy) action() }

    /** A low screen: the slip and the circles are drawn a little tighter, as in the app. */
    private var compact = false

    private fun build() {
        val lines = if (finder != null) 3 else 2
        compact = resources.configuration.screenHeightDp < 660 + 43 * lines
        slip = FrameLayout(this).apply {
            background = Paper(resources.displayMetrics.density)
            addView(slipContent(), FrameLayout.LayoutParams(-1, -2))
        }
        val gap = if (compact) 8 else 12
        val scroll = LowScroll(this, FrameLayout(this).apply {
            setPadding(dp(20), 0, dp(20), 0)
            addView(slip, FrameLayout.LayoutParams(-1, -2))
        })
        saveView = ui.label("", 16f, "ExtraBold", Look.INK).apply {
            gravity = Gravity.CENTER
            setPadding(dp(16), 0, dp(16), 0)
            ellipsize = TextUtils.TruncateAt.END
        }.tap(HapticFeedbackConstants.CONTEXT_CLICK) { save() }
        sheet = SheetLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = top()
            isClickable = true
            scroller = scroll
            addView(handle { close() }, ui.size(-1, 24))
            addView(scroll, ui.size(-1, -2))
            addView(categoryHead(), ui.size(-1, -2, top = gap))
            addView(categoryRow(), ui.size(-1, -2, top = if (compact) 6 else 8))
            for ((i, row) in listOf("123", "456", "789", ".0<").withIndex()) {
                addView(keys(row), ui.size(-1, if (compact) 50 else 56, top = if (i == 0) gap else 6))
            }
            addView(saveView, ui.size(-1, if (compact) 52 else 56, top = 8).apply {
                marginStart = dp(16)
                marginEnd = dp(16)
            })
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
            bottomInset = i.systemWindowInsetBottom
            sheet.setPadding(0, 0, 0, dp(gap) + bottomInset)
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

    private fun top() = GradientDrawable().apply {
        setColor(Look.GROUND)
        val r = dp(28).toFloat()
        cornerRadii = floatArrayOf(r, r, r, r, 0f, 0f, 0f, 0f)
    }

    /** The bar at the top of a sheet: pull it down, or tap it, to close. */
    @SuppressLint("ClickableViewAccessibility")
    private fun handle(shut: () -> Unit) = FrameLayout(this).apply {
        contentDescription = "Close"
        addView(View(context).apply { background = ui.round(Look.OFF, 3f) }, FrameLayout.LayoutParams(dp(40), dp(5), Gravity.CENTER))
        var from = 0f
        setOnClickListener { shut() }
        setOnTouchListener { v, e ->
            val all = v.parent as View
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> from = e.rawY
                MotionEvent.ACTION_MOVE -> all.translationY = max(0f, e.rawY - from)
                MotionEvent.ACTION_UP -> if (all.translationY > dp(80) || e.rawY - from < dp(6)) v.performClick() else back(all)
                MotionEvent.ACTION_CANCEL -> back(all)
            }
            true
        }
    }

    private fun back(v: View) = v.animate().translationY(0f).setDuration(260).setInterpolator(easeOut).start()

    private fun slipContent(): View {
        val high = if (compact) 36 else 42
        dayView = ui.label("", 10f, "Bold", Look.FAINT).apply { letterSpacing = 0.12f }
        signView = ui.label("−$symbol", 28f, "Bold", Look.FAINT)
        amountView = ui.label("", if (compact) 46f else 60f, "ExtraBold", Color.WHITE).apply { letterSpacing = -0.04f }
        val cursor = View(this).apply { background = ui.round(accent, 2f) }
        if (moves) ObjectAnimator.ofFloat(cursor, "alpha", 0f, 1f).apply {
            duration = 1000
            repeatCount = ValueAnimator.INFINITE
            repeatMode = ValueAnimator.REVERSE
            start()
        }
        categoryIcon = ui.lineIcon(AppIcons.OTHER)
        categoryView = ui.label("", 14f, "ExtraBold", Color.WHITE)
        budgetView = ui.label("", 12f, "SemiBold", Look.MUTED)
        whenView = ui.label("", 14f, "ExtraBold", Color.WHITE)
        payView = chip().tap {
            payment = PAYMENTS[(PAYMENTS.indexOf(payment) + 1) % PAYMENTS.size]
            refresh()
        }
        payView.setOnLongClickListener {
            if (!busy) pickPayment()
            true
        }
        noteView = chip().tap { openNote() }
        note = EditText(this).apply {
            id = View.generateViewId()
            hint = "What was it? e.g. Lunch with team"
            setHintTextColor(Look.FAINT)
            setTextColor(Color.WHITE)
            textSize = 14f
            typeface = Look.font(this@QuickSlipActivity, "SemiBold")
            background = null
            setPadding(0, 0, 0, 0)
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            filters = arrayOf(android.text.InputFilter.LengthFilter(120))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) textCursorDrawable = ui.round(accent, 1f).apply { setSize(dp(2), dp(18)) }
            setOnEditorActionListener { _, _, _ ->
                closeNote()
                true
            }
        }
        noteRow = ui.row {
            visibility = View.GONE
            addView(ui.column {
                gravity = Gravity.CENTER_VERTICAL
                addView(note, ui.size(-1, 28))
                addView(View(context).apply { background = ui.round(accent, 1f) }, ui.size(-1, 2))
            }, ui.size(0, -1, 1f))
            addView(ui.label("Done", 13f, "ExtraBold", Look.INK).apply {
                gravity = Gravity.CENTER
                background = ui.round(accent, 15f)
                setPadding(dp(14), 0, dp(14), 0)
            }.tap { closeNote() }, ui.size(-2, 30, start = 10))
        }
        chips = ui.row {
            addView(payView, ui.size(-2, 32))
            addView(noteView, ui.size(-2, 32, start = 6))
        }
        return ui.column {
            isFocusableInTouchMode = true // so the note doesn't take the focus by itself
            setPadding(dp(18), dp(if (compact) 10 else 14), dp(18), dp(if (compact) 20 else 24))
            addView(ui.row {
                addView(ui.label("ESPERE · NEW ENTRY", 10f, "Bold", Look.FAINT).apply { letterSpacing = 0.12f }, ui.size(0, -2, 1f))
                addView(dayView)
            }, ui.size(-1, -2))
            addView(FitView(context, ui.row {
                addView(signView)
                addView(amountView, ui.size(-2, -2, start = 4))
                addView(cursor, ui.size(3, 48, start = 4))
            }), ui.size(-1, if (compact) 50 else 66, top = if (compact) 4 else 8))
            addView(DotsView(context), ui.size(-1, 2, top = 8))
            addView(ui.row {
                addView(categoryIcon, ui.size(28, 28))
                addView(categoryView, ui.size(0, -2, 1f, start = 10))
                addView(budgetView, ui.size(-2, -2, start = 8))
            }, ui.size(-1, high))
            addView(rule(), ui.size(-1, 1))
            addView(ui.row {
                addView(ui.lineIcon(AppIcons.SCHEDULE), ui.size(28, 28))
                addView(whenView, ui.size(0, -2, 1f, start = 10))
                addView(ui.label("Change", 12f, "Bold", Look.MUTED))
                addView(ui.icon(AppIcons.CHEVRON, 18f, Look.FAINT), ui.size(18, 18))
            }.tap(small = 0.98f) { pickWhen() }, ui.size(-1, high))
            if (finder != null) {
                addView(rule(), ui.size(-1, 1))
                place = PlaceLine(ui, add = { if (!busy) addPlace() }, off = { if (!busy) takeOffPlace() })
                addView(place, ui.size(-1, high))
            }
            addView(chips, ui.size(-1, 36, top = 4))
            addView(noteRow, ui.size(-1, 36, top = 4))
        }
    }

    private fun rule() = View(this).apply { setBackgroundColor(Look.CARD) }

    private fun chip() = ui.label("", 12f, "Bold", Color.WHITE).apply {
        gravity = Gravity.CENTER_VERTICAL
        background = ui.round(Look.CARD, 16f)
        setPadding(dp(10), 0, dp(11), 0)
        compoundDrawablePadding = dp(5)
        maxWidth = dp(250)
    }

    private fun TextView.start(icon: Int, colour: Int) =
        setCompoundDrawablesRelativeWithIntrinsicBounds(ui.picture(icon, 14f, colour), null, null, null)

    private fun categoryHead() = ui.row {
        setPadding(dp(18), 0, dp(18), 0)
        addView(ui.label("Category", 13f, "ExtraBold", Look.INK))
        countView = ui.label("", 12f, "SemiBold", Look.QUIET)
        addView(countView, ui.size(0, -2, 1f, start = 8))
        addView(ui.icon(AppIcons.SWIPE, 15f, Look.QUIET), ui.size(15, 15))
        addView(ui.label("Swipe", 12f, "SemiBold", Look.QUIET), ui.size(-2, -2, start = 4))
    }

    /** The categories in a row of circles, most used first; the picked one is bigger. */
    private fun categoryRow(): View {
        val big = if (compact) 50 else 58
        val row = ui.row { setPadding(dp(16), 0, dp(16), 0) }
        categories.forEachIndexed { i, cat ->
            val icon = ui.icon(AppIcons.category(cat.icon), if (compact) 22f else 25f, Look.INK).apply {
                background = ui.round(Color.WHITE, big / 2f)
            }
            val name = ui.label(cat.name, 12f, "SemiBold", Look.QUIET).apply { gravity = Gravity.CENTER }
            circles[cat.id] = icon to name
            row.addView(ui.column {
                gravity = Gravity.CENTER_HORIZONTAL
                contentDescription = cat.name
                addView(icon, ui.size(big, big))
                addView(name, ui.size(-1, -2, top = 4))
            }.tap {
                category = cat
                refresh()
                reveal(true)
            }, ui.size(64, -2, start = if (i == 0) 0 else 6))
        }
        strip = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            addView(row)
        }
        return strip
    }

    /** Brings the picked category to the middle. */
    private fun reveal(smooth: Boolean) {
        val item = circles[category.id]?.first?.parent as? View ?: return
        val x = item.left + item.width / 2 - strip.width / 2
        if (smooth) strip.smoothScrollTo(x, 0) else strip.scrollTo(x, 0)
    }

    private fun keys(row: String) = ui.row {
        setPadding(dp(16), 0, dp(16), 0)
        row.forEachIndexed { i, k ->
            val v: View = if (k == '<') ui.icon(AppIcons.BACKSPACE, 22f, Look.INK).apply {
                contentDescription = "Delete digit"
                setOnLongClickListener {
                    typed = ""
                    refresh()
                    true
                }
            } else ui.label(k.toString(), 24f, "Bold", Look.INK).apply { gravity = Gravity.CENTER }
            v.background = ui.round(Color.WHITE, 16f)
            addView(v.tap(small = 0.92f) { type(k) }, ui.size(0, -1, 1f, start = if (i == 0) 0 else 6))
        }
    }

    // ─── When, payment and note ──────────────────────────────────────────────

    private fun pickWhen() {
        closeNote()
        open(WhenPanel(ui, date) {
            date = it
            shut()
            refresh()
        })
    }

    private fun pickPayment() {
        closeNote()
        open(ui.column {
            setPadding(dp(20), dp(14), dp(20), dp(12))
            addView(ui.label("Paid with", 16f, "Bold", Look.INK), ui.size(-2, -2).apply { bottomMargin = dp(8) })
            for (p in PAYMENTS) addView(ui.row {
                isSelected = p == payment
                addView(ui.icon(p.third, 20f, Look.INK).apply { background = ui.round(Color.WHITE, 20f) }, ui.size(40, 40))
                addView(ui.label(p.second, 15f, "Bold", Look.INK), ui.size(0, -2, 1f, start = 14))
                if (p == payment) addView(ui.icon(AppIcons.CHECK, 22f, Look.INK), ui.size(24, 24))
            }.tap(small = 0.98f) {
                payment = p
                shut()
                refresh()
            }, ui.size(-1, 56))
        })
    }

    /** A second sheet over the slip. */
    private fun open(content: View) {
        if (panel != null) return
        val dim = View(this).apply {
            setBackgroundColor(Color.parseColor("#7A000000"))
            contentDescription = "Close"
            setOnClickListener { shut() }
        }
        val card = ui.column {
            background = top()
            isClickable = true
            setPadding(0, 0, 0, bottomInset)
            addView(handle { shut() }, ui.size(-1, 24))
            addView(content, ui.size(-1, -2))
        }
        panel = FrameLayout(this).apply {
            addView(dim, FrameLayout.LayoutParams(-1, -1))
            addView(card, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        }.also { root.addView(it, FrameLayout.LayoutParams(-1, -1)) }
        dim.alpha = 0f
        card.visibility = View.INVISIBLE
        card.post {
            card.visibility = View.VISIBLE
            card.translationY = card.height.toFloat()
            dim.animate().alpha(1f).setDuration(220).start()
            card.animate().translationY(0f).setDuration(340).setInterpolator(easeOut).start()
        }
    }

    private fun shut() {
        val p = panel as? FrameLayout ?: return
        panel = null
        p.getChildAt(0).animate().alpha(0f).setDuration(200).start()
        val card = p.getChildAt(1)
        card.animate().translationY(card.height.toFloat()).setDuration(220).setInterpolator(easeOut).withEndAction { root.removeView(p) }.start()
    }

    /** The note is typed on the slip itself: its line takes the chips' place. */
    private fun openNote() {
        chips.visibility = View.GONE
        noteRow.visibility = View.VISIBLE
        note.requestFocus()
        note.setSelection(note.length())
        note.post { keyboard?.showSoftInput(note, 0) }
    }

    private fun closeNote() {
        if (noteRow.visibility != View.VISIBLE) return
        keyboard?.hideSoftInputFromWindow(note.windowToken, 0)
        note.clearFocus()
        noteRow.visibility = View.GONE
        chips.visibility = View.VISIBLE
        refresh()
    }

    private val keyboard get() = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
    private val moves get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.O || ValueAnimator.areAnimatorsEnabled()

    private fun type(k: Char) {
        closeNote()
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
        dayView.text = SimpleDateFormat("EEE d MMM", Locale.ENGLISH).format(Date(date ?: System.currentTimeMillis())).uppercase(Locale.ENGLISH)
        amountView.text = shown()
        amountView.setTextColor(if (typed.isEmpty()) Look.RAISED else Color.WHITE)
        (amountView.parent as View).contentDescription = "Amount −$symbol${shown()}"

        categoryIcon.setImageDrawable(ui.picture(AppIcons.category(category.icon), 15f, Color.WHITE))
        categoryView.text = category.name
        val b = budgets[category.id]
        budgetView.visibility = if (b == null) View.GONE else View.VISIBLE
        if (b != null) {
            val left = b.limit - b.spent - amount
            val over = left < 0
            budgetView.text = symbol + WidgetNumbers.grouped(left) + (if (over) " over" else " left") + if (amount > 0) " after this" else ""
            // As in the app: the pill only once this entry goes over the limit.
            val pill = over && amount > 0
            budgetView.typeface = Look.font(this, if (pill) "ExtraBold" else "SemiBold")
            budgetView.setTextColor(if (pill) Look.INK else Look.MUTED)
            budgetView.background = if (pill) ui.round(accent, 10f) else null
            budgetView.setPadding(if (pill) dp(8) else 0, if (pill) dp(5) else 0, if (pill) dp(8) else 0, if (pill) dp(5) else 0)
        }
        whenView.text = whenLabel(date)
        (whenView.parent as View).contentDescription = "When: ${whenLabel(date)}. Change"

        payView.text = payment.second
        payView.contentDescription = "Paid with ${payment.second}. Tap for the next, hold for all"
        payView.start(payment.third, Color.WHITE)
        val words = note.text.toString().trim()
        noteView.text = words.ifEmpty { "Note" }
        noteView.contentDescription = if (words.isEmpty()) "Add a note" else "Note: $words. Change it"
        noteView.setTextColor(if (words.isEmpty()) Look.MUTED else Color.WHITE)
        noteView.start(if (words.isEmpty()) AppIcons.ADD else AppIcons.EDIT_NOTE, if (words.isEmpty()) Look.MUTED else Color.WHITE)

        countView.text = "${categories.indexOf(category) + 1} of ${categories.size}"
        for ((id, views) in circles) {
            val (circle, name) = views
            val on = id == category.id
            circle.backgroundTintList = ColorStateList.valueOf(if (on) accent else Color.WHITE)
            val size = if (on) 1f else 0.83f
            if (!circle.isLaidOut) {
                circle.scaleX = size
                circle.scaleY = size
            } else circle.animate().scaleX(size).scaleY(size).setDuration(240).setInterpolator(easeOut).start()
            name.typeface = Look.font(this, if (on) "ExtraBold" else "SemiBold")
            name.setTextColor(if (on) Look.INK else Look.QUIET)
            (circle.parent as View).isSelected = on
        }
        val ready = amount > 0
        saveView.text = if (busy) "Saved" else if (ready) "Save −$symbol${shown()} · ${category.name}" else "Type the amount"
        saveView.setTextColor(if (ready) Look.INK else Look.QUIET)
        saveView.background = ui.round(if (ready) accent else Look.OFF, 28f)
    }

    // ─── Place ───────────────────────────────────────────────────────────────

    // Looked for only while the slip is on the screen.
    override fun onStart() {
        super.onStart()
        if (::whenView.isInitialized && !busy) refresh() // "Now" is the time now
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
            place?.failed()
            return
        }
        place?.finding("Finding location…")
        f.start(found = { gotPlace(it) }, nothing = { place?.failed() })
    }

    private fun gotPlace(p: Location) {
        spot = p
        val app = applicationContext
        val at = SpentAt.of(p)
        if (savedId != 0L) WidgetEntries.setPlace(app, savedId, at)
        val mine = PlaceNames.remembered(app, at.latitude, at.longitude)
        if (mine != null) return named(p, mine)
        place?.finding("Finding the name…")
        // The name can take long, or never come offline: the entry doesn't wait, the app names it later.
        place?.postDelayed({ if (spot === p && placeName.isEmpty()) place?.found("Pinned place") }, 8_000)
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
        place?.found(name.ifEmpty { "Pinned place" }, near = name.isNotEmpty() && !SavedPlaces.isPrecise(this))
    }

    private fun takeOffPlace() {
        placeOff = true
        spot = null
        placeName = ""
        finder?.stop()
        place?.empty()
    }

    /** "Add current location", or "Not found · Try again". */
    private fun addPlace() {
        placeOff = false
        findPlace()
    }

    /** Leaving: the closest fix so far is used if the slip was saved before a good one came. */
    private fun endPlace() {
        val f = finder ?: return
        f.stop()
        if (savedId != 0L && spot == null && !placeOff) f.usable?.let { gotPlace(it) }
        place?.still()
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
        closeNote()
        leave(220) { finish() }
    }

    private fun leave(ms: Long, then: () -> Unit) {
        shade.animate().alpha(0f).setDuration(ms).start()
        sheet.animate().translationY(sheet.height.toFloat()).setDuration(ms).setInterpolator(easeOut).withEndAction(then).start()
    }

    private fun save() {
        if (amount <= 0) return
        closeNote()
        busy = true
        before = WidgetNumbers.read(this)
        savedId = WidgetEntries.save(
            this, amount, category, payment.first, payment.second, note.text.toString().trim(),
            spot?.let { SpentAt.of(it, placeName) }, date
        )
        getSharedPreferences(WidgetEntries.PREFS, MODE_PRIVATE).edit().putString(LAST_PAYMENT, payment.first).apply()
        refresh()
        stamp()
        slip.postDelayed({ fly() }, 420)
    }

    /** "SAVED" on the slip, as on Quick Add. */
    private fun stamp() {
        val s = ui.label("SAVED", 18f, "ExtraBold", Look.INK).apply {
            letterSpacing = 0.1f
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = ui.round(accent, 12f).apply { setStroke(dp(3), Look.INK) }
            rotation = -13f
            scaleX = 1.3f
            scaleY = 1.3f
            alpha = 0f
        }
        slip.addView(s, FrameLayout.LayoutParams(-2, -2, Gravity.END or Gravity.TOP).apply {
            topMargin = dp(40)
            marginEnd = dp(16)
        })
        s.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(190).setInterpolator(easeOut).withEndAction {
            slip.performHapticFeedback(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.LONG_PRESS
            )
        }.start()
    }

    /**
     * The slip lifts off the sheet and lands on the widget's amount. Where it lands, the old numbers turn
     * to dust and the new ones gather ([WidgetDust]), as after an edit in the app; the + then shows Undo.
     */
    private fun fly() {
        if (isFinishing || isDestroyed) return
        val card = intent.sourceBounds
        val spot = WidgetSpot.of(intent.data)
        val old = before
        if (card == null || spot == null || old == null || !moves || turned != resources.configuration.orientation) {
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
        val dust = WidgetDust(applicationContext, spot, old, WidgetNumbers.read(this), amount)
        val sand = WidgetDust.wanted(this)
        root.addView(flying, FrameLayout.LayoutParams(slip.width, slip.height))
        slip.visibility = View.INVISIBLE
        leave(300) {}
        // The amount on the screen: the card's corner is exact, its size only as the home screen tells it.
        val dp = card.width() / spot.width * Look.SHOWN
        val to = dust.amount
        val scale = (to.width() * dp / slip.width).coerceIn(0.12f, 0.4f)
        flying.animate()
            .translationX(card.left - mine[0] + to.centerX() * dp - slip.width * scale / 2)
            .translationY(card.top - mine[1] + to.centerY() * dp - slip.height * scale / 2)
            .scaleX(scale).scaleY(scale).setDuration(560).setInterpolator(glide)
            .withEndAction {
                if (isFinishing || isDestroyed) return@withEndAction
                undoAt = dust.plus?.let { card.left + it.centerX() * dp to card.top + it.centerY() * dp }
                if (sand) change(dust) else QuickAddWidgetProvider.showSaved(this)
                flying.animate().alpha(0f).setDuration(160).withEndAction { if (!sand) finish() }.start()
            }.start()
    }

    /** The widget changes its numbers; this screen, empty now, gives the buzz and takes a tap on Undo. */
    private fun change(dust: WidgetDust) {
        changing = true
<<<<<<< HEAD
        android.util.Log.i("HOST", "dust start")
        window.addFlags(WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)
        if (android.provider.Settings.Global.getInt(this.contentResolver, "espv", 0) > 0) window.attributes = window.attributes.apply { alpha = 0f }
=======
        window.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)
>>>>>>> claude/same-slip-1798140034
        val app = applicationContext
        dust.play(tick = { root.post { root.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP) } }) {
            android.util.Log.i("HOST", "dust end")
            QuickAddWidgetProvider.showSaved(app)
            root.post { finish() }
        }
    }

    // Android lets no touch through a screen to the one below it, not even through an empty one: until
    // this one closes, a tap on the widget's Undo comes here.
    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (!changing) return super.dispatchTouchEvent(ev)
        val (x, y) = undoAt ?: return true
        if (ev.actionMasked == MotionEvent.ACTION_UP && hypot(ev.rawX - x, ev.rawY - y) < dp(36) && WidgetEntries.undo(this)) {
            root.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            QuickAddWidgetProvider.updateAllWidgets(this) // the dust sees it too, and stops
        }
        return true
    }

    // Left while saving (home pressed): the entry is saved, so the widget says so.
    override fun onStop() {
        super.onStop()
        endPlace()
        if (busy && !isFinishing) {
            if (!changing) QuickAddWidgetProvider.showSaved(this)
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
    override fun onBackPressed() = if (panel != null) shut() else if (noteRow.visibility == View.VISIBLE) closeNote() else close()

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
