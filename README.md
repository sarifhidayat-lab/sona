# Sona (`v1.2.0`)

An F1-automotive-inspired, lossless-capable Flutter music player built on `media_kit` (`libmpv`), `audio_service`, Riverpod, and SQLite — with **no login required**.

## Screenshots

### Android Automotive Headunit (`Sona_Auto` RHD Cockpit)

| Cockpit & Search | Now Playing |
| :---: | :---: |
| <img src="docs/screenshots/headunit.png" alt="Sona RHD Headunit Cockpit" width="420" /> | <img src="docs/screenshots/headunit_now_playing.png" alt="Sona Headunit Now Playing" width="420" /> |

### Phone UI

| Search | Library | Offline |
| :---: | :---: | :---: |
| <img src="docs/screenshots/phone.png" alt="Sona Search" width="220" /> | <img src="docs/screenshots/phone_library.png" alt="Sona Library" width="220" /> | <img src="docs/screenshots/phone_offline.png" alt="Sona Offline" width="220" /> |

| Setup & Telemetry | Equalizer & DSP | Livery & Cockpit Theme |
| :---: | :---: | :---: |
| <img src="docs/screenshots/phone_setup.png" alt="Sona Setup" width="220" /> | <img src="docs/screenshots/phone_equalizer.png" alt="Sona Equalizer" width="220" /> | <img src="docs/screenshots/phone_appearance.png" alt="Sona Livery" width="220" /> |

## Features

- **F1 Automotive Cockpit & Headunit UI**:
  - Asphalt tarmac & AMOLED dark modes, subtle carbon-weave surfaces, chamfered telemetry panels, segmented RPM progress bars, tabular lap-time readouts, and F1 constructor livery accents (Racing Red, Papaya, Petronas Teal, Oracle Blue, Racing Green, Telemetry Amber).
  - Responsive **Headunit Cockpit Deck** (`HeadunitLayout`) for wide/landscape car displays.
- **Multi-Source Playback (No Login Required)**:
  - **YouTube Music**: `WEB_REMIX` InnerTube song search, on-device BotGuard PO Token minting (`PoTokenGenerator`), multi-client InnerTube resolution (`ANDROID_VR` → `IOS` → `MWEB` → `youtube_explode_dart`), `Range: bytes=0-1` stream probing, and automatic Android WebView fallback.
  - **SoundCloud**: Search, stream, and download.
  - **Google Drive**: Public links without login, plus optional OAuth for private folders.
  - **Local Audio & Video Audio**: `FLAC`, `WAV`, `ALAC`, `DSD` (`.dsf`/`.dff`), `MP3`, `M4A`.
  - **Manual Source Switch**: Swap tracks between YouTube Music and SoundCloud on demand with no silent cross-source auto-fallback.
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
  - Full playlist management (create, view, play/shuffle, rename, drag-to-reorder, remove, download all) + library filtering & search history
  - Concurrent offline downloads saved to `Music/Sona/` (Android MediaStore) and `Documents/Sona/` (iOS Files), with parallel HTTP range workers, adaptive quality, Wi-Fi-only upgrade guard, and automatic Android WebView MSE fallback
  - Full JSON `v2` backup/restore (playlists, favorites, EQ profiles & livery settings)
  - **Car & Widget Integration**: Android Auto, Apple CarPlay, and native Home Screen Widgets (Android `AppWidgetProvider` + iOS `WidgetKit`)

## YouTube Extraction & PO Token Architecture

Sona runs **100% on-device** without external Invidious/Companion servers:

1. **Lazy BotGuard Pre-Warm**: On the first YouTube Music interaction (search, play, or download), Sona warms up a hidden `1x1` WebView (`PoTokenGenerator.kt` on Android / `PoTokenGenerator.swift` on iOS) to run Google's WAA (`Waa/Create` → BotGuard VM → `Waa/GenerateIT`) and cache the integrity minter for its TTL (~12h, `<10 ms` per-track minting).
2. **Two-Pass Anonymous-First Resolution**:
   - **Pass 1 (Anonymous)**: Sends `visitorData` + minted `poToken` (with `&pot=` on `MWEB`) without cookies, then verifies stream reachability with a fast `Range: bytes=0-1` probe.
   - **Pass 2 (Cookie Escalation)**: Only if Pass 1 fails (`403` / `LOGIN_REQUIRED` / age-restricted), invalidates the cached PO token once and retries with signed-in WebView cookies (if authenticated).
3. **Engine Mode & Automatic Fallback (Android)**:
   - **Settings → YouTube Playback Engine** lets you choose **Auto** (default), **Direct**, or **WebView**.
   - In **Auto** mode, playback uses native `media_kit` (full EQ, crossfade, lower battery) and downloads use fast parallel HTTP; if direct streaming fails initially or mid-stream (`403` / SABR-only), Sona seamlessly falls back to `YouTubeWebViewExtractor` (dual-iframe player + silent MSE audio recorder).

## Key Files

| Area | Files |
| :--- | :--- |
| **Native YT & PO Token (Android)** | `android/app/src/main/kotlin/com/local/sona/PoTokenGenerator.kt`, `YouTubeWebViewExtractor.kt`, `MainActivity.kt` |
| **Native YT & PO Token (iOS)** | `ios/Runner/PoTokenGenerator.swift`, `AppDelegate.swift` |
| **Providers & Resolver** | `lib/providers/youtube_music_provider.dart`, `soundcloud_provider.dart`, `google_drive_provider.dart`, `lib/services/track_resolver.dart` |
| **Audio, Downloads & Proxy** | `lib/services/app_audio_handler.dart`, `download_manager.dart`, `local_stream_proxy.dart`, `dsp_service.dart` |
| **Persistence & Backup** | `lib/services/database_service.dart`, `backup_service.dart`, `lib/models/yt_engine_mode.dart` |
| **UI & Headunit** | `lib/ui/screens/`, `lib/ui/widgets/headunit_layout.dart`, `headunit_cockpit_deck.dart` |

## Development

```bash
flutter pub get
flutter test
flutter run
```

### Android Emulator Note
If `adb install` reports insufficient space on an Android emulator, increase `disk.dataPartition.size` in `~/.android/avd/<AVD>.avd/config.ini` (e.g. `16G`) and cold-boot once with `-wipe-data`.
