<div align="center">

# AppleMusicChorus

**Automatically jump to the chorus in Apple Music, play only the highlights, and smoothly advance to the next track.**

A lightweight (~2.3 MB), zero-dependency native SwiftUI macOS menu bar app — Universal Binary for Apple Silicon & Intel.

**English** | [简体中文](README_CN.md)

[![macOS](https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Arch](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-blue)](https://github.com/xavier2883/AppleMusicChorus/releases)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%206.0-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Release](https://img.shields.io/github/v/release/xavier2883/AppleMusicChorus?color=pink)](https://github.com/xavier2883/AppleMusicChorus/releases)
[![CI](https://github.com/xavier2883/AppleMusicChorus/actions/workflows/ci.yml/badge.svg)](https://github.com/xavier2883/AppleMusicChorus/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

</div>

---

## Table of Contents

- [Features](#features)
- [System Requirements](#system-requirements)
- [Installation](#installation)
- [Quick Start](#quick-start)
- [Detailed Usage Guide](#detailed-usage-guide)
  - [1. Menu Bar Status & Interactive Timeline](#1-menu-bar-status--interactive-timeline)
  - [2. Quick Controls & Single-Track Chorus Loop](#2-quick-controls--single-track-chorus-loop)
  - [3. Tuning Chorus Rhythm (Lead-in / Tail-out)](#3-tuning-chorus-rhythm-lead-in--tail-out)
  - [4. Manual Editing, Re-detection & Cache Management](#4-manual-editing-re-detection--cache-management)
  - [5. Playlist Lookahead Prefetching](#5-playlist-lookahead-prefetching)
  - [6. One-Click Favorite & Custom Global Shortcuts](#6-one-click-favorite--custom-global-shortcuts)
  - [7. Syncing Chorus Bounds to iPhone](#7-syncing-chorus-bounds-to-iphone)
  - [8. Settings Reference](#8-settings-reference)
- [Architecture & Data Storage](#architecture--data-storage)
- [Privacy & Permissions](#privacy--permissions)
- [FAQ & Troubleshooting](#faq--troubleshooting)
- [Contributing & Changelog](#contributing--changelog)
- [License](#license)

---

## Features

- **Instant Chorus Jumping via 6-Tier Multi-Source Pipeline** (fully asynchronous background resolution, never blocks UI):
  1. **P0 — User Manual Marks**: Highest priority; permanently saved across app restarts and macOS updates.
  2. **P1 — Local Persistent Cache + Configurable Playlist Lookahead Prefetch**: Quietly prefetches the next `0–30` tracks (default `5`) in your active playlist while you listen, so switching tracks hits local cache in **0 ms**.
  3. **P1.5 — Built-in Lightweight Hot-Songs Seed (~19 KB)**: 353 verified popular Mandopop, Western, J-Pop, and K-Pop chorus intervals bundled directly inside the app (< 100 KB RAM), making even Track #1 jump instantaneously.
  4. **P2 — Netease Cloud Music Chorus API**: Official millisecond chorus timestamps with strict artist, title, Simplified/Traditional Chinese normalization, duration tolerance (≤ 4 s), and automatic Live / Remix / Cover / MV / Instrumental rejection.
  5. **P3 — LRCLIB Synced Lyrics Detector**: Keyless, cross-language repeated-block chorus detection with empty-timestamp vocal tail boundaries and smart Pre-Chorus + Chorus pause splitting.
  6. **P4 — Configurable Percentage Fallback**: Customizable start % (`25% / 32% / 40%`) and length (`30s / 40s / 50s`); automatically skips live radio streams and short tracks (`< 30 s`).
- **Customizable Lead-in & Tail-out Padding (`0–15 s`)**: Independently add extra seconds before and after the chorus to tune entry/exit rhythm — visualized as translucent wings on the timeline bar without mutating cached or manual chorus coordinates.
- **Smooth Volume Fade-Out / Fade-In**: Gently ramps Apple Music volume down before skipping and back up on chorus entry, with guaranteed volume restoration on pause, track switch, disable, or app termination.
- **Single-Track Chorus Loop (`repeat.1`)**: Loop your favorite chorus endlessly with one click.
- **One-Click Favorite (`❤️`) & Built-in Shortcut Recorder**: Add/remove the playing song in Apple Music **Favorite Songs** (supports macOS 14+ `favorited` and macOS 13 `loved`) via button or customizable global hotkey — works globally **without** requiring macOS Accessibility permission.
- **Live Bilingual UI (`EN` / `中`)**: Instant one-click Chinese / English switcher in the popover header (persisted across launches).
- **Sync to iPhone via Apple Music Library**: Write the active chorus start/finish bounds directly into the track's Apple Music Library metadata (syncs to iPhone via iCloud Music Library), or restore full playback in one click.
- **Native Launch at Login**: Powered by macOS 13+ `SMAppService`.

---

## System Requirements

| Item | Requirement |
| :--- | :--- |
| **OS** | macOS 13.0 (Ventura), 14 (Sonoma), 15 (Sequoia), or newer |
| **Architecture** | Apple Silicon (M1 / M2 / M3 / M4) & Intel (`arm64` + `x86_64` Universal Binary, no Rosetta 2 needed) |
| **Player** | Built-in macOS Apple Music (`Music.app`) |
| **iOS** | Not directly installable on iOS; use **More → Write to Library** on Mac to sync chorus bounds to iPhone Apple Music |

---

## Installation

### Option 1: Download Prebuilt Universal Binary (Recommended)

1. Open [**Releases**](https://github.com/xavier2883/AppleMusicChorus/releases) and download `AppleMusicChorus-x.y.z.dmg` (or `AppleMusicChorus-x.y.z-universal.zip`).
2. Open the `.dmg` and drag **AppleMusicChorus.app** into `/Applications`.
3. Launch **AppleMusicChorus** from `/Applications` (a music/waveform icon appears in the top macOS menu bar; no Dock icon).

> **First-launch Gatekeeper note (unsigned open-source app)**
> Because this open-source build is ad-hoc signed rather than notarized with a paid Apple Developer certificate, macOS may warn *"Apple cannot check it for malicious software"*.
> Either **Right-click → Open** in Finder, or run once in Terminal:
> ```bash
> xattr -cr /Applications/AppleMusicChorus.app
> open /Applications/AppleMusicChorus.app
> ```

4. **Grant Automation Permission**: On first run, macOS will ask to allow `AppleMusicChorus` to control **Music**. Click **OK** (or enable it later in **System Settings → Privacy & Security → Automation**).

### Option 2: Build from Source

Requires only Apple Command Line Tools (`xcode-select --install`) — full Xcode is **not** required.

```bash
git clone https://github.com/xavier2883/AppleMusicChorus.git
cd AppleMusicChorus

# Run unit tests (Swift Testing)
swift test --disable-xctest --enable-swift-testing

# Build Universal Binary (.app + .dmg) into dist/
chmod +x scripts/build_app.sh
./scripts/build_app.sh --universal --dmg

# Install and launch
cp -R dist/AppleMusicChorus.app /Applications/
open /Applications/AppleMusicChorus.app
```

> **Tip for developers rebuilding frequently**: Ad-hoc signing (`-`) changes the code signature on every build, which can re-prompt macOS Automation permission. Create a free local self-signed Code Signing certificate in **Keychain Access** (e.g. `AppleMusicChorus Local`) and build with:
> ```bash
> SIGN_IDENTITY="AppleMusicChorus Local" ./scripts/build_app.sh
> ```

---

## Quick Start

1. **Launch AppleMusicChorus** and grant **Automation → Music** permission when prompted.
2. **Play any playlist or album in Apple Music** — Chorus Cruise is enabled by default.
3. **Enjoy automatic highlight playback**:
   - The app jumps straight to the detected chorus with a smooth fade-in.
   - Near the end of the chorus, it gently fades out and advances to the next track.
   - Meanwhile, the next `5` songs in your playlist are prefetched quietly in the background for **0 ms** instant switching.

---

## Detailed Usage Guide

### 1. Menu Bar Status & Interactive Timeline

- **Dynamic Menu Bar Icon** (runs as an `LSUIElement` accessory with no Dock icon):
  - `waveform` — Chorus Cruise active & Apple Music is playing.
  - `music.quarternote.3` — Chorus Cruise active, paused or idle.
  - `music.note` — Chorus Cruise paused.
- **Popover Header**:
  - **`EN` / `中` pill**: Switch UI language between English and Simplified Chinese immediately without restarting.
  - **Master Toggle Switch**: Pause or resume Chorus Cruise anytime.
- **Interactive Chorus Timeline Bar**:
  - **Bright pink gradient**: Core detected or manually marked chorus window.
  - **Translucent pink wings**: Your configured **Lead-in** and **Tail-out** padding.
  - **Click anywhere on the bar**: Seek Apple Music directly to that position.
- **Source Badges**:
  - `Manual` (green) — User-defined timestamp (highest priority).
  - `Hot Seed` (teal) — Built-in 353-song verified hot-songs seed (0 ms).
  - `Netease` (red) — Official Netease Cloud Music chorus interval.
  - `LRCLIB` (blue) — Synced lyrics repeated-block climax detection.
  - `Est.` (orange) — Configurable percentage fallback estimate.
  - `Finding` (purple) — Asynchronous online lookup in progress.
  - `N/A` (gray) — Live radio (`duration = 0`) or short interlude (`< 30 s`), skipped automatically.

### 2. Quick Controls & Single-Track Chorus Loop

Directly below the Now Playing card:
- **Jump** (`⌃⌥J`): Immediately seek to the effective chorus start.
- **Start** (`⌃⌥[`): Capture the current playback position as the track's manual chorus start.
- **End** (`⌃⌥]`): Capture the current playback position as the track's manual chorus end.
- **Loop (`repeat.1`)**: Toggle single-track chorus loop — instead of skipping to the next track at chorus end, playback smoothly loops back to the chorus start.

### 3. Tuning Chorus Rhythm (Lead-in / Tail-out)

- Adjust **`Lead-in`** (`0–15 s`) and **`Tail-out`** (`0–15 s`) right in the main popover:
  - **Lead-in**: Start a few seconds before the chorus drops to include pre-chorus build-up.
  - **Tail-out**: Linger a few seconds after the chorus finishes before fading out.
- The effective playback range (`Play mm:ss – mm:ss`) updates immediately and is completely **non-destructive** — your underlying cached and manual chorus coordinates remain untouched.

### 4. Manual Editing, Re-detection & Cache Management

- **Edit**: Click **Edit** to open the inline time editor and enter precise start/end times. Supports `0:52`, `1:35.2`, `52.5`, `0:01:35`, and full-width colons (`：`).
- **Re-detect**: Click **Re-detect** to bypass the local cache and re-query Netease / LRCLIB online for the current song.
- **Clear Manual Mark**: Open **More → Clear manual mark for this track** to delete your manual override and fall back to automatic detection.
- **Cache Stats & Cleanup**: Expand **Settings, Prefetch & Shortcuts** to view `Cache: Manual X · Online Y · Seed Z`, and click **Clear Online** to purge cached remote results (your manual marks are preserved).

### 5. Playlist Lookahead Prefetching

- Expand **Settings, Prefetch & Shortcuts → `Auto-prefetch next tracks`** (`0` to disable, up to `30` tracks; default `5`).
- While the current track plays, the app reads upcoming tracks from your active Apple Music playlist (including wrapping around when Repeat All is on), skips already-cached songs, and resolves the rest quietly at low concurrency (`≤ 2`).
- Click **More → Prefetch next 20 playlist tracks now** to pre-warm a playlist on demand.

### 6. One-Click Favorite & Custom Global Shortcuts

- Click the **❤️** button next to the song title (or press your Favorite hotkey) to add or remove the playing song in Apple Music **Favorite Songs**:
  - Automatically adapts to macOS 14+ (`favorited`) and macOS 13 (`loved`).
  - If a streaming song is not yet in your Library, the app attempts to add it to your Library before favoriting it.
- Global shortcuts are registered via Carbon `RegisterEventHotKey` and work in any foreground app **without macOS Accessibility permission**.
- **Customizing shortcuts**:
  1. Expand **Settings, Prefetch & Shortcuts** and ensure **Enable global shortcuts** is on.
  2. Click any shortcut badge to start recording (`Press keys…`), then press a combination containing at least one modifier (`⌘` / `⌃` / `⌥` / `⇧`).
  3. Duplicate combinations across actions are automatically de-duplicated. Press `Esc` to cancel, click `×` to unbind an action, or click **Reset** to restore all defaults.

| Action | Default Shortcut |
| :--- | :---: |
| Toggle Chorus Cruise | `⌃⌥C` |
| Jump to Chorus Start | `⌃⌥J` |
| Favorite / Unfavorite Track | `⌃⌥L` |
| Mark Current Position as Start | `⌃⌥[` |
| Mark Current Position as End | `⌃⌥]` |

### 7. Syncing Chorus Bounds to iPhone

1. Make sure the current track has been added to your **Apple Music Library**.
2. Click **More → Write to Library (sync to iPhone)** to save the current effective start/end bounds into the track's Apple Music options.
3. Once iCloud Music Library syncs, Apple Music on your iPhone / iPad will play only that highlight range.
4. To undo anytime, click **More → Reset track to full playback** (`0:00 – duration`).

### 8. Settings Reference

| Setting | Range / Options | Default | Description |
| :--- | :--- | :---: | :--- |
| **Auto-prefetch next tracks** | `0` (Off) – `30` | `5` | Number of upcoming playlist tracks resolved in background |
| **Smooth fade-out / fade-in transitions** | On / Off | On | Gradually ramp volume on chorus entry and before skipping |
| **Launch at login** | On / Off | Off | Register as a native macOS login item (`SMAppService`) |
| **Enable global shortcuts** | On / Off | On | Toggle all Carbon global hotkeys and inline recorder |
| **Fallback start** | `25%` / `32%` / `40%` | `32%` | Start position ratio used only when P0–P3 all miss |
| **Fallback length** | `30s` / `40s` / `50s` | `40s` | Playback window length used only for P4 fallback estimates |
| **Clear Online** | Action button | — | Clears cached online hits/misses while preserving manual marks |

---

## Architecture & Data Storage

```text
Sources/
├── ChorusCore/                    # Pure Foundation Swift library (unit-tested, iOS-reusable)
│   ├── Models.swift               # TrackInfo, ChorusWindow, Padding, Settings, HotKeyBinding
│   ├── TextNormalizer.swift       # Hant→Hans normalization, cover/Live/Remix/MV filtering
│   ├── HotChorusSeed.swift        # ~19 KB bundled verified hot-songs seed loader
│   ├── NeteaseClient.swift        # Netease /cloudsearch + /song/chorus client
│   ├── LRCLIBClient.swift         # LRCLIB /api/get + /api/search client
│   ├── LRCLIBChorusDetector.swift # Synced LRC parser & repeated-block climax detector
│   ├── ChorusStore.swift          # Atomic JSON store, dual-key index, legacy DB migration
│   ├── ChorusResolver.swift       # 6-tier resolver + in-flight dedup + lookahead prefetch
│   ├── CruiseStateMachine.swift   # Streaming buffer retry, fade-out trigger, repeat-one guard
│   ├── PlaybackSnapshotStabilizer.swift # Anti-flicker jump/skip transition grace & debounce
│   └── Resources/
│       └── hot_chorus_seed.json   # 353 verified popular chorus intervals (~19 KB)
└── AppleMusicChorus/              # macOS SwiftUI MenuBarExtra application
    ├── AppleMusicChorusApp.swift  # Accessory app lifecycle & dynamic MenuBarExtra icon
    ├── MusicBridge.swift          # Strictly serialized AppleScript bridge with timeouts
    ├── ChorusController.swift     # Event-driven controller, anti-flicker debounce, volume fader
    ├── GlobalHotKeyManager.swift  # Dynamic Carbon RegisterEventHotKey manager
    ├── LaunchAtLoginManager.swift # macOS 13+ SMAppService wrapper
    ├── L10n.swift                 # Live Chinese / English localization strings
    └── MenuBarContentView.swift   # Timeline bar, favorite button, shortcut recorder & settings
```

### Data & Storage Paths

- **Database & Settings**: `~/Library/Application Support/AppleMusicChorus/chorus_db.json`
  - Atomic disk writes prevent corruption on crash or power loss.
  - Dual-indexed by Apple Music `persistentID` and canonical normalized `artist|title|duration` key (resilient to library re-imports).
  - Unmatched online lookups are negatively cached for **7 days** to avoid redundant network requests (overridable anytime via **Re-detect**).
- **Legacy Python Migration**: If `~/.apple_music_chorus.json` exists, manual marks are imported automatically on first launch.
- **Refreshing Built-in Hot Seed**: Run `python3 scripts/generate_hot_seed.py` to regenerate `Sources/ChorusCore/Resources/hot_chorus_seed.json` from live verified chart endpoints.

---

## Privacy & Permissions

- **Automation (`Music.app`) only**: Used strictly to read the current track metadata/position and control playback (seek, next track, volume fade, favorite, optional library bounds).
- **No Accessibility permission required**: Global shortcuts use Carbon `RegisterEventHotKey`, so the app never monitors your keyboard globally or reads keystrokes from other apps.
- **No analytics or tracking**: Network calls are only made for uncached tracks to query public chorus/lyrics APIs (`music.163.com` and `lrclib.net`) using track title, artist, and duration.

---

## FAQ & Troubleshooting

- **The app says Automation permission is required?**
  Open **System Settings → Privacy & Security → Automation**, find `AppleMusicChorus`, and enable **Music**. If you replaced the app with a newly ad-hoc-signed build, toggle the switch off and back on, or reset TCC once in Terminal:
  ```bash
  tccutil reset AppleEvents io.github.xavier2883.AppleMusicChorus
  ```
- **Why does an uncached track wait ~0.5 s before jumping on the first song?**
  The very first uncached track queries Netease / LRCLIB asynchronously in the background. Once resolved it is cached permanently, and the next `N` songs in your playlist are prefetched automatically for 0 ms switching.
- **"Write to Library" or "Favorite" shows an error?**
  Apple Music only allows modifying start/finish bounds on tracks that are in your **Library**. Click `+` in Apple Music to add the track to your Library first, then retry.
- **Does it affect podcasts, live radio, or short intros?**
  No — tracks with duration `0` (live streams) or `< 30 s` are automatically skipped.
- **How do I uninstall completely?**
  Quit the app from the menu bar popover, move `/Applications/AppleMusicChorus.app` to Trash, and optionally remove `~/Library/Application Support/AppleMusicChorus`.

---

## Contributing & Changelog

- Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.
- See [CHANGELOG.md](CHANGELOG.md) for the full release history.

---

## License

[MIT](LICENSE) © 2026 [xavier2883](https://github.com/xavier2883)
