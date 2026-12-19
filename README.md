# JakiFlix

Cross-platform, local-first streaming and synchronized **Watch Party** app built with **Flutter** (`media_kit` / `libmpv`) and an embedded **Go (Fiber)** companion engine.

Runs natively on **Android**, **Windows**, **Linux**, and **macOS** with zero accounts required to watch or sync.

---

## Documentation

| Guide | What it covers |
| :--- | :--- |
| [Architecture](docs/architecture.md) | System diagram, Flutter + Go boundaries, encrypted sync, native bridges |
| [Features](docs/features.md) | UI surface modes, player controls, audio DSP, ambient mode, Watch Party, AI dramas |
| [Sources & Providers](docs/sources-and-providers.md) | Movie, TV, Asian, Anime, AI Drama, and Subtitle providers + `sources.json` hot-reload |
| [Offline Downloads & Updates](docs/offline-and-updates.md) | Storage paths per OS, loopback HLS server, per-server awareness, in-app updater |
| [Building & Releasing](docs/building-and-releasing.md) | Local dev setup, zero-cache checks, CI pipeline, permanent Android signing |
| [Web & iPhone Deployment](docs/web-deployment.md) | Free hosting plan for Flutter Web + Render/Koyeb Go backend + Safari PWA |

---

## Quick Overview

- **Dark Magenta (`#5E0042`) Design System**: 60-30-10 dark/light theme with Solid, Frosted, and experimental Liquid Glass surfaces, progressive top blur headers, and Apple-style grouped settings.
- **Bundled Go Companion Backend**: Ships right beside desktop and Android builds (`server` / `server.exe` / `libgo_backend.so`), aggregating movies, TV series, Asian dramas, multi-season anime, AI-generated micro-dramas, HLS quality tiers, and external subtitles.
- **Accountless Watch Parties**:
  - **Online Cloud Groups**: Worldwide 6-character room codes encrypted with AES-256 over Supabase Realtime.
  - **Local Groups (LAN)**: Direct local Wi-Fi sync across phones and laptops.
- **Video Player**: `media_kit` / `libmpv` with seamless quality switching, locked audio track persistence across seeks, dynamic live-frame Ambient Mode, `1.5x` zoom pan lock, Android Auto-PiP preserving last state, desktop always-on-top detached window, and DLNA Smart TV casting.
- **Offline Downloads**: Single movies, episodes, and batch season queues with HTTP `Range` resume, HLS segment + separate audio packaging, built-in loopback HLS playback server (`127.0.0.1`), and per-server Offline/Online switching.
- **In-App Updater**: Checks GitHub Releases, streams native installers with live progress and magic-byte validation, and upgrades cleanly across Android, Windows, Linux, and macOS.

---

## Quick Start

```bash
# 1. Run Go companion backend standalone (desktop release builds start it automatically)
cd backend
go run ./cmd/server

# 2. Run Flutter client
cd ../frontend
flutter pub get
flutter run -d windows   # or linux, macos, <android-device-id>
```

---

## Downloads

Grab the latest installers from [GitHub Releases](https://github.com/ejhay26/watch2gether/releases/latest):

- **Android**: `watch2gether-android-universal.apk`
- **Windows**: `watch2gether-windows-x64-setup.exe`, `watch2gether-windows-x64.msi`, `watch2gether-windows-x64-portable.exe`
- **Linux**: `watch2gether-linux-x86_64.AppImage`, `watch2gether-linux-amd64.deb`
- **macOS**: `watch2gether-macos-universal.dmg`

See [CHANGELOG.md](CHANGELOG.md) for version-by-version release notes.

---

## Repository Layout

```text
watchtogether/
├── .github/workflows/
│   ├── release.yml              # 4-platform CI build & GitHub Release publisher
│   └── supabase-keepalive.yml   # Scheduled keep-alive & auto-restore workflow
├── backend/                     # Go (Fiber) companion server & Android c-shared library
│   ├── cmd/server/              # Standalone HTTP/WebSocket server entrypoint
│   ├── cmd/mobile/              # c-shared Android JNI/FFI entrypoint (libgo_backend.so)
│   └── internal/                # API handlers, catalog, video/anime/sub scrapers, room hub
├── frontend/                    # Flutter client (Android, Windows, Linux, macOS)
│   ├── android/                 # Kotlin MainActivity (PiP, FileProvider updater, AudioFX, volume)
│   ├── lib/                     # Models, services, UI screens, player, glass components
│   └── test/                    # Unit and widget tests
├── docs/                        # Detailed technical and deployment guides
├── sources.json                 # Live hot-reloadable provider endpoint config
├── CHANGELOG.md
└── README.md
```

---

## License

See [LICENSE](LICENSE).
