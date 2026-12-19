# Web & iPhone Deployment Guide (Free Tier)

Planned free-tier architecture for letting iPhone (Safari) and browser users access JakiFlix without Apple sideloading or a paid developer account.

---

## 1. Why Split Hosting?
- Browsers cannot execute a local Go binary (`server.exe` / `libgo_backend.so`).
- Browsers block cross-origin HLS streams that require custom `Referer` / `Origin` headers (CORS).
- Hosting the static frontend separately from the Go backend lets the UI load instantly while the free-tier backend wakes up.

---

## 2. Recommended \$0/mo Stack

| Layer | Service | Role |
| :--- | :--- | :--- |
| **Go Backend API + HLS Proxy** | **Render** or **Koyeb** (Free tier) | Serves catalog, scrapers, subtitles, and fallback CORS proxy |
| **Keep-Alive Ping** | GitHub Actions (`supabase-keepalive.yml`) | Pings `/health` periodically so free container stays warm |
| **Flutter Web Frontend (PWA)** | **GitHub Pages** or **Cloudflare Pages** | Instant static hosting; iPhone Safari **Add to Home Screen** |
| **Watch Party Sync** | Existing **Supabase Realtime** | Cross-platform sync between iPhone Web, Android, Windows, macOS, Linux |

---

## 3. Do You Need a Dockerfile for the Go Backend?
**No — it is optional.**
- Because Go compiles to a single standalone binary, **Render** and **Koyeb** can build directly with their native Go runtime (`go build -o server ./cmd/server` and start `./server`).
- A `Dockerfile` is only useful if you want to pin the exact Go version, include `ca-certificates`, and move cleanly between hosts without changing dashboard settings.

---

## 4. Planned Implementation Notes
1. **Backend CORS Proxy**: Add a lightweight `/api/v1/proxy` route used **only** as a fallback when direct browser HLS playback fails CORS or requires custom headers (keeps free-tier bandwidth usage low).
2. **Flutter Web Conditional Imports**: Keep 100% of native Android/Windows/Linux/macOS code untouched using `kIsWeb` and conditional imports:
   - HTML5 `<video>` (native HLS on iPhone Safari + `hls.js` on Chrome/Edge/Firefox) instead of `media_kit`.
   - Web stubs for `window_manager`, `dlna_dart`, `DownloadService`, `AppUpdateService`, and LAN `P2PMeshService`.
   - Configurable API base URL via `--dart-define=API_BASE_URL=https://your-backend.onrender.com`.
3. **iPhone PWA Install**: Open the hosted URL in Safari -> **Share -> Add to Home Screen** for fullscreen app-like launch with no 7-day re-signing expiry.
