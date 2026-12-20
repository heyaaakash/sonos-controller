package com.sonoscontroller.android

import android.Manifest
import android.content.ComponentName
import android.graphics.Bitmap
import android.media.MediaMetadata
import androidx.compose.material.icons.Icons
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.material.icons.rounded.Speaker
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.provider.Settings
import android.view.KeyEvent
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import androidx.core.app.NotificationManagerCompat
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.flow.first
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import androidx.compose.ui.graphics.toArgb
import android.net.wifi.WifiManager
import android.os.Bundle
import android.os.Build
import android.util.Xml
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.Alignment
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.SocketTimeoutException
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.URL
import java.io.InputStream
import org.xmlpull.v1.XmlPullParser

class MainActivity : ComponentActivity() {
    private var onVolumeKey: ((Int) -> Unit)? = null

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val adjustment = when (keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> 4
            KeyEvent.KEYCODE_VOLUME_DOWN -> -4
            else -> return super.onKeyDown(keyCode, event)
        }
        val handler = onVolumeKey ?: return super.onKeyDown(keyCode, event)
        handler(adjustment)
        return true
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        PhoneAudioService.restoreVolumeIfStopped(this)
        setContent {
            val dark = isSystemInDarkTheme()
            val context = LocalContext.current
            val colors = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
            } else {
                if (dark) darkColorScheme() else lightColorScheme()
            }
            SideEffect {
                WindowCompat.getInsetsController(window, window.decorView).apply {
                    isAppearanceLightStatusBars = !dark
                    isAppearanceLightNavigationBars = !dark
                }
                @Suppress("DEPRECATION")
                window.statusBarColor = colors.background.toArgb()
                @Suppress("DEPRECATION")
                window.navigationBarColor = colors.background.toArgb()
            }
            MaterialTheme(colorScheme = colors) { ControllerScreen { onVolumeKey = it } }
        }
    }
}

