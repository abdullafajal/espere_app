package com.example.espere_app.autocapture

import android.animation.ObjectAnimator
import android.animation.ValueAnimator
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.TextUtils
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.ViewGroup
import android.view.animation.LinearInterpolator
import android.view.animation.PathInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.location.LocationManagerCompat
import com.example.espere_app.R

/**
 * "Save place" on the "₹60 added" notification: a small sheet over whatever is open that reads
 * where the phone is, once, and closes itself. Espere does not open. Because this sheet is on the
 * screen, "allow while using the app" is enough: nothing is ever read in the background, and
 * leaving the sheet stops it.
 */
class SavePlaceActivity : Activity() {
    companion object {
        private const val EXTRA_ID = "entryId"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_NOTIFICATION = "notificationId"

        /** Close enough (metres) to stop waiting; the same as in the app (Places). */
        private const val GOOD_ENOUGH = 25f
        private const val WAIT_MS = 10_000L
        private const val WAIT_LONGER_MS = 20_000L

        fun intent(context: Context, entryId: Long, title: String, notificationId: Int): Intent =
            Intent(context, SavePlaceActivity::class.java)
                // Its own data, so every notification keeps its own button.
                .setData(Uri.parse("espere-place:$entryId"))
                .putExtra(EXTRA_ID, entryId)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_NOTIFICATION, notificationId)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
    }

    private val main = Handler(Looper.getMainLooper())
    private var entryId = 0L
    private var entryTitle = ""
    private var best: Location? = null
    private var listener: LocationListener? = null
    private var done = false

    private lateinit var card: LinearLayout
    private lateinit var icon: ImageView
    private lateinit var title: TextView
    private lateinit var sub: TextView
    private lateinit var action: TextView
    private var turning: ObjectAnimator? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        entryId = intent.getLongExtra(EXTRA_ID, 0)
        entryTitle = intent.getStringExtra(EXTRA_TITLE) ?: ""
        if (entryId == 0L) {
            finish()
            return
        }
        buildSheet()
    }

    // Reading starts and stops with the sheet being on the screen.
    override fun onStart() {
        super.onStart()
        if (!isFinishing && !done) find()
    }

    override fun onStop() {
        super.onStop()
        stop()
        if (!isChangingConfigurations) finish()
    }

    // ─── Finding ─────────────────────────────────────────────────────────────

    private val manager get() = getSystemService(Context.LOCATION_SERVICE) as LocationManager

    private fun find() {
        stop()
        best = null
        if (!SavedPlaces.isAllowed(this)) {
            problem("Location isn't allowed", "Allow location for Espere to save places", "Settings") {
                open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
            }
            return
        }
        if (!LocationManagerCompat.isLocationEnabled(manager)) {
            problem("Location is off", "Turn on Location on your phone", "Turn on") {
                open(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
            }
            return
        }
        show(R.drawable.ic_compass, "Finding where you are…", entryTitle, null)
        turn(true)

        val last = lastKnown()
        if (last != null && ageMs(last) < 30_000 && last.accuracy <= GOOD_ENOUGH) {
            save(last)
            return
        }
        val l = object : LocationListener {
            override fun onLocationChanged(p: Location) {
                if (ageMs(p) > 60_000) return
                val b = best
                if (b == null || p.accuracy < b.accuracy) best = p
                if (p.accuracy <= GOOD_ENOUGH) save(p)
            }

            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}

            @Deprecated("Called by older Android versions")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }
        listener = l
        for (p in providers()) {
            try {
                manager.requestLocationUpdates(p, 0L, 0f, l, Looper.getMainLooper())
            } catch (_: Exception) {
                // Not on this phone, or not allowed with approximate location: the others go on.
            }
        }
        // The closest one so far after 10 seconds; indoors the first one can take longer.
        main.postDelayed({ best?.let { save(it) } ?: lateStart() }, WAIT_MS)
    }

    private fun lateStart() {
        sub.text = "This can take longer indoors"
        main.postDelayed({
            val fix = best ?: lastKnown()?.takeIf { ageMs(it) < 10 * 60_000 && it.accuracy <= 150 }
            if (fix != null) save(fix)
            else problem("Couldn't find the place", "Try again near a window or outside", "Try again") { find() }
        }, WAIT_LONGER_MS - WAIT_MS)
    }

    private fun providers(): List<String> {
        val wanted = mutableListOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) wanted.add(0, LocationManager.FUSED_PROVIDER)
        return wanted.filter { it in manager.allProviders }
    }

    private fun lastKnown(): Location? = providers().mapNotNull {
        try {
            manager.getLastKnownLocation(it)
        } catch (_: Exception) {
            null
        }
    }.minByOrNull { ageMs(it) }

    private fun ageMs(p: Location): Long =
        (android.os.SystemClock.elapsedRealtimeNanos() - p.elapsedRealtimeNanos) / 1_000_000

    private fun stop() {
        main.removeCallbacksAndMessages(null)
        listener?.let {
            try {
                manager.removeUpdates(it)
            } catch (_: Exception) {
            }
        }
        listener = null
        if (::icon.isInitialized) turn(false)
    }

    private fun save(p: Location) {
        if (done) return
        done = true
        stop()
        SavedPlaces.add(this, entryId, p.latitude, p.longitude)
        // The app puts it on the entry: now if it is still running, else when it next opens.
        AutoCaptureBridge.notifyNewEvents()
        AutoCaptureBridge.showAdded(
            this, entryTitle, "Place saved · Tap to edit", entryId,
            intent.getIntExtra(EXTRA_NOTIFICATION, 0), askPlace = false
        )
        show(R.drawable.ic_place, "Place saved", entryTitle, null)
        card.performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK)
        main.postDelayed({ close() }, 1300)
    }

    private fun open(i: Intent) {
        try {
            startActivity(i)
        } catch (_: Exception) {
        }
    }

    // ─── The sheet ───────────────────────────────────────────────────────────

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun font(name: String): Typeface = try {
        Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/PlusJakartaSans-$name.ttf")
    } catch (_: Exception) {
        Typeface.DEFAULT_BOLD
    }

    /** The colour picked in Settings: AppAccent.options (theme/app_theme.dart), in the same order. */
    private fun accent(): Int {
        val options = listOf("#C8E64A", "#8FE3B8", "#9CCBFF", "#C3B3FF", "#FFA8C8", "#FFB68C", "#F7D64A")
        val i = (getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .all["flutter.accent_colour"] as? Number)?.toInt() ?: 0
        return Color.parseColor(options.getOrElse(i) { options[0] })
    }

    private fun round(colour: Int, radius: Int) = GradientDrawable().apply {
        setColor(colour)
        cornerRadius = dp(radius).toFloat()
    }

    private fun buildSheet() {
        val ink = Color.parseColor("#141414")
        icon = ImageView(this).apply {
            setColorFilter(ink)
            background = round(accent(), 24)
            setPadding(dp(12), dp(12), dp(12), dp(12))
        }
        title = TextView(this).apply {
            typeface = font("ExtraBold")
            textSize = 17f
            setTextColor(Color.WHITE)
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        sub = TextView(this).apply {
            typeface = font("Medium")
            textSize = 13.5f
            setTextColor(Color.parseColor("#B9BCB4"))
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
        }
        action = TextView(this).apply {
            typeface = font("Bold")
            textSize = 14f
            setTextColor(ink)
            gravity = Gravity.CENTER
            background = round(accent(), 24)
            minHeight = dp(48)
            setPadding(dp(18), 0, dp(18), 0)
            visibility = View.GONE
        }
        val words = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(title)
            addView(sub, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(2) })
        }
        card = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = round(ink, 28)
            setPadding(dp(18), dp(20), dp(18), dp(20))
            addView(icon, LinearLayout.LayoutParams(dp(48), dp(48)))
            addView(words, LinearLayout.LayoutParams(0, -2, 1f).apply {
                marginStart = dp(14)
                marginEnd = dp(10)
            })
            addView(action, LinearLayout.LayoutParams(-2, dp(48)))
            isClickable = true // a tap on the sheet is not a tap beside it
        }
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#66000000"))
            setOnClickListener { close() }
            contentDescription = "Close"
            addView(card, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply { setMargins(dp(12), dp(12), dp(12), dp(16)) })
        }
        @Suppress("DEPRECATION")
        root.setOnApplyWindowInsetsListener { _, insets ->
            (card.layoutParams as FrameLayout.LayoutParams).bottomMargin = dp(16) + insets.systemWindowInsetBottom
            card.requestLayout()
            insets
        }
        @Suppress("DEPRECATION")
        root.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
        setContentView(root, ViewGroup.LayoutParams(-1, -1))
        card.translationY = dp(160).toFloat()
        card.animate().translationY(0f).setDuration(300).setInterpolator(PathInterpolator(0.23f, 1f, 0.32f, 1f)).start()
    }

    private fun show(image: Int, head: String, line: String, button: String?) {
        icon.setImageResource(image)
        title.text = head
        sub.text = line
        sub.visibility = if (line.isEmpty()) View.GONE else View.VISIBLE
        action.text = button ?: ""
        action.visibility = if (button == null) View.GONE else View.VISIBLE
    }

    private fun problem(head: String, line: String, button: String, onTap: () -> Unit) {
        stop()
        show(R.drawable.ic_place, head, line, button)
        action.setOnClickListener { onTap() }
    }

    private fun turn(on: Boolean) {
        turning?.cancel()
        turning = null
        icon.rotation = 0f
        if (!on) return
        turning = ObjectAnimator.ofFloat(icon, View.ROTATION, 0f, 360f).apply {
            duration = 1600
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            start()
        }
    }

    private fun close() {
        if (isFinishing) return
        stop()
        card.animate().translationY(card.height + dp(60).toFloat()).setDuration(200)
            .setInterpolator(PathInterpolator(0.23f, 1f, 0.32f, 1f)).withEndAction { finish() }.start()
    }
}
