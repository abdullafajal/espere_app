package com.example.espere_app.widget

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build

/** The app's colours and font for what is drawn without Flutter (widget, its slip, "Save place"). */
object Look {
    val INK = Color.parseColor("#141414") // AppColors.dark
    val GROUND = Color.parseColor("#F5F6F2") // AppColors.background
    val CARD = Color.parseColor("#222520") // AppColors.darkCard
    val RAISED = Color.parseColor("#2B2E28") // AppColors.darkCardRaised
    val TRACK = Color.parseColor("#3A3D38")
    val MUTED = Color.parseColor("#B9BDB5") // AppColors.darkMuted
    val FAINT = Color.parseColor("#8E938A") // AppColors.darkFaint
    val QUIET = Color.parseColor("#5B6058") // AppColors.muted
    val OFF = Color.parseColor("#E3E5DD") // KitColors.track
    val SURFACE = Color.parseColor("#F2F3EE") // AppColors.surface

    /** The colour picked in Settings: AppAccent.options (theme/app_theme.dart), in the same order. */
    private val ACCENTS = listOf("#C8E64A", "#8FE3B8", "#9CCBFF", "#C3B3FF", "#FFA8C8", "#FFB68C", "#F7D64A")

    fun accent(context: Context): Int {
        val i = (context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .all["flutter.accent_colour"] as? Number)?.toInt() ?: 0
        return Color.parseColor(ACCENTS.getOrElse(i) { ACCENTS[0] })
    }

    /**
     * Samsung's own widgets and folders keep this much free around them inside their place on the home
     * screen; a widget that fills its place looks bigger beside them. Other launchers do it themselves.
     */
    val SAMSUNG = Build.MANUFACTURER.equals("samsung", ignoreCase = true)
    val INSET = if (SAMSUNG) 5f else 0f

    /**
     * Samsung's home screen shows widgets smaller than it tells them (measured on a phone). So a round
     * corner has to be bigger there too: drawable/espere_widget_card_samsung.xml.
     * It is only the least we ask for: the home screen rounds the card itself, like every widget.
     */
    val SHOWN = if (SAMSUNG) 0.84f else 1f

    /**
     * The widget's card on Android 12 and newer, as drawable-v31/espere_widget_card.xml mixes it from
     * the wallpaper's colours. Null on older phones: the card is ink there.
     */
    fun card(context: Context): Int? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        val a = context.getColor(android.R.color.system_accent1_200)
        val b = context.getColor(android.R.color.system_accent2_200)
        fun mix(part: (Int) -> Int) = ((part(a) + part(b)) / 2f * 0.95f + 20 * 0.05f).toInt()
        return Color.rgb(mix(Color::red), mix(Color::green), mix(Color::blue))
    }

    private val fonts = HashMap<String, Typeface>()

    /** Plus Jakarta Sans, the app's own font: "Medium", "SemiBold", "Bold" or "ExtraBold". */
    @Synchronized
    fun font(context: Context, name: String): Typeface = fonts.getOrPut(name) {
        try {
            Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/PlusJakartaSans-$name.ttf")
        } catch (_: Exception) {
            Typeface.DEFAULT_BOLD
        }
    }
}
