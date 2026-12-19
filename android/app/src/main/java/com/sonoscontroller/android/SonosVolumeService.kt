package com.sonoscontroller.android

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.ComponentName
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import androidx.core.app.NotificationManagerCompat
import android.media.MediaMetadata
import android.media.AudioManager
import android.media.VolumeProvider
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.IBinder
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.flow.MutableStateFlow
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

data class SpeakerPlayback(val state: String = "", val title: String = "", val artist: String = "", val artwork: String = "")

class SonosVolumeService : Service() {
    companion object {
        val connectedAddress = MutableStateFlow<String?>(null)
        val playback = MutableStateFlow(SpeakerPlayback())
        val connectionError = MutableStateFlow<String?>(null)
        internal const val ACTION_REFRESH = "com.sonoscontroller.android.REFRESH"
        private const val ACTION_DISCONNECT = "com.sonoscontroller.android.DISCONNECT"
        private const val ACTION_PREVIOUS = "com.sonoscontroller.android.PREVIOUS"
        private const val ACTION_TOGGLE = "com.sonoscontroller.android.TOGGLE"
        private const val ACTION_NEXT = "com.sonoscontroller.android.NEXT"
    }

    private val worker = Executors.newSingleThreadScheduledExecutor()
    private var session: MediaSession? = null
    private var provider: VolumeProvider? = null
    @Volatile private var speaker: String? = null
    private var failures = 0
    private var sourceToken: MediaSession.Token? = null
    private var lastNotificationKey: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DISCONNECT) {
            getSharedPreferences("controller", MODE_PRIVATE).edit().putBoolean("auto_connect", false).apply()
            stopService(Intent(this, PhoneAudioService::class.java))
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_REFRESH) {
            worker.execute { refresh() }
            return START_NOT_STICKY
        }
        if (intent?.action in setOf(ACTION_PREVIOUS, ACTION_TOGGLE, ACTION_NEXT)) {
            val command = when (intent?.action) {
                ACTION_PREVIOUS -> "Previous"
                ACTION_NEXT -> "Next"
                else -> if (PhoneAudioService.active.value) {
                    if (phoneController()?.playbackState?.state == PlaybackState.STATE_PLAYING) "Pause" else "Play"
                } else if (playback.value.state == "PLAYING") "Pause" else "Play"
            }
            sendPlaybackCommand(command)
            return START_NOT_STICKY
        }
        val address = intent?.getStringExtra("speaker")
        if (address.isNullOrBlank()) {
            stopSelf()
            return START_NOT_STICKY
        }
        speaker = address
        connectionError.value = null
        connectedAddress.value = address
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("sonos_volume", "Sonos controls", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val disconnect = PendingIntent.getService(this, 0, Intent(this, SonosVolumeService::class.java).setAction(ACTION_DISCONNECT), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = NotificationCompat.Builder(this, "sonos_volume")
            .setSmallIcon(android.R.drawable.ic_lock_silent_mode_off)
            .setContentTitle("Sonos connected")
            .setContentText("Speaker volume control is active")
            .setContentIntent(open)
            .addAction(0, "Disconnect", disconnect)
            .setOngoing(true)
            .build()
        startForeground(2, notification)
        if (session == null) {
            val volumeProvider = object : VolumeProvider(VOLUME_CONTROL_RELATIVE, 100, 0) {
                override fun onAdjustVolume(direction: Int) {
                    val adjustment = when (direction) {
                        AudioManager.ADJUST_RAISE -> 4
                        AudioManager.ADJUST_LOWER -> -4
                        else -> return
                    }
                    val target = speaker ?: return
                    worker.execute {
                        try {
                            val volume = SonosTransport.adjustGroupVolume(target, adjustment)
                            if (target == speaker) setCurrentVolume(volume)
                        } catch (_: Exception) {
                            // The next state refresh checks whether the speaker is still reachable.
                        }
                    }
                }
            }
            provider = volumeProvider
            session = MediaSession(this, "SonosVolume").apply {
                setPlaybackToRemote(volumeProvider)
                setCallback(object : MediaSession.Callback() {
                    override fun onPlay() = sendPlaybackCommand("Play")
                    override fun onPause() = sendPlaybackCommand("Pause")
                    override fun onSkipToPrevious() = sendPlaybackCommand("Previous")
                    override fun onSkipToNext() = sendPlaybackCommand("Next")
                })
                setPlaybackState(PlaybackState.Builder().setState(PlaybackState.STATE_PAUSED, PlaybackState.PLAYBACK_POSITION_UNKNOWN, 0f).build())
                isActive = true
            }
            worker.scheduleWithFixedDelay({ refresh() }, 0, 5, TimeUnit.SECONDS)
        } else {
            failures = 0
            worker.execute { refresh() }
        }
        return START_NOT_STICKY
    }

    private fun refresh() {
        val target = speaker ?: return
        try {
            val volume = SonosTransport.getGroupVolume(target)
            val transport = SonosTransport.invoke(target, "GetTransportInfo")
            val metadata = runCatching {
                val xml = SonosTransport.invoke(target, "GetPositionInfo")
                readXmlFields(xml.byteInputStream(), setOf("title", "creator", "albumArtURI", "streamContent"))
            }.getOrDefault(emptyMap())
            if (target != speaker) return
            val streamContent = metadata["streamContent"].orEmpty()
            val streamParts = streamContent.split(" - ", limit = 2)
            val title = if (streamParts.size == 2) streamParts[1].trim() else metadata["title"].orEmpty()
            val artist = metadata["creator"].orEmpty().ifBlank { if (streamParts.size == 2) streamParts[0].trim() else "" }
            playback.value = SpeakerPlayback(transport, title, artist, metadata["albumArtURI"].orEmpty())
            failures = 0
            provider?.setCurrentVolume(volume)
            val state = if (transport == "PLAYING") PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
            val source = if (PhoneAudioService.active.value) phoneController() else null
            val isPlaying = if (PhoneAudioService.active.value) source?.playbackState?.state == PlaybackState.STATE_PLAYING else state == PlaybackState.STATE_PLAYING
            val actualState = if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
            val actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SKIP_TO_NEXT
            session?.setPlaybackState(PlaybackState.Builder().setActions(actions).setState(actualState, PlaybackState.PLAYBACK_POSITION_UNKNOWN, if (isPlaying) 1f else 0f).build())
            val currentTitle = if (PhoneAudioService.active.value) source?.metadata?.getString(MediaMetadata.METADATA_KEY_TITLE) else title
            val currentArtist = if (PhoneAudioService.active.value) source?.metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST) else artist
            val mediaMetadata = MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle ?: "Sonos")
                .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist.orEmpty())
            val artwork = if (PhoneAudioService.active.value) source?.metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) else null
            if (artwork != null && !artwork.isRecycled) mediaMetadata.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, artwork)
            session?.setMetadata(mediaMetadata.build())
            val notificationKey = "$isPlaying|$currentTitle|$currentArtist"
            if (lastNotificationKey != notificationKey) {
                lastNotificationKey = notificationKey
                showMediaNotification(isPlaying, currentTitle, currentArtist)
            }
        } catch (_: Exception) {
            if (target == speaker && ++failures >= 3) {
                connectionError.value = "Lost connection to the speaker. Check Wi-Fi and search again."
                stopSelf()
            }
        }
    }

    private fun phoneController(): MediaController? {
        if (!NotificationManagerCompat.getEnabledListenerPackages(this).contains(packageName)) return null
        return try {
            val controllers = getSystemService(MediaSessionManager::class.java)
                .getActiveSessions(ComponentName(this, MediaNotificationListener::class.java))
                .filter { it.packageName != packageName }
            val current = controllers.firstOrNull { it.sessionToken == sourceToken }
            val selected = current?.takeIf { it.playbackState?.state == PlaybackState.STATE_PLAYING }
                ?: controllers.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING }
                ?: current ?: controllers.firstOrNull()
            sourceToken = selected?.sessionToken
            selected
        } catch (_: SecurityException) {
            null
        }
    }

    private fun sendPlaybackCommand(command: String) {
        val target = speaker ?: return
        worker.execute {
            try {
                if (PhoneAudioService.active.value) {
                    val controls = phoneController()?.transportControls ?: return@execute
                    when (command) {
                        "Play" -> controls.play()
                        "Pause" -> controls.pause()
                        "Next" -> controls.skipToNext()
                        "Previous" -> controls.skipToPrevious()
                    }
                } else {
                    SonosTransport.invoke(target, command)
                }
                refresh()
            } catch (_: Exception) {
                // The next refresh updates connection state if the speaker is unavailable.
            }
        }
    }

    // Android exempts notifications associated with an active media session from POST_NOTIFICATIONS.
    @SuppressLint("NotificationPermission")
    private fun showMediaNotification(isPlaying: Boolean, title: String?, artist: String?) {
        val token = session?.sessionToken ?: return
        fun actionIntent(action: String, requestCode: Int): PendingIntent = PendingIntent.getService(
            this, requestCode, Intent(this, SonosVolumeService::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = Notification.Builder(this, "sonos_volume")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title?.takeIf { it.isNotBlank() } ?: "Sonos connected")
            .setContentText(artist?.takeIf { it.isNotBlank() } ?: if (isPlaying) "Playing" else "Paused")
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_previous, "Previous", actionIntent(ACTION_PREVIOUS, 1)).build())
            .addAction(Notification.Action.Builder(if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play, if (isPlaying) "Pause" else "Play", actionIntent(ACTION_TOGGLE, 2)).build())
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_next, "Next", actionIntent(ACTION_NEXT, 3)).build())
            .addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Disconnect", actionIntent(ACTION_DISCONNECT, 4)).build())
            .setStyle(Notification.MediaStyle().setMediaSession(token).setShowActionsInCompactView(0, 1, 2))
            .build()
        getSystemService(NotificationManager::class.java).notify(2, notification)
    }

    override fun onDestroy() {
        stopService(Intent(this, PhoneAudioService::class.java))
        speaker = null
        connectedAddress.value = null
        playback.value = SpeakerPlayback()
        session?.isActive = false
        session?.release()
        session = null
        worker.shutdownNow()
        super.onDestroy()
    }
}
