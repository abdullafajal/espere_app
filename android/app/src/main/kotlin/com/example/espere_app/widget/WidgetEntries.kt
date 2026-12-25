package com.example.espere_app.widget

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import com.example.espere_app.QuickAddWidgetProvider
import com.example.espere_app.auth.SecureToken
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** Where an entry was spent, as on the server: five decimals, and a name (empty: the app names it later). */
data class SpentAt(val latitude: Double, val longitude: Double, val name: String) {
    companion object {
        fun of(p: android.location.Location, name: String = "") = SpentAt(five(p.latitude), five(p.longitude), name)
        private fun five(v: Double) = Math.round(v * 1e5) / 1e5
    }
}

data class CategoryItem(val id: Int, val name: String, val icon: String, val color: String)

/**
 * Entries added from the widget. They go into the app's own saved lists and its sync queue, so the
 * app shows them at once and sends them if nothing else did. [WidgetSendJob] sends them a few
 * seconds later without opening the app; until then Undo takes the entry off as if it never was.
 */
object WidgetEntries {
    const val PREFS = "QuickAddWidgetPreferences"
    const val UNDO_MS = 7_000L

    private const val SAVED_ID = "saved_id"
    private const val SAVED_AMOUNT = "saved_amount"
    private const val TXNS = "flutter.cache_transactions"
    private const val DASHBOARD = "flutter.cache_dashboard"
    private const val QUEUE = "flutter.sync_queue"

    private val lock = Any()

    private fun flutter(c: Context) = c.getSharedPreferences(WidgetNumbers.FLUTTER_PREFS, Context.MODE_PRIVATE)
    private fun own(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ─── Categories ──────────────────────────────────────────────────────────

    /** Expense categories, the most used first (as on Quick Add). Empty before the first sync. */
    fun categories(context: Context): List<CategoryItem> = try {
        val arr = JSONObject(flutter(context).getString("flutter.cache_categories", null) ?: "{}").optJSONArray("categories")
        val uses = uses(context)
        (0 until (arr?.length() ?: 0)).mapNotNull { arr!!.optJSONObject(it) }
            .filter { it.optString("type", "expense") == "expense" && it.optInt("id", 0) > 0 }
            .map { CategoryItem(it.optInt("id"), it.optString("name", "Other"), it.optString("icon", "category"), it.optString("color", "")) }
            .sortedByDescending { uses[it.id] ?: 0 }
    } catch (_: Exception) {
        emptyList()
    }

    private fun uses(context: Context): Map<Int, Int> = try {
        val arr = JSONObject(flutter(context).getString(TXNS, null) ?: "{}").optJSONArray("transactions")
        (0 until (arr?.length() ?: 0)).mapNotNull { arr!!.optJSONObject(it) }
            .filter { it.optString("type", "expense") == "expense" }
            .mapNotNull { it.optJSONObject("category")?.optInt("id") }
            .groupingBy { it }.eachCount()
    } catch (_: Exception) {
        emptyMap()
    }

    // ─── Save and undo ───────────────────────────────────────────────────────

    fun save(context: Context, amount: Double, cat: CategoryItem, payment: String, paymentLabel: String, note: String,
             place: SpentAt? = null, spentAt: Long? = null): Long {
        val id = System.currentTimeMillis()
        val utc = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        val date = utc.format(Date(spentAt ?: id))
        val text = money(amount)
        val txn = JSONObject()
            .put("id", id).put("amount", text).put("type", "expense")
            .put("category", JSONObject().put("id", cat.id).put("name", cat.name).put("icon", cat.icon)
                .put("color", cat.color).put("is_system", true).put("type", "expense"))
            .put("date", date).put("payment_method", payment).put("payment_method_display", paymentLabel).put("notes", note)
            .at(place)
        val op = JSONObject()
            .put("id", "${id}000").put("action", "create").put("entity", "transaction")
            .put("data", JSONObject().put("amount", text).put("type", "expense").put("category_id", cat.id)
                .put("date", date).put("payment_method", payment).put("notes", note)
                // The same id whoever sends it: the server saves it once.
                .put("local_id", "widget-$id").at(place))
            .put("entityId", id).put("createdAt", utc.format(Date(id)))
            // Sent by the widget itself; tells the app not to send it in the first moments.
            .put("source", "widget")
        synchronized(lock) {
            change(context, QUEUE, "[]") { JSONArray(it).put(op).toString() }
            change(context, TXNS, "{}") { raw ->
                JSONObject(raw).apply {
                    put("transactions", with(txn, optJSONArray("transactions"), Int.MAX_VALUE))
                    if (!has("currency_symbol")) put("currency_symbol", WidgetNumbers.symbol(context))
                }.toString()
            }
            totals(context, if (thisMonth(date)) amount else 0.0, cat) { put("recent_transactions", with(txn, optJSONArray("recent_transactions"), 5)) }
        }
        own(context).edit().putLong(SAVED_ID, id).putString(SAVED_AMOUNT, text).commit()
        WidgetSendJob.schedule(context)
        return id
    }

    private fun JSONObject.at(p: SpentAt?) = apply {
        if (p != null) put("latitude", p.latitude).put("longitude", p.longitude).put("place", p.name)
    }

    /** The place (or its name) came just after Save. Taken back or already on its way: nothing changes. */
    fun setPlace(context: Context, id: Long, place: SpentAt) {
        synchronized(lock) {
            var waiting = false
            change(context, QUEUE, "[]") { raw ->
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val op = arr.optJSONObject(i) ?: continue
                    if (op.optLong("entityId") != id || op.optString("action") != "create" || op.optBoolean("sent")) continue
                    op.getJSONObject("data").at(place)
                    waiting = true
                }
                arr.toString()
            }
            if (!waiting) return
            for ((key, list) in listOf(TXNS to "transactions", DASHBOARD to "recent_transactions")) {
                if (flutter(context).getString(key, null) == null) continue
                change(context, key, "{}") { raw ->
                    val root = JSONObject(raw)
                    val arr = root.optJSONArray(list)
                    for (i in 0 until (arr?.length() ?: 0)) arr!!.optJSONObject(i)?.takeIf { it.optLong("id") == id }?.at(place)
                    root.toString()
                }
            }
        }
    }

