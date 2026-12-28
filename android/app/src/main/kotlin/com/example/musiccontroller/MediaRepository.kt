package com.example.musiccontroller

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.browse.MediaBrowser
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.service.media.MediaBrowserService
import android.view.KeyEvent
import android.speech.tts.TextToSpeech
import java.util.Locale
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** Immutable snapshot of one media session, for the UI. */
data class SessionInfo(
    val id: String,
    val packageName: String,
    val appLabel: String,
    val title: String?,
    val artist: String?,
    val album: String?,
    val art: Bitmap?,
    val isPlaying: Boolean,
    val positionMs: Long,
    val durationMs: Long,
    val canPrev: Boolean,
    val canNext: Boolean,
    /** False for a remembered app that currently has no media session. */
    val isLive: Boolean = true,
)

data class MediaUiState(
    val hasAccess: Boolean = false,
    val sessions: List<SessionInfo> = emptyList(),
    val volume: Int = 0,
    val maxVolume: Int = 1,
    val selectedId: String? = null,
    /** Bumped whenever something starts playing and the list is re-sorted; the UI rewinds its source row. */
    val playEpoch: Int = 0,
)

/** Process-wide holder; both the listener service and the activity use it. */
object MediaRepository {
    /** Playback states that count as "making sound" when deciding what to pause on a switch. */
    private val ACTIVE_STATES = setOf(
        PlaybackState.STATE_PLAYING, PlaybackState.STATE_BUFFERING, PlaybackState.STATE_CONNECTING,
        PlaybackState.STATE_FAST_FORWARDING, PlaybackState.STATE_REWINDING,
    )

    private val _state = MutableStateFlow(MediaUiState())
    val state: StateFlow<MediaUiState> = _state

    private var selectedId: String? = null
    private var playingIds = emptySet<String>()
    private var liveIdToPackage = emptyMap<String, String>()
    /** Packages that have played media, most recent first. Persisted. */
    private val knownPackages = mutableListOf<String>()
    /** Live session ids that have started playing, most recent first. Orders sessions within one app. */
    private val recentIds = mutableListOf<String>()
    private var playEpoch = 0
    private var started = false
    private lateinit var appContext: Context
    private val controllers = mutableMapOf<String, MediaController>()
    private val callbacks = mutableMapOf<String, MediaController.Callback>()
    private val handler = Handler(Looper.getMainLooper())

    fun start(context: Context) {
        if (started) return
        started = true
        PebbleBridge.start(context)
        GarminBridge.start(context)
        appContext = context.applicationContext
        initTts()
        knownPackages += appContext.getSharedPreferences("known_apps", Context.MODE_PRIVATE)
            .getString("packages", "")!!.split("\n").filter { it.isNotEmpty() }
        val msm = appContext.getSystemService(MediaSessionManager::class.java)
        val listener = ComponentName(appContext, MediaListenerService::class.java)
        msm.addOnActiveSessionsChangedListener({ attach(it.orEmpty()) }, listener, handler)
        attach(msm.getActiveSessions(listener))
        // Volume changes from hardware keys: cheap poll is simplest.
        handler.post(object : Runnable {
            override fun run() { publish(); handler.postDelayed(this, 1000) }
        })
    }

    private fun attach(list: List<MediaController>) {
        callbacks.forEach { (id, cb) -> controllers[id]?.unregisterCallback(cb) }
        callbacks.clear(); controllers.clear()
        for (c in list) {
            val id = idOf(c)
            val cb = object : MediaController.Callback() {
                override fun onPlaybackStateChanged(state: PlaybackState?) = publish()
                override fun onMetadataChanged(metadata: MediaMetadata?) = publish()
            }
            c.registerCallback(cb, handler)
            controllers[id] = c; callbacks[id] = cb
        }
        publish()
    }

    private fun idOf(c: MediaController) = c.packageName + "/" + c.sessionToken.hashCode()

