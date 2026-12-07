import AppKit
import ChorusCore
import Foundation

enum MusicBridgeError: LocalizedError {
    case notRunning
    case permissionDenied(String)
    case timeout
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .notRunning:
            return "Apple Music 未运行 / Apple Music is not running"
        case .permissionDenied:
            return "缺少自动化权限 / Automation permission denied"
        case .timeout:
            return "与 Apple Music 通信超时 / Apple Music timed out"
        case .executionFailed(let msg):
            return msg
        }
    }
}

struct PlayerSnapshot: Sendable {
    let track: TrackInfo
    let soundVolume: Int?
}

enum SnapshotResult: Sendable {
    case track(PlayerSnapshot)
    case musicNotRunning
    case stoppedOrNoTrack
    case transientFailure
}

/// Strictly serialized AppleScript bridge to Apple Music.
/// Every `osascript` invocation runs to completion on a single serial background queue
/// with both an in-script `with timeout of 2 seconds` clause and an external watchdog,
/// preventing concurrent Apple Event collisions, 120s NSAppleScript hangs, and UI flicker.
final class MusicBridge: @unchecked Sendable {
    private let runnerQueue = DispatchQueue(label: "com.applemusicchorus.osascript.serial", qos: .userInitiated)
    /// Apple Music renamed `loved` (macOS 13 Ventura) to `favorited` (macOS 14 Sonoma+).
    private let favoriteProp: String = {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14 ? "favorited" : "loved"
    }()

