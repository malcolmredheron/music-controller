package com.example.testplayer

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.browse.MediaBrowser
import android.service.media.MediaBrowserService
import android.content.pm.ServiceInfo
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Bundle
import android.os.SystemClock

class LaunchActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startService(Intent(this, PlayerService::class.java))
        finish()
    }
}

/** Holds one fake session ("A") and a second ("B") so source switching can be tested. */
class PlayerService : MediaBrowserService() {
    private class Fake(val session: MediaSession, val tracks: List<Pair<String, String>>) {
        var index = 0
        var playing = false
    }
    private val fakes = mutableListOf<Fake>()

    /** For adb: am start-foreground-service -n com.example.testplayer/.PlayerService --es tag A --es cmd play */
    override fun onStartCommand(i: Intent?, flags: Int, startId: Int): Int {
        goForeground()
        val f = fakes.firstOrNull { it.session.controller.tag == "TestPlayer-" + i?.getStringExtra("tag") }
        when (i?.getStringExtra("cmd")) {
            "play" -> f?.session?.controller?.transportControls?.play()
            "pause" -> f?.session?.controller?.transportControls?.pause()
        }
        return START_STICKY
    }

    private fun goForeground() {
        getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel("play", "Playback", NotificationManager.IMPORTANCE_LOW))
        runCatching {
            startForeground(1, Notification.Builder(this, "play").setSmallIcon(android.R.drawable.ic_media_play)
                .setContentTitle("Test Player").build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        }
    }

    override fun onCreate() {
        super.onCreate()
        fakes += make("A", listOf("Song One" to "Artist A", "Song Two" to "Artist A", "Song Three" to "Artist A"))
        fakes += make("B", listOf("Podcast Ep 1" to "Host B", "Podcast Ep 2" to "Host B"))
        sessionToken = fakes[0].session.sessionToken
    }

    // Controllers (e.g. our app) may connect even when we aren't running; play() then starts us.
    override fun onGetRoot(pkg: String, uid: Int, hints: Bundle?) = BrowserRoot("root", null)
    override fun onLoadChildren(parentId: String, result: Result<MutableList<MediaBrowser.MediaItem>>) =
        result.sendResult(mutableListOf())

    private fun make(tag: String, tracks: List<Pair<String, String>>): Fake {
        val s = MediaSession(this, "TestPlayer-$tag")
        val f = Fake(s, tracks)
        s.setCallback(object : MediaSession.Callback() {
            override fun onPlay() {
                f.playing = true; publish(f)
                // Real players start foreground playback here; allowed because a controller sent play().
                startForegroundService(Intent(this@PlayerService, PlayerService::class.java))
            }
            override fun onPause() { f.playing = false; publish(f) }
            override fun onSkipToNext() { f.index = (f.index + 1) % f.tracks.size; publish(f) }
            override fun onSkipToPrevious() { f.index = (f.index - 1 + f.tracks.size) % f.tracks.size; publish(f) }
            override fun onSeekTo(pos: Long) { publish(f, pos) }
        })
        s.isActive = true
        publish(f)
        return f
    }

    private fun publish(f: Fake, pos: Long = 0) {
        val (title, artist) = f.tracks[f.index]
        f.session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, "Test Album")
                .putLong(MediaMetadata.METADATA_KEY_DURATION, 180_000)
                .build()
        )
        f.session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                        PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SEEK_TO
                )
                .setState(
                    if (f.playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    pos, if (f.playing) 1f else 0f, SystemClock.elapsedRealtime()
                )
                .build()
        )
    }

    override fun onDestroy() { fakes.forEach { it.session.release() } }
}
