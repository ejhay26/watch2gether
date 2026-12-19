# Sources & Providers

JakiFlix aggregates metadata, streams, and subtitles from multiple providers inside the Go companion engine (`backend/internal/`). Provider endpoints can also be hot-reloaded at runtime using [sources.json](../sources.json).

---

## 1. Metadata & Multi-Season Anime
- **TMDB Catalog** (`internal/engine/catalog/engine.go`): Provides trending/popular feeds, search, rich cast & crew credits, age ratings, release dates, production studios, countries, and spoken languages.
- **Multi-Season Anime Splitting**: TMDB sometimes lumps multi-season anime (e.g., *Solo Leveling*, *Jujutsu Kaisen*, *Frieren*) into `number_of_seasons = 1`. JakiFlix inspects TMDB `episode_groups` (preferring `type == 6` Seasons) and synthesizes virtual seasons with episode IDs encoding both canonical and grouped coordinates (`-s{origS}-e{origE}-gs{groupS}-ge{groupE}`).
  - TMDB-based providers read `-s{origS}-e{origE}`.
  - HiAnime fallback reads `-gs{groupS}-ge{groupE}` and searches season-specific listings when `groupS > 1`.

---

## 2. Video & Anime Providers
Routing order is selected per title in `internal/scraper/manager.go`:

| Category | Primary Priority | Key Providers |
| :--- | :--- | :--- |
| Global Movies & TV | TMDB ID + year + duration match | Castle HD, VixSrc HD, MovieBox HD, FlixHQ, DahmerMovies, Archive |
| Asian & Philippine Titles | Asian providers first | MovieBox HD, Castle HD, FlixHQ |
| Anime | HiAnime first (movie badge aware) | HiAnime (`[SUB]` / `[DUB]`), Castle HD fallback |
| AI Drama Series | Dailymotion public API | `DailymotionShortProvider` (`dm-<videoId>`) |

### Duration & Title Disambiguation
- **Subtitle & Article Normalization**: Handles `The Obsession` vs `Obsession (2026)`, stripped punctuation, and exact year matching so homonyms do not cross-match.
- **Runtime Verification**: Auto mode checks HLS stream runtime against TMDB metadata duration to avoid substituting wrong films or sequels.
- **HiAnime Movie Detection**: Parses card `MOVIE` badges inside `<div class="fd-infor">` and detail `<span class="item">MOVIE</span>` so anime movies stay typed as `movie` with no fake season list.

---

## 3. AI Drama Series (`DailymotionShortProvider`)
- Queries Dailymotion's unauthenticated public API with AI-drama-specific keywords (`AI drama reborn full`, `AI drama superhero full`, `AI drama billionaire full`, `Short AI Drama`, `AI drama werewolf full`, `AI drama family full`, `Full AI Drama`, `AI micro drama`).
- Filters out news, tech, sports, gaming, music, school, webcam, political, and course-spam entries.
- Requires explicit `AI` / `A.I.` indicator in title or description and deduplicates repeated uploads by normalized title key.
- Strips HTML tags (`<br />`), hashtags (`#shortdrama`), and emoji symbols from titles and descriptions.
- **HTTP 500 Fallback**: When Dailymotion returns HTTP 5xx or 404 on a specific video's player metadata endpoint, `GetStream` retries with an embedder URL + Chrome `User-Agent`, then automatically searches for an alternate upload of the same title and resolves the first playable `.m3u8`.

---

## 4. Subtitles
- Embedded tracks inside HLS/MP4 streams.
- Provider-supplied `.vtt` / `.srt` tracks.
- External online subtitle search (Stremio / Wyzie) proxied through the Go backend and normalized to CORS-safe `WEBVTT`.
- Local `.srt` / `.vtt` file picker upload.

---

## 5. Hot-Reloading `sources.json`
Users can tap **Update Sources** in Settings (or let automatic interval checks run) to pull the latest `sources.json` from GitHub without reinstalling the app. The backend endpoint `/api/v1/sources/update` applies updated base URLs and priority lists in memory immediately.
