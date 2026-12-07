import Foundation

/// Raw playback observation coming from the platform player bridge before anti-flicker stabilization.
public enum RawPlayerObservation: Sendable, Equatable {
    case track(TrackInfo)
    case musicNotRunning
    case stopped
    case transientFailure
}

/// Stabilized playback decision emitted by `PlaybackSnapshotStabilizer`.
public enum StabilizedPlaybackUpdate: Sendable, Equatable {
    /// Update displayed track to `track`. `isRawPlaying` reflects whether the underlying player
    /// actually reported `.playing` on this poll (so seek actions wait until buffering finishes).
    case track(TrackInfo, isRawPlaying: Bool)
    /// Hold the currently displayed track intact without clearing UI or resetting the cruise state machine.
    case holdCurrent(pollInterval: TimeInterval)
    /// Confirmed stopped or Music.app quit — safe to clear active track state.
    case clearActiveTrack(pollInterval: TimeInterval)
}

/// Deterministic anti-flicker stabilizer for macOS Apple Music playback snapshots.
///
/// Apple Music frequently emits transient `stopped`, `paused`, `duration = 0`, or `-1728` metadata errors
/// for several seconds when seeking to a chorus (`set player position`), skipping tracks (`next track`),
/// or switching between online streaming `URL track` items.
/// This stabilizer absorbs those transition glitches so the menu bar icon and popover never flash between
/// "Playing" and "No track detected" and never prematurely reset `CruiseStateMachine`.
public struct PlaybackSnapshotStabilizer: Sendable {
    public struct NotificationTrackHint: Sendable, Equatable {
        public let name: String
        public let artist: String
        public let album: String
        public let duration: Double
        public let receivedAt: TimeInterval

        public init(name: String, artist: String, album: String, duration: Double, receivedAt: TimeInterval) {
            self.name = name
            self.artist = artist
            self.album = album
            self.duration = duration
            self.receivedAt = receivedAt
        }
    }

    public private(set) var lastStableTrack: TrackInfo?
    private var latestNotificationHint: NotificationTrackHint?

    private var consecutiveNotRunningCount: Int = 0
    private var consecutiveStoppedCount: Int = 0
    private var firstStoppedAt: TimeInterval?
    private var consecutivePausedCount: Int = 0
    private var firstPausedAt: TimeInterval?
    private var lastPlaybackActionAt: TimeInterval = -.infinity
    private var lastPlayingNotificationAt: TimeInterval = -.infinity
    private var lastPausedNotificationAt: TimeInterval = -.infinity

    public let transitionGraceDuration: TimeInterval
    public let stopClearMinCount: Int
    public let stopClearMinElapsed: TimeInterval
    public let pauseDebounceDuringTransition: TimeInterval
    public let pauseDebounceNormal: TimeInterval
    public let playingNotificationHoldDuration: TimeInterval

    public init(
        transitionGraceDuration: TimeInterval = 10.0,
        stopClearMinCount: Int = 10,
        stopClearMinElapsed: TimeInterval = 10.0,
        pauseDebounceDuringTransition: TimeInterval = 3.5,
        pauseDebounceNormal: TimeInterval = 1.4,
        playingNotificationHoldDuration: TimeInterval = 6.0
    ) {
        self.transitionGraceDuration = transitionGraceDuration
        self.stopClearMinCount = stopClearMinCount
        self.stopClearMinElapsed = stopClearMinElapsed
        self.pauseDebounceDuringTransition = pauseDebounceDuringTransition
        self.pauseDebounceNormal = pauseDebounceNormal
        self.playingNotificationHoldDuration = playingNotificationHoldDuration
    }

    /// Call immediately before sending a `seek`, `nextTrack`, or `loop` command to Apple Music.
    public mutating func notePlaybackAction(at now: TimeInterval) {
        lastPlaybackActionAt = now
        consecutiveStoppedCount = 0
        firstStoppedAt = nil
        consecutivePausedCount = 0
        firstPausedAt = nil
    }

