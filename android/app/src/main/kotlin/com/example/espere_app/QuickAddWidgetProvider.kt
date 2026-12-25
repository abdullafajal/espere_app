package com.example.espere_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.SizeF
import android.widget.RemoteViews
import com.example.espere_app.widget.Look
import com.example.espere_app.widget.QuickSlipActivity
import com.example.espere_app.widget.WidgetEntries
import com.example.espere_app.widget.WidgetNumbers
import com.example.espere_app.widget.WidgetPainter
import com.example.espere_app.widget.WidgetShape
import com.example.espere_app.widget.WidgetSpot
import es.antonborri.home_widget.HomeWidgetProvider
import kotlin.math.roundToInt

/**
 * Espere's home-screen widget: what was spent today and what is left, and a + that adds an expense
 * over the home screen ([QuickSlipActivity]) without opening the app. One widget in every size
 * ([WidgetShape]); the card takes the wallpaper's colour, the + the colour picked in Settings.
 *
 * The class keeps its old name: phones find the widgets people already placed by it.
 */
class QuickAddWidgetProvider : HomeWidgetProvider() {

    companion object {
        private const val ACTION_UNDO = "com.example.espere_app.WIDGET_UNDO"
        private const val PREVIEW_ACCENT = "preview_light_accent"

        fun updateAllWidgets(context: Context) {
            val app = context.applicationContext
            val m = AppWidgetManager.getInstance(app) ?: return
            val ids = m.getAppWidgetIds(ComponentName(app, QuickAddWidgetProvider::class.java))
            if (ids.isNotEmpty()) render(app, m, ids)
            preview(app, m)
        }

        /** The entry just added shows, with Undo; a few seconds later the + is back. */
        fun showSaved(context: Context) {
            val app = context.applicationContext
            updateAllWidgets(app)
            Handler(Looper.getMainLooper()).postDelayed({ updateAllWidgets(app) }, WidgetEntries.undoLeft(app) + 100)
        }

        /**
         * For [com.example.espere_app.widget.WidgetDust]: puts a new picture on this widget at each call.
         * A whole update, at the one size on the screen: Android quietly drops partial updates of a
         * widget that has several sizes (upright and on its side), as nearly all have.
         */
        fun frames(context: Context, spot: WidgetSpot, n: WidgetNumbers, saved: Double): (Bitmap) -> Unit {
            val m = AppWidgetManager.getInstance(context)
            val rest = without(context, WidgetPainter(context, n, saved), n, spot)
            return { m.updateAppWidget(spot.id, RemoteViews(rest).apply { setImageViewBitmap(R.id.widget_picture, it) }) }
        }

        private fun render(context: Context, m: AppWidgetManager, ids: IntArray) {
            val numbers = WidgetNumbers.read(context)
            val painter = WidgetPainter(context, numbers, WidgetEntries.justSaved(context))
            for (id in ids) {
                try {
                    m.updateAppWidget(id, views(context, painter, numbers, id, m.getAppWidgetOptions(id)))
                } catch (_: Exception) {
                    // Taken off the home screen meanwhile.
                }
            }
        }

        /** One picture for each size the launcher can show it at (upright and on its side). */
        private fun views(context: Context, painter: WidgetPainter, n: WidgetNumbers, id: Int, o: Bundle?): RemoteViews {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                @Suppress("DEPRECATION")
                val sizes = o?.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                    ?.filter { it.width > 0 && it.height > 0 }?.distinct()?.take(4)
                if (!sizes.isNullOrEmpty()) {
                    return RemoteViews(sizes.associateWith { one(context, painter, n, id, it.width, it.height) })
                }
            }
            fun of(w: String, h: String): RemoteViews {
                val ww = o?.getInt(w) ?: 0
                val hh = o?.getInt(h) ?: 0
                return if (ww > 0 && hh > 0) one(context, painter, n, id, ww.toFloat(), hh.toFloat()) else one(context, painter, n, id, 330f, 180f)
            }
            return RemoteViews(
                of(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT),
                of(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            )
        }

        private fun one(context: Context, painter: WidgetPainter, n: WidgetNumbers, id: Int, w: Float, h: Float): RemoteViews {
            val spot = WidgetSpot(id, w - 2 * Look.INSET, h - 2 * Look.INSET, WidgetShape.of(w, h))
            return without(context, painter, n, spot).apply {
                setImageViewBitmap(R.id.widget_picture, painter.picture(spot.width, spot.height, spot.shape))
            }
        }

        /** The widget at one size, without its picture. */
        private fun without(context: Context, painter: WidgetPainter, n: WidgetNumbers, spot: WidgetSpot): RemoteViews {
            val v = RemoteViews(context.packageName, spot.shape.layout)
            val inset = (Look.INSET * context.resources.displayMetrics.density).roundToInt()
            v.setViewPadding(R.id.widget_root, inset, inset, inset, inset)
            if (Look.SAMSUNG) v.setInt(android.R.id.background, "setBackgroundResource", R.drawable.espere_widget_card_samsung)
            v.setContentDescription(R.id.widget_open, painter.spoken())
            open(context)?.let {
                v.setOnClickPendingIntent(R.id.widget_open, it)
                v.setOnClickPendingIntent(R.id.widget_open_beside, it)
            }
            val undo = WidgetEntries.justSaved(context) != null
            v.setContentDescription(R.id.widget_plus, if (undo) "Undo" else "Add expense")
            (if (!n.signedIn) open(context) else if (undo) undo(context) else add(context, spot))
                ?.let { v.setOnClickPendingIntent(R.id.widget_plus, it) }
            return v
        }

        // The same as tapping the app's own icon.
        private fun open(context: Context): PendingIntent? =
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                PendingIntent.getActivity(context, 1000, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            }

        // Not immutable: the launcher fills in where the card is on the screen, and the slip flies there
        // after saving. It names its own screen of this app, so nothing else can be opened with it.
        private fun add(context: Context, spot: WidgetSpot) = PendingIntent.getActivity(
            context, 1001,
            Intent(context, QuickSlipActivity::class.java).setData(spot.uri())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        )

        private fun undo(context: Context) = PendingIntent.getBroadcast(
            context, 1002, Intent(context, QuickAddWidgetProvider::class.java).setAction(ACTION_UNDO),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        /** Android 15 and newer: the list of widgets shows this one in the picked colour too. */
        private fun preview(context: Context, m: AppWidgetManager) {
            if (Build.VERSION.SDK_INT < 35) return
            val p = context.getSharedPreferences(WidgetEntries.PREFS, Context.MODE_PRIVATE)
            val accent = Look.accent(context)
            if (p.getInt(PREVIEW_ACCENT, 0) == accent) return
            try {
                val v = RemoteViews(context.packageName, R.layout.espere_widget_top)
                v.setImageViewBitmap(R.id.widget_picture, WidgetPainter(context, sample(context), null).picture(330f, 180f))
                // The system allows only a few of these an hour; false: try at the next change.
                val done = m.setWidgetPreview(
                    ComponentName(context, QuickAddWidgetProvider::class.java),
                    android.appwidget.AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN, v
                )
                if (done) p.edit().putInt(PREVIEW_ACCENT, accent).apply()
            } catch (_: Exception) {
            }
        }

        /** Made-up numbers for the list of widgets. */
        fun sample(context: Context) = WidgetNumbers(
            signedIn = true, symbol = WidgetNumbers.symbol(context), today = 312.0, month = 26180.0, share = 1355.0,
            week = listOf("F" to 640.0, "S" to 1480.0, "S" to 920.0, "M" to 410.0, "T" to 760.0, "W" to 1032.0, "T" to 312.0),
            last = null, dayGone = 0.8f, monthName = ""
        )
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_UNDO) {
            android.util.Log.i("HOST", "undo got " + WidgetEntries.undo(context))
            updateAllWidgets(context)
            return
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        render(context, appWidgetManager, appWidgetIds)
        preview(context, appWidgetManager)
    }

    // Resized: drawn again at its new size.
    override fun onAppWidgetOptionsChanged(context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        render(context, appWidgetManager, intArrayOf(appWidgetId))
    }
}
