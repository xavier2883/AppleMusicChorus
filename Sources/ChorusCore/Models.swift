import Foundation

public enum AppLanguage: String, Codable, Sendable, Equatable, CaseIterable {
    case zh
    case en

    public var shortLabel: String {
        switch self {
        case .zh: return "中"
        case .en: return "EN"
        }
    }

    public var toggled: AppLanguage {
        self == .zh ? .en : .zh
    }
}

public enum HotKeyAction: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case toggleCruise
    case jumpToChorus
    case toggleFavorite
    case markStart
    case markEnd

    public var id: String { rawValue }

    public var numericID: UInt32 {
        switch self {
        case .toggleCruise: return 1
        case .jumpToChorus: return 2
        case .toggleFavorite: return 3
        case .markStart: return 4
        case .markEnd: return 5
        }
    }

    public static func from(numericID: UInt32) -> HotKeyAction? {
        allCases.first { $0.numericID == numericID }
    }

    public var defaultBinding: HotKeyBinding {
        // Carbon modifiers: controlKey = 0x1000 (4096), optionKey = 0x0800 (2048)
        let ctrlOpt: UInt32 = 4096 | 2048
        switch self {
        case .toggleCruise:   return HotKeyBinding(keyCode: 8, carbonModifiers: ctrlOpt)   // ⌃⌥C
        case .jumpToChorus:   return HotKeyBinding(keyCode: 38, carbonModifiers: ctrlOpt)  // ⌃⌥J
        case .toggleFavorite: return HotKeyBinding(keyCode: 37, carbonModifiers: ctrlOpt)  // ⌃⌥L
        case .markStart:      return HotKeyBinding(keyCode: 33, carbonModifiers: ctrlOpt)  // ⌃⌥[
        case .markEnd:        return HotKeyBinding(keyCode: 30, carbonModifiers: ctrlOpt)  // ⌃⌥]
        }
    }
}

public struct HotKeyBinding: Codable, Sendable, Equatable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    public var displayString: String {
        var parts = ""
        if (carbonModifiers & 4096) != 0 { parts += "⌃" } // controlKey
        if (carbonModifiers & 2048) != 0 { parts += "⌥" } // optionKey
        if (carbonModifiers & 512) != 0  { parts += "⇧" } // shiftKey
        if (carbonModifiers & 256) != 0  { parts += "⌘" } // cmdKey
        parts += Self.keyName(for: keyCode)
        return parts
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "↩"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "⇥"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "⌫"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "Key\(keyCode)"
        }
    }
}

public enum PlayerState: String, Codable, Sendable, Equatable {
    case playing
    case paused
    case stopped
}

public struct TrackInfo: Sendable, Equatable {
    public let persistentID: String
    public let name: String
    public let artist: String
    public let album: String
    public let duration: Double
    public let position: Double
    public let state: PlayerState
    public let isFavorited: Bool
    /// Mirrors Apple Music's own `song repeat == one` (Single Repeat) setting.
    public let isRepeatOne: Bool

    public init(
        persistentID: String,
        name: String,
        artist: String,
        album: String = "",
        duration: Double,
        position: Double,
        state: PlayerState,
        isFavorited: Bool = false,
        isRepeatOne: Bool = false
    ) {
        self.persistentID = persistentID
        self.name = name
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
        self.state = state
        self.isFavorited = isFavorited
        self.isRepeatOne = isRepeatOne
    }

    public func withFavorited(_ favorited: Bool) -> TrackInfo {
        TrackInfo(
            persistentID: persistentID,
            name: name,
            artist: artist,
            album: album,
            duration: duration,
            position: position,
            state: state,
            isFavorited: favorited,
            isRepeatOne: isRepeatOne
        )
    }

    /// Stable cross-library track key resilient to persistentID changes.
    public var trackKey: String {
        TextNormalizer.canonicalTrackKey(name: name, artist: artist, duration: duration)
    }

    /// Skip chorus jumping for live radio streams (duration <= 0) and very short skits/interludes.
    public var isEligibleForChorus: Bool {
        duration.isFinite && duration >= 30.0
    }
}

public enum ChorusSource: String, Codable, Sendable, Equatable {
    case manual
    case seed
    case netease
    case lrclib
    case estimate

