package com.example.espere_app.autocapture

import android.content.Context
import android.location.Geocoder
import android.location.Location
import org.json.JSONArray
import java.util.Locale

/** One answer of the phone's geocoder, with the fields the app's geocoding plugin gives. */
data class Mark(
    val name: String? = null, val street: String? = null, val road: String? = null, val houseNumber: String? = null,
    val subLocality: String? = null, val locality: String? = null, val district: String? = null,
    val state: String? = null, val country: String? = null
)

/**
 * "North Ghonda, Delhi" for a spot, without the app running. The same rules as `Places`
 * (lib/services/places.dart: bestName, areaName, neighbourhood, shortName): change both together,
 * or the widget and the app name the same spot differently.
 */
object PlaceNames {
    /** The name the person gave a place within 250 m, else the geocoder's. Empty offline. Blocks. */
    fun of(context: Context, lat: Double, lng: Double): String = remembered(context, lat, lng) ?: try {
        @Suppress("DEPRECATION")
        val found = Geocoder(context, Locale("en", "IN")).getFromLocation(lat, lng, 5) ?: emptyList()
        best(found.map {
            Mark(
                it.featureName, it.getAddressLine(0), it.thoroughfare, it.subThoroughfare,
                it.subLocality, it.locality, it.subAdminArea, it.adminArea, it.countryName
            )
        })
    } catch (_: Exception) {
        ""
    }

    fun remembered(context: Context, lat: Double, lng: Double): String? = try {
        val all = JSONArray(
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.place_names", null) ?: "[]"
        )
        (0 until all.length()).map { all.getJSONArray(it) }.map {
            val m = FloatArray(1)
            Location.distanceBetween(it.getDouble(0), it.getDouble(1), lat, lng, m)
            m[0] to it.getString(2)
        }.filter { it.first < 250f }.minByOrNull { it.first }?.second
    } catch (_: Exception) {
        null
    }

    private val plus = Regex("^[0-9A-Z]{4}\\+[0-9A-Z]{2,}")
    private val letters = Regex("[A-Za-z]{3}")
    private val roads = Regex(
        "\\b(road|rd|marg|street|st|gali|lane|path|highway|hwy|flyover|bypass|expressway)\\b", RegexOption.IGNORE_CASE
    )
    private val number = Regex("^([a-z]{0,4}[\\s.\\-/]*(no\\.?|number)?[\\s.\\-/]*)?\\d", RegexOption.IGNORE_CASE)
    private val building = Regex(
        "^(block|blk|tower|twr|wing|plot|flat|house|h\\.?\\s?no|gate|floor|building|bldg|shop|unit|apartment|apt|door|room|suite|hall|basement)\\b|\\b(floor|tower|wing)$",
        RegexOption.IGNORE_CASE
    )
    private val pin = Regex("\\s*\\d{6}$")

    private fun useful(s: String?) = !s.isNullOrBlank() && !plus.containsMatchIn(s.trim())
    private fun same(a: String, b: String?) = b != null && a.trim().equals(b.trim(), ignoreCase = true)

    /** Reads like the name of an area: not a house number, plus code, road or part of a building. */
    private fun areaLike(s: String?): Boolean {
        val t = s?.trim() ?: return false
        return useful(t) && t.length <= 40 && letters.containsMatchIn(t) &&
            !number.containsMatchIn(t) && !roads.containsMatchIn(t) && !building.containsMatchIn(t)
    }

    /** "Area, City": the smallest named area of all the answers wins. */
    fun best(marks: List<Mark>): String {
        val area = area(marks) ?: return marks.map { short(it) }.firstOrNull { it.isNotEmpty() } ?: ""
        return join(area, marks.firstNotNullOfOrNull { city(it) })
    }

    private fun city(m: Mark) = listOf(m.locality, m.district, m.state).firstOrNull { useful(it) }?.trim()

    private fun join(area: String?, city: String?) = listOfNotNull(area?.trim(), city?.trim())
        .distinctBy { it.lowercase() }.joinToString(", ").take(120)

    private fun area(marks: List<Mark>): String? {
        fun broad(n: String) = marks.any { same(n, it.locality) || same(n, it.district) || same(n, it.state) || same(n, it.country) }
        for (m in marks) {
            if (!m.road.isNullOrBlank() || !m.houseNumber.isNullOrBlank()) continue
            if (areaLike(m.name) && !broad(m.name!!)) return m.name.trim()
        }
        marks.firstNotNullOfOrNull { m -> neighbourhood(m)?.takeIf { !broad(it) } }?.let { return it }
        return marks.firstOrNull { areaLike(it.subLocality) && !broad(it.subLocality!!) }?.subLocality?.trim()
    }

    /** The part of the address line just before the broad area the geocoder names. */
    fun neighbourhood(m: Mark): String? {
        val line = m.street?.takeIf { ',' in it } ?: return null
        val parts = line.split(",").map { it.trim() }.filter { it.isNotEmpty() }
        var stop = -1
        for (broad in listOf(m.subLocality, m.locality, m.district, m.state)) {
            if (broad.isNullOrBlank()) continue
            stop = parts.indexOfFirst { same(it.replace(pin, ""), broad) }
            if (stop >= 0) break
        }
        return (stop - 1 downTo 0).map { parts[it] }.firstOrNull { areaLike(it) }
    }

    private fun short(m: Mark): String = join(
        neighbourhood(m) ?: m.subLocality?.takeIf { useful(it) } ?: m.name?.takeIf { areaLike(it) } ?: m.road?.takeIf { useful(it) },
        city(m)
    )
}
