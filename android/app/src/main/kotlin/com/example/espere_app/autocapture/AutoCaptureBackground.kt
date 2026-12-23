package com.example.espere_app.autocapture

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Adds payments while the app is closed.
 *
 * With the app open (or still alive in the background) its own Dart code is told about the new
 * event. With no app, a FlutterEngine without a screen runs `autoCaptureBackground` (main.dart):
 * it reads the queue, adds the payment on the phone, shows "₹60 added" and is stopped again. It
 * uses no network. The process is alive anyway, because Android keeps the notification listener
 * bound, so this needs no foreground service.
 *
 * The app and the background run never work at the same time: the app waits ([whenIdle]) for a
 * run that is going on. Everything here happens on the main thread.
 */
object AutoCaptureBackground {
    /** A payment app and the bank's SMS often come together: one run for both. */
    private const val START_DELAY_MS = 1200L

    /** A run that takes this long is stuck: stop it. The event stays queued. */
    private const val MAX_RUN_MS = 25_000L

    private val main = Handler(Looper.getMainLooper())

    /** The engine of the open app, if there is one. */
    private var appEngine: FlutterEngine? = null
    private var engine: FlutterEngine? = null
    private var again = false
    private val waiting = mutableListOf<() -> Unit>()

    fun appOpened(e: FlutterEngine) {
        appEngine = e
    }

    fun appClosed(e: FlutterEngine) {
        if (appEngine === e) appEngine = null
    }

    /** Called by the listener after it queued an event (any thread). */
    fun onNewEvent(context: Context) {
        val app = context.applicationContext
        main.post {
            if (appEngine != null) AutoCaptureBridge.notifyNewEvents() else schedule(app)
        }
    }

    /** Runs [action] now, or as soon as the background run has finished. */
    fun whenIdle(action: () -> Unit) {
        if (engine == null) action() else waiting.add(action)
    }

    fun finished(context: Context) {
        val app = context.applicationContext
        // Not inside the call that came from this engine.
        main.post { stop(app) }
    }

    private fun schedule(app: Context) {
        if (engine != null) {
            again = true
            return
        }
        main.removeCallbacksAndMessages(START)
        main.postAtTime({ start(app) }, START, android.os.SystemClock.uptimeMillis() + START_DELAY_MS)
    }

    private fun start(app: Context) {
        if (engine != null) return
        if (appEngine != null) {
            // Opened in the meantime: the app does it.
            AutoCaptureBridge.notifyNewEvents()
            return
        }
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(app)
            loader.ensureInitializationComplete(app, null)
            val e = FlutterEngine(app)
            engine = e
            AutoCaptureBridge.register(app, e.dartExecutor.binaryMessenger, background = true) { null }
            e.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "autoCaptureBackground")
            )
            main.postAtTime({ stop(app) }, STUCK, android.os.SystemClock.uptimeMillis() + MAX_RUN_MS)
        } catch (_: Throwable) {
            // Could not start: the event stays queued and is added when the app opens.
            stop(app)
        }
    }

    private fun stop(app: Context) {
        main.removeCallbacksAndMessages(STUCK)
        val e = engine
        engine = null
        try {
            e?.destroy()
        } catch (_: Throwable) {
        }
        val actions = waiting.toList()
        waiting.clear()
        actions.forEach { it() }
        if (again) {
            again = false
            if (appEngine != null) AutoCaptureBridge.notifyNewEvents() else schedule(app)
        }
    }

    private val START = Any()
    private val STUCK = Any()
}