    public func displayName(language: AppLanguage = .zh) -> String {
        switch (self, language) {
        case (.manual, .zh):   return "手动"
        case (.manual, .en):   return "Manual"
        case (.seed, .zh):     return "热歌库"
        case (.seed, .en):     return "Hot Seed"
        case (.netease, .zh):  return "网易云"
        case (.netease, .en):  return "Netease"
        case (.lrclib, _):     return "LRCLIB"
        case (.estimate, .zh): return "估算"
        case (.estimate, .en): return "Est."
        }
    }
}

public struct ChorusWindow: Codable, Sendable, Equatable {
    public let start: Double
    public let end: Double
    public let source: ChorusSource
    public let updatedAt: Date

    public init(start: Double, end: Double, source: ChorusSource, updatedAt: Date = Date()) {
        self.start = start
        self.end = end
        self.source = source
        self.updatedAt = updatedAt
    }

    public var length: Double {
        max(0, end - start)
    }

    public func clamped(to duration: Double, fallbackLength: Double = 40.0) -> ChorusWindow {
        guard duration > 0 else { return self }
        let safeStart = max(0.0, min(start, max(0.0, duration - 2.0)))
        let rawEnd = end > safeStart + 1.0 ? end : safeStart + fallbackLength
        let safeEnd = min(max(safeStart + 2.0, rawEnd), max(safeStart + 2.0, duration - 0.5))
        return ChorusWindow(
            start: safeStart,
            end: min(safeEnd, duration),
            source: source,
            updatedAt: updatedAt
        )
    }

    /// Returns an effective playback window expanded by lead-in (before chorus) and tail-out (after chorus) seconds,
    /// without mutating the underlying cached chorus boundaries.
    public func applyingPadding(leadIn: Double, tailOut: Double, trackDuration: Double) -> ChorusWindow {
        guard trackDuration > 0 else { return self }
        let safeLead = max(0.0, leadIn)
        let safeTail = max(0.0, tailOut)
        guard safeLead > 0 || safeTail > 0 else {
            return clamped(to: trackDuration)
        }
        let paddedStart = max(0.0, start - safeLead)
        let maxEnd = max(paddedStart + 2.0, trackDuration - 0.5)
        let paddedEnd = min(maxEnd, end + safeTail)
        return ChorusWindow(
            start: round(paddedStart * 100) / 100,
            end: round(min(paddedEnd, trackDuration) * 100) / 100,
            source: source,
            updatedAt: updatedAt
        )
    }
}

