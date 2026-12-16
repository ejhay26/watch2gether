# JakiFlix Frontend (Flutter)

Multiplatform Flutter client for **JakiFlix**, powered by `media_kit` (`libmpv`), `provider`, `dio`, `window_manager`, and a bundled Go companion backend.

## Platforms Supported

- **Android** (Universal APK with `libgo_backend.so`, PiP, in-app APK updater, offline storage)
- **Windows** (`x64` setup `.exe`, portable standalone `.exe`, and `.msi` with bundled `server.exe`)
- **Linux** (`x86_64` `.AppImage` and `amd64` `.deb` with bundled `server`)
- **macOS** (Universal `.dmg`)

## Run & Test

```bash
flutter pub get
flutter analyze lib test
flutter test
```
