import Foundation
import Testing
@testable import ChorusCore

final class MockHTTPClient: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (URL) -> (Data, Int)
    private var requestedURLs: [URL] = []

    init(handler: @escaping (URL) -> (Data, Int)) {
        self.handler = handler
    }

    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requestedURLs.count
    }

    func get(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (Data, Int) {
        let fn: (URL) -> (Data, Int) = lock.withLock {
            requestedURLs.append(url)
            return handler
        }
        return fn(url)
    }
}

@Suite("ChorusCore Tests")
struct ChorusCoreTests {
    // MARK: - TextNormalizer Tests

    @Test("Traditional/Simplified normalization and cover rejection")
    func traditionalSimplifiedAndCoverRejection() {
        #expect(TextNormalizer.toSimplifiedChinese("周杰倫") == "周杰伦")
        #expect(TextNormalizer.normalize("陳奕迅") == TextNormalizer.normalize("陈奕迅"))

        // Reject cover even when title mentions "原唱 周杰伦"
        #expect(!TextNormalizer.artistsMatch(
            trackArtist: "周杰伦",
            candidateArtists: ["RyaVocal"],
            candidateTitle: "晴天 (原唱 周杰伦)"
        ))

        // Accept legitimate Traditional/Simplified match
        #expect(TextNormalizer.artistsMatch(
            trackArtist: "陳奕迅",
            candidateArtists: ["陈奕迅"],
            candidateTitle: "十年 (国语版)"
        ))

        // Version tags should detect live/remix/mv but NOT match "deliver" as "live"
        #expect(TextNormalizer.detectVersionTags("十年 (Live)").contains("live"))
        #expect(TextNormalizer.detectVersionTags("七里香 (MV版)").contains("mv"))
        #expect(!TextNormalizer.detectVersionTags("Deliver Us").contains("live"))
    }

    @Test("Time parsing and formatting")
    func timeFormattingParseAndFormat() throws {
        #expect(abs((try TimeFormatting.parse("95.5")) - 95.5) < 0.001)
        #expect(abs((try TimeFormatting.parse("1:35")) - 95.0) < 0.001)
        #expect(abs((try TimeFormatting.parse("1：35.2")) - 95.2) < 0.001)
        #expect(TimeFormatting.format(95.2) == "1:35.2")
        #expect(TimeFormatting.formatWhole(95.9) == "1:35")
    }

    // MARK: - LRCLIB Chorus Detection Tests

    @Test("LRCLIB detector smartly splits Qing Tian pre-chorus + chorus")
    func lrcDetectorQingTianSmartSplit() throws {
        let qingTianLRC = """
        [00:01.00] 作词：周杰伦
        [00:03.00] 作曲：周杰伦
        [00:29.36] 故事的小黃花
        [00:32.77] 從出生那年就飄著
        [00:36.15] 童年的盪鞦韆
        [00:39.66] 隨記憶一直晃到現在
        [00:49.63] 吹著前奏望著天空
        [00:53.00] 我想起花瓣試著掉落
        [00:56.57] 為妳翹課的那一天 花落的那一天
        [01:00.55] 教室的那一間 我怎麼看不見
        [01:04.02] 消失的下雨天 我好想再淋一遍
        [01:09.80] 沒想到失去的勇氣我還留著
        [01:15.86] 好想再問一遍 妳會等待還是離開
        [01:24.81] 颳風這天 我試過握著妳手
        [01:30.47] 但偏偏 雨漸漸 大到我看妳不見
        [01:38.81] 還要多久 我才能在妳身邊
        [01:45.46] 等到放晴的那天 也許我會比較好一點
        [01:52.98] 從前從前 有個人愛妳很久
        [01:58.49] 但偏偏 風漸漸 把距離吹得好遠
        [02:06.77] 好不容易 又能再多愛一天
        [02:13.30] 但故事的最後妳好像還是說了拜拜
        [02:22.41]
        [02:34.63] 為妳翹課的那一天 花落的那一天
        [02:38.61] 教室的那一間 我怎麼看不見
        [02:42.12] 消失的下雨天 我好想再淋一遍
        [02:48.08] 沒想到失去的勇氣我還留著
        [02:54.00] 好想再問一遍 妳會等待還是離開
        [03:02.85] 颳風這天 我試過握著妳手
        [03:08.75] 但偏偏 雨漸漸 大到我看妳不見
        [03:16.75] 還要多久 我才能在妳身邊
        [03:23.45] 等到放晴的那天 也許我會比較好一點
        [03:30.98] 從前從前 有個人愛妳很久
        [03:36.92] 但偏偏 風漸漸 把距離吹得好遠
        [03:44.92] 好不容易 又能再多愛一天
        [03:51.43] 但故事的最後妳好像還是說了拜拜
        """

        let win = try #require(LRCLIBChorusDetector.detectChorus(syncedLyrics: qingTianLRC, trackDuration: 269.0))
        #expect(win.source == .lrclib)
        // Smart split at the 8.95s vocal pause before "颳風這天" (1:24.81) through empty boundary (2:22.41)
        #expect(abs(win.start - 84.81) < 0.5)
        #expect(abs(win.end - 142.41) < 1.0)
    }

    @Test("LRCLIB detector expands multi-timestamp compressed LRC")
    func lrcDetectorMultiTimestampCompressedFormat() throws {
        let compressedLRC = """
        [00:18.00] Walking down the quiet avenue tonight
        [00:25.00] Searching for a spark of fading light
        [00:48.00][01:52.00] Hold me closer when the skies turn grey
        [00:55.00][01:59.00] Never let this melody slip away
        [01:03.00][02:07.00] Dancing under neon stars until the dawn
        [01:12.00][02:16.00] Singing every word until the night is gone
        [01:21.00]
        [01:28.00] Second verse begins with a softer beat
        [01:36.00] Footsteps echo down the empty street
        [02:25.00]
        """

        let win = try #require(LRCLIBChorusDetector.detectChorus(syncedLyrics: compressedLRC, trackDuration: 185.0))
        #expect(abs(win.start - 48.0) < 0.5)
        #expect(abs(win.end - 81.0) < 1.0)
    }

    // MARK: - Multi-Source Resolver & Fallback Tests

    @Test("Netease cover rejection falls back to LRCLIB and caches by canonical trackKey")
    func neteaseCoverRejectionFallsBackToLRCLIBAndCaches() async {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dbURL = tmpDir.appendingPathComponent("db.json")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let mock = MockHTTPClient { url in
            if url.host == "music.163.com", url.path.contains("cloudsearch") {
                let json = """
                {"code":200,"result":{"songs":[{"id":2668397359,"name":"晴天 (原唱 周杰伦)","dt":270000,"ar":[{"name":"RyaVocal"}]}]}}
                """
                return (Data(json.utf8), 200)
            }
            if url.host == "lrclib.net", url.path == "/api/get" {
                let payload: [String: Any] = [
                    "id": 17788,
                    "duration": 270.0,
                    "syncedLyrics": """
                    [00:29.36] 故事的小黄花
                    [00:50.00] 吹着前奏望着天空
                    [01:00.00] 刮风这天 我试过握着你手
                    [01:08.00] 但偏偏 雨渐渐 大到我看你不见
                    [01:16.00] 还要多久 我才能在你身边
                    [01:24.00] 等到放晴的那天 也许我会比较好一点
                    [01:34.00]
                    [01:55.00] 刮风这天 我试过握着你手
                    [02:03.00] 但偏偏 雨渐渐 大到我看你不见
                    [02:11.00] 还要多久 我才能在你身边
                    [02:19.00] 等到放晴的那天 也许我会比较好一点
                    """
                ]
                let data = try! JSONSerialization.data(withJSONObject: payload)
                return (data, 200)
            }
            return (Data(), 404)
        }

        let store = ChorusStore(fileURL: dbURL, legacyURL: nil)
        let resolver = ChorusResolver(
            store: store,
            seed: HotChorusSeed(jsonURL: URL(fileURLWithPath: "/nonexistent")),
            netease: NeteaseClient(http: mock),
            lrclib: LRCLIBClient(http: mock)
        )

        let track = TrackInfo(
            persistentID: "PID1",
            name: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            duration: 269.0,
            position: 0,
            state: .playing
        )

        let win1 = await resolver.resolve(for: track)
        #expect(win1.source == .lrclib)
        #expect(abs(win1.start - 60.0) < 0.5)

        let requestCountAfterFirst = mock.requestCount

        // Different persistentID & Traditional Chinese artist -> still hits cache with 0 network calls!
        let sameSongNewPID = TrackInfo(
            persistentID: "PID_NEW_LIBRARY",
            name: "晴天",
            artist: "周杰倫",
            duration: 269.5,
            position: 0,
            state: .playing
        )
        let win2 = await resolver.resolve(for: sameSongNewPID)
        #expect(win2.source == .lrclib)
        #expect(mock.requestCount == requestCountAfterFirst)
    }

    @Test("Netease exact match selects studio original and rejects Live/Remix")
    func neteaseExactMatchRejectsLiveAndRemix() async {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dbURL = tmpDir.appendingPathComponent("db.json")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let mock = MockHTTPClient { url in
            if url.host == "music.163.com", url.path.contains("cloudsearch") {
                let json = """
                {"code":200,"result":{"songs":[
                    {"id":999,"name":"十年 (Live)","dt":206000,"ar":[{"name":"陈奕迅"}]},
                    {"id":888,"name":"十年 (DJ Remix)","dt":205000,"ar":[{"name":"陈奕迅"}]},
                    {"id":66842,"name":"十年","dt":205400,"ar":[{"name":"陈奕迅"}]}
                ]}}
                """
                return (Data(json.utf8), 200)
            }
            if url.host == "music.163.com", url.path.contains("/api/song/chorus") {
                let json = """
                {"code":200,"chorus":[{"id":66842,"startTime":60648,"endTime":95111,"ugcLocked":1}]}
                """
                return (Data(json.utf8), 200)
            }
            return (Data(), 404)
        }

        let store = ChorusStore(fileURL: dbURL, legacyURL: nil)
        let resolver = ChorusResolver(
            store: store,
            seed: HotChorusSeed(jsonURL: URL(fileURLWithPath: "/nonexistent")),
            netease: NeteaseClient(http: mock),
            lrclib: LRCLIBClient(http: mock)
        )

        let track = TrackInfo(
            persistentID: "EASON1",
            name: "十年",
            artist: "陳奕迅",
            duration: 205.0,
            position: 0,
            state: .playing
        )

        let win = await resolver.resolve(for: track)
        #expect(win.source == .netease)
        #expect(abs(win.start - 60.65) < 0.05)
        #expect(abs(win.end - 95.11) < 0.05)
    }

    @Test("Legacy Python JSON migration and canonical key promotion")
    func legacyPythonDBMigrationAndManualOverride() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let legacyURL = tmpDir.appendingPathComponent(".apple_music_chorus.json")
        let legacyJSON = """
        {
          "ABC123": { "name": "十年", "artist": "陈奕迅", "start": 60.5, "end": 95.0 }
        }
        """
        try Data(legacyJSON.utf8).write(to: legacyURL)

        let dbURL = tmpDir.appendingPathComponent("chorus_db.json")
        let store = ChorusStore(fileURL: dbURL, legacyURL: legacyURL)

        let track = TrackInfo(
            persistentID: "ABC123",
            name: "十年",
            artist: "陈奕迅",
            duration: 205.0,
            position: 0,
            state: .playing
        )

        let migrated = try #require(await store.lookupManual(for: track))
        #expect(migrated.source == .manual)
        #expect(abs(migrated.start - 60.5) < 0.01)
        #expect(abs(migrated.end - 95.0) < 0.01)

        // After promotion, even a changed persistentID still finds the manual mark via canonical trackKey
        let trackNewPID = TrackInfo(
            persistentID: "NEW_PID_999",
            name: "十年",
            artist: "陳奕迅",
            duration: 205.4,
            position: 0,
            state: .playing
        )
        let byKey = try #require(await store.lookupManual(for: trackNewPID))
        #expect(abs(byKey.start - 60.5) < 0.01)
    }

    // MARK: - Playback State Machine Tests

    @Test("State machine handles streaming buffer retry, fade-out skip, and single-repeat restart")
    func stateMachineStreamingRetryAndFadeSkip() {
        var sm = CruiseStateMachine()
        let settings = ChorusSettings(enabled: true, loopChorus: false, fadeEnabled: true, fadeDuration: 1.2)
        let win = ChorusWindow(start: 60.0, end: 95.0, source: .netease)

        func makeTrack(pos: Double, pid: String = "T1", dur: Double = 205.0) -> TrackInfo {
            TrackInfo(persistentID: pid, name: "十年", artist: "陈奕迅", duration: dur, position: pos, state: .playing)
        }

        // 1. Track starts at 0s -> immediately seeks to 60s with fade-in
        let a1 = sm.tick(track: makeTrack(pos: 0.2), window: win, isResolving: false, settings: settings, now: 100.0)
        #expect(a1 == .seek(to: 60.0, fadeIn: true))

        // 2. Streaming buffer reset back to 0.5s after 1.0s -> retries seek!
        let a2 = sm.tick(track: makeTrack(pos: 0.5), window: win, isResolving: false, settings: settings, now: 101.0)
        #expect(a2 == .seek(to: 60.0, fadeIn: false))

        // 3. Seek succeeds at 60.5s -> enters .done
        let a3 = sm.tick(track: makeTrack(pos: 60.5), window: win, isResolving: false, settings: settings, now: 101.5)
        #expect(a3 == .none)
        #expect(sm.jumpState == .done)

        // 4. Approaches end (93.9s >= 95.0 - 1.2) -> begins smooth fade-out
        let a4 = sm.tick(track: makeTrack(pos: 93.9), window: win, isResolving: false, settings: settings, now: 135.0)
        #expect(a4 == .beginFadeOut(targetAction: .nextTrack))

        // 5. Reaches 95.1s -> executes nextTrack
        let a5 = sm.tick(track: makeTrack(pos: 95.1), window: win, isResolving: false, settings: settings, now: 136.2)
        #expect(a5 == .executeEndAction(.nextTrack))

        // 6. Single Repeat restarts same track at 0.3s -> resets and jumps again!
        let a6 = sm.tick(track: makeTrack(pos: 0.3), window: win, isResolving: false, settings: settings, now: 136.8)
        #expect(a6 == .seek(to: 60.0, fadeIn: true))
    }

    @Test("State machine skips radio streams and short tracks")
    func stateMachineSkipsShortAudioAndRadio() {
        var sm = CruiseStateMachine()
        let settings = ChorusSettings(enabled: true)
        let radio = TrackInfo(persistentID: "R1", name: "Apple Music 1", artist: "Live", duration: 0, position: 10, state: .playing)
        let skit = TrackInfo(persistentID: "S1", name: "Intro Skit", artist: "Artist", duration: 18, position: 2, state: .playing)

        #expect(sm.tick(track: radio, window: nil, isResolving: false, settings: settings, now: 1) == .none)
        #expect(sm.tick(track: skit, window: nil, isResolving: false, settings: settings, now: 2) == .none)
    }

    // MARK: - Lead-in / Tail-out Padding, Hot Seed & Lookahead Prefetch Tests

    @Test("Lead-in and tail-out padding expands effective window safely without mutating raw chorus")
    func leadInAndTailOutPaddingAndBackwardCompatSettings() throws {
        let raw = ChorusWindow(start: 60.0, end: 95.0, source: .netease)
        let padded = raw.applyingPadding(leadIn: 3.5, tailOut: 2.5, trackDuration: 205.0)
        #expect(abs(padded.start - 56.5) < 0.01)
        #expect(abs(padded.end - 97.5) < 0.01)

        // Clamps safely to track boundaries
        let clamped = ChorusWindow(start: 2.0, end: 198.0, source: .netease)
            .applyingPadding(leadIn: 8.0, tailOut: 10.0, trackDuration: 200.0)
        #expect(clamped.start == 0.0)
        #expect(clamped.end <= 199.5)

        // Backward-compatible decoding of legacy settings JSON missing leadIn/tailOut/prefetchCount/language/hotKeyBindings
        let oldJSON = """
        {"enabled":true,"loopChorus":false,"fadeEnabled":true,"fadeDuration":1.2,"hotKeysEnabled":true,"defaultStartPercent":0.32,"defaultLengthSeconds":40.0}
        """
        let decoded = try JSONDecoder().decode(ChorusSettings.self, from: Data(oldJSON.utf8))
        #expect(decoded.leadInSeconds == 0.0)
        #expect(decoded.tailOutSeconds == 0.0)
        #expect(decoded.prefetchCount == 5)
        #expect(decoded.language == .zh)
        #expect(decoded.binding(for: .toggleFavorite)?.displayString == "⌃⌥L")
        #expect(ChorusSource.seed.displayName(language: .en) == "Hot Seed")
        #expect(ChorusSource.seed.displayName(language: .zh) == "热歌库")
    }

    @Test("Bundled hot-songs seed loads verified entries and hits in 0ms")
    func bundledHotSeedLoadsAndMatches() throws {
        let seed = HotChorusSeed.shared
        #expect(seed.entryCount >= 300)

        let qingTianTraditional = TrackInfo(
            persistentID: "SEED1",
            name: "晴天",
            artist: "周杰倫",
            duration: 269.0,
            position: 0,
            state: .playing
        )
        let hit = try #require(seed.lookup(for: qingTianTraditional))
        #expect(hit.source == .seed)
        #expect(hit.start > 50.0 && hit.end > hit.start + 20.0)
    }

    @Test("Playlist lookahead prefetcher warms upcoming tracks into 0ms cache")
    func playlistLookaheadPrefetchWarmsCache() async {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dbURL = tmpDir.appendingPathComponent("db.json")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let mock = MockHTTPClient { url in
            if url.host == "music.163.com", url.path.contains("cloudsearch") {
                let q = url.absoluteString.removingPercentEncoding ?? ""
                if q.contains("AlphaSong") {
                    let json = #"{"code":200,"result":{"songs":[{"id":101,"name":"AlphaSong","dt":210000,"ar":[{"name":"ArtistA"}]}]}}"#
                    return (Data(json.utf8), 200)
                }
                if q.contains("BetaSong") {
                    let json = #"{"code":200,"result":{"songs":[{"id":102,"name":"BetaSong","dt":190000,"ar":[{"name":"ArtistB"}]}]}}"#
                    return (Data(json.utf8), 200)
                }
            }
            if url.host == "music.163.com", url.path.contains("/api/song/chorus") {
                if url.absoluteString.contains("101") {
                    return (Data(#"{"code":200,"chorus":[{"id":101,"startTime":55000,"endTime":92000,"ugcLocked":1}]}"#.utf8), 200)
                }
                if url.absoluteString.contains("102") {
                    return (Data(#"{"code":200,"chorus":[{"id":102,"startTime":48000,"endTime":83000,"ugcLocked":1}]}"#.utf8), 200)
                }
            }
            return (Data(), 404)
        }

        let store = ChorusStore(fileURL: dbURL, legacyURL: nil)
        let resolver = ChorusResolver(
            store: store,
            seed: HotChorusSeed(jsonURL: URL(fileURLWithPath: "/nonexistent")),
            netease: NeteaseClient(http: mock),
            lrclib: LRCLIBClient(http: mock)
        )

        let upcoming = [
            TrackInfo(persistentID: "P1", name: "AlphaSong", artist: "ArtistA", duration: 210.0, position: 0, state: .stopped),
            TrackInfo(persistentID: "P2", name: "BetaSong", artist: "ArtistB", duration: 190.0, position: 0, state: .stopped)
        ]

        let progress = await resolver.prefetch(tracks: upcoming)
        #expect(progress.ready == 2)
        #expect(progress.total == 2)
        #expect(!progress.isRunning)

        // Both tracks should now hit fastLookup in 0ms without any further HTTP calls!
        let reqsBefore = mock.requestCount
        let hit1 = await resolver.fastLookup(for: upcoming[0])
        let hit2 = await resolver.fastLookup(for: upcoming[1])
        #expect(hit1?.source == .netease)
        #expect(hit1?.start == 55.0)
        #expect(hit2?.source == .netease)
        #expect(hit2?.start == 48.0)
        #expect(mock.requestCount == reqsBefore)
    }

    // MARK: - Playback Snapshot Anti-Flicker Stabilizer Tests

    @Test("Stabilizer holds active track across chorus-jump stopped/paused/transient buffering gaps")
    func stabilizerAbsorbsChorusJumpBufferingFlicker() {
        var st = PlaybackSnapshotStabilizer()
        let playing = TrackInfo(
            persistentID: "TRACK_1",
            name: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            duration: 269.0,
            position: 1.0,
            state: .playing
        )

        // Initial playing snapshot establishes stable state
        #expect(st.process(.track(playing), at: 100.0) == .track(playing, isRawPlaying: true))

        // Controller initiates jump to chorus at t = 100.2 -> enters 8s transition grace window
        st.notePlaybackAction(at: 100.2)
        #expect(st.shouldIgnoreStoppedNotification(at: 101.0))

        // Apple Music reports 5 seconds of STOPPED + transient metadata errors while seeking lossless stream
        for step in 1...8 {
            let t = 100.2 + Double(step) * 0.65
            let res = st.process(step % 3 == 0 ? .transientFailure : .stopped, at: t)
            if case .holdCurrent = res {
                // Expected: never clears active track during jump buffering!
            } else {
                Issue.record("Unexpectedly cleared track during seek buffering at t=\(t): \(res)")
            }
        }

        // Apple Music briefly reports `.paused` for 1 poll right as the chorus finishes buffering
        let pausedBlip = TrackInfo(
            persistentID: "TRACK_1",
            name: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            duration: 269.0,
            position: 84.8,
            state: .paused
        )
        let resPaused = st.process(.track(pausedBlip), at: 102.0)
        if case .track(let stabilized, let isRawPlaying) = resPaused {
            #expect(stabilized.state == .playing)
            #expect(!isRawPlaying)
        } else {
            Issue.record("Expected stabilized playing track during transient pause blip, got \(resPaused)")
        }

        // Next poll resumes `.playing` cleanly
        let resumed = TrackInfo(
            persistentID: "TRACK_1",
            name: "晴天",
            artist: "周杰伦",
            album: "叶惠美",
            duration: 269.0,
            position: 85.4,
            state: .playing
        )
        #expect(st.process(.track(resumed), at: 102.65) == .track(resumed, isRawPlaying: true))
    }

    @Test("Stabilizer preserves duration/PID glitches and cleanly handles real pause, real stop, and quit")
    func stabilizerPreservesMetadataAndHandlesRealStateChanges() {
        var st = PlaybackSnapshotStabilizer()
        let playing = TrackInfo(
            persistentID: "PID_42",
            name: "十年",
            artist: "陈奕迅",
            album: "黑白灰",
            duration: 205.0,
            position: 61.0,
            state: .playing
        )
        #expect(st.process(.track(playing), at: 200.0) == .track(playing, isRawPlaying: true))

        // Glitchy streaming snapshot with duration == 0 and empty persistentID -> preserves 205.0 & PID_42
        let glitch = TrackInfo(
            persistentID: "",
            name: "十年",
            artist: "陳奕迅",
            album: "",
            duration: 0.0,
            position: 61.7,
            state: .playing
        )
        let resGlitch = st.process(.track(glitch), at: 200.7)
        if case .track(let stabilized, let isRawPlaying) = resGlitch {
            #expect(isRawPlaying)
            #expect(stabilized.duration == 205.0)
            #expect(stabilized.persistentID == "PID_42")
            #expect(stabilized.album == "黑白灰")
            #expect(stabilized.isEligibleForChorus)
        } else {
            Issue.record("Expected metadata-stabilized track, got \(resGlitch)")
        }

        // Genuine user pause (outside transition) confirmed by distributed notification transitions immediately
        st.noteDistributedNotification(playerState: "Paused", at: 210.0)
        let userPaused = TrackInfo(
            persistentID: "PID_42",
            name: "十年",
            artist: "陈奕迅",
            album: "黑白灰",
            duration: 205.0,
            position: 70.0,
            state: .paused
        )
        #expect(st.process(.track(userPaused), at: 210.1) == .track(userPaused, isRawPlaying: false))

        // Sustained real stop outside transition clears only after >= 10 polls & >= 10.0s
        for i in 0..<9 {
            let r = st.process(.stopped, at: 220.0 + Double(i) * 1.1)
            if case .holdCurrent = r {
                // Expected while confirming stop
            } else {
                Issue.record("Cleared too early on poll \(i): \(r)")
            }
        }
        let cleared = st.process(.stopped, at: 230.5)
        if case .clearActiveTrack = cleared {
            #expect(st.lastStableTrack == nil)
        } else {
            Issue.record("Expected clearActiveTrack after sustained stop, got \(cleared)")
        }

        // Brand-new streaming track whose first poll reports duration == 0 backfills duration from notification hint
        st.noteDistributedNotification(
            playerState: "Playing",
            name: "Call of Silence",
            artist: "Hiroyuki Sawano",
            album: "OST",
            durationSeconds: 161.0,
            at: 240.0
        )
        let brandNewZeroDur = TrackInfo(
            persistentID: "NEW_STREAM",
            name: "Call of Silence",
            artist: "",
            album: "",
            duration: 0.0,
            position: 0.5,
            state: .playing
        )
        let hinted = st.process(.track(brandNewZeroDur), at: 240.4)
        if case .track(let stabilized, let isRawPlaying) = hinted {
            #expect(isRawPlaying)
            #expect(stabilized.duration == 161.0)
            #expect(stabilized.artist == "Hiroyuki Sawano")
            #expect(stabilized.isEligibleForChorus)
        } else {
            Issue.record("Expected notification-hinted track, got \(hinted)")
        }

        // Single sporadic musicNotRunning glitch holds current track; second consecutive confirms quit
        _ = st.process(.track(playing), at: 250.0)
        let glitchNotRunning = st.process(.musicNotRunning, at: 251.0)
        if case .holdCurrent = glitchNotRunning {
            #expect(st.lastStableTrack != nil)
        } else {
            Issue.record("Expected holdCurrent on single transient musicNotRunning, got \(glitchNotRunning)")
        }
        let confirmedQuit = st.process(.musicNotRunning, at: 251.5)
        if case .clearActiveTrack = confirmedQuit {
            #expect(st.lastStableTrack == nil)
        } else {
            Issue.record("Expected clearActiveTrack on 2nd consecutive musicNotRunning, got \(confirmedQuit)")
        }
    }

    @Test("State machine follows Apple Music Repeat One by looping chorus instead of skipping to next track")
    func stateMachineHonorsAppleMusicRepeatOne() {
        var sm = CruiseStateMachine()
        let settingsNoFade = ChorusSettings(enabled: true, loopChorus: false, fadeEnabled: false)
        let win = ChorusWindow(start: 60.0, end: 95.0, source: .netease)

        func makeTrack(pos: Double, repeatOne: Bool) -> TrackInfo {
            TrackInfo(
                persistentID: "R1_TRACK",
                name: "十年",
                artist: "陈奕迅",
                duration: 205.0,
                position: pos,
                state: .playing,
                isRepeatOne: repeatOne
            )
        }

        // Initial jump to chorus start
        #expect(sm.tick(track: makeTrack(pos: 1.0, repeatOne: true), window: win, isResolving: false, settings: settingsNoFade, now: 10.0) == .seek(to: 60.0, fadeIn: false))
        #expect(sm.tick(track: makeTrack(pos: 60.5, repeatOne: true), window: win, isResolving: false, settings: settingsNoFade, now: 11.0) == .none)

        // Reaching chorus end with Apple Music Repeat One ON -> loops to chorus start (NOT nextTrack!)
        #expect(sm.tick(track: makeTrack(pos: 95.2, repeatOne: true), window: win, isResolving: false, settings: settingsNoFade, now: 45.0) == .executeEndAction(.loopTo(60.0)))
        #expect(sm.consecutiveEndTriggers == 0)

        // Second loop also cleanly loops without ever exhausting
        #expect(sm.tick(track: makeTrack(pos: 60.4, repeatOne: true), window: win, isResolving: false, settings: settingsNoFade, now: 47.0) == .none)
        #expect(sm.tick(track: makeTrack(pos: 95.3, repeatOne: true), window: win, isResolving: false, settings: settingsNoFade, now: 82.0) == .executeEndAction(.loopTo(60.0)))

        // Turning OFF Apple Music Repeat One immediately restores advancing to next track
        #expect(sm.tick(track: makeTrack(pos: 60.4, repeatOne: false), window: win, isResolving: false, settings: settingsNoFade, now: 84.0) == .none)
        #expect(sm.tick(track: makeTrack(pos: 95.3, repeatOne: false), window: win, isResolving: false, settings: settingsNoFade, now: 119.0) == .executeEndAction(.nextTrack))

        // Verify PlaybackSnapshotStabilizer preserves isRepeatOne across metadata glitches
        var st = PlaybackSnapshotStabilizer()
        _ = st.process(.track(makeTrack(pos: 65.0, repeatOne: true)), at: 300.0)
        let glitch = TrackInfo(persistentID: "", name: "十年", artist: "陈奕迅", duration: 0.0, position: 66.0, state: .playing, isRepeatOne: true)
        if case .track(let stabilized, _) = st.process(.track(glitch), at: 300.7) {
            #expect(stabilized.isRepeatOne)
            #expect(stabilized.duration == 205.0)
        } else {
            Issue.record("Expected stabilized track preserving isRepeatOne")
        }
    }
}
