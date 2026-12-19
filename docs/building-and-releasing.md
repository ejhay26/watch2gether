# Building & Releasing

---

## 1. Prerequisites
- **Go** `1.22+`
- **Flutter** `3.44.2` (stable)
- **Android**: JDK 17 + Android SDK/NDK (for `libgo_backend.so` CGO build)
- **Linux**: `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libmpv-dev mpv libpulse-dev`
- **Windows**: Visual Studio Build Tools (C++ desktop workload), Inno Setup 6 (optional, for setup `.exe`)
- **macOS**: Xcode + CocoaPods

---

## 2. Local Development

```bash
# Run Go backend
cd backend
go run ./cmd/server

# Run Flutter frontend
cd ../frontend
flutter pub get
flutter run -d windows   # or linux, macos, <android-device-id>
```

### Tests & Static Checks

```bash
# Backend
cd backend
go test ./internal/engine/catalog/... ./internal/engine/video/... ./internal/engine/anime/... ./internal/api/...

# Frontend
cd ../frontend
dart analyze lib test --no-fatal-warnings
flutter test
```

### Low-Disk Verification (No Build Caches)
On machines with limited `C:` space, syntax-check without writing build caches:

```powershell
gofmt -e backend/internal/engine/video/dailymotion_provider.go
dart format --output=none frontend/lib/services/download_service.dart
```

---

## 3. GitHub Actions CI Pipeline (`.github/workflows/release.yml`)

Triggered on pushing a version tag (`v*`) or manual `workflow_dispatch`:

1. **Build Android Universal APK** (`ubuntu-latest`):
   - Cross-compiles Go backend via Android NDK Clang into `libgo_backend.so` (`arm64-v8a`).
   - Signs APK using repository Secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`).
   - Produces `watch2gether-android-universal.apk`.
2. **Build Windows Desktop** (`windows-latest`):
   - Builds Flutter Windows release + bundled `server.exe`.
   - Packages portable `.exe`, Inno Setup `.exe`, and `.msi`.
3. **Build Linux Desktop** (`ubuntu-22.04`):
   - Builds Flutter Linux release + bundled `server` binary.
   - Packages `watch2gether-linux-x86_64.AppImage` and `watch2gether-linux-amd64.deb`.
4. **Build macOS Universal DMG** (`macos-latest`):
   - Builds universal macOS app bundle + Go sidecar into `watch2gether-macos-universal.dmg`.
5. **Publish GitHub Release**:
   - Reads matching `## vX.Y.Z` section from `CHANGELOG.md`.
   - Cleans stale versioned duplicate asset filenames.
   - Publishes exact 7 clean `watch2gether-*` assets.

---

## 4. Re-Updating Assets on Existing Release
To hotfix the latest release without bumping the version number:

```bash
git commit -m "v1.1.65: Hotfix description"
git tag -fa v1.1.65 -m "JakiFlix v1.1.65"
git push origin main
git push origin +refs/tags/v1.1.65
```

CI rebuilds all 4 platforms and overwrites the 7 assets on the existing `v1.1.65` release.

---

## 5. Android Signing Secrets
Permanent Android signing uses four GitHub Actions Secrets:
- `ANDROID_KEYSTORE_BASE64`: Base64-encoded PKCS12/JKS keystore
- `ANDROID_KEYSTORE_PASSWORD`: Keystore password
- `ANDROID_KEY_ALIAS`: Key alias
- `ANDROID_KEY_PASSWORD`: Key password

Never commit keystore files (`newkey`, `*.jks`, `*.keystore`) to Git.