    /** What was just added, while it can still be taken back. */
    fun justSaved(context: Context): Double? {
        val p = own(context)
        val age = System.currentTimeMillis() - p.getLong(SAVED_ID, 0)
        return if (age in 0 until UNDO_MS) p.getString(SAVED_AMOUNT, null)?.toDoubleOrNull() else null
    }

    fun undoLeft(context: Context) =
        (own(context).getLong(SAVED_ID, 0) + UNDO_MS - System.currentTimeMillis()).coerceIn(0, UNDO_MS)

    /** Takes the entry just added off again. False: too late, it may be on its way to the server. */
    fun undo(context: Context): Boolean {
        val p = own(context)
        val id = p.getLong(SAVED_ID, 0)
        // A little longer than it shows, for a tap at the last moment.
        if (id == 0L || System.currentTimeMillis() - id > UNDO_MS + 700) return false
        synchronized(lock) {
            var found = false
            change(context, QUEUE, "[]") { raw ->
                without(JSONArray(raw)) {
                    (it.optLong("entityId") == id && it.optString("action") == "create" && !it.optBoolean("sent"))
                        .also { hit -> found = found || hit }
                }.toString()
            }
            if (!found) return false
            var cat: CategoryItem? = null
            var amount = 0.0
            var entries = JSONArray()
            change(context, TXNS, "{}") { raw ->
                JSONObject(raw).apply {
                    put("transactions", without(optJSONArray("transactions") ?: JSONArray()) {
                        (it.optLong("id") == id).also { hit ->
                            if (hit) {
                                amount = if (thisMonth(it.optString("date"))) it.optString("amount").toDoubleOrNull() ?: 0.0 else 0.0
                                cat = it.optJSONObject("category")?.let { k ->
                                    CategoryItem(k.optInt("id"), k.optString("name"), k.optString("icon"), k.optString("color"))
                                }
                            }
                        }
                    }.also { entries = it })
                }.toString()
            }
            totals(context, -amount, cat) {
                val recent = without(optJSONArray("recent_transactions") ?: JSONArray()) { it.optLong("id") == id }
                // The row that made room for it comes back.
                val shown = (0 until recent.length()).map { recent.getJSONObject(it).optLong("id") }
                (0 until entries.length()).map { entries.getJSONObject(it) }
                    .firstOrNull { it.optLong("id") !in shown }
                    ?.takeIf { shown.size == 4 }?.let { recent.put(it) }
                put("recent_transactions", recent)
            }
        }
        p.edit().remove(SAVED_ID).remove(SAVED_AMOUNT).commit()
        return true
    }