    /// Record a `com.apple.Music.playerInfo` distributed notification state (and optional track metadata).
    public mutating func noteDistributedNotification(
        playerState: String,
        name: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        durationSeconds: Double? = nil,
        at now: TimeInterval
    ) {
        if let name, !name.isEmpty {
            let dur = durationSeconds ?? 0
            latestNotificationHint = NotificationTrackHint(
                name: name,
                artist: artist ?? "",
                album: album ?? "",
                duration: dur,
                receivedAt: now
            )
            // If this is a brand-new track switching in Apple Music (even triggered manually by user),
            // open the transition grace window so slow online buffering never flashes "No track".
            if let prev = lastStableTrack,
               TextNormalizer.normalize(name) != TextNormalizer.normalize(prev.name) {
                lastPlaybackActionAt = max(lastPlaybackActionAt, now)
            }
        }

        switch playerState.lowercased() {
        case "playing":
            lastPlayingNotificationAt = now
            consecutiveStoppedCount = 0
            firstStoppedAt = nil
            consecutivePausedCount = 0
            firstPausedAt = nil
        case "paused":
            lastPausedNotificationAt = now
        default:
            break
        }
    }

    /// Whether a `"Stopped"` distributed notification should be ignored because we recently initiated
    /// a seek or track switch and Apple Music routinely broadcasts a spurious `"Stopped"` during buffering.
    public func shouldIgnoreStoppedNotification(at now: TimeInterval) -> Bool {
        (now - lastPlaybackActionAt) < transitionGraceDuration
    }

    public mutating func reset() {
        lastStableTrack = nil
        latestNotificationHint = nil
        consecutiveNotRunningCount = 0
        consecutiveStoppedCount = 0
        firstStoppedAt = nil
        consecutivePausedCount = 0
        firstPausedAt = nil
    }

    public mutating func process(_ observation: RawPlayerObservation, at now: TimeInterval) -> StabilizedPlaybackUpdate {
        let inStopGrace = (now - lastPlaybackActionAt) < transitionGraceDuration
        let recentPlayingNotif = (now - lastPlayingNotificationAt) < playingNotificationHoldDuration

        switch observation {
        case .musicNotRunning:
            guard lastStableTrack != nil else {
                reset()
                return .clearActiveTrack(pollInterval: 3.0)
            }
            // Require 2 consecutive not-running polls to shield against sporadic LaunchServices hiccups;
            // genuine Music.app termination is handled immediately via NSWorkspace.didTerminateApplicationNotification.
            consecutiveNotRunningCount += 1
            if consecutiveNotRunningCount >= 2 {
                reset()
                return .clearActiveTrack(pollInterval: 3.0)
            }
            return .holdCurrent(pollInterval: 0.5)

        case .transientFailure:
            consecutiveNotRunningCount = 0
            if inStopGrace || recentPlayingNotif {
                consecutiveStoppedCount = 0
                firstStoppedAt = nil
            }
            let interval: TimeInterval = lastStableTrack?.state == .playing ? 0.65 : 2.0
            return .holdCurrent(pollInterval: interval)

        case .stopped:
            consecutiveNotRunningCount = 0
            guard lastStableTrack != nil else {
                return .clearActiveTrack(pollInterval: 2.5)
            }
            if inStopGrace || recentPlayingNotif {
                consecutiveStoppedCount = 0
                firstStoppedAt = nil
                return .holdCurrent(pollInterval: 0.65)
            }
            if firstStoppedAt == nil {
                firstStoppedAt = now
            }
            consecutiveStoppedCount += 1
            let elapsed = now - (firstStoppedAt ?? now)
            if consecutiveStoppedCount >= stopClearMinCount && elapsed >= stopClearMinElapsed {
                reset()
                return .clearActiveTrack(pollInterval: 2.5)
            }
            return .holdCurrent(pollInterval: 0.75)

        case .track(let incoming):
            consecutiveNotRunningCount = 0
            consecutiveStoppedCount = 0
            firstStoppedAt = nil

            let normalizedTrack = stabilizeMetadata(incoming, at: now)
            let isRawPlaying = (normalizedTrack.state == .playing)

            if isRawPlaying {
                consecutivePausedCount = 0
                firstPausedAt = nil
                lastStableTrack = normalizedTrack
                return .track(normalizedTrack, isRawPlaying: true)
            }

            // Debounce transient `.paused` blips right after a seek/skip or single-poll glitches
            // so the menu bar icon (`waveform` <-> `music.quarternote.3`) never flickers.
            if normalizedTrack.state == .paused, lastStableTrack?.state == .playing {
                let inPauseTransition = (now - lastPlaybackActionAt) < pauseDebounceDuringTransition
                let explicitUserPauseNotif = (now - lastPausedNotificationAt) < 2.0 && !inPauseTransition

                if !explicitUserPauseNotif {
                    if firstPausedAt == nil {
                        firstPausedAt = now
                    }
                    consecutivePausedCount += 1
                    let pausedElapsed = now - (firstPausedAt ?? now)
                    let stillDebouncing: Bool
                    if inPauseTransition {
                        stillDebouncing = !(consecutivePausedCount >= 4 && pausedElapsed >= 2.2)
                    } else {
                        stillDebouncing = (consecutivePausedCount < 2 && pausedElapsed < pauseDebounceNormal)
                    }

                    if stillDebouncing {
                        let heldAsPlaying = TrackInfo(
                            persistentID: normalizedTrack.persistentID,
                            name: normalizedTrack.name,
                            artist: normalizedTrack.artist,
                            album: normalizedTrack.album,
                            duration: normalizedTrack.duration,
                            position: normalizedTrack.position,
                            state: .playing,
                            isFavorited: normalizedTrack.isFavorited,
                            isRepeatOne: normalizedTrack.isRepeatOne
                        )
                        lastStableTrack = heldAsPlaying
                        return .track(heldAsPlaying, isRawPlaying: false)
                    }
                }
            }

            lastStableTrack = normalizedTrack
            return .track(normalizedTrack, isRawPlaying: false)
        }
    }

