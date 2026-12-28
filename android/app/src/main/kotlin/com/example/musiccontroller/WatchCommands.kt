package com.example.musiccontroller

/**
 * Commands a watch sends to the phone; the same numbers on Pebble and Garmin.
 * Keep in sync with watch/PROTOCOL.md, watch/src/c/main.c and garmin/source/MusicApp.mc.
 */
object WatchCommands {
    const val REFRESH = 0
    const val PLAY_PAUSE = 1
    const val NEXT = 2
    const val PREV = 3
    const val VOL_UP = 4
    const val VOL_DOWN = 5
    const val NEXT_SOURCE = 6

    /** Carry out [cmd]; [refresh] resends the full state to the watch that asked. */
    fun handle(cmd: Int, refresh: () -> Unit) {
        when (cmd) {
            REFRESH -> refresh()
            PLAY_PAUSE -> MediaRepository.selected()?.let {
                if (it.isPlaying) MediaRepository.pause(it.id) else MediaRepository.play(it.id)
            }
            NEXT -> MediaRepository.selected()?.let { MediaRepository.next(it.id) }
            PREV -> MediaRepository.selected()?.let { MediaRepository.prev(it.id) }
            VOL_UP -> MediaRepository.adjustVolume(+1)
            VOL_DOWN -> MediaRepository.adjustVolume(-1)
            NEXT_SOURCE -> MediaRepository.cycleSource()
        }
    }
}