    private fun publish() {
        val audio = appContext.getSystemService(AudioManager::class.java)
        val pm = appContext.packageManager
        val live = controllers.map { (id, c) ->
            val md = c.metadata
            val ps = c.playbackState
            val label = runCatching {
                pm.getApplicationLabel(pm.getApplicationInfo(c.packageName, 0)).toString()
            }.getOrDefault(c.packageName)
            val playing = ps?.state == PlaybackState.STATE_PLAYING
            // Extrapolate position so the UI needn't poll the session.
            val pos = when {
                ps == null -> 0L
                playing -> ps.position + ((SystemClock.elapsedRealtime() - ps.lastPositionUpdateTime) * ps.playbackSpeed).toLong()
                else -> ps.position
            }
            val actions = ps?.actions ?: 0L
            SessionInfo(
                id = id,
                packageName = c.packageName,
                // Several sessions from one app get told apart by tag.
                appLabel = if (controllers.values.count { it.packageName == c.packageName } > 1) "$label ${c.tag.removePrefix("TestPlayer-")}" else label,
                title = md?.getString(MediaMetadata.METADATA_KEY_TITLE),
                artist = md?.getString(MediaMetadata.METADATA_KEY_ARTIST)
                    ?: md?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
                album = md?.getString(MediaMetadata.METADATA_KEY_ALBUM),
                art = md?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                    ?: md?.getBitmap(MediaMetadata.METADATA_KEY_ART),
                isPlaying = playing,
                positionMs = pos.coerceAtLeast(0),
                durationMs = md?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L,
                canPrev = actions and PlaybackState.ACTION_SKIP_TO_PREVIOUS != 0L,
                canNext = actions and PlaybackState.ACTION_SKIP_TO_NEXT != 0L,
            )
        }
        // Follow playback: if something else started playing (via system controls, the app itself,
        // a headset...), show it instead of a stale explicit selection. Silent: no pause, no speech.
        // Whatever starts playing also moves to the front of the source list, so the selection is
        // back at the start of the list and cycling goes on from there.
        val nowPlaying = live.filter { it.isPlaying }.map { it.id }.toSet()
        val started = nowPlaying - playingIds
        if (started.isNotEmpty()) {
            if (selectedId !in started) selectedId = started.first()
            // The selected one is moved last, so it ends up first.
            val order = live.filter { it.id in started }.sortedBy { it.id == selectedId }
            order.forEach { recentIds.remove(it.id); recentIds.add(0, it.id) }
            remember(order.map { it.packageName })
            playEpoch++
        }
        playingIds = nowPlaying
        recentIds.retainAll(controllers.keys)

        // Remembered apps with no live session stay selectable, in their recency position.
        val liveForPkg = live.groupBy { it.packageName }
        val inactive = knownPackages.filter { it !in liveForPkg }.mapNotNull { pkg ->
            val label = runCatching { pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString() }.getOrNull()
                ?: return@mapNotNull null // uninstalled
            SessionInfo(
                id = pkg, packageName = pkg, appLabel = label, title = "Not running",
                artist = "Press play to start", album = null, art = null, isPlaying = false,
                positionMs = 0, durationMs = 0, canPrev = false, canNext = false, isLive = false,
            )
        }
        // Most recently played first; only starting playback reorders this, switching source doesn't.
        // Sessions that have never played go last.
        fun rank(l: List<String>, k: String) = l.indexOf(k).let { if (it < 0) Int.MAX_VALUE else it }
        val sessions = (live + inactive).sortedWith(
            compareBy<SessionInfo> { rank(knownPackages, it.packageName) }
                .thenBy { rank(recentIds, it.id) }.thenBy { it.id })

        // Keep the selection on the same *app* when its session appears or disappears.
        val sel = selectedId
        if (sel != null && sessions.none { it.id == sel }) {
            val pkg = liveIdToPackage[sel] ?: sel
            selectedId = liveForPkg[pkg]?.first()?.id ?: pkg.takeIf { p -> inactive.any { it.id == p } }
        }
        liveIdToPackage = live.associate { it.id to it.packageName }

        _state.value = MediaUiState(
            hasAccess = true,
            sessions = sessions,
            volume = audio.getStreamVolume(AudioManager.STREAM_MUSIC),
            maxVolume = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC),
            selectedId = (sessions.firstOrNull { it.id == selectedId } ?: sessions.firstOrNull())?.id,
            playEpoch = playEpoch,
        )
        PebbleBridge.push(appContext, _state.value)
        GarminBridge.push(appContext, _state.value)
    }

    // --- Commands -------------------------------------------------------

    fun selected(): SessionInfo? = _state.value.let { u -> u.sessions.firstOrNull { it.id == u.selectedId } }

    /**
     * Switch source: pause everything else that is active, then say the new app's name.
     * Nothing starts playing on the new source; the user does that.
     * (Pauses all other active sessions, not just the previously selected one: the playing app
     * isn't necessarily the selected one.)
     */
    fun select(id: String) {
        if (selected()?.id == id) return
        controllers.filter { (cid, c) -> cid != id && c.playbackState?.state in ACTIVE_STATES }.values.forEach { c ->
            c.transportControls.pause()
        }
        selectedId = id
        publish()
        selected()?.let { speak(it.appLabel) }
    }

    /** Steps through the recency-ordered list; selecting doesn't reorder it, only playing does. */
    fun cycleSource() {
        val l = _state.value.sessions
        if (l.isEmpty()) return
        val i = l.indexOfFirst { it.id == _state.value.selectedId }
        select(l[(i + 1) % l.size].id)
    }

    private var tts: TextToSpeech? = null
    private var ttsReady = false

    private fun initTts() {
        tts = TextToSpeech(appContext) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (ttsReady) tts?.language = Locale.getDefault()
        }
    }

    // QUEUE_FLUSH: when cycling quickly, each new name cuts off the previous one.
    private fun speak(text: String) {
        if (ttsReady) tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "source")
    }
    fun adjustVolume(delta: Int) {
        val u = _state.value; setVolume((u.volume + delta).coerceIn(0, u.maxVolume))
    }

    private fun tc(id: String) = controllers[id]?.transportControls

    fun play(id: String) {
        val t = tc(id)
        if (t != null) t.play() else wake(id.substringBefore('/'))
    }

    /**
     * Start an app that has no media session. Preferred: connect to its MediaBrowserService and send
     * play() as a controller (Android lets the app start foreground playback for that, as for assistants).
     * Fallback: a media-button PLAY broadcast, for apps without a browser service.
     */
    private fun wake(pkg: String) {
        val svc = appContext.packageManager.queryIntentServices(
            Intent(MediaBrowserService.SERVICE_INTERFACE).setPackage(pkg), 0
        ).firstOrNull()?.serviceInfo
        if (svc == null) { sendPlayKey(pkg); return }
        lateinit var browser: MediaBrowser
        browser = MediaBrowser(appContext, ComponentName(svc.packageName, svc.name),
            object : MediaBrowser.ConnectionCallback() {
                override fun onConnected() {
                    MediaController(appContext, browser.sessionToken).transportControls.play()
                    handler.postDelayed({ browser.disconnect() }, 5000)
                }
                override fun onConnectionFailed() = sendPlayKey(pkg)
            }, null)
        browser.connect()
    }

    /** Fallback wake-up: a media-button PLAY is how headsets start playback. */
    private fun sendPlayKey(pkg: String) {
        for (action in intArrayOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            appContext.sendBroadcast(
                Intent(Intent.ACTION_MEDIA_BUTTON).setPackage(pkg)
                    .addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES) // also reaches force-stopped apps
                    .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(action, KeyEvent.KEYCODE_MEDIA_PLAY))
            )
        }
    }

    private fun remember(packages: List<String>) {
        if (packages.isEmpty()) return
        packages.forEach { knownPackages.remove(it); knownPackages.add(0, it) }
        while (knownPackages.size > 10) knownPackages.removeAt(knownPackages.lastIndex)
        appContext.getSharedPreferences("known_apps", Context.MODE_PRIVATE).edit()
            .putString("packages", knownPackages.joinToString("\n")).apply()
    }
    fun pause(id: String) = tc(id)?.pause()
    fun next(id: String) = tc(id)?.skipToNext()
    fun prev(id: String) = tc(id)?.skipToPrevious()
    fun seek(id: String, ms: Long) = tc(id)?.seekTo(ms)

    fun setVolume(level: Int) {
        appContext.getSystemService(AudioManager::class.java)
            .setStreamVolume(AudioManager.STREAM_MUSIC, level, 0)
        publish()
    }

    /** Called by the activity so the UI can show the "grant access" prompt. */
    fun noAccess(context: Context) {
        _state.value = MediaUiState(hasAccess = false)
        if (!::appContext.isInitialized) appContext = context.applicationContext
    }
}