    private func stabilizeMetadata(_ incoming: TrackInfo, at now: TimeInterval) -> TrackInfo {
        var stablePID = incoming.persistentID
        var stableDuration = incoming.duration
        var stableAlbum = incoming.album
        var stableArtist = incoming.artist

        // 1. Preserve metadata across glitches for the same active track
        if let prev = lastStableTrack {
            let samePID = !incoming.persistentID.isEmpty && incoming.persistentID == prev.persistentID
            let sameMeta = !incoming.name.isEmpty
                && TextNormalizer.normalize(incoming.name) == TextNormalizer.normalize(prev.name)
                && TextNormalizer.normalize(incoming.artist) == TextNormalizer.normalize(prev.artist)

            if samePID || sameMeta {
                if stablePID.isEmpty { stablePID = prev.persistentID }
                if stableDuration < 1.0 && prev.duration >= 30.0 { stableDuration = prev.duration }
                if stableAlbum.isEmpty { stableAlbum = prev.album }
            }
        }

        // 2. Backfill brand-new streaming tracks whose first AppleScript poll reports duration == 0
        //    using the `com.apple.Music.playerInfo` Total Time hint that arrived immediately on track change.
        if let hint = latestNotificationHint,
           (now - hint.receivedAt) < 15.0,
           !incoming.name.isEmpty,
           TextNormalizer.normalize(incoming.name) == TextNormalizer.normalize(hint.name) {
            if stableDuration < 1.0 && hint.duration >= 30.0 {
                stableDuration = hint.duration
            }
            if stableArtist.isEmpty && !hint.artist.isEmpty {
                stableArtist = hint.artist
            }
            if stableAlbum.isEmpty && !hint.album.isEmpty {
                stableAlbum = hint.album
            }
        }

        if stablePID == incoming.persistentID
            && stableDuration == incoming.duration
            && stableAlbum == incoming.album
            && stableArtist == incoming.artist {
            return incoming
        }

        return TrackInfo(
            persistentID: stablePID,
            name: incoming.name,
            artist: stableArtist,
            album: stableAlbum,
            duration: stableDuration,
            position: incoming.position,
            state: incoming.state,
            isFavorited: incoming.isFavorited,
            isRepeatOne: incoming.isRepeatOne
        )
    }
}
