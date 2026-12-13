package com.example.musiccontroller

import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { MaterialTheme(colorScheme = darkColorScheme()) { Surface(Modifier.fillMaxSize()) {
            // testTagsAsResourceId lets uiautomator (and thus scripts/agents) find tagged nodes by id.
            Box(Modifier.semantics { testTagsAsResourceId = true }) { App() }
        } } }
    }

    override fun onResume() {
        super.onResume()
        if (hasListenerAccess()) {
            MediaRepository.start(applicationContext)
        } else {
            MediaRepository.noAccess(applicationContext)
        }
    }

    private fun hasListenerAccess(): Boolean {
        val me = ComponentName(this, MediaListenerService::class.java).flattenToString()
        return Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
            ?.split(':')?.contains(me) == true
    }
}

@Composable
fun App() {
    val ui by MediaRepository.state.collectAsStateWithLifecycle()
    val ctx = androidx.compose.ui.platform.LocalContext.current


    Column(Modifier.fillMaxSize().systemBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        if (!ui.hasAccess) {
            Text("Notification access needed", style = MaterialTheme.typography.titleLarge)
            Text("Android only lets apps see other apps' media sessions if they hold notification access. Nothing is read from your notifications.")
            Button(
                onClick = { ctx.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) },
                modifier = Modifier.testTag("grant_access"),
            ) { Text("Open settings") }
            return@Column
        }
        if (ui.sessions.isEmpty()) {
            Text("Nothing is playing", style = MaterialTheme.typography.titleLarge, modifier = Modifier.testTag("empty"))
            return@Column
        }
        val s = ui.sessions.first { it.id == ui.selectedId }

        // Source switcher
        if (ui.sessions.size > 1) {
            // Something started playing: the list was re-sorted with it first, so show the start again.
            val scroll = rememberScrollState()
            LaunchedEffect(ui.playEpoch) { scroll.animateScrollTo(0) }
            Row(Modifier.testTag("sources").horizontalScroll(scroll), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ui.sessions.forEach { o ->
                    FilterChip(
                        selected = o.id == s.id,
                        onClick = { MediaRepository.select(o.id) },
                        label = { Text(o.appLabel, maxLines = 1, softWrap = false) },
                        leadingIcon = if (o.isPlaying) ({ Icon(Icons.Filled.GraphicEq, null) }) else null,
                    )
                }
            }
        } else {
            Text(s.appLabel, style = MaterialTheme.typography.labelLarge)
        }

        // Art
        Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
            if (s.art != null) {
                Image(s.art.asImageBitmap(), null, Modifier.aspectRatio(1f).clip(RoundedCornerShape(16.dp)), contentScale = ContentScale.Crop)
            } else {
                Icon(Icons.Filled.MusicNote, null, Modifier.size(128.dp))
            }
        }

        Column {
            Text(s.title ?: "Unknown", style = MaterialTheme.typography.headlineSmall,
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.testTag("title"))
            Text(listOfNotNull(s.artist, s.album).joinToString(" — "),
                style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.testTag("artist"))
        }

        // Seek bar
        if (s.durationMs > 0) {
            Slider(
                value = s.positionMs.toFloat().coerceAtMost(s.durationMs.toFloat()),
                onValueChange = { MediaRepository.seek(s.id, it.toLong()) },
                valueRange = 0f..s.durationMs.toFloat(),
            )
        }

        // Transport
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
            IconButton({ MediaRepository.prev(s.id) }, Modifier.testTag("prev"), enabled = s.canPrev) {
                Icon(Icons.Filled.SkipPrevious, "Previous", Modifier.size(40.dp))
            }
            FilledIconButton({ if (s.isPlaying) MediaRepository.pause(s.id) else MediaRepository.play(s.id) },
                Modifier.size(72.dp).testTag("play_pause")) {
                Icon(if (s.isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                    if (s.isPlaying) "Pause" else "Play", Modifier.size(40.dp))
            }
            IconButton({ MediaRepository.next(s.id) }, Modifier.testTag("next"), enabled = s.canNext) {
                Icon(Icons.Filled.SkipNext, "Next", Modifier.size(40.dp))
            }
        }

        // Volume
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.AutoMirrored.Filled.VolumeUp, null)
            Slider(
                value = ui.volume.toFloat(),
                onValueChange = { MediaRepository.setVolume(it.toInt()) },
                valueRange = 0f..ui.maxVolume.toFloat(),
                steps = (ui.maxVolume - 1).coerceAtLeast(0),
                modifier = Modifier.padding(start = 8.dp).testTag("volume"),
            )
        }
    }
}
