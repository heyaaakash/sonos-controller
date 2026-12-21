# Contributing

Issues and pull requests are welcome for both macOS and Android. Open an issue first before proposing a large UI overhaul, new audio codec pipeline, or changes to UPnP discovery. Include the app version, operating system version, Mac or phone model, Sonos speaker model, and what you tested live versus in automated tests.

For macOS changes, run `./scripts/verify.sh` locally before opening a pull request and `./scripts/screenshots.sh` whenever UI layout or styling changes. For Android changes, run the build, lint, and unit tests in [android/README.md](android/README.md), and document any emulator or live-device checks. The macOS unit tests and screenshot renderer use isolated state and fictional sample data (`192.0.2.x`); keep all test fixtures isolated from real household IPs, speaker UUIDs, and `UserDefaults`.

Keep SOAP requests off the main actor when possible, avoid slider jitter by keeping `isAdjustingVolume` guards intact, and update [Docs/CAPABILITY_MATRIX.md](Docs/CAPABILITY_MATRIX.md) whenever hardware compatibility changes. Remove real speaker IPs, MAC addresses, UUIDs, and private audio filenames from logs or screenshots before posting.
