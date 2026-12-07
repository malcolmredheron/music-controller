package com.example.musiccontroller

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.SystemClock
import com.getpebble.android.kit.PebbleKit
import com.getpebble.android.kit.Constants
import com.getpebble.android.kit.util.PebbleDictionary
import java.util.UUID
import kotlin.math.abs

/**
 * Talks to the watch app in /watch via the Pebble phone app (PebbleKit).
 * Protocol: watch/PROTOCOL.md. Keep the UUID and key ids in sync with watch/package.json.
 */
object PebbleBridge {
    private val APP_UUID = UUID.fromString("6f1d0b3e-6a52-4c0e-9d0e-3b1f5f6a2c11")
    // Message keys are numbered from 10000 in the order declared in package.json.
    private const val KEY_TITLE = 10000
    private const val KEY_ARTIST = 10001
    private const val KEY_SOURCE = 10002
    private const val KEY_PLAYING = 10003
    private const val KEY_VOLUME = 10004
    private const val KEY_COMMAND = 10005
    private const val KEY_POSITION = 10006
    private const val KEY_DURATION = 10007

    private const val CMD_REFRESH = 0
    private const val CMD_PLAY_PAUSE = 1
    private const val CMD_NEXT = 2
    private const val CMD_PREV = 3
    private const val CMD_VOL_UP = 4
    private const val CMD_VOL_DOWN = 5
    private const val CMD_NEXT_SOURCE = 6

    private var registered = false
    private var lastSent: PebbleDictionary? = null
    // What the watch believes about position: it ticks once a second while playing.
    private var sentPosSec = 0
    private var sentAtMs = 0L
    private var sentDurSec = -1

    fun start(context: Context) {
        if (registered) return
        registered = true
        val app = context.applicationContext
        // PebbleKit 4.0.1's registerReceivedDataHandler omits the RECEIVER_EXPORTED flag that
        // Android 14+ requires (it crashes), so register the same broadcast ourselves.
        app.registerReceiver(object : BroadcastReceiver() {
            // Typed getSerializableExtra needs API 33; minSdk is 29.
            @Suppress("DEPRECATION")
            override fun onReceive(c: Context, intent: Intent) {
                if (intent.getSerializableExtra(Constants.APP_UUID) != APP_UUID) return
                PebbleKit.sendAckToPebble(c, intent.getIntExtra(Constants.TRANSACTION_ID, -1))
                // Never crash the app on a malformed message from outside.
                runCatching {
                    val data = PebbleDictionary.fromJson(intent.getStringExtra(Constants.MSG_DATA) ?: return)
                    // The watch sends COMMAND as uint8; getInteger() rejects unsigned values.
                    handle(c, data.getUnsignedIntegerAsLong(KEY_COMMAND)?.toInt() ?: return)
                }.onFailure { android.util.Log.w("PebbleBridge", "bad message", it) }
            }
        }, IntentFilter(Constants.INTENT_APP_RECEIVE), Context.RECEIVER_EXPORTED)
    }

    private fun handle(c: Context, cmd: Int) {
        when (cmd) {
            CMD_REFRESH -> { lastSent = null; push(c, MediaRepository.state.value) }
            CMD_PLAY_PAUSE -> MediaRepository.selected()?.let {
                if (it.isPlaying) MediaRepository.pause(it.id) else MediaRepository.play(it.id)
            }
            CMD_NEXT -> MediaRepository.selected()?.let { MediaRepository.next(it.id) }
            CMD_PREV -> MediaRepository.selected()?.let { MediaRepository.prev(it.id) }
            CMD_VOL_UP -> MediaRepository.adjustVolume(+1)
            CMD_VOL_DOWN -> MediaRepository.adjustVolume(-1)
            CMD_NEXT_SOURCE -> MediaRepository.cycleSource()
        }
    }

    /** Send the current state to the watch if it changed since the last push. */
    fun push(context: Context, ui: MediaUiState) {
        val s = ui.sessions.firstOrNull { it.id == ui.selectedId } ?: ui.sessions.firstOrNull()
        fun build(extra: PebbleDictionary.() -> Unit = {}) = PebbleDictionary().apply {
            addString(KEY_TITLE, s?.title ?: "")
            addString(KEY_ARTIST, s?.artist ?: "")
            addString(KEY_SOURCE, s?.appLabel ?: "No media")
            addUint8(KEY_PLAYING, if (s?.isPlaying == true) 1 else 0)
            addUint8(KEY_VOLUME, (ui.volume * 100 / ui.maxVolume.coerceAtLeast(1)).toByte())
            extra()
        }
        val d = build() // no position: used to detect real state changes
        val posSec = ((s?.positionMs ?: 0L) / 1000).toInt()
        val durSec = ((s?.durationMs ?: 0L) / 1000).toInt()
        val now = SystemClock.elapsedRealtime()
        val watchPos = if (s?.isPlaying == true) sentPosSec + ((now - sentAtMs) / 1000).toInt() else sentPosSec

        val stateChanged = d.toJsonString() != lastSent?.toJsonString() || durSec != sentDurSec
        val drifted = abs(posSec - watchPos) > 2 // seek, buffering, or a missed tick
        if (!stateChanged && !drifted) return

        lastSent = d
        sentPosSec = posSec; sentAtMs = now; sentDurSec = durSec
        val out = build { addInt32(KEY_POSITION, posSec); addInt32(KEY_DURATION, durSec) }
        if (PebbleKit.isWatchConnected(context)) PebbleKit.sendDataToPebble(context, APP_UUID, out)
    }
}
