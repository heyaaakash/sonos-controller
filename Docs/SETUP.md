# Setup and Troubleshooting

## First launch

1. Ensure your Mac and Sonos speaker(s) are connected to the same Wi-Fi subnet without AP/client isolation.
2. Open `SonosController.app` and click the speaker icon in the menu bar.
3. Grant **Local Network** access when macOS prompts so SSDP multicast and port 1400 SOAP requests can reach your speakers.
4. Click **Stream** when ready to send Mac audio to Sonos, and allow **System Audio Recording** when macOS prompts.
5. If streaming from Music, Spotify, VLC, or a browser/PWA (such as YouTube Music in Brave or Chrome), allow the **Automation** prompt so SonosController can display live titles and artwork.

## Speaker discovery troubleshooting

SonosController uses four discovery paths in parallel:

1. SSDP multicast (`239.255.255.250:1900`) bound explicitly to each active non-loopback IPv4 interface.
2. Bonjour mDNS browsing for `_sonos._tcp.local.`.
3. Saved speaker IPs cached from prior sessions.
4. Direct IP entry or `/24` TCP port 1400 subnet scanning (`Scan Wi-Fi`).

If speakers do not appear automatically:

- Open **System Settings → Privacy & Security → Local Network** and confirm **SonosController** is enabled.
- Disable VPN split-tunneling blocks or client isolation on your Wi-Fi router if multicast/port 1400 traffic is filtered.
- Find your speaker IP in the official Sonos mobile app (**Settings → System → About My System**) and enter it in **Rooms & Scenes → Add Speaker** or click **Scan Wi-Fi**.

## Browser metadata notes

- For Brave, Chrome, Edge, Arc, and Safari, SonosController scans active tabs across all open windows, including Chromium PWAs such as YouTube Music (`com.brave.Browser.app.*` / `com.google.Chrome.app.*`).
- No "Allow JavaScript from Apple Events" toggle is needed; SonosController reads only the active tab URL and title, then resolves YouTube titles and thumbnails via YouTube oEmbed.
- Check **Device & Diagnostics** for `[Metadata]` log lines if an AppleScript permission (`-1743`) was previously denied. You can reset Automation permissions under **System Settings → Privacy & Security → Automation**.

## Gatekeeper notice on downloaded builds

Release ZIPs are ad-hoc signed and not notarized with an Apple Developer ID certificate. If macOS says the app cannot be opened because the developer cannot be verified, Control-click `SonosController.app` in Applications, choose **Open**, or allow it under **System Settings → Privacy & Security**.
