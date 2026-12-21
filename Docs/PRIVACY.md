# Privacy

This document describes the current macOS app and Android preview. Both control speakers on the local network and can stream device audio. The project does not include an analytics SDK, telemetry endpoint, crash uploader or account server of its own.

## Network and audio

- **Both apps:** discover or connect to speakers on the local network and send control requests. Audio streaming serves captured audio over **unencrypted local HTTP**. The Android stream endpoint does not authenticate clients; other devices on the same network may be able to access the stream. Use a trusted network and stop streaming when finished. Speaker metadata and artwork may point to external services, which may receive a request for artwork.
- **macOS:** local connections include SSDP, Bonjour, UPnP and GENA. When streaming a YouTube or YouTube Music browser tab, the app can request its title and thumbnail from YouTube oEmbed and thumbnail services. Album artwork URLs from Spotify or Sonos metadata may also be fetched directly.
- **Android:** playback capture requires the user's audio permission and system screen-sharing consent. The app uses Android playback capture for eligible media audio; source apps may block it. The phone remains the streaming source. When the speaker connects, the app lowers phone media volume and attempts to restore the previous level when the stream ends.

## Permissions and local data

- **Android notification access:** optional for controlling another phone media session. Android grants a notification listener broad access to notifications, not just media notifications. The app uses active media sessions to display and control playback. You can revoke access in Android settings.
- **Android local storage:** app-private preferences include auto-connect state and, temporarily, the previous phone media volume for restoration. Clearing app data or uninstalling removes these preferences.
- **macOS local storage:** `UserDefaults` stores last-seen speaker IPs, saved room scenes and custom radio URLs. Captured audio and artwork are held in memory by the app.

## Removing data

On Android, stop streaming, revoke notification access if granted, and clear app storage or uninstall the app. On macOS, quit the app, move it to Trash, and remove its stored defaults if desired:

```sh
defaults delete com.aakashrohilla.SonosController
```
