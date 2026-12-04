# Changelog

All notable changes to **AppleMusicChorus** are documented in this file.

## [1.2.1] - 2026-12-05

### Fixed
- **Chorus-jump & track-switch playback state flickering**:
  - Added deterministic `PlaybackSnapshotStabilizer` in `ChorusCore` with an 8-second post-seek / post-skip transition grace window, transient `.paused` debounce (so the menu bar icon no longer flashes between waveform and music note during chorus jumps), and streaming `duration == 0` / empty `persistentID` metadata preservation.
  - Hardened `MusicBridge` AppleScript polling to use direct `player state` enum checks, individually guard every track attribute, and classify active-state `current track` metadata errors (`ACTIVE_NO_META`) as transient failures instead of `STOPPED`.
  - Tuned `CruiseStateMachine` seek-verification retry interval (`0.55s → 0.95s`, max 3 attempts) and delayed background playlist prefetching (`0.5s → 2.5s`) so chorus-jump seeking and volume fade-in no longer collide with Apple Music streaming buffers.
  - Decoupled `MenuBarExtra` label updates via `MenuBarIconModel` so the status bar icon only redraws on genuine state transitions instead of every 0.65s progress tick.
  - Improved fade-out / fade-in transitions across track switches to eliminate redundant volume jumps and cancelled-task races.

## [1.2.0] - 2026-12-04

### Added
- **Bilingual UI switcher (`EN` / `中`)** right in the menu bar header with instant live switching and persistence.
- **One-click Favorite (`❤️`) button** to add/remove the playing song in Apple Music **Favorite Songs** (supports macOS 14+ `favorited` and macOS 13 `loved`).
- **Inline Custom Global Shortcut Recorder** in Settings for all 5 actions (including Favorite Track, default `⌃⌥L`), with conflict deduplication, clear, and reset-to-defaults.
- Full bilingual documentation (`README.md` + `README_CN.md`), `CHANGELOG.md`, `CONTRIBUTING.md`, and GitHub issue templates.

### Fixed
- **Playback state flickering bug**: Eliminated alternating *"Playing"* / *"No track detected"* flicker by strictly serializing `osascript` executions with in-script timeouts, reading pipe EOF before exit, separating transient failures from real stops, and adding anti-flicker debounce across track switches and streaming buffers.

## [1.1.0] - 2026-12-04

### Added
- **Customizable Lead-in & Tail-out padding (`0–15 s`)** with translucent timeline wings (non-destructive on cached chorus timestamps).
- **User-configurable Playlist Lookahead Prefetching (`0–30` tracks, default `5`)** plus one-click *"Prefetch next 20 playlist tracks"* for near-instant chorus switching.
- **Lightweight built-in Hot-Songs Seed (~19 KB)** with 353 verified popular chorus timestamps for 0 ms first-track hits.
- Combined atomic volume + seek AppleScript invocation and zero-dropped distributed notification handling.

## [1.0.0] - 2026-12-04

### Added
- Initial native SwiftUI `MenuBarExtra` macOS app (Universal Binary `arm64 + x86_64`).
- Multi-source chorus detection (Manual → Local Cache → Netease Chorus API → LRCLIB Synced Lyrics Repeated-Block Detector → Fallback Estimate).
- Streaming buffer retry state machine, smooth fade-out/fade-in volume transitions, Apple Music Library sync, native `SMAppService` launch at login, and Carbon global shortcuts.
- Automated `.app` / `.dmg` build script and GitHub Actions CI & Release workflows.
