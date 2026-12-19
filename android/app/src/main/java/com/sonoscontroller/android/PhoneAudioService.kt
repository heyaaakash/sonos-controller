package com.sonoscontroller.android

import android.Manifest
import android.content.pm.PackageManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.Context
import android.media.AudioManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.flow.MutableStateFlow
import java.io.IOException
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket

class PhoneAudioService : Service() {
    companion object {
        val status = MutableStateFlow("Stream audio from apps that allow playback capture.")
        val active = MutableStateFlow(false)
        private const val ACTION_STOP = "com.sonoscontroller.android.STOP_PHONE_AUDIO"

        fun restoreVolumeIfStopped(context: Context) {
            if (!active.value) restorePhoneVolume(context)
        }

        private fun restorePhoneVolume(context: Context) {
            val preferences = context.getSharedPreferences("phone_audio", Context.MODE_PRIVATE)
            if (!preferences.contains("previous_media_volume")) return
            val audioManager = context.getSystemService(AudioManager::class.java)
            val previousVolume = preferences.getInt("previous_media_volume", 0)
            if (!audioManager.isVolumeFixed && audioManager.getStreamVolume(AudioManager.STREAM_MUSIC) == 0) {
                audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, previousVolume, 0)
            }
            preferences.edit().remove("previous_media_volume").apply()
        }
    }

    @Volatile private var running = false
    private var server: ServerSocket? = null
    private var client: Socket? = null
    private var recorder: AudioRecord? = null
    private var projection: MediaProjection? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (running) return START_NOT_STICKY
        val data = if (Build.VERSION.SDK_INT >= 33) {
            intent?.getParcelableExtra("projectionData", Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra<Intent>("projectionData")
        }
        val speaker = intent?.getStringExtra("speaker")
        if (data == null || speaker.isNullOrBlank()) {
            status.value = "Could not start phone audio. Connect a speaker and try again."
            stopSelf()
            return START_NOT_STICKY
        }
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("phone_audio", "Phone audio streaming", NotificationManager.IMPORTANCE_LOW))
        val stop = PendingIntent.getService(
            this, 10, Intent(this, PhoneAudioService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification = NotificationCompat.Builder(this, "phone_audio")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("Streaming phone audio")
            .setContentText("Phone audio is being sent to Sonos")
            .addAction(0, "Stop", stop)
            .setOngoing(true)
            .build()
        startForeground(1, notification)
        try {
            projection = getSystemService(MediaProjectionManager::class.java)
                .getMediaProjection(intent.getIntExtra("projectionResult", 0), data)
            projection!!.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    if (running) status.value = "Phone audio sharing stopped."
                    stopSelf()
                }
            }, Handler(Looper.getMainLooper()))
            running = true
            active.value = true
            status.value = "Starting phone audio…"
            Thread { stream(speaker) }.start()
        } catch (error: Exception) {
            status.value = "Could not start phone audio: ${error.message ?: "unknown error"}"
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun stream(speaker: String) {
        try {
            val localAddress = DatagramSocket().use { socket ->
                socket.connect(InetAddress.getByName(speaker), 1400)
                socket.localAddress
            }
            val listener = ServerSocket().apply { bind(InetSocketAddress(localAddress, 0)) }
            server = listener
            val capture = AudioPlaybackCaptureConfiguration.Builder(requireNotNull(projection))
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .build()
            val format = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(48000).setChannelMask(AudioFormat.CHANNEL_IN_STEREO).build()
            val minimum = AudioRecord.getMinBufferSize(48000, AudioFormat.CHANNEL_IN_STEREO, AudioFormat.ENCODING_PCM_16BIT)
            check(minimum > 0) { "Audio format is unavailable on this phone." }
            check(checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                "Audio permission was revoked. Allow it and try again."
            }
            val audio = AudioRecord.Builder().setAudioFormat(format).setBufferSizeInBytes(minimum * 2)
                .setAudioPlaybackCaptureConfig(capture).build()
            recorder = audio
            check(audio.state == AudioRecord.STATE_INITIALIZED) { "Audio capture could not be initialized." }
            audio.startRecording()
            Thread {
                try {
                    while (running) {
                        val socket = listener.accept()
                        client = socket
                        try {
                            socket.use {
                                socket.soTimeout = 5000
                                val input = socket.getInputStream().bufferedReader()
                                val request = input.readLine() ?: return@use
                                while (true) {
                                    val line = input.readLine() ?: return@use
                                    if (line.isEmpty()) break
                                }
                                val isGet = request.startsWith("GET /stream.wav ")
                                val isHead = request.startsWith("HEAD /stream.wav ")
                                if (!isGet && !isHead) return@use
                                val output = socket.getOutputStream()
                                output.write(("HTTP/1.1 200 OK\r\nContent-Type: audio/wav\r\n" +
                                    "Accept-Ranges: none\r\nCache-Control: no-store, no-cache\r\n" +
                                    "transferMode.dlna.org: Streaming\r\n" +
                                    "contentFeatures.dlna.org: DLNA.ORG_PN=LPCM;DLNA.ORG_OP=00;DLNA.ORG_CI=0\r\n" +
                                    "Connection: close\r\n\r\n").toByteArray())
                                if (isHead) return@use
                                output.write(streamingWavHeader())
                                output.flush()
                                mutePhoneAudio()
                                status.value = "Streaming phone audio. Some apps may block capture."
                                val buffer = ByteArray(8192)
                                while (running) {
                                    val count = audio.read(buffer, 0, buffer.size)
                                    if (count < 0) error("Audio capture stopped ($count).")
                                    if (count > 0) output.write(buffer, 0, count)
                                }
                            }
                        } catch (error: IOException) {
                            synchronized(this@PhoneAudioService) {
                                if (running) {
                                    restorePhoneVolume(this@PhoneAudioService)
                                    status.value = "Speaker disconnected. Waiting for it to reconnect…"
                                }
                            }
                        } finally {
                            client = null
                        }
                    }
                } catch (error: Exception) {
                    if (running) {
                        status.value = "Phone audio stream ended: ${error.message ?: "connection closed"}"
                        stopSelf()
                    }
                }
            }.start()
            val url = "http://${localAddress.hostAddress}:${listener.localPort}/stream.wav"
            if (!running) return
            status.value = "Waiting for the speaker to connect…"
            SonosTransport.invoke(speaker, "SetAVTransportURI", url)
            if (!running) return
            SonosTransport.invoke(speaker, "Play")
        } catch (error: Exception) {
            if (running) status.value = "Could not start phone audio: ${error.message ?: "unknown error"}"
            stopSelf()
        }
    }

    @Synchronized
    private fun mutePhoneAudio() {
        if (!running) return
        val preferences = getSharedPreferences("phone_audio", MODE_PRIVATE)
        if (preferences.contains("previous_media_volume")) return
        val audioManager = getSystemService(AudioManager::class.java)
        if (audioManager.isVolumeFixed) return
        val currentVolume = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
        if (currentVolume > 0) {
            preferences.edit().putInt("previous_media_volume", currentVolume).commit()
            audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0)
        }
    }

    override fun onDestroy() {
        synchronized(this) {
            running = false
            active.value = false
            restoreVolumeIfStopped(this)
        }
        runCatching { client?.close() }
        runCatching { server?.close() }
        runCatching { recorder?.stop() }
        recorder?.release()
        recorder = null
        projection?.stop()
        projection = null
        if (status.value.startsWith("Streaming") || status.value.startsWith("Waiting") || status.value.startsWith("Speaker disconnected") || status.value.startsWith("Starting")) {
            status.value = "Phone audio stopped."
        }
        super.onDestroy()
    }
}
