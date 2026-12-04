import Foundation

public struct LRCLIBClient: Sendable {
    private let http: HTTPClient
    private let timeout: TimeInterval

    private static let headers: [String: String] = [
        "User-Agent": "AppleMusicChorus/1.2.0 (https://github.com/xavier2883/AppleMusicChorus)"
    ]

    public init(http: HTTPClient = URLSessionHTTPClient(), timeout: TimeInterval = 4.0) {
        self.http = http
        self.timeout = timeout
    }

    public func fetchChorus(for track: TrackInfo) async -> ChorusWindow? {
        if let synced = await fetchExactSyncedLyrics(for: track),
           let window = LRCLIBChorusDetector.detectChorus(syncedLyrics: synced, trackDuration: track.duration) {
            return window
        }

        if let synced = await searchSyncedLyrics(for: track),
           let window = LRCLIBChorusDetector.detectChorus(syncedLyrics: synced, trackDuration: track.duration) {
            return window
        }

        return nil
    }

    private func fetchExactSyncedLyrics(for track: TrackInfo) async -> String? {
        var comps = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "track_name", value: track.name),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))
        ]
        if !track.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: track.album))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }

        guard let (data, status) = try? await http.get(url: url, headers: Self.headers, timeout: timeout),
              status == 200,
              let record = try? JSONDecoder().decode(LRCLIBRecord.self, from: data),
              let synced = record.syncedLyrics,
              !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        if let dur = record.duration, abs(dur - track.duration) > 6.0 {
            return nil
        }
        return synced
    }

    private func searchSyncedLyrics(for track: TrackInfo) async -> String? {
        let cleanTitle = TextNormalizer.cleanBaseTitle(track.name)
        let simpArtist = TextNormalizer.toSimplifiedChinese(track.artist)

        var comps = URLComponents(string: "https://lrclib.net/api/search")
        comps?.queryItems = [
            URLQueryItem(name: "track_name", value: cleanTitle),
            URLQueryItem(name: "artist_name", value: simpArtist)
        ]
        guard let url = comps?.url else { return nil }

        guard let (data, status) = try? await http.get(url: url, headers: Self.headers, timeout: timeout),
              status == 200,
              let records = try? JSONDecoder().decode([LRCLIBRecord].self, from: data) else {
            return nil
        }

        let targetTags = TextNormalizer.detectVersionTags(track.name)
        var best: (synced: String, score: Double)?

        for rec in records {
            guard let synced = rec.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            if let dur = rec.duration, abs(dur - track.duration) > 5.0 {
                continue
            }
            let candArtist = rec.artistName ?? ""
            let candTrack = rec.trackName ?? ""

            guard TextNormalizer.artistsMatch(
                trackArtist: track.artist,
                candidateArtists: [candArtist],
                candidateTitle: candTrack
            ) else {
                continue
            }

            let unwanted = TextNormalizer.detectVersionTags(candTrack).subtracting(targetTags)
            if !unwanted.isEmpty { continue }

            let titleSim = TextNormalizer.titleSimilarity(trackTitle: track.name, candidateTitle: candTrack)
            guard titleSim >= 0.70 else { continue }

            let durDiff = rec.duration.map { abs($0 - track.duration) } ?? 2.0
            let score = titleSim * 10.0 - durDiff * 0.7
            if best == nil || score > best!.score {
                best = (synced, score)
            }
        }

        return best?.synced
    }

    private struct LRCLIBRecord: Decodable {
        let id: Int?
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let syncedLyrics: String?
    }
}
