import Foundation

public struct StoredMark: Codable, Sendable, Equatable {
    public var name: String
    public var artist: String
    public var duration: Double
    public var persistentID: String?
    public var start: Double
    public var end: Double
    public var updatedAt: Date

    public init(
        name: String,
        artist: String,
        duration: Double,
        persistentID: String? = nil,
        start: Double,
        end: Double,
        updatedAt: Date = Date()
    ) {
        self.name = name
        self.artist = artist
        self.duration = duration
        self.persistentID = persistentID
        self.start = start
        self.end = end
        self.updatedAt = updatedAt
    }

    public var window: ChorusWindow {
        ChorusWindow(start: start, end: end, source: .manual, updatedAt: updatedAt)
    }
}

public struct CachedRemoteEntry: Codable, Sendable, Equatable {
    public var start: Double?
    public var end: Double?
    public var source: ChorusSource?
    public var isMiss: Bool
    public var updatedAt: Date

    public static func hit(_ window: ChorusWindow) -> CachedRemoteEntry {
        CachedRemoteEntry(
            start: window.start,
            end: window.end,
            source: window.source,
            isMiss: false,
            updatedAt: Date()
        )
    }

    public static func miss() -> CachedRemoteEntry {
        CachedRemoteEntry(start: nil, end: nil, source: nil, isMiss: true, updatedAt: Date())
    }

    public var window: ChorusWindow? {
        guard !isMiss, let start, let end, let source else { return nil }
        return ChorusWindow(start: start, end: end, source: source, updatedAt: updatedAt)
    }
}

public struct StoreSnapshot: Codable, Sendable {
    public var schemaVersion: Int = 2
    public var settings: ChorusSettings = ChorusSettings()
    public var manualMarks: [String: StoredMark] = [:]
    public var persistentIDToTrackKey: [String: String] = [:]
    public var remoteCache: [String: CachedRemoteEntry] = [:]
    public var migratedLegacyPythonDB: Bool = false

    public init() {}
}

public struct StoreStats: Sendable, Equatable {
    public let manualCount: Int
    public let cacheHitCount: Int
    public let cacheMissCount: Int

    public init(manualCount: Int = 0, cacheHitCount: Int = 0, cacheMissCount: Int = 0) {
        self.manualCount = manualCount
        self.cacheHitCount = cacheHitCount
        self.cacheMissCount = cacheMissCount
    }
}

