import Foundation

/// Lightweight (~19 KB) bundled verified chorus cache for popular songs.
/// Loaded once into an in-memory dictionary (< 100 KB RAM) for 0ms instant first-track hits.
public final class HotChorusSeed: Sendable {
    public static let shared = HotChorusSeed()

    private struct SeedInterval: Sendable {
        let start: Double
        let end: Double
    }

    private let index: [String: SeedInterval]
    public let entryCount: Int

    public init(jsonURL: URL? = nil) {
        let resolvedURL = jsonURL
            ?? Bundle.main.url(forResource: "hot_chorus_seed", withExtension: "json")
            ?? Self.moduleResourceURL()

        guard let url = resolvedURL,
              let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = raw["entries"] as? [[Any]] else {
            self.index = [:]
            self.entryCount = 0
            return
        }

        var map: [String: SeedInterval] = [:]
        map.reserveCapacity(entries.count * 2)
        var validCount = 0

        for item in entries {
            guard item.count >= 5,
                  let name = item[0] as? String,
                  let artist = item[1] as? String,
                  let dur = Self.asDouble(item[2]),
                  let start = Self.asDouble(item[3]),
                  let end = Self.asDouble(item[4]),
                  end > start + 8.0 else {
                continue
            }

            let interval = SeedInterval(start: start, end: end)
            let primaryKey = TextNormalizer.canonicalTrackKey(name: name, artist: artist, duration: dur)
            if map[primaryKey] == nil {
                map[primaryKey] = interval
            }

            // Also index under primary artist for collaborations (e.g. "Artist A, Artist B")
            let artists = TextNormalizer.splitArtists(artist)
            if artists.count > 1, let firstArtist = artists.first {
                let firstKey = TextNormalizer.canonicalTrackKey(name: name, artist: firstArtist, duration: dur)
                if map[firstKey] == nil {
                    map[firstKey] = interval
                }
            }
            validCount += 1
        }

        self.index = map
        self.entryCount = validCount
    }

    public func lookup(for track: TrackInfo) -> ChorusWindow? {
        guard !index.isEmpty else { return nil }

        let primaryKeys = [track.trackKey] + TextNormalizer.neighborTrackKeys(
            name: track.name,
            artist: track.artist,
            duration: track.duration
        )
        for key in primaryKeys {
            if let hit = index[key] {
                return ChorusWindow(start: hit.start, end: hit.end, source: .seed)
                    .clamped(to: track.duration)
            }
        }

        // Try matching by primary artist if track lists featuring artists
        let artists = TextNormalizer.splitArtists(track.artist)
        if artists.count > 1, let firstArtist = artists.first {
            let altKeys = [TextNormalizer.canonicalTrackKey(name: track.name, artist: firstArtist, duration: track.duration)]
                + TextNormalizer.neighborTrackKeys(name: track.name, artist: firstArtist, duration: track.duration)
            for key in altKeys {
                if let hit = index[key] {
                    return ChorusWindow(start: hit.start, end: hit.end, source: .seed)
                        .clamped(to: track.duration)
                }
            }
        }

        return nil
    }

    private static func asDouble(_ val: Any) -> Double? {
        if let d = val as? Double { return d }
        if let i = val as? Int { return Double(i) }
        if let n = val as? NSNumber { return n.doubleValue }
        return nil
    }

    private static func moduleResourceURL() -> URL? {
        // Safely locate SwiftPM resource bundle without crashing if absent in custom distributions
        let bundleName = "AppleMusicChorus_ChorusCore.bundle"
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent(bundleName),
            Bundle.main.bundleURL.appendingPathComponent(bundleName),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(bundleName),
            Bundle(for: HotChorusSeed.self).resourceURL?.appendingPathComponent(bundleName),
            Bundle(for: HotChorusSeed.self).bundleURL.appendingPathComponent(bundleName),
            Bundle(for: HotChorusSeed.self).bundleURL.deletingLastPathComponent().appendingPathComponent(bundleName)
        ]
        for candidate in candidates.compactMap({ $0 }) {
            if let bundle = Bundle(url: candidate),
               let url = bundle.url(forResource: "hot_chorus_seed", withExtension: "json") {
                return url
            }
        }
        return nil
    }
}
