# Offline Downloads & In-App Updates

---

## 1. Where Offline Downloads Are Stored

Every platform stores offline media in a predictable directory. The exact path is also displayed in **History -> Offline Downloads -> Saved Location** (with **Open Folder** on desktop and **Copy** on mobile).

| Platform | Path | Notes |
| :--- | :--- | :--- |
| **Windows** | `%USERPROFILE%\Downloads\Tomo\<task_id>\` | e.g. `C:\Users\<Name>\Downloads\Tomo\dl_tmdb-movie-...` |
| **macOS** | `~/Downloads/Tomo/<task_id>/` | No App Sandbox restriction |
| **Linux** | `~/Downloads/Tomo/<task_id>/` | Standard user Downloads folder |
| **Android** | `Android/data/com.watch2gether.watch2gether/files/Movies/TomoDownloads/<task_id>/` | App-scoped external storage; zero storage permission prompt needed |

---

## 2. How Offline Downloading Works
- **Direct MP4**: Streams with HTTP `Range` resume into `video.mp4.part` before atomic rename to `video.mp4`.
- **HLS Playlists (`.m3u8` or extensionless `/playlist/...`)**:
  - Sniffs both `Content-Type` (`mpegurl`) and the first chunk (`#EXTM3U`) so HLS playlists are never mistakenly saved as a tiny `11 KB` `video.mp4`.
  - Resolves master playlist variants against your chosen quality preset (`Best`, `1080p`, `720p`, `480p`, `360p`).
  - Downloads separate `#EXT-X-MEDIA:TYPE=AUDIO` renditions (`video.m3u8` + `audio.m3u8` + local master `index.m3u8`) when present.
  - Downloads segments concurrently (4 workers, 3 retries with backoff) alongside `#EXT-X-KEY` / `#EXT-X-MAP` assets and optional `.vtt` subtitles.
  - Validates downloaded size (`>= 64 KB`) and flags incomplete legacy files for one-tap retry.

---

## 3. Loopback Offline HLS Playback
Many HLS streams use AES-128 encryption (`#EXT-X-KEY:METHOD=AES-128,URI="key_0.bin"`). Opening a local Windows `index.m3u8` directly in `libmpv` causes FFmpeg to reject `crypto:` over `file:` paths.

`LocalOfflineMediaServer` (`frontend/lib/services/download_service.dart`) solves this cleanly:
- Lazily binds an ephemeral loopback socket on `http://127.0.0.1:<port>/offline/<token>/<file>`.
- Works 100% offline (zero internet traffic).
- Serves `.m3u8`, `.ts`, `.m4s`, `.mp4`, `.aac`, `.vtt`, and `key_*.bin` with accurate `Content-Type` and HTTP `Range` support.
- Rejects path traversal (`..`, `/`, `\`, null bytes) with HTTP `403`.
- Works identically inside the main player and the detached desktop mini-player window.

---

## 4. Per-Server Offline Awareness
- Each `DownloadTask` records both `serverId` and `serverName` (including the real server resolved under `Auto`).
- **Media Preview Modal**: The downloaded server pill displays an **Offline** badge. Selecting that pill (or `Auto` when offline auto-play is enabled) shows **Play Offline**; selecting a different online server shows **Play Online** and streams directly.
- **In-Player Servers Tab**: Always lists online servers alongside an **Offline Download** card at the top and an **Offline** chip on the matching server row. Switching Offline <-> Online preserves the current playback timestamp. If an online server fails while playing offline, offline playback keeps running without error loops.
- **Global Toggle**: Settings -> Playback -> **Auto-Play Offline Downloads** (on by default).

---

## 5. In-App Updater
`AppUpdateService` checks GitHub Releases (with Go backend fallback), strips download tables from release notes, streams the asset into a `.part` file with live progress/speed and magic-byte verification, and launches the OS installer:

- **Android**: Uses `FileProvider` + `REQUEST_INSTALL_PACKAGES` permission prompt (auto-resumes after returning from Settings) + explicit `grantUriPermission` for HyperOS/Android 14+ installers. Releases are signed with a permanent keystore stored in GitHub Actions Secrets so upgrades install cleanly in-place without uninstalling.
- **Windows**: Launches `watch2gether-windows-x64-setup.exe` with `/CLOSEAPPLICATIONS` (Inno Setup configured with `CloseApplications=force` and `RestartApplications=yes`). Falls back to `.msi` or portable `.exe`.
- **Linux**: If running from an `AppImage` (`$APPIMAGE`), replaces the binary atomically in place (`copy -> chmod +x -> rename`) and restarts; otherwise launches the downloaded AppImage.
- **macOS**: Downloads and mounts `watch2gether-macos-universal.dmg` via `open` for drag-and-drop install into Applications.
