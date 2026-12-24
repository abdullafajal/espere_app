package com.example.espere_app.autocapture

import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.location.LocationManagerCompat

/**
 * Reads where the phone is, once, for a screen that is showing ("Save place", the widget's slip).
 * The screen starts it and must [stop] it when it goes: nothing is ever read in the background.
 */
class PlaceFinder(private val context: Context) {
    companion object {
        /** Close enough (metres) to stop waiting; the same as in the app (Places). */
        private const val GOOD_ENOUGH = 25f

        /** Farther off than this names the wrong area. Approximate location is allowed to be. */
        private const val TOO_FAR = 300f
        private const val WAIT_MS = 10_000L
        private const val WAIT_LONGER_MS = 20_000L
    }

    private val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val main = Handler(Looper.getMainLooper())
    private var listener: LocationListener? = null

    /** The closest fix so far. */
    var best: Location? = null
        private set

    /** [best], when it is close enough to be used without waiting any longer. */
    val usable: Location? get() = best?.takeIf { it.accuracy <= TOO_FAR || !SavedPlaces.isPrecise(context) }

    val isLocationOn: Boolean get() = LocationManagerCompat.isLocationEnabled(manager)

    /**
     * [found] gets a fix within 25 m at once, else the closest one after 10 seconds. With none by
     * then [slow] is called; [nothing] after 20 seconds.
     */
    fun start(found: (Location) -> Unit, slow: () -> Unit = {}, nothing: () -> Unit) {
        stop()
        best = null
        val last = lastKnown()
        if (last != null && ageMs(last) < 30_000 && last.accuracy <= GOOD_ENOUGH) {
            best = last
            found(last)
            return
        }
        fun done(p: Location) {
            stop()
            found(p)
        }
        val l = object : LocationListener {
            override fun onLocationChanged(p: Location) {
                if (listener !== this || ageMs(p) > 60_000) return
                val b = best
                if (b == null || p.accuracy < b.accuracy) best = p
                if (p.accuracy <= GOOD_ENOUGH) done(p)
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
        main.postDelayed({
            val fix = best
            if (fix != null) done(fix)
            else {
                slow()
                main.postDelayed({
                    val late = best ?: lastKnown()?.takeIf { ageMs(it) < 10 * 60_000 && it.accuracy <= 150 }
                    if (late != null) done(late)
                    else {
                        stop()
                        nothing()
                    }
                }, WAIT_LONGER_MS - WAIT_MS)
            }
        }, WAIT_MS)
    }

    fun stop() {
        main.removeCallbacksAndMessages(null)
        listener?.let {
            try {
                manager.removeUpdates(it)
            } catch (_: Exception) {
            }
        }
        listener = null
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

    private fun ageMs(p: Location): Long = (SystemClock.elapsedRealtimeNanos() - p.elapsedRealtimeNanos) / 1_000_000
}
