# Tomo Architecture & Technical Specification

**Tomo** is a local-first, cross-platform streaming and synchronized Watch Party application pairing a **Flutter (`media_kit` / `libmpv`)** UI with an embedded **Go (Fiber)** companion backend across Android, Windows, Linux, and macOS.

---

## 1. System Overview

```text
+-----------------------------------------------------------------------+
|                    FLUTTER CLIENT (TOMO UI + PLAYER)                  |
|  - Dark Magenta (#5E0042) 60-30-10 palette & progressive blur header  |
|  - Single-pass virtual-landscape fullscreen & mini-player morph       |
|  - Video Core: media_kit / libmpv (buffered seekbar + custom subs)    |
|  - Offline Downloader: MP4 Range resume & pure-Dart HLS packager      |
|  - In-App Updater: HTTP redirect streamer + native platform installer |
+--------------------+----------------------------------+---------------+
                     | HTTP/REST (:8080)                | Watch Party Sync
                     v                                  v
+--------------------------------------+  +-----------------------------+
|     BUNDLED GO COMPANION ENGINE      |  |    ENCRYPTED SYNC LAYER     |
|  - Desktop sidecar / Android .so     |  |  - AES-256 payload cipher   |
|  - Multi-provider stream resolver    |  |  - Accountless 6-char codes |
|  - HLS master quality splitter       |  |  - Supabase Realtime relay  |
|  - Subtitle search & SRT->VTT proxy  |  |  - Direct LAN P2P mesh      |
|  - Hot-reload remote sources.json    |  +-----------------------------+
+--------------------------------------+
```

---

## 2. Subsystems

### A. Embedded Go Companion Engine (`backend/`)
- Runs cleanly on `:8080` as a background sidecar process on Windows/Linux desktop (`server.exe` / `server`), compiled as `libgo_backend.so` on Android (`cmd/mobile`), or standalone (`cmd/server`).
- **Stream Resolution & Quality Tiers (`internal/engine/video/`)**:
  - Queries configured video/anime providers and hot-reloads endpoints via `/api/v1/sources/update` (`sources.json`).
  - Parses master `#EXT-X-STREAM-INF` playlists (`ExpandHLSQualityVariants`) to expose concrete `1080p`, `720p`, `480p`, `360p`, and adaptive `Auto` tracks.
- **Subtitle Proxy (`internal/api/media_handler.go`)**:
  - Searches external subtitles, fetches compressed `.gz` / `.srt` upstream tracks, and normalizes them into CORS-enabled `WEBVTT` streams.

### B. Encrypted Accountless Watch Party Sync
- Zero login requirement: local profile identity (`peerId` + display name) stored locally via `LocalStoreService`.
- Supports **Online Relay** (Supabase Realtime Broadcast + PostgreSQL keep-alive workflow) and **LAN P2P Mesh** (UDP/TCP local network discovery and Persistent Circles), with AES-256 encryption keyed by the room code.

### C. Player & Platform Integrations (`frontend/lib/`)
- **Player Morph Engine (`ui/player/player_screen.dart` & `ui/components/floating_mini_player.dart`)**:
  - Locks Android/iOS OS orientation to portrait and renders fullscreen via a single continuous GPU `Rect` + rotation (`0 -> pi/2`) transform, preventing double screen-rotation flashes.
  - Shares exact geometry (`FloatingMiniPlayer.computeTargetRects`) so minimizing, tapping the bar, or tapping Expand animates continuously along the player bounds.
- **Native Bridges (`MainActivity.kt`)**:
  - `watch2gether/pip`: Android Picture-in-Picture with play/pause `RemoteAction` and `setSourceRectHint` coordinates.
  - `watch2gether/updater`: Android `canRequestPackageInstalls`, `FileProvider` APK installer handoff, and offline download directory resolution.

### D. Offline Media Manager (`services/download_service.dart`)
- Persistent download queue (`DownloadTask`) backed by `SharedPreferences`.
- Direct MP4 files support HTTP `Range` resumption; HLS streams resolve master playlist quality against Data Saver presets and download segments concurrently into self-contained local `.m3u8` directories alongside offline `.srt`/`.vtt` subtitles.
