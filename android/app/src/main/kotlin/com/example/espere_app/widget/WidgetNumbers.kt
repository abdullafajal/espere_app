package com.example.espere_app.widget

import android.content.Context
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.roundToLong

/** A category's budget this month, and what has been spent of it. */
data class Budget(val limit: Double, val spent: Double)

/** What the widget shows, counted from the entries saved on the phone. */
data class WidgetNumbers(
    val signedIn: Boolean,
    val symbol: String,
    val today: Double,
    val month: Double,
    /** Today's share of the month's income (income ÷ days in the month), as on Home. 0: no income. */
    val share: Double,
    /** The last 7 days, oldest first, today last: the day's letter and what was spent. */
    val week: List<Pair<String, Double>>,
    val last: Last?,
    /** How much of the day has gone (0..1): the tick on the bar. */
    val dayGone: Float,
    val monthName: String
) {
    data class Last(val title: String, val time: String, val amount: Double, val icon: Int)

    companion object {
        const val FLUTTER_PREFS = "FlutterSharedPreferences"

        fun read(context: Context, now: Calendar = Calendar.getInstance()): WidgetNumbers {
            val p = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            var today = 0.0
            var month = 0.0
            var income = 0.0
            var last: JSONObject? = null
            var lastAt = Long.MIN_VALUE
            val days = (6 downTo 0).map { back -> (now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, -back) } }
            val spent = DoubleArray(7)
            try {
                val arr = JSONObject(p.getString("flutter.cache_transactions", null) ?: "{}").optJSONArray("transactions")
                for (i in 0 until (arr?.length() ?: 0)) {
                    val t = arr!!.optJSONObject(i) ?: continue
                    val at = parseDate(t.optString("date")) ?: continue
                    val amount = number(t.optString("amount"))
                    val sameMonth = sameMonth(at, now)
                    if (t.optString("type", "expense") == "income") {
                        if (sameMonth) income += amount
                        continue
                    }
                    if (sameMonth) month += amount
                    val d = days.indexOfFirst { sameDay(it, at) }
                    if (d >= 0) spent[d] += amount
                    if (d == 6) today += amount
                    if (at.timeInMillis > lastAt && at.timeInMillis <= now.timeInMillis + 60_000) {
                        last = t
                        lastAt = at.timeInMillis
                    }
                }
            } catch (_: Exception) {
                // Nothing saved yet, or not readable: zeros.
            }
            val letters = "SMTWTFS"
            return WidgetNumbers(
                signedIn = signedIn(context),
                symbol = symbol(context),
                today = today,
                month = month,
                share = income / now.getActualMaximum(Calendar.DAY_OF_MONTH),
                week = days.mapIndexed { i, d -> letters[d.get(Calendar.DAY_OF_WEEK) - 1].toString() to spent[i] },
                last = last?.let { lastOf(it, lastAt, now) },
                dayGone = (now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)) / 1440f,
                monthName = now.getDisplayName(Calendar.MONTH, Calendar.LONG, Locale.ENGLISH) ?: ""
            )
        }

        /** This month's category budgets by category id (BudgetService.byCategory in the app). */
        fun budgets(context: Context, now: Calendar = Calendar.getInstance()): Map<Int, Budget> = try {
            val p = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            val spent = HashMap<Int, Double>()
            val txns = JSONObject(p.getString("flutter.cache_transactions", null) ?: "{}").optJSONArray("transactions")
            for (i in 0 until (txns?.length() ?: 0)) {
                val t = txns!!.optJSONObject(i) ?: continue
                val at = parseDate(t.optString("date")) ?: continue
                if (t.optString("type") != "expense" || !sameMonth(at, now)) continue
                val id = t.optJSONObject("category")?.optInt("id") ?: continue
                spent[id] = (spent[id] ?: 0.0) + number(t.optString("amount"))
            }
            val month = "%04d-%02d".format(Locale.ENGLISH, now.get(Calendar.YEAR), now.get(Calendar.MONTH) + 1)
            val out = HashMap<Int, Budget>()
            val all = JSONObject(p.getString("flutter.cache_budgets", null) ?: "{}").optJSONArray("budgets")
            for (i in 0 until (all?.length() ?: 0)) {
                val b = all!!.optJSONObject(i) ?: continue
                if (!b.isNull("month") && !b.optString("month").startsWith(month)) continue
                val id = b.optJSONObject("category")?.optInt("id") ?: b.optInt("category_id")
                val limit = number(b.optString("amount"))
                if (id > 0 && limit > 0) out[id] = Budget(limit, spent[id] ?: 0.0)
            }
            out
        } catch (_: Exception) {
            emptyMap()
        }

        fun sameMonth(a: Calendar, b: Calendar) =
            a.get(Calendar.YEAR) == b.get(Calendar.YEAR) && a.get(Calendar.MONTH) == b.get(Calendar.MONTH)

        private fun lastOf(t: JSONObject, at: Long, now: Calendar): Last {
            val cat = t.optJSONObject("category")
            val name = cat?.optString("name").orEmpty().ifEmpty { "Expense" }
            val note = if (t.isNull("notes")) "" else t.optString("notes").trim().lineSequence().first()
            val c = Calendar.getInstance().apply { timeInMillis = at }
            val yesterday = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, -1) }
            return Last(
                title = note.ifEmpty { name },
                time = when {
                    sameDay(c, now) -> clock(c)
                    sameDay(c, yesterday) -> "Yesterday"
                    else -> "${c.get(Calendar.DAY_OF_MONTH)} ${c.getDisplayName(Calendar.MONTH, Calendar.SHORT, Locale.ENGLISH)}"
                },
                amount = number(t.optString("amount")),
                icon = AppIcons.category(cat?.optString("icon").orEmpty())
            )
        }

        fun signedIn(context: Context): Boolean {
            val p = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            return p.getBoolean("flutter.logged_in", false) || !p.getString("flutter.auth_token", null).isNullOrEmpty()
        }

        fun symbol(context: Context): String {
            return try {
                val raw = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                    .getString("flutter.cache_categories", null)
                JSONObject(raw ?: "{}").optString("currency_symbol").ifEmpty { "₹" }
            } catch (_: Exception) {
                "₹"
            }
        }

        private fun number(s: String) = s.replace(",", "").toDoubleOrNull() ?: 0.0

        private fun sameDay(a: Calendar, b: Calendar) =
            a.get(Calendar.YEAR) == b.get(Calendar.YEAR) && a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR)

        private fun clock(c: Calendar): String {
            val h = c.get(Calendar.HOUR).let { if (it == 0) 12 else it }
            return "%d:%02d %s".format(Locale.ENGLISH, h, c.get(Calendar.MINUTE), if (c.get(Calendar.AM_PM) == Calendar.AM) "am" else "pm")
        }

        private val DATE = Regex("""^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?)?\s*(Z|[+-]\d{2}:?\d{2})?$""")

        /** The phone's own time for a saved date ("…Z", "…+05:30", or without a zone: local). */
        fun parseDate(s: String?): Calendar? {
            val g = DATE.find(s?.trim() ?: return null)?.groupValues ?: return null
            fun n(i: Int) = g[i].toIntOrNull() ?: 0
            val zone = when {
                g[7].isEmpty() -> TimeZone.getDefault()
                g[7] == "Z" -> TimeZone.getTimeZone("UTC")
                else -> TimeZone.getTimeZone("GMT${g[7]}")
            }
            val c = Calendar.getInstance(zone, Locale.US)
            c.clear()
            c.set(n(1), n(2) - 1, n(3), n(4), n(5), n(6))
            return Calendar.getInstance().apply { timeInMillis = c.timeInMillis }
        }

        /** 1,23,456 (Indian grouping, as in the app); paise only where [exact] and there are any. */
        fun grouped(v: Double, exact: Boolean = false): String {
            val paise = (abs(v) * 100).roundToLong()
            val whole = if (exact) paise / 100 else abs(v).roundToLong()
            val rest = if (exact) (paise % 100).toInt() else 0
            val s = whole.toString()
            val head = if (s.length <= 3) s else {
                val front = s.dropLast(3)
                front.reversed().chunked(2).joinToString(",").reversed() + "," + s.takeLast(3)
            }
            return if (rest == 0) head else head + ".%02d".format(Locale.ENGLISH, rest)
        }
    }
}
