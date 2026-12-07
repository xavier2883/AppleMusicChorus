import Foundation

public enum EndAction: Sendable, Equatable {
    case loopTo(Double)
    case nextTrack
}

public enum CruiseAction: Sendable, Equatable {
    case none
    case seek(to: Double, fadeIn: Bool)
    case beginFadeOut(targetAction: EndAction)
    case executeEndAction(EndAction)
}

public struct CruiseStateMachine: Sendable {
    public enum JumpState: Sendable, Equatable {
        case pending
        case verifying(target: Double, attempts: Int, lastAttemptAt: TimeInterval)
        case done
    }

    public enum EndActionState: Sendable, Equatable {
        case idle
        case fadingOut(startedAt: TimeInterval)
        case cooldown(until: TimeInterval)
        case exhausted
    }

    public private(set) var activeTrackID: String?
    public private(set) var activeTrackKey: String?
    public private(set) var trackStartedAt: TimeInterval = 0
    public private(set) var jumpState: JumpState = .pending
    public private(set) var endActionState: EndActionState = .idle
    public private(set) var consecutiveEndTriggers: Int = 0
    public private(set) var lastPosition: Double = 0

    private let maxWaitForResolution: TimeInterval = 3.5

    public init() {}

    public mutating func resetForManualJump() {
        jumpState = .done
        endActionState = .idle
        consecutiveEndTriggers = 0
    }

    public mutating func resetForReenable() {
        jumpState = .pending
        endActionState = .idle
        consecutiveEndTriggers = 0
    }

    public mutating func notifyWindowUpdated(currentPosition: Double, newWindow: ChorusWindow) {
        if currentPosition < newWindow.end - 1.0 {
            endActionState = .idle
            consecutiveEndTriggers = 0
        }
    }

    public mutating func resetAll() {
        activeTrackID = nil
        activeTrackKey = nil
        trackStartedAt = 0
        jumpState = .pending
        endActionState = .idle
        consecutiveEndTriggers = 0
        lastPosition = 0
    }

    public mutating func tick(
        track: TrackInfo,
        window: ChorusWindow?,
        isResolving: Bool,
        settings: ChorusSettings,
        now: TimeInterval
    ) -> CruiseAction {
        guard settings.enabled, track.state == .playing, track.isEligibleForChorus else {
            return .none
        }

        // 1. Detect track change
        let isNewTrack = (track.persistentID != activeTrackID) || (track.trackKey != activeTrackKey)
        if isNewTrack {
            activeTrackID = track.persistentID
            activeTrackKey = track.trackKey
            trackStartedAt = now
            jumpState = .pending
            endActionState = .idle
            consecutiveEndTriggers = 0
            lastPosition = track.position
        } else {
            // 2. Detect same-track restart (e.g. Apple Music single-repeat restarted at 0:00)
            if lastPosition >= 15.0 && track.position < 4.0 && (endActionState != .idle || consecutiveEndTriggers > 0) {
                jumpState = .pending
                endActionState = .idle
                consecutiveEndTriggers = 0
            }
            // If user manually scrubbed back before the chorus end, allow end detection again
            if let w = window, endActionState == .exhausted, track.position < w.end - 3.0 {
                endActionState = .idle
                consecutiveEndTriggers = 0
            }
            lastPosition = track.position
        }

        // 3. Wait briefly while online lookup is in flight instead of prematurely jumping to a rough guess
        guard let w = window else {
            if isResolving && (now - trackStartedAt) < maxWaitForResolution {
                return .none
            }
            return .none
        }

        // 4. Jump-to-chorus phase (with streaming buffer retry)
        switch jumpState {
        case .pending:
            if track.position < w.start - 1.5 {
                jumpState = .verifying(target: w.start, attempts: 1, lastAttemptAt: now)
                return .seek(to: w.start, fadeIn: settings.fadeEnabled)
            } else {
                jumpState = .done
            }

        case .verifying(let target, let attempts, let lastAttemptAt):
            if track.position >= target - 2.0 {
                jumpState = .done
            } else if track.position < 4.0 && attempts < 3 && (now - lastAttemptAt) >= 0.95 {
                jumpState = .verifying(target: target, attempts: attempts + 1, lastAttemptAt: now)
                return .seek(to: target, fadeIn: false)
            } else if (now - lastAttemptAt) >= 4.5 || attempts >= 3 {
                jumpState = .done
            } else {
                return .none
            }

        case .done:
            break
        }

        // 5. End-of-chorus phase
        let shouldLoop = settings.loopChorus || track.isRepeatOne

        if case .cooldown(let until) = endActionState {
            if now < until {
                return .none
            }
            endActionState = .idle
        }

        if endActionState == .exhausted {
            if shouldLoop {
                endActionState = .idle
                consecutiveEndTriggers = 0
            } else {
                return .none
            }
        }

        let endAction: EndAction = shouldLoop ? .loopTo(w.start) : .nextTrack

        if settings.fadeEnabled && settings.fadeDuration >= 0.4 {
            let fadeTrigger = max(w.start + 3.0, w.end - settings.fadeDuration)
            switch endActionState {
            case .idle:
                if track.position >= fadeTrigger {
                    if !shouldLoop && consecutiveEndTriggers >= 2 {
                        endActionState = .exhausted
                        return .none
                    }
                    endActionState = .fadingOut(startedAt: now)
                    return .beginFadeOut(targetAction: endAction)
                }

            case .fadingOut(let startedAt):
                if track.position >= w.end || (now - startedAt) >= settings.fadeDuration + 0.25 {
                    let cooldown = shouldLoop ? 1.5 : 2.2
                    endActionState = .cooldown(until: now + cooldown)
                    if !shouldLoop {
                        consecutiveEndTriggers += 1
                    }
                    return .executeEndAction(endAction)
                }

            case .cooldown, .exhausted:
                break
            }
        } else {
            if track.position >= w.end {
                if !shouldLoop && consecutiveEndTriggers >= 2 {
                    endActionState = .exhausted
                    return .none
                }
                let cooldown = shouldLoop ? 1.5 : 2.2
                endActionState = .cooldown(until: now + cooldown)
                if !shouldLoop {
                    consecutiveEndTriggers += 1
                }
                return .executeEndAction(endAction)
            }
        }

        return .none
    }
}
