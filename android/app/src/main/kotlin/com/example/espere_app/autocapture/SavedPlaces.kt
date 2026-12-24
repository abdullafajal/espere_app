package com.example.espere_app.autocapture

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import org.json.JSONArray
import org.json.JSONObject

/**
 * Places read with "Save place" on the "₹60 added" notification (SavePlaceActivity), waiting for
 * the app to put them on their entries (AutoExpenseService.addPlaces). Only the app changes the
 * saved entries, so nothing here can clash with a sync. Kept on the phone, never backed up.
 */
object SavedPlaces {
    private const val PREFS = "auto_places"
    private const val KEY = "waiting"
    private const val MAX = 30

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** "Save where I spend" is on and location is allowed, so the button can work. */
    fun canAsk(context: Context): Boolean = isOn(context) && isAllowed(context)

    private fun isOn(context: Context): Boolean = try {
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getBoolean("flutter.places_on", false)
    } catch (_: ClassCastException) {
        false
    }

    fun isAllowed(context: Context): Boolean = isPrecise(context) ||
        context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    fun isPrecise(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    private fun load(context: Context): List<JSONObject> = try {
        val a = JSONArray(prefs(context).getString(KEY, "[]"))
        (0 until a.length()).map { a.getJSONObject(it) }
    } catch (_: Exception) {
        emptyList()
    }

    private fun save(context: Context, list: List<JSONObject>) {
        prefs(context).edit().putString(KEY, JSONArray(list).toString()).commit()
    }

    /** One place per entry: the last one read counts. */
    @Synchronized
    fun add(context: Context, entryId: Long, latitude: Double, longitude: Double) {
        val rest = load(context).filter { it.optLong("entryId") != entryId }
        val one = JSONObject().put("entryId", entryId).put("latitude", latitude).put("longitude", longitude)
        save(context, (rest + one).takeLast(MAX))
    }

    @Synchronized
    fun waiting(context: Context): List<Map<String, Any>> = load(context).map {
        mapOf(
            "entryId" to it.optLong("entryId"),
            "latitude" to it.optDouble("latitude"),
            "longitude" to it.optDouble("longitude")
        )
    }

    @Synchronized
    fun remove(context: Context, entryId: Long) =
        save(context, load(context).filter { it.optLong("entryId") != entryId })

    @Synchronized
    fun clear(context: Context) {
        prefs(context).edit().clear().commit()
    }
}
