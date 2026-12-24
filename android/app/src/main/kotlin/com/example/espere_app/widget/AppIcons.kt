package com.example.espere_app.widget

import android.content.Context
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.Drawable

/**
 * The app's own icons, drawn from the icon font it ships with, so the widget and its slip show the
 * same ones. The font holds only icons the app uses. test/home_widget_test.dart compares both lists.
 */
object AppIcons {
    const val SCHEDULE = 0xf012b
    const val MY_LOCATION = 0xf8f0
    const val PLACE = 0xf009e
    const val EXPLORE = 0xf724
    const val CHEVRON = 0xf63b
    const val SWIPE = 0xf01fe
    const val CLOSE = 0xf647
    const val ADD = 0xf537
    const val EDIT_NOTE = 0xf030f
    const val CALENDAR = 0xf06c8
    const val BACKSPACE = 0xeeb5
    const val CHECK = 0xf636

    /** The categories' icons: IconMapper (utils/icon_mapper.dart). */
    private val CATEGORIES = mapOf(
        "restaurant" to 0xf0108, "directions_car" to 0xf6b3, "home" to 0xf7f5, "movie" to 0xf8e7,
        "shopping_bag" to 0xf016f, "local_hospital" to 0xf86f, "school" to 0xf012e, "payments" to 0xf0058,
        "work" to 0xf02c7, "trending_up" to 0xf0254, "redeem" to 0xf00e6, "category" to 0xf624,
        "receipt_long" to 0xf00e1, "flight" to 0xf772, "checkroom" to 0xf639, "fitness_center" to 0xf767,
        "pets" to 0xf0077, "coffee" to 0xf655, "savings" to 0xf0128, "arrow_upward" to 0xf57e,
        "arrow_downward" to 0xf575, "flag" to 0xf768, "devices" to 0xf6a8, "favorite" to 0xf738,
        "emergency" to 0xf0313, "diamond" to 0xf0306, "volunteer_activism" to 0xf029b, "cash" to 0xf0058,
        "card" to 0xf67c, "bank" to 0xf51f, "upi" to 0xf520, "other" to 0xf8d9, "medical_services" to 0xf8b0,
        "sports_esports" to 0xf01bc, "sports_soccer" to 0xf01c7, "brush" to 0xf5ef, "music_note" to 0xf8ed,
        "science" to 0xf012f, "build" to 0xf5f3, "celebration" to 0xf625, "fastfood" to 0xf736,
        "local_gas_station" to 0xf86d, "electric_bolt" to 0xf07f4, "water_drop" to 0xf03b4,
        "family_restroom" to 0xf733, "child_care" to 0xf63c, "groups" to 0xf7c8, "shopping_cart" to 0xf0171,
        "directions_bus" to 0xf6b1, "smartphone" to 0xf019b, "subscriptions" to 0xf01ed, "spa" to 0xf01ad,
        "account_balance" to 0xf51f, "swap_horiz" to 0xf01fa, "local_cafe" to 0xf866, "storefront" to 0xf01e1,
        "laptop_mac" to 0xf841, "sell" to 0xf0145, "percent" to 0xf035e, "undo" to 0xf0261,
        "more_horiz" to 0xf8d9
    )

    val UPI = category("upi")
    val CASH = category("cash")
    val CARD = category("card")
    val BANK = category("bank")
    val OTHER = category("other")

    fun category(name: String): Int = CATEGORIES[name] ?: CATEGORIES.getValue("category")

    private var face: Typeface? = null

    @Synchronized
    fun font(context: Context): Typeface = face ?: try {
        Typeface.createFromAsset(context.assets, "flutter_assets/fonts/MaterialIcons-Regular.otf").also { face = it }
    } catch (_: Exception) {
        Typeface.DEFAULT
    }

    fun text(icon: Int) = String(Character.toChars(icon))
}

/** An icon of the app as a picture for a view: [size] px, in [colour]. */
class IconDrawable(context: Context, private val icon: Int, private val size: Int, colour: Int) : Drawable() {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = AppIcons.font(context)
        textSize = size.toFloat()
        color = colour
    }

    // The font's box is the icon's own: as wide and as high as the text size.
    override fun draw(canvas: Canvas) {
        val x = bounds.exactCenterX() - size / 2f
        val y = bounds.exactCenterY() + size / 2f
        canvas.drawText(AppIcons.text(icon), x, y, paint)
    }

    override fun getIntrinsicWidth() = size
    override fun getIntrinsicHeight() = size
    override fun setAlpha(alpha: Int) { paint.alpha = alpha }
    override fun setColorFilter(f: ColorFilter?) { paint.colorFilter = f }

    @Deprecated("Deprecated in Java")
    override fun getOpacity() = PixelFormat.TRANSLUCENT
}
