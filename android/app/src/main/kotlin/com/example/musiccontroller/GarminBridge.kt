package com.example.musiccontroller

import android.content.Context
import android.util.Log
import com.garmin.android.connectiq.ConnectIQ
import com.garmin.android.connectiq.IQApp
import com.garmin.android.connectiq.IQDevice
import java.util.concurrent.Executors

/**
 * Talks to the Connect IQ watch app in /garmin via Garmin Connect (Connect IQ mobile SDK).
 * Protocol: garmin/README.md. Keep the app ids in sync with garmin/manifest.xml (sideloaded)
 * and scripts/garmin-build (the Connect IQ store beta, which must have its own id).
 */
object GarminBridge {
    private const val TAG = "GarminBridge"
    private val APPS = listOf(
        IQApp("5095256457c1437ca07e4edae9ea881c"), // sideloaded (manifest.xml)
        IQApp("17b6a010bbcf486fb466cd2619672a0e"), // store beta (scripts/garmin-build beta)
    )

    private var ciq: ConnectIQ? = null
    private var ready = false
    private val devices = mutableSetOf<IQDevice>()
    private var lastSent: Map<String, Any>? = null
    private var saidNoWatch = false  // log "no connected watch" once, not on every update
    // sendMessage can block (in tethered mode it writes to a socket), so keep it off the main thread.
    private val sender = Executors.newSingleThreadExecutor()

    fun start(context: Context) {
        if (ciq != null) return
        val app = context.applicationContext
        // TETHERED talks to the Connect IQ simulator over adb (adb forward tcp:7381 tcp:7381)
        // instead of to a real watch through Garmin Connect.
        val type = if (BuildConfig.GARMIN_TETHERED) ConnectIQ.IQConnectType.TETHERED else ConnectIQ.IQConnectType.WIRELESS
        val c = ConnectIQ.getInstance(app, type)
        ciq = c
        c.initialize(app, false, object : ConnectIQ.ConnectIQListener {
            override fun onSdkReady() {
                ready = true
                runCatching {
                    val known = c.knownDevices.orEmpty()
                    Log.i(TAG, "ready ($type); known devices: " + known.joinToString { "${it.friendlyName} ${it.deviceIdentifier}" })
                    known.forEach { register(c, app, it) }
                }.onFailure { Log.w(TAG, "listing devices", it) }
            }
            // Usually: Garmin Connect isn't installed. Pebble-only users land here; stay quiet.
            override fun onInitializeError(status: ConnectIQ.IQSdkErrorStatus) { Log.i(TAG, "unavailable: $status") }
            override fun onSdkShutDown() { ready = false }
        })
    }

    private fun register(c: ConnectIQ, context: Context, device: IQDevice) {
        c.registerForDeviceEvents(device) { d, status ->
            Log.i(TAG, "${d.friendlyName}: $status")
            if (status == IQDevice.IQDeviceStatus.CONNECTED) {
                devices += d
                lastSent = null; push(context, MediaRepository.state.value)
            } else {
                devices -= d
            }
        }
        val onMessage = ConnectIQ.IQApplicationEventListener { _, _, message, status ->
            Log.d(TAG, "received $message ($status)")
            if (status != ConnectIQ.IQMessageStatus.SUCCESS) return@IQApplicationEventListener
            // The watch sends a bare number; never crash on anything else.
            val cmd = (message.firstOrNull() as? Number)?.toInt() ?: return@IQApplicationEventListener
            WatchCommands.handle(cmd) { lastSent = null; push(context, MediaRepository.state.value) }
        }
        APPS.forEach { c.registerForAppEvents(device, it, onMessage) }
        // Tethered, the SDK delivers every simulator message as from app id "".
        if (BuildConfig.GARMIN_TETHERED) c.registerForAppEvents(device, IQApp(""), onMessage)
        val status = runCatching { c.getDeviceStatus(device) }.onFailure { Log.w(TAG, "status", it) }.getOrNull()
        Log.i(TAG, "${device.friendlyName} is $status")
        if (status == IQDevice.IQDeviceStatus.CONNECTED) devices += device
    }

    /** Send the current state to the watch if it changed since the last push. */
    fun push(context: Context, ui: MediaUiState) {
        val c = ciq ?: return
        if (!ready) return
        if (devices.isEmpty()) {
            if (!saidNoWatch) Log.i(TAG, "no connected watch; not sending")
            saidNoWatch = true
            return
        }
        saidNoWatch = false
        val s = ui.sessions.firstOrNull { it.id == ui.selectedId } ?: ui.sessions.firstOrNull()
        val msg: Map<String, Any> = mapOf(
            "title" to (s?.title ?: ""),
            "artist" to (s?.artist ?: ""),
            "source" to (s?.appLabel ?: "No media"),
            "playing" to (s?.isPlaying == true),
            "volume" to ui.volume * 100 / ui.maxVolume.coerceAtLeast(1),
        )
        if (msg == lastSent) return
        lastSent = msg
        for (d in devices.toList()) sender.execute {
            runCatching {
                // Not delivered when the watch app is closed; it asks for a refresh when it opens.
                // To both ids: whichever is installed gets it; the other send just fails.
                for (app in APPS) {
                    c.sendMessage(d, app, msg) { _, a, status ->
                        Log.d(TAG, "sent to ${d.friendlyName}/${a.applicationId.take(8)}: $status")
                    }
                }
            }.onFailure { Log.w(TAG, "send", it) }
        }
    }
}
