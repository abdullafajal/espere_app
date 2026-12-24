package com.example.espere_app.autocapture

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.example.espere_app.R
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Dart <-> native glue for auto-capture.
 *
 * MethodChannel "com.example.espere_app/auto_capture":
 *   isPermissionGranted, openPermissionSettings, getPendingEvents, ackEvents, clearAll,
 *   setConfig, getSources, showAddedNotification, waitForBackground, backgroundDone,
 *   getSavedPlaces, removeSavedPlace ("Save place" on the notification)
 * EventChannel "com.example.espere_app/auto_capture_events":
 *   emits "new" when an event was queued or a place was saved (Dart then calls
 *   getPendingEvents and getSavedPlaces).
 */
object AutoCaptureBridge {
    private const val METHOD_CHANNEL = "com.example.espere_app/auto_capture"
    private const val EVENT_CHANNEL = "com.example.espere_app/auto_capture_events"
    private const val NOTIF_CHANNEL_ID = "auto_capture"

    private var sink: EventChannel.EventSink? = null

    /** Main thread only. */
    fun notifyNewEvents() {
        sink?.success("new")
    }

    /**
     * [background]: this is the short run without a screen (AutoCaptureBackground), not the app.
     */
    fun register(
        context: Context,
        messenger: BinaryMessenger,
        background: Boolean = false,
        activityProvider: () -> android.app.Activity?
    ) {
        val app = context.applicationContext

        if (!background) EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })

        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isAvailable" -> result.success(isListenerDeclared(app))
                    "isPermissionGranted" -> result.success(isPermissionGranted(app))
                    "openPermissionSettings" -> {
                        openPermissionSettings(activityProvider() ?: app)
                        result.success(null)
                    }
                    // The app never reads the queue while the background run is on it.
                    "getPendingEvents" ->
                        if (background) result.success(pendingEvents(app))
                        else AutoCaptureBackground.whenIdle { result.success(pendingEvents(app)) }
                    "waitForBackground" -> AutoCaptureBackground.whenIdle { result.success(null) }
                    "backgroundDone" -> {
                        result.success(null)
                        if (background) AutoCaptureBackground.finished(app)
                    }
                    "ackEvents" -> {
                        AutoCaptureQueue.ack(app, call.argument<List<String>>("ids") ?: emptyList())
                        result.success(null)
                    }
                    "clearAll" -> {
                        AutoCaptureQueue.clear(app)
                        SavedPlaces.clear(app)
                        result.success(null)
                    }
                    "setConfig" -> {
                        AutoCaptureConfig.set(
                            app,
                            call.argument<Boolean>("enabled") ?: false,
                            call.argument<List<String>>("disabledGroups") ?: emptyList()
                        )
                        result.success(null)
                    }
                    "getSources" -> result.success(
                        AutoCaptureSources.GROUPS.map { (id, label) -> mapOf("id" to id, "label" to label) }
                    )
                    "getSavedPlaces" -> result.success(SavedPlaces.waiting(app))
                    "removeSavedPlace" -> {
                        call.argument<Number>("entryId")?.let { SavedPlaces.remove(app, it.toLong()) }
                        result.success(null)
                    }
                    "showAddedNotification" -> {
                        showAdded(
                            app,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: "",
                            (call.argument<Number>("entryId"))?.toLong(),
                            (System.currentTimeMillis() % Int.MAX_VALUE).toInt(),
                            askPlace = call.argument<Boolean>("askPlace") ?: false
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("AUTO_CAPTURE", e.javaClass.simpleName, null)
            }
        }
    }

    private fun pendingEvents(app: Context) = AutoCaptureQueue.pending(app).map { e ->
        mapOf(
            "id" to e.optString("id"),
            "key" to e.optString("key"),
            "packageName" to e.optString("packageName"),
            "group" to e.optString("group"),
            "label" to e.optString("label"),
            "title" to e.optString("title"),
            "text" to e.optString("text"),
            "bigText" to e.optString("bigText"),
            "postTime" to e.optLong("postTime")
        )
    }

    /** False in website (sideloaded) builds, where the listener is removed from the manifest. */
    private fun isListenerDeclared(context: Context): Boolean = try {
        context.packageManager.getServiceInfo(
            ComponentName(context, PaymentNotificationListener::class.java), 0
        )
        true
    } catch (_: Exception) {
        false
    }

    private fun isPermissionGranted(context: Context): Boolean =
        NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)

    private fun openPermissionSettings(context: Context) {
        val flags = if (context is android.app.Activity) 0 else Intent.FLAG_ACTIVITY_NEW_TASK
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Straight to Espere's own switch on Android 11+.
            val detail = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).apply {
                putExtra(
                    Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                    ComponentName(context, PaymentNotificationListener::class.java).flattenToString()
                )
                addFlags(flags)
            }
            try {
                context.startActivity(detail)
                return
            } catch (_: Exception) {
            }
        }
        context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(flags))
    }

    /**
     * "₹250 added to Food" - tap opens that entry for editing. [askPlace]: with "Save place", which
     * reads where the phone is without opening Espere (only when places are on and allowed).
     */
    fun showAdded(
        context: Context, title: String, body: String, entryId: Long?, notificationId: Int, askPlace: Boolean
    ) {
        val nm = NotificationManagerCompat.from(context)
        if (!nm.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIF_CHANNEL_ID, "Auto-tracked payments", NotificationManager.IMPORTANCE_LOW
            ).apply { description = "Shows when a payment was added automatically" }
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("https://espere.in/transactions" + (if (entryId != null) "/edit/$entryId" else ""))).apply {
            setPackage(context.packageName)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        // The link differs per entry, so each notification keeps its own (same link = same intent).
        val pi = PendingIntent.getActivity(
            context, 2001, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = NotificationCompat.Builder(context, NOTIF_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOnlyAlertOnce(true)
        if (askPlace && entryId != null && SavedPlaces.canAsk(context)) {
            val place = PendingIntent.getActivity(
                context, 2002, SavePlaceActivity.intent(context, entryId, title, notificationId),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            builder.addAction(R.drawable.ic_place, "Save place", place)
        }
        try {
            nm.notify(notificationId, builder.build())
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS not granted: silently skip (the entry is still added).
        }
    }
}
