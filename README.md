# Sona (`v1.2.0`)

An F1-automotive-inspired, lossless-capable Flutter music player built on `media_kit` (`libmpv`), `audio_service`, Riverpod, and SQLite — with **no login required**.

## Features

- **F1 Automotive Cockpit UI**: Asphalt tarmac & AMOLED dark modes, subtle carbon-weave surfaces, chamfered telemetry panels, segmented RPM progress bars, tabular lap-time readouts, and F1 constructor livery accents (Racing Red, Papaya, Petronas Teal, Oracle Blue, Racing Green, Telemetry Amber).
- **Multi-Source Playback (No Login)**:
  - **YouTube Music** (`WEB_REMIX` InnerTube song search + multi-client stream resolution)
  - **SoundCloud**
  - **Google Drive** (public links without login, optional OAuth for private folders)
  - **Local Audio & Video Audio** (`FLAC`, `WAV`, `ALAC`, `DSD` `.dsf`/`.dff`, `MP3`, `M4A`)
  - **Manual Source Switch**: Swap tracks between YouTube Music and SoundCloud on demand with no silent auto-fallback.
- **Audiophile DSP Engine**:
  - 10-, 15-, and 29-band ISO graphic equalizer (`mpv` `lavfi` peaking filters)
  - Custom user EQ presets + per-output-device auto-switching profiles
  - Real-time `dynaudnorm` loudness normalizer with `alimiter` anti-clipping safeguard
  - Gapless playback + 0–12s equal-power crossfade
- **Listening & Queue Controls**:
  - Fisher–Yates non-repeating shuffle, drag-to-reorder queue, **Play Next**, and automatic session restore on launch
  - Synced LRC & plain lyrics via **LRCLIB** with local SQLite offline caching and tap-to-seek
  - Sleep timer (15m / 30m / 45m / 60m / End of track) with 10-second gentle fade-out
  - Playback speed (`0.5x` – `2.0x`)
- **Library, Offline Downloads & Backup**:
  - Full playlist management (view, play/shuffle, rename, drag-to-reorder, remove, download all) + library filtering & search history
  - Concurrent offline downloads with adaptive quality & Wi-Fi-only upgrade guard
  - Full JSON `v2` backup/restore (playlists, favorites, EQ profiles & livery settings), plus Android Auto, CarPlay, and Home Screen Widget support.

## Development

```bash
flutter pub get
flutter test
flutter run
```
