# Changelog

All notable changes to **AppleMusicChorus** are documented in this file.

## [1.2.2] - 2026-12-07

### Fixed
- **Respect Apple Music Repeat One (单曲循环)**: `MusicBridge` now reads Apple Music's native `song repeat == one` state directly via AppleScript enum comparison, and `CruiseStateMachine` automatically loops back to the chorus start instead of calling `next track` (which previously forced Apple Music to skip even when Repeat One was enabled). The menu bar loop icon highlights automatically while following Apple Music Repeat One.
- **Always enable Chorus Cruise on app launch**: `ChorusController` now automatically enables Chorus Cruise whenever the app starts, preventing confusion if the user paused cruise mode in a prior session before quitting.

## [1.2.1] - 2026-12-05

### Fixed
- **Root-cause fix for playback state flickering ("Playing" ↔ "No track detected")**:
  - Moved `NSWorkspace.shared.runningApplications` / `NSRunningApplication` checks strictly onto `@MainActor` in `MusicBridge`, eliminating sporadic off-main-thread LaunchServices empty-array (`musicNotRunning`) false positives while Apple Music is actively playing.
  - Added direct `NSWorkspace.didTerminateApplicationNotification` handling for genuine `Music.app` quits and a 2-poll guard against transient `.musicNotRunning` observations in `PlaybackSnapshotStabilizer`.
  - Added deterministic `PlaybackSnapshotStabilizer` in `ChorusCore` with a 10-second post-seek / post-skip transition grace window, `com.apple.Music.playerInfo` metadata hint backfilling for brand-new streaming tracks, transient `.paused` debounce, and streaming `duration == 0` / empty `persistentID` preservation.
  - Fixed a 3.4-second `-1731` prefetch stall on Apple Music streaming `URL track` items by checking `count of tracks of current playlist <= 1` before indexing.
  - Hardened `MusicBridge` AppleScript polling with direct `player state` enum checks, per-attribute guards, and `ACTIVE_NO_META` transient classification.
  - Decoupled `MenuBarExtra` label updates via `MenuBarIconModel` and improved fade-out / fade-in transitions across track switches.
  - Added lightweight rolling transition log (`~/Library/Logs/AppleMusicChorus/diagnostic.log`, capped at 64 KB).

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
