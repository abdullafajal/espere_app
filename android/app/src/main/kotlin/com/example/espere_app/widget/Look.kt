package com.example.espere_app.widget

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface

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