    // ─── Sending ─────────────────────────────────────────────────────────────

    /** Sends what the widget added. False: no luck this time, try again later. */
    fun send(context: Context): Boolean {
        val token = SecureToken.read(context) ?: return true // the app sends it when it next opens
        val base = flutter(context).getString("flutter.base_url", null) ?: "https://montra.pythonanywhere.com"
        var fine = true
        while (true) {
            val op = claim(context) ?: return fine
            val data = op.getJSONObject("data")
            var conn: HttpURLConnection? = null
            try {
                conn = URL("$base/api/transactions/").openConnection() as HttpURLConnection
                conn.requestMethod = "POST"
                conn.setRequestProperty("Content-Type", "application/json")
                conn.setRequestProperty("Authorization", "Bearer $token")
                conn.doOutput = true
                conn.connectTimeout = 10_000
                conn.readTimeout = 15_000
                conn.outputStream.use { it.write(data.toString().toByteArray()) }
                val code = conn.responseCode
                if (code == 200 || code == 201) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    JSONObject(body).optJSONObject("transaction")?.let { sent(context, op.optLong("entityId"), it) }
                } else if (code >= 500) {
                    fine = false
                }
                // Refused (4xx): stays in the queue, where the app deals with it.
            } catch (_: Exception) {
                fine = false
            } finally {
                conn?.disconnect()
            }
            if (!fine) {
                release(context, op.optString("id"))
                return false
            }
        }
    }

    /** The next entry to send, marked as sent: from now on Undo and the app leave its create alone. */
    private fun claim(context: Context): JSONObject? = synchronized(lock) {
        var next: JSONObject? = null
        change(context, QUEUE, "[]") { raw ->
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val op = arr.optJSONObject(i) ?: continue
                if (op.optString("source") != "widget" || op.optString("action") != "create") continue
                if (op.optBoolean("sent") && !op.optBoolean("retry")) continue
                if (System.currentTimeMillis() - op.optLong("entityId") < UNDO_MS + 700) continue
                op.put("sent", true).remove("retry")
                next = op
                break
            }
            arr.toString()
        }
        next
    }

    /** It didn't arrive, or the answer was lost: may be sent again (the server keeps one per id). */
    private fun release(context: Context, opId: String) = synchronized(lock) {
        change(context, QUEUE, "[]") { raw ->
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                // Stays "sent" for the app, which may not drop it as never sent; free for this job.
                arr.optJSONObject(i)?.takeIf { it.optString("id") == opId }?.put("retry", true)
            }
            arr.toString()
        }
    }

    /** The server has it: out of the queue, and its real id in the saved list. */
    private fun sent(context: Context, tempId: Long, real: JSONObject) = synchronized(lock) {
        val realId = real.optLong("id")
        if (realId <= 0) return@synchronized
        change(context, QUEUE, "[]") { raw ->
            val arr = without(JSONArray(raw)) { it.optLong("entityId") == tempId && it.optString("action") == "create" }
            for (i in 0 until arr.length()) {
                // Changed in the app meanwhile: that goes to the entry's real id.
                arr.optJSONObject(i)?.takeIf { it.optLong("entityId") == tempId }?.put("entityId", realId)
            }
            arr.toString()
        }
        for (key in listOf(TXNS, DASHBOARD)) {
            change(context, key, "{}") { raw ->
                val root = JSONObject(raw)
                val arr = root.optJSONArray(if (key == TXNS) "transactions" else "recent_transactions")
                for (i in 0 until (arr?.length() ?: 0)) {
                    if (arr!!.optJSONObject(i)?.optLong("id") == tempId) arr.put(i, real)
                }
                root.toString()
            }
        }
    }

    // ─── Helpers ─────────────────────────────────────────────────────────────

    private fun change(context: Context, key: String, empty: String, edit: (String) -> String) {
        val p = flutter(context)
        val old = p.getString(key, null)
        try {
            val new = edit(old ?: empty)
            if (new != old) p.edit().putString(key, new).commit()
        } catch (_: Exception) {
            // Not readable: leave it as it is.
        }
    }

    /** The month's totals on Home, until the server's own come. */
    private fun totals(context: Context, amount: Double, cat: CategoryItem?, more: JSONObject.() -> Unit) {
        if (flutter(context).getString(DASHBOARD, null) == null) return
        change(context, DASHBOARD, "{}") { raw ->
            JSONObject(raw).apply {
                fun add(key: String, by: Double) = put(key, money((optString(key).replace(",", "").toDoubleOrNull() ?: 0.0) + by))
                add("total_balance", -amount)
                add("monthly_expenses", amount)
                add("monthly_savings", -amount)
                val names = optJSONArray("pie_labels")
                val values = optJSONArray("pie_values")
                val colours = optJSONArray("pie_colors")
                if (cat != null && names != null && values != null && colours != null) {
                    val at = (0 until names.length()).firstOrNull { names.optString(it) == cat.name }
                    if (at != null) values.put(at, maxOf(0.0, values.optDouble(at, 0.0) + amount))
                    else if (amount > 0) {
                        names.put(cat.name)
                        values.put(amount)
                        colours.put(cat.color)
                    }
                }
                more()
            }.toString()
        }
    }

    /** Home's totals are this month's: an entry for an earlier month leaves them alone. */
    private fun thisMonth(date: String) =
        WidgetNumbers.parseDate(date)?.let { WidgetNumbers.sameMonth(it, java.util.Calendar.getInstance()) } ?: true

    /** [new] in its place by date (newest first), above others of the same time. */
    private fun with(new: JSONObject, rest: JSONArray?, most: Int): JSONArray {
        fun time(o: JSONObject?) = o?.let { WidgetNumbers.parseDate(it.optString("date")) }?.timeInMillis ?: 0L
        val all = (0 until (rest?.length() ?: 0)).map { rest!!.get(it) }.toMutableList()
        val at = all.indexOfFirst { time(it as? JSONObject) <= time(new) }
        all.add(if (at < 0) all.size else at, new)
        return JSONArray(all.take(most))
    }

    private fun without(all: JSONArray, drop: (JSONObject) -> Boolean) = JSONArray().also { out ->
        for (i in 0 until all.length()) {
            val o = all.optJSONObject(i)
            if (o == null || !drop(o)) out.put(all.get(i))
        }
    }

    private fun money(v: Double) = String.format(Locale.US, "%.2f", v)
}

/** Sends entries added from the widget once Undo is over, when there is internet. */
class WidgetSendJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        val app = applicationContext
        Thread {
            // Undo is over: the widget shows its + again, even if its own timer was stopped.
            QuickAddWidgetProvider.updateAllWidgets(app)
            val fine = WidgetEntries.send(app)
            QuickAddWidgetProvider.updateAllWidgets(app)
            jobFinished(params, !fine)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = true

    companion object {
        private const val ID = 4107

        fun schedule(context: Context) {
            val job = JobInfo.Builder(ID, ComponentName(context, WidgetSendJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setMinimumLatency(WidgetEntries.UNDO_MS + 1_000)
                .setBackoffCriteria(30_000, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
            try {
                (context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler).schedule(job.build())
            } catch (_: Exception) {
                // The app sends it when it next opens.
            }
        }
    }
}
