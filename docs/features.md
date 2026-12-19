# Features Guide

Complete overview of user-facing features in JakiFlix.

---

## 1. Visual Design & Themes
- **60-30-10 Dark Magenta Palette** (`#5E0042`): Obsidian-plum dark mode and crisp light mode with circular top-right theme transition.
- **Surface Styles** (Settings -> Appearance):
  - **Solid**: Opaque surfaces and solid sticky headers for maximum clarity and lowest GPU usage.
  - **Frosted**: Translucent blurred cards, navigation bar, dialogs, sheets, player settings, and progressive blur headers.
  - **Liquid Glass (Experimental)**: Configurable blur, depth, dispersion, and magnification sliders.
- **Responsive Navigation**:
  - Bottom floating nav bar (Home, Explore, History, Settings).
  - Double-tapping Explore jumps straight into the search input.
  - Sticky filter pills, category expand chevrons (`>`), horizontal desktop arrows, and Back-to-Top button.

---

## 2. Discovery & Filtering
- **Home Screen**: Auto-cycling hero carousel with interactive progress dot indicator, Recently Watched shelf, infinite dynamic discovery categories (including Anime, Asian Dramas, Philippine films, Zombie & Survival, and AI Drama Series).
- **Explore Screen**:
  - Media filters: `All`, `Movies`, `TV Shows`, `Anime`, `Asian`, `AI Dramas`.
  - Advanced filters: Genre, Release Year (`2026` through `1990s`), and Sort (`Popular`, `Top Rated`, `Newest`).
  - Normalized title search handling punctuation (`t.i.t.l.e.`) and leading articles (`The Obsession` / `Obsession`).
- **Content Safety**: Mature/intimate titles (e.g., Vivamax) are hidden by default while keeping standard `18+` action/horror. Toggle anytime under Settings -> Content & Safety.
- **Film Preview Modal**: Cast portraits/characters, director, studio, countries, spoken languages, vote count, tagline, age rating, release year, episode search, per-server download badges, and rubbery overscroll dismiss physics.

---

## 3. Video Player
- **Playback Controls**: Center and bottom-left play/pause only (so screen taps cleanly toggle HUD without accidental pauses), double-tap seek with configurable step duration (`5s`-`30s`), buffered seekbar range, and auto-hide timer (`2.0s`, `3.5s`, `5.0s`, or `Never`).
- **Audio Language & Track Persistence**:
  - Defaults to the title's original language or English instead of unintended dubs.
  - Locking an audio track saves the track ID, language, and title and automatically re-applies it across seeks and track reloads while keeping the Player Settings Audio tab synchronized.
- **Subtitles**:
  - Embedded tracks, stream-bundled VTT/SRT tracks, external online search (Stremio/Wyzie), and local `.srt`/`.vtt` upload.
  - Full appearance customization (font size, text color, background opacity, bottom padding, delay offset) and `C` keyboard shortcut.
- **Zoom & Pan**: Pinch/wheel zoom with snap detents (`1.0x`, Fit, `1.5x`). Panning locks at `1.5x` so video stays centered unless zoomed past `1.6x` or below `1.4x`.
- **Dynamic Ambient Mode**: Dark-mode non-fullscreen glow that samples live playing frame colors into 3 wide radial gradients fading seamlessly into the background. Toggleable from the player pill or Settings -> Appearance / Playback Settings.
- **Volume Boost & Equalizer**:
  - Desktop unified `0%`-`250%` volume slider with `+/-3%` magnetic snap at `100%` and warning color above `100%`.
  - 10-band and 15-band EQ presets, Bass/Mid/Treble tone controls, and Surround Virtualization modes.
  - Android hardware volume key HUD takeover (iOS-style slim bar sliding off to the right).
- **Picture-in-Picture & Detached Window**:
  - **Android Auto-PiP**: Entering home while playing triggers PiP with play/pause actions. Exiting PiP preserves the exact previous state (fullscreen stays fullscreen; minimized browsing returns to the mini-player).
  - **Desktop Detach**: Spawns a separate always-on-top mini video window in its own OS process with seamless reattach.
- **DLNA Smart TV Casting**: Scans local Wi-Fi receivers and casts playback directly from the player.

---

## 4. Watch Party Groups
- **No Accounts Required**: Set any display name on first boot; join/host with a 6-character code.
- **Online Cloud Groups**: Sync across the internet (Android, Windows, Linux, macOS) via AES-256 encrypted Supabase Realtime messages.
- **Local Groups (LAN)**: Sync directly over local Wi-Fi without cloud relay.
- **Server & Timestamp Sync**: Changing a server or seeking propagates exact `serverId`, `serverName`, and timestamp to all synced members.
