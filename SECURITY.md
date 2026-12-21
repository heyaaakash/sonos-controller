# Security Policy

Both apps can stream device audio over unencrypted local HTTP. The Android phone-audio endpoint is not authenticated, so another device on the local network may be able to connect to the stream. Use a trusted network and stop streaming when finished.

Do not post local network maps, real speaker UUIDs, diagnostic dumps containing private URLs, or unpatched exploit details in a public issue.

If GitHub private vulnerability reporting is enabled on this repository, use **Security → Report a vulnerability**. Otherwise, open a minimal issue asking for a private contact address and wait for a maintainer reply before sharing details.

For normal bugs (discovery issues, UPnP SOAP error codes, UI glitches, or audio tap errors), open an issue with the bug report template and redact any personal IP addresses or filenames.