public actor ChorusStore {
    public static let defaultFileURL: URL = {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("AppleMusicChorus", isDirectory: true)
            .appendingPathComponent("chorus_db.json")
    }()

    public static let legacyPythonDBURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".apple_music_chorus.json")
    }()

    private let fileURL: URL
    private let legacyURL: URL?
    private let missTTL: TimeInterval
    private var snapshot: StoreSnapshot

    public init(
        fileURL: URL = ChorusStore.defaultFileURL,
        legacyURL: URL? = ChorusStore.legacyPythonDBURL,
        missTTL: TimeInterval = 7 * 24 * 3600
    ) {
        self.fileURL = fileURL
        self.legacyURL = legacyURL
        self.missTTL = missTTL
        self.snapshot = Self.loadFromDisk(fileURL: fileURL)

        if !self.snapshot.migratedLegacyPythonDB, let legacyURL {
            if Self.importLegacyPythonDB(from: legacyURL, into: &self.snapshot) {
                self.snapshot.migratedLegacyPythonDB = true
                Self.saveToDisk(self.snapshot, fileURL: fileURL)
            }
        }
    }

    // MARK: - Settings

    public func getSettings() -> ChorusSettings {
        snapshot.settings
    }

    public func updateSettings(_ newSettings: ChorusSettings) {
        snapshot.settings = newSettings
        persist()
    }

    // MARK: - Manual Marks (P0)

    public func lookupManual(for track: TrackInfo) -> ChorusWindow? {
        if let mark = snapshot.manualMarks[track.trackKey] {
            if !track.persistentID.isEmpty && snapshot.persistentIDToTrackKey[track.persistentID] != track.trackKey {
                snapshot.persistentIDToTrackKey[track.persistentID] = track.trackKey
            }
            return mark.window.clamped(to: track.duration, fallbackLength: snapshot.settings.defaultLengthSeconds)
        }
        // Check adjacent duration buckets (±2s) to avoid bucket boundary straddling
        for altKey in TextNormalizer.neighborTrackKeys(name: track.name, artist: track.artist, duration: track.duration) {
            if let mark = snapshot.manualMarks[altKey] {
                return mark.window.clamped(to: track.duration, fallbackLength: snapshot.settings.defaultLengthSeconds)
            }
        }
        if !track.persistentID.isEmpty,
           let mappedKey = snapshot.persistentIDToTrackKey[track.persistentID],
           let mark = snapshot.manualMarks[mappedKey] {
            if mark.duration <= 0 && track.duration > 0 && mappedKey != track.trackKey {
                var upgraded = mark
                upgraded.duration = track.duration
                upgraded.persistentID = track.persistentID
                snapshot.manualMarks[track.trackKey] = upgraded
                snapshot.manualMarks.removeValue(forKey: mappedKey)
                snapshot.persistentIDToTrackKey[track.persistentID] = track.trackKey
                persist()
                return upgraded.window.clamped(to: track.duration, fallbackLength: snapshot.settings.defaultLengthSeconds)
            }
            return mark.window.clamped(to: track.duration, fallbackLength: snapshot.settings.defaultLengthSeconds)
        }
        // Fallback for migrated legacy entries keyed directly by persistentID (where duration was unknown)
        if !track.persistentID.isEmpty,
           let mark = snapshot.manualMarks[track.persistentID] {
            var upgraded = mark
            upgraded.duration = track.duration
            upgraded.persistentID = track.persistentID
            snapshot.manualMarks[track.trackKey] = upgraded
            snapshot.manualMarks.removeValue(forKey: track.persistentID)
            snapshot.persistentIDToTrackKey[track.persistentID] = track.trackKey
            persist()
            return upgraded.window.clamped(to: track.duration, fallbackLength: snapshot.settings.defaultLengthSeconds)
        }
        return nil
    }

    public func saveManualMark(for track: TrackInfo, start: Double, end: Double) -> ChorusWindow {
        let clamped = ChorusWindow(start: start, end: end, source: .manual)
            .clamped(to: track.duration, fallbackLength: snapshot.settings.defaultLengthSeconds)
        let record = StoredMark(
            name: track.name,
            artist: track.artist,
            duration: track.duration,
            persistentID: track.persistentID,
            start: round(clamped.start * 100) / 100,
            end: round(clamped.end * 100) / 100
        )
        snapshot.manualMarks[track.trackKey] = record
        if !track.persistentID.isEmpty {
            snapshot.persistentIDToTrackKey[track.persistentID] = track.trackKey
            snapshot.manualMarks.removeValue(forKey: track.persistentID)
        }
        persist()
        return record.window
    }

    public func clearManualMark(for track: TrackInfo) -> Bool {
        var removed = false
        if snapshot.manualMarks.removeValue(forKey: track.trackKey) != nil {
            removed = true
        }
        if !track.persistentID.isEmpty {
            if let mapped = snapshot.persistentIDToTrackKey.removeValue(forKey: track.persistentID) {
                if snapshot.manualMarks.removeValue(forKey: mapped) != nil {
                    removed = true
                }
            }
            if snapshot.manualMarks.removeValue(forKey: track.persistentID) != nil {
                removed = true
            }
        }
        if removed {
            persist()
        }
        return removed
    }

    // MARK: - Remote Cache (P1)

    public enum CacheLookup: Sendable, Equatable {
        case hit(ChorusWindow)
        case recentMiss
        case absent
    }

    public func lookupCache(for track: TrackInfo) -> CacheLookup {
        let candidateKeys = [track.trackKey] + TextNormalizer.neighborTrackKeys(
            name: track.name,
            artist: track.artist,
            duration: track.duration
        )
        for key in candidateKeys {
            guard let entry = snapshot.remoteCache[key] else { continue }
            if entry.isMiss {
                if Date().timeIntervalSince(entry.updatedAt) < missTTL {
                    return .recentMiss
                } else {
                    snapshot.remoteCache.removeValue(forKey: key)
                    continue
                }
            }
            if let win = entry.window {
                return .hit(win.clamped(to: track.duration, fallbackLength: snapshot.settings.defaultLengthSeconds))
            }
        }
        return .absent
    }

    public func saveCacheHit(for track: TrackInfo, window: ChorusWindow) {
        snapshot.remoteCache[track.trackKey] = .hit(window)
        persist()
    }

    public func saveCacheMiss(for track: TrackInfo) {
        snapshot.remoteCache[track.trackKey] = .miss()
        persist()
    }

    public func clearCacheEntry(for track: TrackInfo) {
        if snapshot.remoteCache.removeValue(forKey: track.trackKey) != nil {
            persist()
        }
    }

    public func clearAllRemoteCache() {
        snapshot.remoteCache.removeAll()
        persist()
    }

    public func stats() -> StoreStats {
        let hits = snapshot.remoteCache.values.filter { !$0.isMiss }.count
        let misses = snapshot.remoteCache.values.filter { $0.isMiss }.count
        return StoreStats(
            manualCount: snapshot.manualMarks.count,
            cacheHitCount: hits,
            cacheMissCount: misses
        )
    }

    // MARK: - Persistence

    private func persist() {
        Self.saveToDisk(snapshot, fileURL: fileURL)
    }

    private static func loadFromDisk(fileURL: URL) -> StoreSnapshot {
        guard let data = try? Data(contentsOf: fileURL) else {
            return StoreSnapshot()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(StoreSnapshot.self, from: data)) ?? StoreSnapshot()
    }

    private static func saveToDisk(_ snapshot: StoreSnapshot, fileURL: URL) {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        // Atomic write prevents JSON corruption on crash or abrupt quit
        try? data.write(to: fileURL, options: .atomic)
    }

    private struct LegacyPythonEntry: Decodable {
        let name: String?
        let artist: String?
        let start: Double?
        let end: Double?
    }

    private static func importLegacyPythonDB(from url: URL, into snapshot: inout StoreSnapshot) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let legacy = try? JSONDecoder().decode([String: LegacyPythonEntry].self, from: data) else {
            return false
        }
        var importedAny = false
        for (pid, entry) in legacy {
            guard let start = entry.start else { continue }
            let end = entry.end ?? (start + snapshot.settings.defaultLengthSeconds)
            guard end > start else { continue }
            snapshot.manualMarks[pid] = StoredMark(
                name: entry.name ?? "",
                artist: entry.artist ?? "",
                duration: 0,
                persistentID: pid,
                start: start,
                end: end
            )
            snapshot.persistentIDToTrackKey[pid] = pid
            importedAny = true
        }
        return importedAny
    }
}