public struct ChorusSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var loopChorus: Bool
    public var fadeEnabled: Bool
    public var fadeDuration: Double
    public var hotKeysEnabled: Bool
    public var defaultStartPercent: Double
    public var defaultLengthSeconds: Double
    public var leadInSeconds: Double
    public var tailOutSeconds: Double
    public var prefetchCount: Int
    public var language: AppLanguage
    /// Custom global hotkey bindings keyed by `HotKeyAction.rawValue` (nil value = unbound).
    public var hotKeyBindings: [String: HotKeyBinding]

    public static var defaultHotKeyBindings: [String: HotKeyBinding] {
        var map: [String: HotKeyBinding] = [:]
        for action in HotKeyAction.allCases {
            map[action.rawValue] = action.defaultBinding
        }
        return map
    }

    public init(
        enabled: Bool = true,
        loopChorus: Bool = false,
        fadeEnabled: Bool = true,
        fadeDuration: Double = 1.2,
        hotKeysEnabled: Bool = true,
        defaultStartPercent: Double = 0.32,
        defaultLengthSeconds: Double = 40.0,
        leadInSeconds: Double = 0.0,
        tailOutSeconds: Double = 0.0,
        prefetchCount: Int = 5,
        language: AppLanguage = .zh,
        hotKeyBindings: [String: HotKeyBinding] = ChorusSettings.defaultHotKeyBindings
    ) {
        self.enabled = enabled
        self.loopChorus = loopChorus
        self.fadeEnabled = fadeEnabled
        self.fadeDuration = fadeDuration
        self.hotKeysEnabled = hotKeysEnabled
        self.defaultStartPercent = defaultStartPercent
        self.defaultLengthSeconds = defaultLengthSeconds
        self.leadInSeconds = leadInSeconds
        self.tailOutSeconds = tailOutSeconds
        self.prefetchCount = prefetchCount
        self.language = language
        self.hotKeyBindings = hotKeyBindings
    }

    /// Backward-compatible decoder so existing v1.0/v1.1 chorus_db.json files upgrade seamlessly.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.loopChorus = try c.decodeIfPresent(Bool.self, forKey: .loopChorus) ?? false
        self.fadeEnabled = try c.decodeIfPresent(Bool.self, forKey: .fadeEnabled) ?? true
        self.fadeDuration = try c.decodeIfPresent(Double.self, forKey: .fadeDuration) ?? 1.2
        self.hotKeysEnabled = try c.decodeIfPresent(Bool.self, forKey: .hotKeysEnabled) ?? true
        self.defaultStartPercent = try c.decodeIfPresent(Double.self, forKey: .defaultStartPercent) ?? 0.32
        self.defaultLengthSeconds = try c.decodeIfPresent(Double.self, forKey: .defaultLengthSeconds) ?? 40.0
        self.leadInSeconds = try c.decodeIfPresent(Double.self, forKey: .leadInSeconds) ?? 0.0
        self.tailOutSeconds = try c.decodeIfPresent(Double.self, forKey: .tailOutSeconds) ?? 0.0
        self.prefetchCount = try c.decodeIfPresent(Int.self, forKey: .prefetchCount) ?? 5
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .zh
        if let saved = try c.decodeIfPresent([String: HotKeyBinding].self, forKey: .hotKeyBindings) {
            self.hotKeyBindings = saved
        } else {
            self.hotKeyBindings = Self.defaultHotKeyBindings
        }
    }

    public func binding(for action: HotKeyAction) -> HotKeyBinding? {
        hotKeyBindings[action.rawValue]
    }

    public func estimateWindow(for duration: Double) -> ChorusWindow {
        let start = max(0.0, min(duration * defaultStartPercent, max(0.0, duration - 12.0)))
        let end = min(start + defaultLengthSeconds, max(start + 8.0, duration - 1.0))
        return ChorusWindow(start: start, end: min(end, duration), source: .estimate)
    }

    public func effectiveWindow(from raw: ChorusWindow, trackDuration: Double) -> ChorusWindow {
        raw.applyingPadding(leadIn: leadInSeconds, tailOut: tailOutSeconds, trackDuration: trackDuration)
    }
}

public enum TimeFormatting {
    /// Supports "95", "95.5", "1:35", "1:35.2", "0:01:35"
    public static func parse(_ raw: String) throws -> Double {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty else {
            throw TimeParseError.empty
        }
        if trimmed.contains(":") {
            let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
            if parts.count == 2,
               let m = Double(parts[0]),
               let s = Double(parts[1]),
               m >= 0, s >= 0 {
                return m * 60.0 + s
            }
            if parts.count == 3,
               let h = Double(parts[0]),
               let m = Double(parts[1]),
               let s = Double(parts[2]),
               h >= 0, m >= 0, s >= 0 {
                return h * 3600.0 + m * 60.0 + s
            }
            throw TimeParseError.invalidFormat(raw)
        }
        guard let seconds = Double(trimmed), seconds >= 0, seconds.isFinite else {
            throw TimeParseError.invalidFormat(raw)
        }
        return seconds
    }

    public static func format(_ seconds: Double) -> String {
        let clamped = max(0.0, seconds.isFinite ? seconds : 0.0)
        let mins = Int(clamped) / 60
        let secs = clamped - Double(mins * 60)
        return String(format: "%d:%04.1f", mins, secs)
    }

    public static func formatWhole(_ seconds: Double) -> String {
        let clamped = max(0.0, seconds.isFinite ? seconds : 0.0)
        let total = Int(clamped.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

public enum TimeParseError: LocalizedError {
    case empty
    case invalidFormat(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "时间不能为空 / Time cannot be empty"
        case .invalidFormat(let val):
            return "无法解析时间格式 / Invalid time format: \(val)"
        }
    }
}
