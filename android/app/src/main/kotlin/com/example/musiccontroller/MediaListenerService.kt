package com.example.musiccontroller

import android.service.notification.NotificationListenerService

/** Empty on purpose: holding notification access is what authorises getActiveSessions(). */
class MediaListenerService : NotificationListenerService() {
    override fun onListenerConnected() {
        MediaRepository.start(applicationContext)
    }
}
