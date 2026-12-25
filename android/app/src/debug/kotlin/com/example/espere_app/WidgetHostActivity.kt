package com.example.espere_app
import android.app.Activity
import android.appwidget.*
import android.content.*
import android.graphics.*
import android.os.Bundle
import android.util.SizeF
import android.view.ViewGroup
import android.widget.*
import com.example.espere_app.widget.*
class WidgetHostActivity : Activity() {
    private lateinit var host: AppWidgetHost
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        val m = AppWidgetManager.getInstance(this)
        val me = ComponentName(this, QuickAddWidgetProvider::class.java)
        if (intent.hasExtra("pin")) { m.requestPinAppWidget(me, null, null); return }
        host = AppWidgetHost(this, 77); host.deleteHost(); host = AppWidgetHost(this, 77)
        val d = resources.displayMetrics.density
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(Color.rgb(140, 155, 155)); setPadding(20, 120, 0, 0) }
        fun row() = LinearLayout(this).also { col.addView(it) }
        var r = row()
        val list = if (intent.hasExtra("two")) listOf(164f to 188f, 164f to 172f, 140f to 150f, 135f to 130f, 150f to 165f, 180f to 220f) else if (intent.hasExtra("odd")) listOf(130f to 60f, 240f to 80f, 340f to 76f, 135f to 150f, 215f to 138f, 340f to 260f) else listOf(164f to 88f, 164f to 188f, 254f to 188f, 350f to 188f)
        var used = 0f
        for ((w, h) in list) {
            if (used + w > 370f) { r = row(); used = 0f }
            used += w + 8
            val id = host.allocateAppWidgetId()
            val o = Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, w.toInt()); putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w.toInt())
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, h.toInt()); putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, h.toInt())
                putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, arrayListOf(SizeF(w, h)))
            }
            val ok = m.bindAppWidgetIdIfAllowed(id, me, o)
            android.util.Log.i("HOST", "bind $ok")
            val v = host.createView(this, id, m.getAppWidgetInfo(id)); v.setPadding(0, 0, 0, 0)
            v.pivotX = 0f; v.pivotY = 0f; v.scaleX = 0.84f; v.scaleY = 0.84f
            r.addView(v, LinearLayout.LayoutParams((w * d).toInt(), (h * d).toInt()).apply { setMargins(10, 10, 10, 10) })
        }
        setContentView(ScrollView(this).apply { isFillViewport = true; addView(col, ViewGroup.LayoutParams(-1, -1)) })
        host.startListening()
        val s = 3f; val p = WidgetPainter(this, QuickAddWidgetProvider.sample(this), null).picture(330f, 180f)
        val out = Bitmap.createBitmap(990, 540, Bitmap.Config.ARGB_8888); val c = Canvas(out)
        c.drawRoundRect(RectF(0f, 0f, 990f, 540f), 26 * s, 26 * s, Paint(1).apply { color = Look.INK })
        c.drawBitmap(p, null, RectF(0f, 0f, 990f, 540f), Paint(2))
        openFileOutput("preview.png", 0).use { out.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
}
