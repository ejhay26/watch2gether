# JakiFlix

A cross-platform, local-first streaming and synchronized **Watch Party** app built with **Flutter** (`media_kit` / `libmpv`) and a bundled **Go (Fiber)** companion engine.

---

## Core Features

- **Dark Magenta (`#5E0042`) Frosted Interface**: 60-30-10 OLED dark obsidian-plum surface palette with progressive multi-band top blur headers, frosted navigation bar, and clean high-contrast typography across Android, Windows, Linux, and macOS.
- **Bundled Go Companion Engine**: Multi-provider media aggregation (movies, TV series, anime), HLS master playlist variant extraction (`Auto`, `1080p`, `720p`, `480p`, `360p`), and external subtitle search/VTT proxy bundled right alongside the desktop and Android binaries (`server` / `server.exe` / `libgo_backend.so`).
- **Hot-Reload `sources.json` Config**: One-tap in-app mirror refresh pulls updated provider endpoints live from GitHub (`sources.json`) without reinstalling the app.
- **Accountless Encrypted Watch Parties**:
  - **Worldwide Online Sync**: Passwordless rooms secured with 6-character codes and end-to-end AES encryption over Supabase Realtime + Go WebSocket room hub.
  - **LAN P2P Mesh**: Direct local Wi-Fi synchronization with Persistent Circles for instant device pairing across laptop and mobile.
- **Smooth Player Ergonomics**:
  - Single-pass continuous virtual-landscape fullscreen and minimize/expand morphs from top player and bottom mini-player.
  - Buffered seekbar indicator, Data Saver default quality presets, adjustable gesture seek durations, custom subtitle typography, Android Auto-PiP with play/pause actions, desktop always-on-top window detach, and DLNA Smart TV casting.
- **Offline Single & Season Batch Downloads**: Save MP4 streams with HTTP `Range` resume or package multi-segment HLS playlists (`.m3u8` + `.ts`) locally for offline playback (individual titles or entire seasons).
- **In-App Updater**: Checks GitHub Releases (with Go backend fallback), downloads native installers directly with live progress and SHA/magic checks, and launches installation inside the app.

---

## Project Structure

```text
watchtogether/
├── .github/workflows/
│   ├── release.yml              # Multiplatform release pipeline (Android, Windows, Linux, macOS)
│   └── supabase-keepalive.yml   # Scheduled keep-alive & auto-restore workflow for Supabase
├── backend/                     # Go (Fiber) companion server & shared mobile library
│   ├── cmd/server/              # Standalone desktop/server entrypoint
│   ├── cmd/mobile/              # c-shared Android JNI/FFI build entrypoint
│   └── internal/                # API handlers, video/anime/subtitle scrapers, catalog, room hub
├── frontend/                    # Flutter client (Android, Windows, Linux, macOS)
│   ├── android/                 # Kotlin MainActivity (PiP, APK FileProvider install, signing config)
│   ├── lib/                     # Screens, frosted components, media player, offline downloader, sync
│   └── test/                    # Unit & widget test suite
├── docs/
│   └── architecture.md          # Detailed system architecture & protocol overview
├── sources.json                 # Live hot-reloadable provider endpoint configuration
└── README.md
```

---

## Getting Started

### Prerequisites

- **Go** `1.22+`
- **Flutter** `3.44+` (with desktop/Android toolchains for target platforms)
- **libmpv** development libraries on Linux (`libmpv-dev`, `mpv`)

### Local Development

1. **Start Go companion backend** (optional on desktop release builds where `server`/`server.exe` starts automatically):
   ```bash
   cd backend
   go run ./cmd/server
   ```
2. **Run Flutter client**:
   ```bash
   cd frontend
   flutter pub get
   flutter run -d windows   # or linux, macos, <android-device-id>
   ```

### Running Tests

```bash
# Backend tests
cd backend
go test ./internal/engine/catalog/... ./internal/api/... ./internal/engine/video/...

# Frontend static analysis & tests
cd ../frontend
dart analyze lib test --no-fatal-warnings
flutter test
```

### Android CI Release Signing (In-Place Updates)

To make GitHub Actions APKs update existing Android installs cleanly across runners without signature mismatches, add your Base64-encoded keystore to repository Secrets:

- `ANDROID_KEYSTORE_BASE64` (required for permanent key identity)
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

When secrets are absent, `.github/workflows/release.yml` persists a cached CI release keystore via `actions/cache` across workflow runs.
