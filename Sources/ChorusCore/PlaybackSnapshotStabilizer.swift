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
/// for 0.5–5+ seconds right when seeking to a chorus (`set player position`) or skipping tracks (`next track`).
/// This stabilizer absorbs those transition glitches so the menu bar icon and popover never flash between
/// "Playing" and "No track detected" and never prematurely reset `CruiseStateMachine`.
public struct PlaybackSnapshotStabilizer: Sendable {
    public private(set) var lastStableTrack: TrackInfo?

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
        transitionGraceDuration: TimeInterval = 8.0,
        stopClearMinCount: Int = 6,
        stopClearMinElapsed: TimeInterval = 5.0,
        pauseDebounceDuringTransition: TimeInterval = 3.5,
        pauseDebounceNormal: TimeInterval = 1.4,
        playingNotificationHoldDuration: TimeInterval = 4.0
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

    /// Record a `com.apple.Music.playerInfo` distributed notification state.
    public mutating func noteDistributedNotification(playerState: String, at now: TimeInterval) {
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

    /// Whether a `"Stopped"` distributed notification should be ignored because we just initiated
    /// a seek or track switch and Apple Music routinely broadcasts a spurious `"Stopped"` during buffering.
    public func shouldIgnoreStoppedNotification(at now: TimeInterval) -> Bool {
        (now - lastPlaybackActionAt) < transitionGraceDuration
    }

    public mutating func reset() {
        lastStableTrack = nil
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
            reset()
            return .clearActiveTrack(pollInterval: 3.0)

        case .transientFailure:
            if inStopGrace || recentPlayingNotif {
                consecutiveStoppedCount = 0
                firstStoppedAt = nil
            }
            let interval: TimeInterval = lastStableTrack?.state == .playing ? 0.55 : 2.0
            return .holdCurrent(pollInterval: interval)

        case .stopped:
            guard lastStableTrack != nil else {
                return .clearActiveTrack(pollInterval: 2.5)
            }
            if inStopGrace || recentPlayingNotif {
                consecutiveStoppedCount = 0
                firstStoppedAt = nil
                return .holdCurrent(pollInterval: 0.55)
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
            return .holdCurrent(pollInterval: 0.6)

        case .track(let incoming):
            consecutiveStoppedCount = 0
            firstStoppedAt = nil

            let normalizedTrack = stabilizeMetadata(incoming)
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
                        // Even during a transition, honor sustained pause if user genuinely paused (>= 4 polls & >= 2.2s).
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
                            isFavorited: normalizedTrack.isFavorited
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

    private func stabilizeMetadata(_ incoming: TrackInfo) -> TrackInfo {
        guard let prev = lastStableTrack else { return incoming }

        let samePID = !incoming.persistentID.isEmpty && incoming.persistentID == prev.persistentID
        let sameMeta = !incoming.name.isEmpty
            && TextNormalizer.normalize(incoming.name) == TextNormalizer.normalize(prev.name)
            && TextNormalizer.normalize(incoming.artist) == TextNormalizer.normalize(prev.artist)

        guard samePID || sameMeta else { return incoming }

        let stablePID = incoming.persistentID.isEmpty ? prev.persistentID : incoming.persistentID
        let stableDuration = (incoming.duration < 1.0 && prev.duration >= 30.0) ? prev.duration : incoming.duration
        let stableAlbum = incoming.album.isEmpty ? prev.album : incoming.album

        if stablePID == incoming.persistentID && stableDuration == incoming.duration && stableAlbum == incoming.album {
            return incoming
        }

        return TrackInfo(
            persistentID: stablePID,
            name: incoming.name,
            artist: incoming.artist,
            album: stableAlbum,
            duration: stableDuration,
            position: incoming.position,
            state: incoming.state,
            isFavorited: incoming.isFavorited
        )
    }
}
