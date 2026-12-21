# Features

The macOS and Android apps are separate native clients; the features below are not interchangeable. See the [capability matrix](CAPABILITY_MATRIX.md) for testing scope.

## Android preview

- Discover speakers on local Wi-Fi or connect by IP; view Now Playing, artwork and transport controls, and adjust group volume.
- Group rooms and browse playable Sonos Favorites and the queue; availability depends on speaker and music service.
- With Android audio and screen-sharing consent, capture permitted phone playback and stream it over local HTTP. The phone remains the source; some apps prohibit capture. Phone media volume is lowered while streaming and the app attempts to restore it afterward.
- Optional notification access enables controls for a phone media session. Android chooses which media session receives background media and volume-key events.

## macOS

## Mac audio streaming

- Captures global Mac system audio or selected running apps using macOS Core Audio Process Taps (`CATapDescription`). No BlackHole or third-party kernel/HAL audio driver is required.
- Streams uncompressed 48 kHz stereo PCM WAV (selectable 16-bit or 24-bit) over a local HTTP server (`LocalAudioHTTPServer`) to the active Sonos group coordinator via `SetAVTransportURI`.
- Sends 20 ms silence keepalive packets while paused so Sonos speakers keep the HTTP stream connected without dropping playback.
- Optionally mutes Mac built-in speakers via `.mutedWhenTapped` while streaming, restoring Mac output on stop or quit.
- Includes an automatic reconnect watchdog (`autoReconnectStream`) that re-establishes playback if the speaker drops the stream.
- Reads live song/video titles and album or video artwork from Music, Spotify, VLC, MediaRemote, and browsers/PWAs (Chrome, Brave, Arc, Edge, Safari), including YouTube and YouTube Music.

## Menu bar panel

- Opens in a non-activating `NSPanel` anchored directly beneath the menu bar icon (`preferredEdge: .minY`) so clicking it from any Desktop Space or full-screen app opens immediately without switching Spaces.
- Displays room selector, Mac audio stream toggle and level meter, Now Playing artwork and transport controls, Control Center style group and per-speaker volume sliders, and inline Rooms, Sound & EQ, and Sleep Timer drawers.
- Right-clicking the menu bar icon opens quick actions for Full Controller, Stream Mac Audio, and Quit.

## Desktop controller window

- **Now Playing**: Large artwork hero, live Mac audio level bar, scrubbable progress bar, transport controls, and group volume slider.
- **Queue**: Search filter, artwork thumbnails, double-click play, drag-to-reorder (`ReorderTracksInQueue`), single-track removal, queue clear, and Save as Sonos Playlist.
- **Browse & Files**: Browse Sonos Favorites (`FV:2`), Sonos Playlists (`SQ:`), Radio (`R:0/0`), and local Music Libraries (`A:`), play or save custom internet radio URLs (`x-rincon-mp3radio://`), and drag-and-drop or import local MP3, FLAC, WAV, M4A, AAC, AIFF, or OGG files over HTTP `Range` streaming.
- **Mac Audio**: Switch between All Mac Audio and Specific Apps capture, choose 16-bit vs 24-bit WAV, toggle Mac mute and watchdog, and enable Launch at Login (`SMAppService.mainApp`).
- **Rooms & Scenes**: Group and ungroup rooms, Group All / Ungroup All, switch Line-In and Home Theater TV inputs, add speakers by IP or subnet scan, and save 1-click room + volume + soundbar presets (`SonosScene`).
- **Sound & EQ**: Bass (-10 to +10), Treble (-10 to +10), Stereo Balance (`LF`/`RF` channels), Loudness, Trueplay tuning toggle, Smooth Fade (`RampToVolume`), Line-In gain, Night Sound, Speech Enhancement, TV Audio Delay, TV Autoplay, Sub enable/gain, and Surround levels/mode.
- **Alarms & Timer**: Sleep timer presets and custom minute stepper, plus full Sonos alarm creation, editing, toggling, and deletion (`AlarmClock`).
- **Device & Diagnostics**: Room rename, status LED toggle, touch control lock, hardware/firmware metadata inspector, active IPv4 interface list, and live UPnP/GENA/Stream log.
