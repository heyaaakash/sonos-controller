# Contributing

Issues and pull requests are welcome. Open an issue first before proposing a large UI overhaul, new audio codec pipeline, or changes to UPnP discovery. Include the app version, macOS version, Mac architecture, Sonos speaker model, and what you tested live versus in unit tests.

Run `./scripts/verify.sh` locally before opening a pull request. Run `./scripts/screenshots.sh` whenever UI layout or styling changes. Both the unit test suite (`SonosKitTests`) and `ScreenshotRenderer` use isolated state and fictional sample data (`192.0.2.x`); keep all test fixtures isolated from real household IPs, speaker UUIDs, and `UserDefaults`.

Keep SOAP requests off the main actor when possible, avoid slider jitter by keeping `isAdjustingVolume` guards intact, and update [Docs/CAPABILITY_MATRIX.md](Docs/CAPABILITY_MATRIX.md) whenever hardware compatibility changes. Remove real speaker IPs, MAC addresses, UUIDs, and private audio filenames from logs or screenshots before posting.