    /// AppKit's `NSWorkspace.runningApplications` / `NSRunningApplication.runningApplications(withBundleIdentifier:)`
    /// MUST be queried on the main thread; calling them from Swift Concurrency's background pool
    /// sporadically returns `[]` even while Music.app is actively playing!
    @MainActor
    static func isMusicRunningOnMain() -> Bool {
        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleIdentifier == "com.apple.Music" && !$0.isTerminated
        }) {
            return true
        }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty
    }

    func fetchPlayerSnapshot() async throws -> SnapshotResult {
        guard await Self.isMusicRunningOnMain() else { return .musicNotRunning }

        let script = """
        set sep to character id 30
        with timeout of 2 seconds
            tell application "Music"
                set ps to player state
                if ps is stopped then
                    return "STOPPED"
                end if
                set pState to "stopped"
                if ps is playing then
                    set pState to "playing"
                else if ps is paused then
                    set pState to "paused"
                else if ps is fast forwarding or ps is rewinding then
                    set pState to "playing"
                else
                    return "STOPPED"
                end if
                try
                    set t to current track
                    set tid to ""
                    try
                        set rawID to persistent ID of t
                        if rawID is not missing value then set tid to (rawID as string)
                    end try
                    set tname to ""
                    try
                        set rawName to name of t
                        if rawName is not missing value then set tname to (rawName as string)
                    end try
                    if tname is "" then
                        return "ACTIVE_NO_META"
                    end if
                    set tartist to ""
                    try
                        set rawArtist to artist of t
                        if rawArtist is not missing value then set tartist to (rawArtist as string)
                    end try
                    set talbum to ""
                    try
                        set rawAlbum to album of t
                        if rawAlbum is not missing value then set talbum to (rawAlbum as string)
                    end try
                    set tdur to 0
                    try
                        set rawDur to duration of t
                        if rawDur is not missing value then set tdur to rawDur
                    end try
                    set ppos to 0
                    try
                        set rawPos to player position
                        if rawPos is not missing value then set ppos to rawPos
                    end try
                    set svol to -1
                    try
                        set svol to sound volume
                    end try
                    set tfav to false
                    try
                        set tfav to \(favoriteProp) of t
                    end try
                    set trepOne to false
                    try
                        if song repeat is one then set trepOne to true
                    end try
                    return pState & sep & tid & sep & tname & sep & tartist & sep & talbum & sep & (tdur as string) & sep & (ppos as string) & sep & (svol as string) & sep & (tfav as string) & sep & (trepOne as string)
                on error
                    return "ACTIVE_NO_META"
                end try
            end tell
        end timeout
        """

        let out: String
        do {
            out = try await runSerialized(script, timeout: 2.8)
        } catch MusicBridgeError.permissionDenied(let msg) {
            throw MusicBridgeError.permissionDenied(msg)
        } catch {
            return .transientFailure
        }

        if out.isEmpty || out == "ACTIVE_NO_META" {
            return .transientFailure
        }
        if out == "STOPPED" {
            return .stoppedOrNoTrack
        }

        let parts = out.components(separatedBy: "\u{001E}")
        guard parts.count == 10 else {
            return .transientFailure
        }

        let state: PlayerState
        switch parts[0].lowercased() {
        case "playing": state = .playing
        case "paused": state = .paused
        default: return .stoppedOrNoTrack
        }

        let duration = Self.parseAppleScriptDouble(parts[5])
        let position = Self.parseAppleScriptDouble(parts[6])
        let rawVol = Int(parts[7].trimmingCharacters(in: .whitespacesAndNewlines))
        let soundVolume = (rawVol != nil && rawVol! >= 0) ? rawVol : nil
        let isFavorited = parts[8].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
        let isRepeatOne = parts[9].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"

        let track = TrackInfo(
            persistentID: parts[1],
            name: parts[2],
            artist: parts[3],
            album: parts[4],
            duration: duration,
            position: position,
            state: state,
            isFavorited: isFavorited,
            isRepeatOne: isRepeatOne
        )
        return .track(PlayerSnapshot(track: track, soundVolume: soundVolume))
    }

    /// Reads the next `limit` tracks in the current Apple Music playlist via O(1) indexed access.
    func fetchUpcomingTracks(limit: Int) async -> [TrackInfo] {
        guard await Self.isMusicRunningOnMain(), limit > 0 else { return [] }
        let safeLimit = min(max(1, limit), 30)

        let script = """
        set sep to character id 30
        set lineSep to character id 31
        with timeout of 2 seconds
            tell application "Music"
                try
                    set pl to current playlist
                    set totalCount to count of tracks of pl
                    if totalCount <= 1 then return ""
                    set curT to current track
                    set curIdx to index of curT
                    if curIdx < 1 or curIdx > totalCount then return ""
                    set repMode to ""
                    try
                        set repMode to (song repeat as string)
                    end try
                    set outLines to {}
                    repeat with offsetIdx from 1 to \(safeLimit)
                        set targetIdx to curIdx + offsetIdx
                        if targetIdx > totalCount then
                            if repMode is "all" then
                                set targetIdx to ((targetIdx - 1) mod totalCount) + 1
                            else
                                exit repeat
                            end if
                        end if
                        if targetIdx is curIdx then exit repeat
                        try
                            set nt to track targetIdx of pl
                            set nid to persistent ID of nt
                            set nname to name of nt
                            set nartist to artist of nt
                            set nalbum to ""
                            try
                                set nalbum to album of nt
                            end try
                            set ndur to 0
                            try
                                set rawDur to duration of nt
                                if rawDur is not missing value then set ndur to rawDur
                            end try
                            set end of outLines to (nid & sep & nname & sep & nartist & sep & nalbum & sep & (ndur as string))
                        end try
                    end repeat
                    set AppleScript's text item delimiters to lineSep
                    return outLines as string
                on error
                    return ""
                end try
            end tell
        end timeout
        """

        guard let out = try? await runSerialized(script, timeout: 2.5), !out.isEmpty else {
            return []
        }

        var result: [TrackInfo] = []
        for rawLine in out.components(separatedBy: "\u{001F}") {
            let parts = rawLine.components(separatedBy: "\u{001E}")
            guard parts.count == 5 else { continue }
            let dur = Self.parseAppleScriptDouble(parts[4])
            result.append(TrackInfo(
                persistentID: parts[0],
                name: parts[1],
                artist: parts[2],
                album: parts[3],
                duration: dur,
                position: 0,
                state: .stopped
            ))
        }
        return result
    }

    func seek(to seconds: Double) async throws {
        try await seekAndSetVolume(to: seconds, volume: nil)
    }

    func seekAndSetVolume(to seconds: Double, volume: Int?) async throws {
        guard await Self.isMusicRunningOnMain() else { throw MusicBridgeError.notRunning }
        let formatted = String(format: "%.2f", max(0.0, seconds))
        let script: String
        if let volume {
            let clamped = max(0, min(100, volume))
            script = """
            with timeout of 2 seconds
                tell application "Music"
                    set sound volume to \(clamped)
                    set player position to \(formatted)
                end tell
            end timeout
            """
        } else {
            script = """
            with timeout of 2 seconds
                tell application "Music" to set player position to \(formatted)
            end timeout
            """
        }
        _ = try await runSerialized(script, timeout: 2.5)
    }

    func nextTrack() async throws {
        guard await Self.isMusicRunningOnMain() else { throw MusicBridgeError.notRunning }
        let script = """
        with timeout of 2 seconds
            tell application "Music" to next track
        end timeout
        """
        _ = try await runSerialized(script, timeout: 2.5)
    }

    /// Toggles the current track's Favorite (喜爱歌曲) status in Apple Music and returns the new state.
    func toggleFavorite() async throws -> Bool {
        guard await Self.isMusicRunningOnMain() else { throw MusicBridgeError.notRunning }
        let script = """
        with timeout of 3 seconds
            tell application "Music"
                set t to current track
                set curFav to false
                try
                    set curFav to \(favoriteProp) of t
                end try
                set newFav to not curFav
                try
                    set \(favoriteProp) of t to newFav
                on error errMsg number errNum
                    if newFav is true then
                        try
                            set dupTrack to duplicate t to library playlist 1
                            set \(favoriteProp) of dupTrack to true
                        on error
                            error errMsg number errNum
                        end try
                    else
                        error errMsg number errNum
                    end if
                end try
                return (newFav as string)
            end tell
        end timeout
        """
        let out = try await runSerialized(script, timeout: 3.5)
        return out.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
    }

    func getSoundVolume() async -> Int? {
        guard await Self.isMusicRunningOnMain() else { return nil }
        let script = """
        with timeout of 2 seconds
            tell application "Music" to get sound volume
        end timeout
        """
        guard let out = try? await runSerialized(script, timeout: 2.0) else { return nil }
        return Int(out.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func setSoundVolume(_ value: Int) async {
        guard await Self.isMusicRunningOnMain() else { return }
        let clamped = max(0, min(100, value))
        let script = """
        with timeout of 2 seconds
            tell application "Music" to set sound volume to \(clamped)
        end timeout
        """
        _ = try? await runSerialized(script, timeout: 2.0)
    }

    @MainActor
    func setSoundVolumeSync(_ value: Int) {
        guard Self.isMusicRunningOnMain() else { return }
        let clamped = max(0, min(100, value))
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "with timeout of 1 seconds\ntell application \"Music\" to set sound volume to \(clamped)\nend timeout"]
        try? proc.run()
        proc.waitUntilExit()
    }

    func setTrackBoundsInLibrary(start: Double, finish: Double) async throws {
        guard await Self.isMusicRunningOnMain() else { throw MusicBridgeError.notRunning }
        let s = String(format: "%.2f", max(0.0, start))
        let e = String(format: "%.2f", max(0.0, finish))
        let script = """
        with timeout of 3 seconds
            tell application "Music"
                set t to current track
                set start of t to \(s)
                set finish of t to \(e)
            end tell
        end timeout
        """
        _ = try await runSerialized(script, timeout: 3.5)
    }

    func resetTrackBoundsInLibrary() async throws -> Double {
        guard await Self.isMusicRunningOnMain() else { throw MusicBridgeError.notRunning }
        let script = """
        with timeout of 3 seconds
            tell application "Music"
                set t to current track
                set d to duration of t
                set start of t to 0
                set finish of t to d
                return d as string
            end tell
        end timeout
        """
        let out = try await runSerialized(script, timeout: 3.5)
        return Self.parseAppleScriptDouble(out)
    }

    // MARK: - Strictly Serialized Subprocess Execution

    private final class AtomicFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.withLock { value = true } }
        func get() -> Bool { lock.withLock { value } }
    }

    private func runSerialized(_ script: String, timeout: TimeInterval) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            runnerQueue.async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", script]

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                proc.standardOutput = stdoutPipe
                proc.standardError = stderrPipe

                let timedOut = AtomicFlag()
                let watchdog = DispatchWorkItem {
                    timedOut.set()
                    if proc.isRunning {
                        proc.terminate()
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)

                do {
                    try proc.run()
                } catch {
                    watchdog.cancel()
                    continuation.resume(throwing: MusicBridgeError.executionFailed(error.localizedDescription))
                    return
                }

                // Read pipes to EOF before waitUntilExit (prevents pipe race & buffer deadlock,
                // and keeps runnerQueue strictly occupied until this osascript fully finishes!)
                let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                watchdog.cancel()

                if timedOut.get() {
                    continuation.resume(throwing: MusicBridgeError.timeout)
                    return
                }

                let stdout = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let stderr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                if proc.terminationStatus == 0 {
                    continuation.resume(returning: stdout)
                } else if stderr.contains("-1743") || stderr.localizedCaseInsensitiveContains("Not authorized to send Apple events") {
                    continuation.resume(throwing: MusicBridgeError.permissionDenied(stderr))
                } else {
                    continuation.resume(throwing: MusicBridgeError.executionFailed(stderr.isEmpty ? "AppleScript error" : stderr))
                }
            }
        }
    }

    private static func parseAppleScriptDouble(_ raw: String) -> Double {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(cleaned) ?? 0.0
    }
}
