# JakiFlix Architecture

JakiFlix pairs a **Flutter** UI client (`media_kit` / `libmpv`) with an embedded **Go (Fiber)** companion backend running locally on `:8080`. No user account or central database is required for browsing, streaming, offline playback, or Watch Parties.

---

## 1. High-Level Diagram

```text
+-------------------------------------------------------------------------+
|                   FLUTTER CLIENT (JAKIFLIX UI + PLAYER)                 |
|  - Dark Magenta (#5E0042) theme (Solid / Frosted / Liquid Glass)        |
|  - Home, Explore (Genre/Year/Sort), History/Downloads, Settings         |
|  - Video Core: media_kit / libmpv (locked audio tracks, subs, EQ/boost) |
|  - Dynamic AmbientVideoBackdrop (live frame 3-zone radial gradients)    |
|  - Offline Manager: Range MP4 + HLS packager + loopback HTTP server     |
|  - In-App Updater: GitHub Releases CDN streamer + OS installer handoff  |
+----------------------+-------------------------------+------------------+
                       | HTTP/REST (:8080)             | Encrypted Sync
                       v                               v
+----------------------------------------+  +-----------------------------+
|       EMBEDDED GO COMPANION ENGINE     |  |    WATCH PARTY SYNC LAYER   |
|  - Windows: server.exe sidecar         |  |  - AES-256 payload cipher   |
|  - Linux/macOS: server sidecar         |  |  - Accountless 6-char codes |
|  - Android: libgo_backend.so (CGO)     |  |  - Supabase Realtime cloud  |
|  - Multi-provider video/anime/AI drama |  |  - Local LAN WebSocket mesh |
|  - TMDB metadata + episode_groups      |  |  - Server ID + time sync    |
|  - Subtitle search & SRT->VTT proxy    |  +-----------------------------+
|  - Hot-reload sources.json config      |
+----------------------------------------+
```

---

## 2. Backend (`backend/`)

### Entrypoints
- `cmd/server/main.go`: Standalone Fiber HTTP/WebSocket server. Runs in **zero-cloud standalone mode** whenever `DATABASE_URL` is unset or unreachable.
- `cmd/mobile/`: CGO `c-shared` library compiled as `libgo_backend.so` (`arm64-v8a`) and loaded automatically inside Android `MainActivity`.
- `cmd/keepalive/`: Scheduled maintenance utility invoked by `.github/workflows/supabase-keepalive.yml`.

### Core Packages
- `internal/api/`: REST handlers (`/api/v1/catalog`, `/api/v1/discover`, `/api/v1/search`, `/api/v1/servers`, `/api/v1/sources`, `/api/v1/subtitles`, `/api/v1/app/version`, `/api/v1/sources/update`), security headers, input sanitizer, and rate limiter (`120 req/min`).
- `internal/engine/catalog/`: TMDB integration for movies, TV shows, cast portraits, age ratings, release dates, recommendations, and virtual multi-season splitting via TMDB `episode_groups`.
- `internal/engine/video/`: Multi-provider stream resolvers (`Castle`, `MovieBox`, `VixSrc`, `FlixHQ`, `DahmerMovies`, `Archive`, `Dailymotion` AI Dramas), HLS master playlist variant expansion (`ExpandHLSQualityVariants`), and stream reachability verification.
- `internal/engine/anime/`: HiAnime card/detail scraper with movie vs TV detection (`MOVIE` badge) and season-aware matching (`PickBestMatch`).
- `internal/scraper/manager.go`: Orchestrates provider ordering (Anime -> HiAnime first, Asian/PH -> MovieBox first, AI Dramas -> Dailymotion first), duration verification, title disambiguation, and subtitle enrichment.
- `internal/room/`: WebSocket room hub for companion-hosted fallback Watch Parties.

---

## 3. Frontend (`frontend/lib/`)

### State & Services (`lib/services/`)
- `api_service.dart`: Dio HTTP client targeting `127.0.0.1:8080` by default (with Android loopback auto-detection).
- `settings_service.dart`: Persisted preferences (`SharedPreferences` + optional remote sync): theme mode, surface style, liquid glass tuning, subtitle styling, seek duration, auto-hide timer, audio boost/EQ/surround, `ambientMode`, `preferOfflineDownloads`, `showIntimateContent`.
- `download_service.dart`: Persistent offline queue (`DownloadTask`), direct MP4 `Range` resume, pure-Dart HLS segment + separate audio packager, per-server lookup (`findCompletedForServer`), and `LocalOfflineMediaServer` (`127.0.0.1`).
- `playback_service.dart`: Manages floating mini-player state and Android PiP lifecycle without forcing fullscreen when exiting PiP from browsing mode.
- `room_service.dart`: Unified facade switching between `OnlineRoomService` (Supabase Realtime) and `P2PMeshService` (LAN WebSocket server on native platforms).
- `app_update_service.dart`: GitHub Releases checker, changelog sanitizer, binary streamer with magic-byte checks, and native installer launcher.
- `detached_player_service.dart`: Launches a separate OS always-on-top mini video window on desktop.
- `audio_fx_service.dart` & `volume_control_service.dart`: Android hardware AudioFX (Equalizer, BassBoost, Virtualizer, LoudnessEnhancer) and hardware volume key HUD takeover.

### Native Bridges
- **Android** (`frontend/android/app/src/main/kotlin/com/watch2gether/watch2gether/MainActivity.kt`):
  - `watch2gether/pip`: Auto-PiP, `RemoteAction` play/pause, `setSourceRectHint`.
  - `watch2gether/updater`: `getDownloadDir`, `getOfflineDownloadsDir`, `canRequestPackageInstalls`, `openUnknownSourcesSettings`, `installApk` (with explicit `grantUriPermission`).
  - `watch2gether/volume`: Hardware volume key interception and normalized `STREAM_MUSIC` control.
  - `watch2gether/audio_fx`: Native Android DSP effects bound to audio session.
- **Desktop**: `window_manager` for fullscreen/window controls, `Process.start` for bundled Go sidecar and detached player window, `explorer.exe`/`open`/`xdg-open` for opening offline download folders.

---

## 4. Watch Party Protocol

1. **Identity**: Zero-login local identity (`peerId` + display name) stored locally via `LocalStoreService`.
2. **Encryption**: Payloads are encrypted client-side with AES-256 keyed by the 6-character room code (`room_crypto_service.dart`).
3. **Sync Scope**: Syncs playback position, play/pause state, seek timestamps, chat messages, and exact selected `serverId` / `serverName` (`CHANGE_MEDIA` / `ROOM_STATE`) so every member watches the same stream.
4. **Drift Correction**: Micro-adjusts playback clock drift within `150ms` when `autoSyncParty` is enabled.
