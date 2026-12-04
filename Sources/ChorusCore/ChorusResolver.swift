import Foundation

public struct PrefetchProgress: Sendable, Equatable {
    public let ready: Int
    public let total: Int
    public let isRunning: Bool

    public init(ready: Int, total: Int, isRunning: Bool) {
        self.ready = ready
        self.total = total
        self.isRunning = isRunning
    }
}

public actor ChorusResolver {
    private let store: ChorusStore
    private let seed: HotChorusSeed
    private let netease: NeteaseClient
    private let lrclib: LRCLIBClient
    private var inFlight: [String: Task<ChorusWindow, Never>] = [:]

    public init(
        store: ChorusStore,
        seed: HotChorusSeed = .shared,
        netease: NeteaseClient = NeteaseClient(),
        lrclib: LRCLIBClient = LRCLIBClient()
    ) {
        self.store = store
        self.seed = seed
        self.netease = netease
        self.lrclib = lrclib
    }

    public var seedCount: Int {
        seed.entryCount
    }

    /// Fast 0ms local lookup (P0 manual -> P1 local cache -> P1.5 bundled hot-songs seed) without hitting the network.
    public func fastLookup(for track: TrackInfo) async -> ChorusWindow? {
        if let manual = await store.lookupManual(for: track) {
            return manual
        }
        switch await store.lookupCache(for: track) {
        case .hit(let cached):
            return cached
        case .recentMiss:
            let settings = await store.getSettings()
            return settings.estimateWindow(for: track.duration)
        case .absent:
            break
        }
        if let seedHit = seed.lookup(for: track) {
            return seedHit
        }
        return nil
    }

    /// Full multi-tier resolution:
    /// P0 Manual -> P1 Local Cache -> P1.5 Bundled Hot Seed -> P2 Netease Chorus -> P3 LRCLIB Synced Lyrics -> P4 Estimate.
    public func resolve(for track: TrackInfo, forceRefresh: Bool = false) async -> ChorusWindow {
        if !forceRefresh {
            if let fast = await fastLookup(for: track) {
                return fast
            }
        } else {
            await store.clearCacheEntry(for: track)
        }

        let key = track.trackKey
        if !forceRefresh, let existing = inFlight[key] {
            return await existing.value
        }

        let task = Task<ChorusWindow, Never> {
            // Tier 2: Netease Cloud Music chorus API
            if let ncm = await netease.fetchChorus(for: track) {
                let clamped = ncm.clamped(to: track.duration)
                await store.saveCacheHit(for: track, window: clamped)
                return clamped
            }

            // Tier 3: LRCLIB synced lyrics repeated-block detector
            if let lrc = await lrclib.fetchChorus(for: track) {
                let clamped = lrc.clamped(to: track.duration)
                await store.saveCacheHit(for: track, window: clamped)
                return clamped
            }

            // Tier 4: Negative cache + percentage estimate fallback
            await store.saveCacheMiss(for: track)
            let settings = await store.getSettings()
            return settings.estimateWindow(for: track.duration)
        }

        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    /// Background lookahead prefetcher for upcoming tracks in the current playlist.
    /// Skips tracks already available in P0/P1/P1.5 and gently resolves the rest (concurrency <= 2)
    /// so switching to the next track hits local cache in 0ms.
    public func prefetch(
        tracks: [TrackInfo],
        onProgress: (@Sendable (PrefetchProgress) -> Void)? = nil
    ) async -> PrefetchProgress {
        let eligible = tracks.filter(\.isEligibleForChorus)
        let total = eligible.count
        guard total > 0 else {
            let done = PrefetchProgress(ready: 0, total: 0, isRunning: false)
            onProgress?(done)
            return done
        }

        var ready = 0
        var toFetch: [TrackInfo] = []
        for track in eligible {
            if await fastLookup(for: track) != nil {
                ready += 1
            } else {
                toFetch.append(track)
            }
        }

        onProgress?(PrefetchProgress(ready: ready, total: total, isRunning: !toFetch.isEmpty))
        if toFetch.isEmpty {
            return PrefetchProgress(ready: ready, total: total, isRunning: false)
        }

        // Process sequentially in small pairs (2 at a time) so we stay polite to APIs and respect cancellation.
        var idx = 0
        while idx < toFetch.count {
            if Task.isCancelled { break }
            let batchEnd = min(idx + 2, toFetch.count)
            let batch = Array(toFetch[idx..<batchEnd])

            await withTaskGroup(of: Void.self) { group in
                for item in batch {
                    group.addTask {
                        if Task.isCancelled { return }
                        _ = await self.resolve(for: item, forceRefresh: false)
                    }
                }
            }

            if Task.isCancelled { break }
            ready += batch.count
            onProgress?(PrefetchProgress(ready: min(ready, total), total: total, isRunning: batchEnd < toFetch.count))
            idx = batchEnd
        }

        let finalState = PrefetchProgress(ready: min(ready, total), total: total, isRunning: false)
        onProgress?(finalState)
        return finalState
    }
}