@Composable
private fun ControllerScreen(setVolumeHandler: (((Int) -> Unit)?) -> Unit) {
    var address by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("Searching for speakers…") }
    var connected by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val preferences = remember { context.getSharedPreferences("controller", Context.MODE_PRIVATE) }
    var autoConnectAllowed by remember { mutableStateOf(preferences.getBoolean("auto_connect", true)) }
    val volumeMutex = remember { Mutex() }
    var volume by remember { mutableStateOf<Float?>(null) }
    var adjustingVolume by remember { mutableStateOf(false) }
    var pendingVolumeChanges by remember { mutableIntStateOf(0) }

    LaunchedEffect(connected, address) {
        volume = null
        if (connected) {
            val selectedAddress = address.trim()
            while (true) {
                try {
                    val level = withContext(Dispatchers.IO) {
                        volumeMutex.withLock { SonosTransport.getGroupVolume(selectedAddress) }
                    }
                    if (!adjustingVolume && pendingVolumeChanges == 0 && address.trim() == selectedAddress) {
                        volume = level.toFloat()
                    }
                } catch (_: Exception) {
                    // A later refresh can recover when the speaker is reachable again.
                }
                delay(3000)
            }
        }
    }

    val volumeHandler: (Int) -> Unit = { adjustment ->
        val selectedAddress = address.trim()
        pendingVolumeChanges++
        scope.launch {
            try {
                val level = withContext(Dispatchers.IO) {
                    volumeMutex.withLock { SonosTransport.adjustGroupVolume(selectedAddress, adjustment) }
                }
                if (address.trim() == selectedAddress && !adjustingVolume && pendingVolumeChanges == 1) volume = level.toFloat()
            } catch (error: Exception) {
                status = error.message ?: "Could not adjust speaker volume."
            } finally {
                pendingVolumeChanges--
            }
        }
    }
    SideEffect { setVolumeHandler(if (connected) volumeHandler else null) }
    DisposableEffect(Unit) { onDispose { setVolumeHandler(null) } }
    val serviceAddress by SonosVolumeService.connectedAddress.collectAsState()
    val connectionError by SonosVolumeService.connectionError.collectAsState()
    LaunchedEffect(serviceAddress) {
        if (serviceAddress != null) {
            address = serviceAddress.orEmpty()
            connected = true
        } else {
            if (connected) status = connectionError ?: "Disconnected"
            connected = false
            autoConnectAllowed = preferences.getBoolean("auto_connect", true)
        }
    }
    val streamStatus by PhoneAudioService.status.collectAsState()
    val streaming by PhoneAudioService.active.collectAsState()
    var mediaController by remember { mutableStateOf<MediaController?>(null) }
    var mediaAccess by remember { mutableStateOf(false) }
    var mediaError by remember { mutableStateOf<String?>(null) }
    var mediaTitle by remember { mutableStateOf<String?>(null) }
    var mediaArtist by remember { mutableStateOf<String?>(null) }
    var mediaAppName by remember { mutableStateOf<String?>(null) }
    var mediaArtwork by remember { mutableStateOf<Bitmap?>(null) }
    var mediaArtworkUri by remember { mutableStateOf<String?>(null) }
    var loadedMediaArtwork by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(streaming, mediaArtworkUri) {
        loadedMediaArtwork = null
        val location = mediaArtworkUri
        if (streaming && !location.isNullOrBlank()) {
            loadedMediaArtwork = withContext(Dispatchers.IO) { loadArtwork(context, location, "") }
        }
    }
    var phonePlaybackState by remember { mutableIntStateOf(PlaybackState.STATE_NONE) }
    val speakerPlayback by SonosVolumeService.playback.collectAsState()
    var speakerArtwork by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(address, speakerPlayback.artwork) {
        speakerArtwork = null
        val artworkPath = speakerPlayback.artwork
        val host = address.trim()
        if (artworkPath.isNotBlank() && host.isNotBlank()) {
            speakerArtwork = withContext(Dispatchers.IO) { loadArtwork(context, artworkPath, host) }
        }
    }
    var showConnectionOptions by remember { mutableStateOf(false) }
    var showManualAddress by remember { mutableStateOf(false) }
    var showRooms by remember { mutableStateOf(false) }
    var rooms by remember { mutableStateOf<List<SonosRoom>>(emptyList()) }
    var roomsLoading by remember { mutableStateOf(false) }
    var roomsError by remember { mutableStateOf<String?>(null) }
    var librarySection by remember { mutableStateOf<String?>(null) }
    var libraryItems by remember { mutableStateOf<List<LibraryItem>>(emptyList()) }
    var libraryBusy by remember { mutableStateOf(false) }
    var libraryError by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(streaming) {
        while (streaming) {
            mediaAccess = NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)
            if (mediaAccess) {
                val manager = context.getSystemService(MediaSessionManager::class.java)
                val sessions = try {
                    manager.getActiveSessions(ComponentName(context, MediaNotificationListener::class.java))
                        .filter { it.packageName != context.packageName }
                } catch (_: SecurityException) {
                    emptyList()
                }
                val current = sessions.firstOrNull { it.sessionToken == mediaController?.sessionToken }
                mediaController = current?.takeIf { it.playbackState?.state == PlaybackState.STATE_PLAYING }
                    ?: sessions.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING }
                    ?: current ?: sessions.firstOrNull()
            } else {
                mediaController = null
            }
            val metadata = mediaController?.metadata
            mediaTitle = metadata?.getString(MediaMetadata.METADATA_KEY_TITLE)
            mediaArtist = metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST)
            mediaArtwork = metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
            mediaArtworkUri = metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI)
                ?: metadata?.getString(MediaMetadata.METADATA_KEY_ART_URI)
                ?: metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI)
            phonePlaybackState = mediaController?.playbackState?.state ?: PlaybackState.STATE_NONE
            mediaAppName = mediaController?.packageName?.let { packageName ->
                runCatching {
                    val info = context.packageManager.getApplicationInfo(packageName, 0)
                    context.packageManager.getApplicationLabel(info).toString()
                }.getOrDefault("Phone app")
            }
            delay(1000)
        }
        mediaController = null
        mediaTitle = null
        mediaArtist = null
        mediaArtwork = null
        mediaArtworkUri = null
        loadedMediaArtwork = null
        phonePlaybackState = PlaybackState.STATE_NONE
        mediaAppName = null
    }

    fun controlPhone(action: String) {
        val controller = mediaController
        if (!mediaAccess) {
            mediaError = "Enable notification access to control the app playing on your phone."
        } else if (controller == null) {
            mediaError = "Start playback in an app on your phone first."
        } else {
            try {
                when (action) {
                    "Play" -> {
                        controller.transportControls.play()
                        phonePlaybackState = PlaybackState.STATE_PLAYING
                    }
                    "Pause" -> {
                        controller.transportControls.pause()
                        phonePlaybackState = PlaybackState.STATE_PAUSED
                    }
                    "Previous" -> controller.transportControls.skipToPrevious()
                    "Next" -> controller.transportControls.skipToNext()
                }
                mediaError = null
            } catch (error: Exception) {
                mediaError = "Could not send the command to the phone app."
            }
        }
    }
    val projectionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val data = result.data
        if (result.resultCode == Activity.RESULT_OK && data != null) {
            val intent = Intent(context, PhoneAudioService::class.java)
                .putExtra("projectionResult", result.resultCode)
                .putExtra("projectionData", data)
                .putExtra("speaker", address.trim())
            ContextCompat.startForegroundService(context, intent)
        }
    }
    val audioPermissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) {
            val manager = context.getSystemService(MediaProjectionManager::class.java)
            projectionLauncher.launch(manager.createScreenCaptureIntent())
        } else {
            PhoneAudioService.status.value = "Audio permission is required to stream phone audio."
        }
    }
    var speakers by remember { mutableStateOf<List<DiscoveredSpeaker>>(emptyList()) }
    var scanning by remember { mutableStateOf(false) }
    var discoveryStatus by remember { mutableStateOf("Looking for speakers…") }

    fun discover() {
        scope.launch {
            scanning = true
            discoveryStatus = "Looking for speakers…"
            try {
                speakers = withContext(Dispatchers.IO) { SonosDiscovery.discover(context) }
                discoveryStatus = if (speakers.isEmpty()) "No speakers found. Check Wi-Fi or enter an IP address below." else "Select a speaker to connect."
                if (!connected && address.isBlank()) status = if (speakers.isEmpty()) "No speaker found. Tap Find speaker to try again." else "Select a speaker to connect."
            } catch (error: Exception) {
                discoveryStatus = "Could not search for speakers. Check Wi-Fi or enter an IP address below."
                if (!connected && address.isBlank()) status = discoveryStatus
            } finally {
                scanning = false
            }
        }
    }

    LaunchedEffect(Unit) { discover() }

    fun send(action: String) {
        scope.launch {
            busy = true
            try {
                val requestedAddress = address.trim()
                val targetAddress = withContext(Dispatchers.IO) {
                    if (action == "GetTransportInfo") {
                        runCatching { SonosTopology.coordinatorAddress(requestedAddress) }.getOrDefault(requestedAddress)
                    } else requestedAddress
                }
                val result = withContext(Dispatchers.IO) { SonosTransport.invoke(targetAddress, action) }
                address = targetAddress
                connected = true
                if (action == "GetTransportInfo") {
                    val serviceIntent = Intent(context, SonosVolumeService::class.java).putExtra("speaker", address.trim())
                    ContextCompat.startForegroundService(context, serviceIntent)
                }
                if (action == "Play" || action == "Pause") {
                    val state = if (action == "Play") "PLAYING" else "PAUSED_PLAYBACK"
                    SonosVolumeService.playback.value = SonosVolumeService.playback.value.copy(state = state)
                    runCatching { context.startService(Intent(context, SonosVolumeService::class.java).setAction(SonosVolumeService.ACTION_REFRESH)) }
                }
                status = if (action == "GetTransportInfo") "Connected · $result" else ""
            } catch (error: SonosCommandException) {
                if (action == "GetTransportInfo") connected = false
                status = error.message ?: "The speaker could not complete the request."
            } catch (error: Exception) {
                connected = false
                status = error.message ?: "Unable to reach the speaker."
            } finally {
                busy = false
            }
        }
    }

    LaunchedEffect(speakers) {
        if (autoConnectAllowed && speakers.size == 1 && address.isBlank() && !busy) {
            address = speakers.single().address
            send("GetTransportInfo")
        }
    }

    fun loadRooms() {
        scope.launch {
            roomsLoading = true
            roomsError = null
            try {
                rooms = withContext(Dispatchers.IO) { SonosTopology.rooms(address.trim()) }
            } catch (error: Exception) {
                roomsError = error.message ?: "Could not load rooms."
            } finally {
                roomsLoading = false
            }
        }
    }

    fun loadLibrary(section: String) {
        librarySection = section
        libraryItems = emptyList()
        libraryError = null
        libraryBusy = true
        val target = address.trim()
        scope.launch {
            try {
                val items = withContext(Dispatchers.IO) { SonosLibrary.browse(target, if (section == "Favorites") "FV:2" else "Q:0") }
                if (address.trim() == target && librarySection == section) libraryItems = items
            } catch (error: Exception) {
                if (librarySection == section) libraryError = error.message ?: "Could not load $section."
            } finally {
                if (librarySection == section) libraryBusy = false
            }
        }
    }

    var selectedRoomName by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(connected, address) {
        selectedRoomName = null
        if (connected) {
            val target = address.trim()
            val found = withContext(Dispatchers.IO) {
                runCatching { SonosTopology.rooms(target).firstOrNull { it.address == target }?.name }.getOrNull()
            }
            if (address.trim() == target) selectedRoomName = found
        }
    }
    val speakerName = speakers.firstOrNull { it.address == address.trim() }?.name ?: selectedRoomName ?: "Sonos speaker"
    val isPlaying = if (streaming) phonePlaybackState == PlaybackState.STATE_PLAYING else speakerPlayback.state == "PLAYING"
    val title = if (streaming) mediaTitle?.takeIf { it.isNotBlank() } else speakerPlayback.title.ifBlank { null }
    val artist = if (streaming) mediaArtist else speakerPlayback.artist.ifBlank { null }

    val volumeSliderState = rememberSliderState(trackRange = 0f..100f)
    LaunchedEffect(volume, adjustingVolume) {
        if (!adjustingVolume) volumeSliderState.value = volume ?: 0f
    }

    Scaffold(containerColor = MaterialTheme.colorScheme.surface) { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
                val compactHeader = maxWidth < 300.dp && LocalDensity.current.fontScale > 1.1f
                val roomChip: @Composable () -> Unit = {
                    AssistChip(
                        modifier = Modifier.widthIn(max = if (compactHeader) maxWidth else 160.dp),
                        onClick = { showConnectionOptions = true },
                        label = { Text(if (connected) speakerName else "Find speaker", maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        leadingIcon = { Icon(Icons.Rounded.Speaker, contentDescription = null, modifier = Modifier.size(18.dp)) },
                        trailingIcon = { Icon(Icons.Rounded.ExpandMore, contentDescription = null, modifier = Modifier.size(18.dp)) },
                    )
                }
                if (compactHeader) {
                    Column {
                        Text("Now playing", style = MaterialTheme.typography.titleLarge)
                        roomChip()
                    }
                } else {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text("Now playing", style = MaterialTheme.typography.titleLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(if (connected) "Connected" else "Not connected", style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Spacer(Modifier.width(8.dp))
                        roomChip()
                    }
                }
            }

            AnimatedVisibility(visible = status.isNotBlank() && !status.startsWith("Connected")) {
                Text(status.replace('_', ' '), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }

            NowPlayingHero(
                title = title ?: if (streaming) "Phone audio" else if (connected) "Nothing playing" else "Connect a speaker",
                artist = artist,
                source = if (streaming) mediaAppName ?: "Phone audio" else if (connected) {
                    when (speakerPlayback.state) {
                        "PLAYING" -> "Playing"
                        "PAUSED_PLAYBACK" -> "Paused"
                        "STOPPED" -> "Stopped"
                        "TRANSITIONING" -> "Connecting…"
                        else -> "Speaker playback"
                    }
                } else "Choose a speaker to get started",
                artwork = if (streaming) mediaArtwork ?: loadedMediaArtwork else speakerArtwork,
                isPlaying = isPlaying,
                controlsEnabled = connected && !busy,
                onPrevious = { if (streaming) controlPhone("Previous") else send("Previous") },
                onTogglePlayback = {
                    val action = if (isPlaying) "Pause" else "Play"
                    if (streaming) controlPhone(action) else send(action)
                },
                onNext = { if (streaming) controlPhone("Next") else send("Next") },
            )

            AnimatedVisibility(visible = streaming && !mediaAccess) {
                TextButton(onClick = { context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }) {
                    Text("Enable phone playback controls")
                }
            }
            AnimatedVisibility(visible = streaming && mediaError != null) {
                Text(mediaError.orEmpty(), color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
            }

            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = MaterialTheme.shapes.extraLarge,
                color = MaterialTheme.colorScheme.surfaceContainerLow,
            ) {
                Column(Modifier.padding(horizontal = 18.dp, vertical = 12.dp)) {
                    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.AutoMirrored.Rounded.VolumeUp, contentDescription = null, modifier = Modifier.size(20.dp), tint = MaterialTheme.colorScheme.primary)
                        Spacer(Modifier.width(10.dp))
                        Text("Speaker volume", style = MaterialTheme.typography.titleSmall, modifier = Modifier.weight(1f))
                        Text(volume?.let { "${it.toInt()}%" } ?: "—", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Slider(
                        state = volumeSliderState,
                        onValueChange = { value ->
                            adjustingVolume = true
                            volumeSliderState.value = value
                            volume = value
                        },
                        onValueChangeFinished = {
                            val selectedAddress = address.trim()
                            val target = volume?.toInt() ?: 0
                            adjustingVolume = false
                            pendingVolumeChanges++
                            scope.launch {
                                try {
                                    withContext(Dispatchers.IO) {
                                        volumeMutex.withLock { SonosTransport.setGroupVolume(selectedAddress, target) }
                                    }
                                } catch (error: Exception) {
                                    status = error.message ?: "Could not adjust speaker volume."
                                } finally {
                                    pendingVolumeChanges--
                                }
                            }
                        },
                        modifier = Modifier.semantics { contentDescription = "Speaker volume" },
                        enabled = connected && volume != null,
                    )
                }
            }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                FilledTonalButton(onClick = { loadLibrary("Favorites") }, enabled = connected,
                    modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 10.dp)) {
                    Icon(Icons.Rounded.FavoriteBorder, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Favorites", maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                FilledTonalButton(onClick = { loadLibrary("Queue") }, enabled = connected,
                    modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 10.dp)) {
                    Icon(Icons.AutoMirrored.Rounded.QueueMusic, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Queue", maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }

            ElevatedCard(modifier = Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.extraLarge) {
                Column(Modifier.fillMaxWidth().animateContentSize().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Rounded.GraphicEq, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                        Text("Phone audio", style = MaterialTheme.typography.titleMedium)
                    }
                    Text(streamStatus, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (streaming) {
                        OutlinedButton(onClick = { context.stopService(Intent(context, PhoneAudioService::class.java)) }, modifier = Modifier.fillMaxWidth()) { Text("Stop phone audio") }
                    } else {
                        Button(onClick = {
                            if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                                projectionLauncher.launch(context.getSystemService(MediaProjectionManager::class.java).createScreenCaptureIntent())
                            } else {
                                audioPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                            }
                        }, enabled = connected && !busy, modifier = Modifier.fillMaxWidth()) { Text("Start phone audio") }
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
        }
    }

    if (librarySection != null) {
        val section = librarySection.orEmpty()
        AlertDialog(
            onDismissRequest = { if (!libraryBusy) librarySection = null },
            title = { Text(section) },
            text = {
                Column(Modifier.fillMaxWidth().heightIn(max = 440.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (libraryBusy) LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                    if (libraryError != null) Text(libraryError.orEmpty(), color = MaterialTheme.colorScheme.error)
                    if (!libraryBusy && libraryError == null && libraryItems.isEmpty()) Text("No items found.")
                    libraryItems.forEachIndexed { index, item ->
                        val canPlay = section == "Queue" || item.uri.isNotBlank()
                        TextButton(onClick = {
                            val target = address.trim()
                            libraryBusy = true
                            libraryError = null
                            context.stopService(Intent(context, PhoneAudioService::class.java))
                            scope.launch {
                                try {
                                    withTimeout(3000) { PhoneAudioService.active.first { !it } }
                                    withContext(Dispatchers.IO) {
                                        if (section == "Queue") SonosLibrary.playQueue(target, index + 1)
                                        else SonosLibrary.playFavorite(target, item)
                                    }
                                    librarySection = null
                                } catch (error: Exception) {
                                    libraryError = if (PhoneAudioService.active.value) "Could not stop phone audio. Try again." else error.message ?: "Could not play this item."
                                } finally {
                                    libraryBusy = false
                                }
                            }
                        }, enabled = !libraryBusy && canPlay, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.fillMaxWidth()) {
                                Text(item.title, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                if (item.artist.isNotBlank()) Text(item.artist, style = MaterialTheme.typography.bodySmall)
                                else if (!canPlay) Text("Unavailable for direct playback", style = MaterialTheme.typography.bodySmall)
                            }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { librarySection = null }, enabled = !libraryBusy) { Text("Done") } }
        )
    }

    if (showRooms) {
        val coordinator = rooms.firstOrNull { it.address == address.trim() }?.coordinator
        AlertDialog(
            onDismissRequest = { showRooms = false },
            title = { Text("Rooms") },
            text = {
                Column(Modifier.fillMaxWidth().heightIn(max = 440.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (roomsLoading) LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                    if (roomsError != null) Text(roomsError.orEmpty(), color = MaterialTheme.colorScheme.error)
                    if (!roomsLoading && rooms.size == 1) Text("Only one room was found.", style = MaterialTheme.typography.bodyMedium)
                    rooms.forEach { room ->
                        val inGroup = coordinator != null && room.coordinator == coordinator
                        val isCoordinator = room.id == coordinator
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                            Text(room.name, modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                            Switch(checked = inGroup, modifier = Modifier.semantics { contentDescription = "Group ${room.name}" }, enabled = !roomsLoading && coordinator != null && !isCoordinator,
                                onCheckedChange = { join ->
                                    val targetCoordinator = coordinator ?: return@Switch
                                    roomsLoading = true
                                    scope.launch {
                                        try {
                                            withContext(Dispatchers.IO) {
                                                if (join) SonosTransport.invoke(room.address, "SetAVTransportURI", "x-rincon:$targetCoordinator")
                                                else SonosTransport.invoke(room.address, "BecomeCoordinatorOfStandaloneGroup")
                                            }
                                            rooms = withContext(Dispatchers.IO) { SonosTopology.rooms(address.trim()) }
                                            roomsError = null
                                        } catch (error: Exception) {
                                            roomsError = error.message ?: "Could not update rooms."
                                        } finally {
                                            roomsLoading = false
                                        }
                                    }
                                })
                        }
                    }
                    TextButton(onClick = { loadRooms() }, enabled = !roomsLoading) { Text("Refresh rooms") }
                }
            },
            confirmButton = { TextButton(onClick = { showRooms = false }) { Text("Done") } }
        )
    }

    if (showConnectionOptions) {
        AlertDialog(
            onDismissRequest = { showConnectionOptions = false },
            title = { Text("Speakers") },
            text = {
                Column(Modifier.fillMaxWidth().heightIn(max = 440.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(if (connected) "$speakerName · Connected" else discoveryStatus, style = MaterialTheme.typography.bodyMedium)
                    speakers.forEach { speaker ->
                        OutlinedButton(onClick = {
                            context.stopService(Intent(context, SonosVolumeService::class.java))
                            address = speaker.address
                            connected = false
                            autoConnectAllowed = true
                            preferences.edit().putBoolean("auto_connect", true).apply()
                            showConnectionOptions = false
                            send("GetTransportInfo")
                        }, enabled = !busy, modifier = Modifier.fillMaxWidth()) { Text(speaker.name) }
                    }
                    TextButton(onClick = { discover() }, enabled = !scanning) { Text(if (scanning) "Searching…" else "Search again") }
                    TextButton(onClick = { showManualAddress = !showManualAddress }) { Text(if (showManualAddress) "Hide IP address" else "Connect by IP address") }
                    if (showManualAddress) {
                        OutlinedTextField(value = address, onValueChange = {
                            context.stopService(Intent(context, SonosVolumeService::class.java))
                            address = it
                            connected = false
                        }, enabled = !busy, modifier = Modifier.fillMaxWidth(), label = { Text("Speaker IP address") },
                            placeholder = { Text("192.168.1.100") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true)
                        Button(onClick = {
                            autoConnectAllowed = true
                            preferences.edit().putBoolean("auto_connect", true).apply()
                            showConnectionOptions = false
                            send("GetTransportInfo")
                        }, enabled = !busy && address.isNotBlank(), modifier = Modifier.fillMaxWidth()) { Text("Connect") }
                    }
                    if (connected) {
                        TextButton(onClick = { showConnectionOptions = false; showRooms = true; loadRooms() }) { Text("Manage rooms") }
                        TextButton(onClick = {
                            context.stopService(Intent(context, SonosVolumeService::class.java))
                            context.stopService(Intent(context, PhoneAudioService::class.java))
                            connected = false
                            autoConnectAllowed = false
                            preferences.edit().putBoolean("auto_connect", false).apply()
                            status = "Disconnected"
                            showConnectionOptions = false
                        }) { Text("Disconnect") }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { showConnectionOptions = false }) { Text("Done") } }
        )
    }
}

private data class DiscoveredSpeaker(val name: String, val address: String)

private object SonosDiscovery {
    fun discover(context: Context): List<DiscoveredSpeaker> {
        val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val lock = wifi.createMulticastLock("sonos-discovery")
        val addresses = linkedSetOf<String>()
        try {
            lock.acquire()
            DatagramSocket().use { socket ->
                socket.soTimeout = 500
                val message = ("M-SEARCH * HTTP/1.1\r\n" +
                    "HOST: 239.255.255.250:1900\r\n" +
                    "MAN: \"ssdp:discover\"\r\n" +
                    "MX: 2\r\n" +
                    "ST: urn:schemas-upnp-org:device:ZonePlayer:1\r\n\r\n").toByteArray(Charsets.US_ASCII)
                socket.send(DatagramPacket(message, message.size, InetAddress.getByName("239.255.255.250"), 1900))
                val deadline = System.currentTimeMillis() + 3000
                while (System.currentTimeMillis() < deadline) {
                    val packet = DatagramPacket(ByteArray(8192), 8192)
                    try {
                        socket.receive(packet)
                        val ip = packet.address
                        if (ip is Inet4Address && (ip.isSiteLocalAddress || ip.isLinkLocalAddress)) {
                            addresses.add(ip.hostAddress ?: continue)
                        }
                    } catch (_: SocketTimeoutException) {
                        // Continue listening until the discovery window closes.
                    }
                }
            }
        } finally {
            if (lock.isHeld) lock.release()
        }
        return addresses.mapNotNull { address ->
            try {
                val connection = URL("http://$address:1400/xml/device_description.xml").openConnection() as HttpURLConnection
                try {
                    connection.connectTimeout = 1500
                    connection.readTimeout = 1500
                    val fields = connection.inputStream.use { readXmlFields(it, setOf("manufacturer", "roomName")) }
                    val manufacturer = fields["manufacturer"].orEmpty()
                    if (!manufacturer.contains("sonos", ignoreCase = true)) return@mapNotNull null
                    val room = fields["roomName"]
                    val name = room?.takeIf { it.isNotBlank() } ?: "Sonos speaker ($address)"
                    DiscoveredSpeaker(name, address)
                } finally {
                    connection.disconnect()
                }
            } catch (_: Exception) {
                null
            }
        }.sortedBy { it.name.lowercase() }
    }
}

private class SonosCommandException(message: String) : Exception(message)

internal object SonosTransport {
    fun getGroupVolume(address: String): Int = groupVolume(address, null)

    fun adjustGroupVolume(address: String, adjustment: Int): Int = groupVolume(address, adjustment)

    fun setGroupVolume(address: String, volume: Int) {
        groupVolume(address, null, volume.coerceIn(0, 100))
    }

    private fun groupVolume(address: String, adjustment: Int?, desired: Int? = null): Int {
        val ip = InetAddress.getByName(address)
        require(ip is Inet4Address && (ip.isSiteLocalAddress || ip.isLinkLocalAddress)) { "Enter a local IPv4 address." }
        val service = "urn:schemas-upnp-org:service:GroupRenderingControl:1"
        val action = when {
            desired != null -> "SetGroupVolume"
            adjustment != null -> "SetRelativeGroupVolume"
            else -> "GetGroupVolume"
        }
        val arguments = when {
            desired != null -> "<InstanceID>0</InstanceID><DesiredVolume>$desired</DesiredVolume>"
            adjustment != null -> "<InstanceID>0</InstanceID><Adjustment>$adjustment</Adjustment>"
            else -> "<InstanceID>0</InstanceID>"
        }
        val body = """<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:$action xmlns:u="$service">$arguments</u:$action></s:Body></s:Envelope>"""
        val connection = URL("http://${ip.hostAddress}:1400/MediaRenderer/GroupRenderingControl/Control").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 3000
            connection.readTimeout = 3000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "text/xml; charset=utf-8")
            connection.setRequestProperty("SOAPACTION", "\"$service#$action\"")
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            check(connection.responseCode in 200..299) { "Could not adjust speaker volume (${connection.responseCode})." }
            if (desired != null) return desired
            val resultField = if (adjustment == null) "CurrentVolume" else "NewVolume"
            val fields = connection.inputStream.use { readXmlFields(it, setOf(resultField)) }
            return fields[resultField]?.toIntOrNull() ?: error("Speaker did not return its volume.")
        } finally {
            connection.disconnect()
        }
    }

    fun invoke(address: String, action: String, streamUrl: String? = null): String {
        require(address.matches(Regex("[0-9.]+"))) { "Enter a valid IPv4 address." }
        val ip = InetAddress.getByName(address)
        require(ip is Inet4Address && (ip.isSiteLocalAddress || ip.isLinkLocalAddress)) { "Enter a local IPv4 address." }
        val service = "urn:schemas-upnp-org:service:AVTransport:1"
        val args = when (action) {
            "Play" -> "<InstanceID>0</InstanceID><Speed>1</Speed>"
            "SetAVTransportURI" -> "<InstanceID>0</InstanceID><CurrentURI>${streamUrl ?: error("Missing stream URL")}</CurrentURI><CurrentURIMetaData></CurrentURIMetaData>"
            else -> "<InstanceID>0</InstanceID>"
        }
        val body = """<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:$action xmlns:u="$service">$args</u:$action></s:Body></s:Envelope>"""
        val connection = URL("http://${ip.hostAddress}:1400/MediaRenderer/AVTransport/Control").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 3000
            connection.readTimeout = 3000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "text/xml; charset=utf-8")
            connection.setRequestProperty("SOAPACTION", "\"$service#$action\"")
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val responseCode = connection.responseCode
            if (responseCode !in 200..299) {
                val fields = connection.errorStream?.use { stream ->
                    runCatching { readXmlFields(stream, setOf("errorCode")) }.getOrDefault(emptyMap())
                }.orEmpty()
                val message = if (fields["errorCode"] == "701") {
                    "The speaker cannot $action this source right now. Start an available source and try again."
                } else {
                    "The speaker could not complete $action (HTTP $responseCode${fields["errorCode"]?.let { ", Sonos $it" } ?: ""})."
                }
                throw SonosCommandException(message)
            }
            val responseField = when (action) {
                "GetTransportInfo" -> "CurrentTransportState"
                "GetPositionInfo" -> "TrackMetaData"
                else -> return ""
            }
            val fields = connection.inputStream.use { readXmlFields(it, setOf(responseField)) }
            return fields[responseField].orEmpty()
        } finally {
            connection.disconnect()
        }
    }
}

internal fun readXmlFields(input: InputStream, names: Set<String>): Map<String, String> {
    val parser = Xml.newPullParser()
    parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
    parser.setInput(input, null)
    val fields = mutableMapOf<String, String>()
    var event = parser.eventType
    while (event != XmlPullParser.END_DOCUMENT) {
        if (event == XmlPullParser.DOCDECL) {
            throw IllegalArgumentException("Unsupported XML document declaration.")
        }
        if (event == XmlPullParser.START_TAG && parser.name in names) {
            val name = parser.name
            fields.putIfAbsent(name, parser.nextText())
        }
        event = parser.nextToken()
    }
    return fields
}
