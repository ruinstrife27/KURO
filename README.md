# KURO

KURO is an independent, minimalist Flutter audio player built around Material 3 and Liquid Glass surfaces — featuring dynamic ambient cover palettes, low-latency playback, smart radio queues, synced lyrics, and offline library management.

> **Educational & Personal Research Notice:** KURO is a non-commercial open-source software project developed strictly for educational and personal research into Flutter audio engines, adaptive glassmorphism UI, and client-side queue algorithms.

---

## Highlights

- **Midnight & Linen Liquid Glass UI:** Pure neutral dark and light themes with adaptive cover-art ambient washes, spring physics, and high-refresh-rate rendering.
- **Smart Queue & Radio Continuation:** Instant first-track playback with background queue curation, artist variety scoring, and persistent playback state.
- **Synced Lyrics & Equalizer:** Time-synced lyric tracking with depth-of-field focus, crossfade/gapless transitions, skip-silence, and multi-band audio equalization.
- **Offline Library & Portable Backups:** Adaptive offline caching with storage caps, lyrics/artwork bundling, and single-file JSON library backup & restore.
- **In-App Release Notifications:** Checks GitHub Releases once per day (or on demand in **Settings → Check for updates**) so sideloaded APK users can view release notes and install updates directly.

---

## Building from Source

### Prerequisites

- Flutter SDK (Dart `^3.10.4`)
- Android SDK / JDK 17+ (for Android builds)

### Run Locally

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

### Release APK & Optional Cloud Fallback

See [docs/RELEASE.md](docs/RELEASE.md) for signing key setup, Android resource shrinker checks, and optional `--dart-define-from-file=release_defines.json` build flags.

---

## Disclaimer

1. **Educational & Non-Commercial Purpose:** KURO is developed and shared free of charge solely for educational study and personal experimentation. There are no ads, telemetry sales, paid tiers, or commercial distributions.
2. **Non-Affiliation:** KURO is an independent project and is **not** affiliated with, endorsed by, sponsored by, or certified by Google LLC, YouTube, or any music label or rights holder. Any third-party trademarks referenced in code or settings belong to their respective owners.
3. **No Hosted Media Content:** This repository and application **do not** host, store, archive, or distribute any copyrighted audio files, music, or media streams. All external streams, artwork, and metadata remain the sole property of their respective copyright holders.
4. **No Warranty & User Responsibility:** This software is provided **"AS IS"**, without warranty of any kind. Accessing third-party services through unofficial client endpoints may conflict with those services' Terms of Service; users assume all responsibility and risk for ensuring their usage complies with applicable local laws and third-party terms.

---

## Copyright & Licence

Copyright © 2026 **rvn_lrc**

KURO is free software: you can redistribute it and/or modify it under the terms of the **GNU General Public License v3.0** (or, at your option, any later version) as published by the Free Software Foundation. Any modified or redistributed version based on KURO must be released under the same licence with its corresponding source code.

See [LICENSE](LICENSE) for the full licence text.
