import Foundation

public struct NeteaseClient: Sendable {
    private let http: HTTPClient
    private let timeout: TimeInterval

    private static let headers: [String: String] = [
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
        "Referer": "https://music.163.com/"
    ]

    public init(http: HTTPClient = URLSessionHTTPClient(), timeout: TimeInterval = 3.5) {
        self.http = http
        self.timeout = timeout
    }

    public func fetchChorus(for track: TrackInfo) async -> ChorusWindow? {
        let candidates = await searchCandidates(for: track)
        guard !candidates.isEmpty else { return nil }

        let ids = candidates.prefix(3).map(\.id)
        let chorusMap = await fetchChorusIntervals(ids: ids)
        guard !chorusMap.isEmpty else { return nil }

        // Prefer highest-scored matching candidate that has a valid chorus interval
        for cand in candidates.prefix(3) {
            guard let item = chorusMap[cand.id] else { continue }
            let startSec = Double(item.startTime) / 1000.0
            let endSec = Double(item.endTime) / 1000.0
            guard validateInterval(start: startSec, end: endSec, duration: track.duration) else { continue }

            let clampedEnd = min(endSec, max(startSec + 10.0, track.duration - 0.5))
            return ChorusWindow(
                start: round(startSec * 100) / 100,
                end: round(clampedEnd * 100) / 100,
                source: .netease
            )
        }

        return nil
    }

    private func searchCandidates(for track: TrackInfo) async -> [ScoredCandidate] {
        let query = "\(TextNormalizer.cleanBaseTitle(track.name)) \(TextNormalizer.toSimplifiedChinese(track.artist))"
        var comps = URLComponents(string: "https://music.163.com/api/cloudsearch/pc")
        comps?.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "8")
        ]
        guard let url = comps?.url else { return [] }

        guard let (data, status) = try? await http.get(url: url, headers: Self.headers, timeout: timeout),
              status == 200,
              let decoded = try? JSONDecoder().decode(SearchResponse.self, from: data),
              let songs = decoded.result?.songs else {
            return []
        }

        return Self.rankCandidates(songs: songs, for: track)
    }

    private func fetchChorusIntervals(ids: [Int]) async -> [Int: ChorusItem] {
        guard !ids.isEmpty else { return [:] }
        let idsParam = "[\(ids.map(String.init).joined(separator: ","))]"
        var comps = URLComponents(string: "https://music.163.com/api/song/chorus")
        comps?.queryItems = [URLQueryItem(name: "ids", value: idsParam)]
        guard let url = comps?.url else { return [:] }

        guard let (data, status) = try? await http.get(url: url, headers: Self.headers, timeout: timeout),
              status == 200,
              let decoded = try? JSONDecoder().decode(ChorusResponse.self, from: data),
              decoded.code == 200 else {
            return [:]
        }

        let items = decoded.chorus ?? decoded.data ?? []
        var map: [Int: ChorusItem] = [:]
        for item in items {
            if let existing = map[item.id] {
                if (item.ugcLocked ?? 0) > (existing.ugcLocked ?? 0) {
                    map[item.id] = item
                }
            } else {
                map[item.id] = item
            }
        }
        return map
    }

    static func rankCandidates(songs: [SongItem], for track: TrackInfo) -> [ScoredCandidate] {
        let targetTags = TextNormalizer.detectVersionTags(track.name)
        var results: [ScoredCandidate] = []

        for song in songs {
            let candDur = Double(song.dt) / 1000.0
            let durDiff = abs(candDur - track.duration)
            guard durDiff <= 4.0 else { continue }

            let candArtists = song.ar.map(\.name)
            guard TextNormalizer.artistsMatch(
                trackArtist: track.artist,
                candidateArtists: candArtists,
                candidateTitle: song.name
            ) else {
                continue
            }

            let candTags = TextNormalizer.detectVersionTags(song.name)
            // Reject Live / Remix / Cover / Instrumental / MV unless the source track itself has those tags
            let unwantedTags = candTags.subtracting(targetTags)
            if !unwantedTags.isEmpty { continue }

            let titleSim = TextNormalizer.titleSimilarity(trackTitle: track.name, candidateTitle: song.name)
            guard titleSim >= 0.70 else { continue }

            let score = titleSim * 10.0 - durDiff * 0.8
            results.append(ScoredCandidate(id: song.id, score: score))
        }

        return results.sorted { $0.score > $1.score }
    }

    private func validateInterval(start: Double, end: Double, duration: Double) -> Bool {
        guard start.isFinite, end.isFinite else { return false }
        guard start >= 0, end > start else { return false }
        let span = end - start
        guard span >= 12.0, span <= 120.0 else { return false }
        guard start < duration - 8.0, end <= duration + 3.0 else { return false }
        return true
    }

    struct ScoredCandidate {
        let id: Int
        let score: Double
    }

    struct SearchResponse: Decodable {
        let code: Int?
        let result: SearchResult?
    }

    struct SearchResult: Decodable {
        let songs: [SongItem]?
    }

    struct SongItem: Decodable {
        let id: Int
        let name: String
        let dt: Int
        let ar: [ArtistItem]
    }

    struct ArtistItem: Decodable {
        let name: String
    }

    struct ChorusResponse: Decodable {
        let code: Int
        let chorus: [ChorusItem]?
        let data: [ChorusItem]?
    }

    struct ChorusItem: Decodable {
        let id: Int
        let startTime: Int
        let endTime: Int
        let ugcLocked: Int?
    }
}
