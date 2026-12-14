# Privacy

SonosController has no analytics SDK, telemetry endpoint, crash uploader, or cloud account server.

## Network connections

- **Local Wi-Fi (`192.168.x.x` / LAN)**: SSDP discovery (`239.255.255.250:1900`), Bonjour (`_sonos._tcp`), UPnP SOAP & device XML on TCP port 1400, GENA `NOTIFY` event callbacks to the Mac, and local HTTP WAV/file streaming from the Mac to your Sonos speakers.
- **Public internet (optional, while Mac audio streaming is active)**: When you stream a YouTube or YouTube Music browser tab, SonosController queries `https://www.youtube.com/oembed` and `https://i.ytimg.com` to fetch the video title, channel name, and thumbnail image. Album art URLs embedded in Spotify or Sonos `DIDL-Lite` metadata are fetched directly from their respective CDN URLs.

## Local storage

- `UserDefaults` stores last-seen speaker IPs (`sonos.savedSpeakerIPs`), saved room scenes (`sonos.savedScenes`), and custom radio stations (`sonos.customRadioStations`).
- Captured system audio and album artwork stay strictly in memory and are never written to disk.

## Removing local data

Quit `SonosController.app`, move it to Trash, and clear stored defaults if desired:

```sh
defaults delete com.aakashrohilla.SonosController
```
