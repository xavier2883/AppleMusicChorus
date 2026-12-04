import AppKit
import ChorusCore
import Combine
import Foundation

@MainActor
final class ChorusController: ObservableObject {
    @Published var currentTrack: TrackInfo?
    /// Pure (un-padded) chorus window from manual/cache/seed/Netease/LRCLIB/estimate.
    @Published var currentWindow: ChorusWindow?
    @Published var isResolvingWindow: Bool = false
    @Published var settings: ChorusSettings = ChorusSettings()
    @Published var permissionDenied: Bool = false
    @Published var statusToast: ToastMessage?
    @Published var cacheStats: StoreStats = StoreStats()
    @Published var prefetchProgress: PrefetchProgress?
    @Published var hotSeedCount: Int = 0

    var l10n: L10n { L10n(lang: settings.language) }

    /// Effective playback window after applying user-configured lead-in and tail-out seconds.
    var effectiveWindow: ChorusWindow? {
        guard let track = currentTrack, let raw = currentWindow else { return currentWindow }
        return settings.effectiveWindow(from: raw, trackDuration: track.duration)
    }

    struct ToastMessage: Equatable {
        let text: String
        let isError: Bool
    }

    private let bridge = MusicBridge()
    private let store: ChorusStore
    private let resolver: ChorusResolver
    private let hotKeyManager = GlobalHotKeyManager()
    private var stateMachine = CruiseStateMachine()

    private var pollTimer: Timer?
    private var isPollingNow = false
    private var needsImmediateRefresh = false
    private var activePollInterval: TimeInterval = 0
    private var resolveTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var fadeTask: Task<Void, Never>?
    private var toastClearTask: Task<Void, Never>?

    /// Anti-flicker debounce for transient STOPPED / NO_TRACK gaps during seeks & track switches.
    private var consecutiveEmptySnapshots = 0
    private var firstEmptySnapshotAt: TimeInterval?

    private var lastKnownVolume: Int?
    private var savedVolumeBeforeFade: Int?
    private var resolvedTrackKey: String?
    private var prefetchedForTrackKey: String?
    private let observers = ObserverBag()

    private final class ObserverBag: @unchecked Sendable {
        var distributedObserver: NSObjectProtocol?
        var terminateObserver: NSObjectProtocol?

        deinit {
            if let obs = distributedObserver {
                DistributedNotificationCenter.default().removeObserver(obs)
            }
            if let obs = terminateObserver {
                NotificationCenter.default.removeObserver(obs)
            }
        }
    }

    init(store: ChorusStore = ChorusStore()) {
        self.store = store
        self.resolver = ChorusResolver(store: store)

        Task {
            self.settings = await store.getSettings()
            self.cacheStats = await store.stats()
            self.hotSeedCount = await resolver.seedCount
            self.configureHotKeys()
            self.startMonitoring()
            await self.refreshNow()
        }
    }

    private func configureHotKeys() {
        hotKeyManager.configure(
            enabled: settings.hotKeysEnabled,
            bindings: settings.hotKeyBindings
        ) { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggleCruise:
                self.toggleEnabled()
            case .jumpToChorus:
                self.jumpToChorusNow()
            case .toggleFavorite:
                self.toggleFavoriteCurrentTrack()
            case .markStart:
                self.markCurrentPositionAsStart()
            case .markEnd:
                self.markCurrentPositionAsEnd()
            }
        }
    }

    // MARK: - Monitoring

    private func startMonitoring() {
        // Instant track-change & play/pause updates from Apple Music.
        // Note: During track switches or seeks, Music briefly broadcasts "Stopped" before "Playing";
        // delay polling slightly on "Stopped" so we don't chase the transient gap.
        observers.distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let stateStr = (note.userInfo?["Player State"] as? String)?.lowercased()
            Task { @MainActor [weak self] in
                if stateStr == "stopped" {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
                await self?.refreshNow()
            }
        }

        observers.terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hotKeyManager.unregisterAll()
                if let vol = self.savedVolumeBeforeFade {
                    self.bridge.setSoundVolumeSync(vol)
                    self.savedVolumeBeforeFade = nil
                }
            }
        }

        scheduleTimer(interval: 1.5)
    }

    private func scheduleTimer(interval: TimeInterval) {
        guard abs(activePollInterval - interval) > 0.05 else { return }
        pollTimer?.invalidate()
        activePollInterval = interval
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshNow()
            }
        }
    }

    func refreshNow() async {
        if isPollingNow {
            needsImmediateRefresh = true
            return
        }
        isPollingNow = true
        repeat {
            needsImmediateRefresh = false
            await performSingleRefresh()
        } while needsImmediateRefresh
        isPollingNow = false
    }

    private func performSingleRefresh() async {
        let result: SnapshotResult
        do {
            result = try await bridge.fetchPlayerSnapshot()
            if permissionDenied { permissionDenied = false }
        } catch MusicBridgeError.permissionDenied {
            permissionDenied = true
            clearActiveTrackState()
            scheduleTimer(interval: 4.0)
            return
        } catch {
            // Keep current UI intact on unexpected error
            scheduleTimer(interval: 1.5)
            return
        }

        switch result {
        case .musicNotRunning:
            clearActiveTrackState()
            scheduleTimer(interval: 3.0)
            return

        case .transientFailure:
            // Never wipe the currently displayed track on a transient AppleScript hiccup!
            scheduleTimer(interval: currentTrack?.state == .playing ? 0.5 : 2.0)
            return

        case .stoppedOrNoTrack:
            // Anti-flicker debounce: Music.app routinely reports STOPPED / NO_TRACK for 0.2–1.2s
            // while buffering online streams, seeking, or switching tracks.
            let now = Date().timeIntervalSince1970
            if currentTrack == nil {
                scheduleTimer(interval: 2.5)
                return
            }
            if firstEmptySnapshotAt == nil {
                firstEmptySnapshotAt = now
            }
            consecutiveEmptySnapshots += 1
            let elapsed = now - (firstEmptySnapshotAt ?? now)
            if consecutiveEmptySnapshots >= 4 && elapsed >= 2.5 {
                clearActiveTrackState()
                scheduleTimer(interval: 2.5)
            } else {
                // Keep showing current track cleanly and re-check soon
                scheduleTimer(interval: 0.5)
            }
            return

        case .track(let snapshot):
            consecutiveEmptySnapshots = 0
            firstEmptySnapshotAt = nil
            await handleActiveSnapshot(snapshot)
        }
    }

    private func clearActiveTrackState() {
        consecutiveEmptySnapshots = 0
        firstEmptySnapshotAt = nil
        currentTrack = nil
        currentWindow = nil
        resolvedTrackKey = nil
        prefetchedForTrackKey = nil
        prefetchProgress = nil
        isResolvingWindow = false
        resolveTask?.cancel()
        prefetchTask?.cancel()
        restoreVolumeIfFading()
        stateMachine.resetAll()
    }

    private func handleActiveSnapshot(_ snapshot: PlayerSnapshot) async {
        let track = snapshot.track
        if savedVolumeBeforeFade == nil, let vol = snapshot.soundVolume {
            lastKnownVolume = vol
        }

        let trackChanged = (currentTrack?.persistentID != track.persistentID) || (currentTrack?.trackKey != track.trackKey)
        currentTrack = track

        // Adaptive polling: responsive 0.65s while playing (avoids saturating Music Apple Events), quiet 2.5s while paused
        scheduleTimer(interval: track.state == .playing ? 0.65 : 2.5)

        if track.state != .playing {
            restoreVolumeIfFading()
        }

        if trackChanged || resolvedTrackKey != track.trackKey {
            if trackChanged {
                restoreVolumeIfFading()
            }
            await beginResolution(for: track, forceRefresh: false)
        }

        guard track.isEligibleForChorus else {
            currentWindow = nil
            return
        }

        let activeWindow = currentWindow.map { settings.effectiveWindow(from: $0, trackDuration: track.duration) }
        let action = stateMachine.tick(
            track: track,
            window: activeWindow,
            isResolving: isResolvingWindow,
            settings: settings,
            now: Date().timeIntervalSince1970
        )

        await perform(action: action, for: track)

        if settings.prefetchCount > 0 && prefetchedForTrackKey != track.trackKey {
            prefetchedForTrackKey = track.trackKey
            scheduleLookaheadPrefetch(for: track, count: settings.prefetchCount)
        }
    }

    // MARK: - Multi-Source Resolution & Lookahead Prefetch

    private func beginResolution(for track: TrackInfo, forceRefresh: Bool) async {
        resolveTask?.cancel()
        resolvedTrackKey = track.trackKey

        guard track.isEligibleForChorus else {
            currentWindow = nil
            isResolvingWindow = false
            return
        }

        if !forceRefresh, let fast = await resolver.fastLookup(for: track) {
            currentWindow = fast
            isResolvingWindow = false
            return
        }

        currentWindow = nil
        isResolvingWindow = true
        let expectedKey = track.trackKey

        resolveTask = Task { [weak self] in
            guard let self else { return }
            let resolved = await self.resolver.resolve(for: track, forceRefresh: forceRefresh)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.currentTrack?.trackKey == expectedKey else { return }
                self.currentWindow = resolved
                self.isResolvingWindow = false
                if let track = self.currentTrack {
                    let eff = self.settings.effectiveWindow(from: resolved, trackDuration: track.duration)
                    self.stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
                }
                Task {
                    self.cacheStats = await self.store.stats()
                    await self.refreshNow()
                }
            }
        }
    }

    private func scheduleLookaheadPrefetch(for track: TrackInfo, count: Int) {
        prefetchTask?.cancel()
        let anchorKey = track.trackKey
        prefetchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }

            let upcoming = await self.bridge.fetchUpcomingTracks(limit: count)
            guard !Task.isCancelled else { return }
            guard !upcoming.isEmpty else {
                await MainActor.run {
                    if self.currentTrack?.trackKey == anchorKey {
                        self.prefetchProgress = nil
                    }
                }
                return
            }

            let finalProgress = await self.resolver.prefetch(tracks: upcoming) { progress in
                Task { @MainActor [weak self] in
                    guard let self, self.currentTrack?.trackKey == anchorKey else { return }
                    self.prefetchProgress = progress
                }
            }
            guard !Task.isCancelled else { return }
            let updatedStats = await self.store.stats()
            await MainActor.run {
                guard self.currentTrack?.trackKey == anchorKey else { return }
                self.prefetchProgress = finalProgress
                self.cacheStats = updatedStats
            }
        }
    }

    func prefetchCurrentPlaylistNow(limit: Int = 20) {
        prefetchTask?.cancel()
        showToast(l10n.toastPrefetching(limit))
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            let upcoming = await self.bridge.fetchUpcomingTracks(limit: limit)
            guard !Task.isCancelled else { return }
            guard !upcoming.isEmpty else {
                await MainActor.run {
                    self.showToast(self.l10n.toastNoUpcoming)
                }
                return
            }
            let finalProgress = await self.resolver.prefetch(tracks: upcoming) { progress in
                Task { @MainActor [weak self] in
                    self?.prefetchProgress = progress
                }
            }
            let updatedStats = await self.store.stats()
            await MainActor.run {
                self.prefetchProgress = finalProgress
                self.cacheStats = updatedStats
                self.showToast(self.l10n.toastPrefetchDone(finalProgress.ready, finalProgress.total))
            }
        }
    }

    // MARK: - Playback Action Execution & Smooth Volume Fade

    private func perform(action: CruiseAction, for track: TrackInfo) async {
        switch action {
        case .none:
            return

        case .seek(let target, let fadeIn):
            if fadeIn {
                await seekWithFadeIn(to: target)
            } else {
                try? await bridge.seek(to: target)
            }

        case .beginFadeOut:
            startFadeOut(duration: settings.fadeDuration)

        case .executeEndAction(let endAction):
            fadeTask?.cancel()
            switch endAction {
            case .loopTo(let start):
                try? await bridge.seek(to: start)
                if settings.fadeEnabled {
                    startFadeIn(duration: 0.65)
                } else {
                    restoreVolumeIfFading()
                }
            case .nextTrack:
                try? await bridge.nextTrack()
                if settings.fadeEnabled {
                    startFadeIn(duration: 0.55)
                } else {
                    restoreVolumeIfFading()
                }
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    await self?.refreshNow()
                }
            }
        }
    }

    private func seekWithFadeIn(to target: Double) async {
        fadeTask?.cancel()
        if savedVolumeBeforeFade == nil {
            if let cached = lastKnownVolume {
                savedVolumeBeforeFade = cached
            } else {
                savedVolumeBeforeFade = await bridge.getSoundVolume()
            }
        }
        guard let origVol = savedVolumeBeforeFade, origVol > 5 else {
            savedVolumeBeforeFade = nil
            try? await bridge.seek(to: target)
            return
        }

        let entryVol = max(4, Int(Double(origVol) * 0.18))
        try? await bridge.seekAndSetVolume(to: target, volume: entryVol)
        startFadeIn(duration: 0.60)
    }

    private func startFadeOut(duration: Double) {
        fadeTask?.cancel()
        fadeTask = Task { [weak self] in
            guard let self else { return }
            if self.savedVolumeBeforeFade == nil {
                if let cached = self.lastKnownVolume {
                    self.savedVolumeBeforeFade = cached
                } else {
                    self.savedVolumeBeforeFade = await self.bridge.getSoundVolume()
                }
            }
            guard let origVol = self.savedVolumeBeforeFade, origVol > 5 else {
                self.savedVolumeBeforeFade = nil
                return
            }

            let steps = 5
            let stepDelayNs = UInt64(max(0.08, (duration * 0.85) / Double(steps)) * 1_000_000_000)
            let floorVol = max(4, Int(Double(origVol) * 0.10))

            for step in 1...steps {
                if Task.isCancelled { return }
                let ratio = Double(step) / Double(steps)
                let nextVol = Int(Double(origVol) - Double(origVol - floorVol) * ratio)
                await self.bridge.setSoundVolume(nextVol)
                try? await Task.sleep(nanoseconds: stepDelayNs)
            }
        }
    }

    private func startFadeIn(duration: Double) {
        fadeTask?.cancel()
        guard let origVol = savedVolumeBeforeFade else { return }
        fadeTask = Task { [weak self] in
            guard let self else { return }
            let steps = 4
            let stepDelayNs = UInt64(max(0.06, duration / Double(steps)) * 1_000_000_000)
            let floorVol = max(4, Int(Double(origVol) * 0.15))

            for step in 1...steps {
                if Task.isCancelled {
                    await self.bridge.setSoundVolume(origVol)
                    self.savedVolumeBeforeFade = nil
                    return
                }
                let ratio = Double(step) / Double(steps)
                let nextVol = Int(Double(floorVol) + Double(origVol - floorVol) * ratio)
                await self.bridge.setSoundVolume(nextVol)
                if step < steps {
                    try? await Task.sleep(nanoseconds: stepDelayNs)
                }
            }
            await self.bridge.setSoundVolume(origVol)
            self.savedVolumeBeforeFade = nil
        }
    }

    private func restoreVolumeIfFading() {
        fadeTask?.cancel()
        fadeTask = nil
        guard let origVol = savedVolumeBeforeFade else { return }
        savedVolumeBeforeFade = nil
        Task {
            await bridge.setSoundVolume(origVol)
        }
    }

    // MARK: - User Actions & Settings

    func toggleLanguage() {
        settings.language = settings.language.toggled
        persistSettings()
    }

    func toggleEnabled() {
        settings.enabled.toggle()
        persistSettings()
        if settings.enabled {
            stateMachine.resetForReenable()
            showToast(l10n.toastCruiseOn)
            Task { await refreshNow() }
        } else {
            restoreVolumeIfFading()
            showToast(l10n.toastCruiseOff)
        }
    }

    func toggleLoop() {
        settings.loopChorus.toggle()
        persistSettings()
        showToast(settings.loopChorus ? l10n.toastLoopOn : l10n.toastLoopOff)
    }

    func toggleFade() {
        settings.fadeEnabled.toggle()
        if !settings.fadeEnabled {
            restoreVolumeIfFading()
        }
        persistSettings()
    }

    func toggleFavoriteCurrentTrack() {
        Task {
            guard let track = currentTrack else {
                showToast(l10n.toastNoTrack, isError: true)
                return
            }
            do {
                let newFav = try await bridge.toggleFavorite()
                if currentTrack?.persistentID == track.persistentID {
                    currentTrack = track.withFavorited(newFav)
                }
                showToast(newFav ? l10n.toastFavorited : l10n.toastUnfavorited)
            } catch {
                showToast(l10n.toastFavoriteFailed(error.localizedDescription), isError: true)
            }
        }
    }

    func setLeadInSeconds(_ seconds: Double) {
        let clamped = round(max(0.0, min(15.0, seconds)) * 2.0) / 2.0
        settings.leadInSeconds = clamped
        persistSettings()
        if let track = currentTrack, let eff = effectiveWindow {
            stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
        }
    }

    func setTailOutSeconds(_ seconds: Double) {
        let clamped = round(max(0.0, min(15.0, seconds)) * 2.0) / 2.0
        settings.tailOutSeconds = clamped
        persistSettings()
        if let track = currentTrack, let eff = effectiveWindow {
            stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
        }
    }

    func setPrefetchCount(_ count: Int) {
        settings.prefetchCount = max(0, min(30, count))
        persistSettings()
        if settings.prefetchCount == 0 {
            prefetchTask?.cancel()
            prefetchProgress = nil
        } else if let track = currentTrack {
            prefetchedForTrackKey = track.trackKey
            scheduleLookaheadPrefetch(for: track, count: settings.prefetchCount)
        }
    }

    func setDefaultStartPercent(_ pct: Double) {
        settings.defaultStartPercent = pct
        persistSettings()
        if let track = currentTrack, currentWindow?.source == .estimate {
            let updated = settings.estimateWindow(for: track.duration)
            currentWindow = updated
            let eff = settings.effectiveWindow(from: updated, trackDuration: track.duration)
            stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
        }
    }

    func setDefaultLength(_ sec: Double) {
        settings.defaultLengthSeconds = sec
        persistSettings()
        if let track = currentTrack, currentWindow?.source == .estimate {
            let updated = settings.estimateWindow(for: track.duration)
            currentWindow = updated
            let eff = settings.effectiveWindow(from: updated, trackDuration: track.duration)
            stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
        }
    }

    func setHotKeysEnabled(_ enabled: Bool) {
        settings.hotKeysEnabled = enabled
        hotKeyManager.update(enabled: enabled, bindings: settings.hotKeyBindings)
        persistSettings()
    }

    func setHotKeyPausedForRecording(_ paused: Bool) {
        hotKeyManager.setPausedForRecording(paused)
    }

    func updateHotKey(action: HotKeyAction, binding: HotKeyBinding?) {
        // Avoid duplicate shortcut conflicts across actions
        if let binding {
            for (k, existing) in settings.hotKeyBindings where existing == binding && k != action.rawValue {
                settings.hotKeyBindings.removeValue(forKey: k)
            }
            settings.hotKeyBindings[action.rawValue] = binding
        } else {
            settings.hotKeyBindings.removeValue(forKey: action.rawValue)
        }
        hotKeyManager.update(enabled: settings.hotKeysEnabled, bindings: settings.hotKeyBindings)
        persistSettings()
    }

    func resetHotKeysToDefaults() {
        settings.hotKeyBindings = ChorusSettings.defaultHotKeyBindings
        hotKeyManager.update(enabled: settings.hotKeysEnabled, bindings: settings.hotKeyBindings)
        persistSettings()
        showToast(l10n.toastShortcutsReset)
    }

    func jumpToChorusNow() {
        Task {
            guard let track = currentTrack else {
                showToast(l10n.toastNoTrack, isError: true)
                return
            }
            let targetWin = effectiveWindow
                ?? settings.effectiveWindow(from: settings.estimateWindow(for: track.duration), trackDuration: track.duration)
            do {
                try await bridge.seek(to: targetWin.start)
                stateMachine.resetForManualJump()
                showToast(l10n.toastJumped(TimeFormatting.format(targetWin.start)))
                await refreshNow()
            } catch {
                showToast(l10n.toastJumpFailed(error.localizedDescription), isError: true)
            }
        }
    }

    func seekDirectly(to seconds: Double) {
        Task {
            do {
                try await bridge.seek(to: seconds)
                await refreshNow()
            } catch {
                showToast(l10n.toastSeekFailed(error.localizedDescription), isError: true)
            }
        }
    }

    func markCurrentPositionAsStart() {
        Task {
            let latest: TrackInfo?
            if case .track(let snap) = try? await bridge.fetchPlayerSnapshot() {
                latest = snap.track
            } else {
                latest = currentTrack
            }
            guard let track = latest else {
                showToast(l10n.toastNoTrack, isError: true)
                return
            }
            let newStart = track.position
            let existingEnd = currentWindow?.end ?? (newStart + settings.defaultLengthSeconds)
            let newEnd = existingEnd > newStart + 2.0
                ? existingEnd
                : min(newStart + settings.defaultLengthSeconds, track.duration)

            let saved = await store.saveManualMark(for: track, start: newStart, end: newEnd)
            currentWindow = saved
            isResolvingWindow = false
            let eff = settings.effectiveWindow(from: saved, trackDuration: track.duration)
            stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
            cacheStats = await store.stats()
            showToast(l10n.toastMarkedStart(TimeFormatting.format(saved.start)))
        }
    }

    func markCurrentPositionAsEnd() {
        Task {
            let latest: TrackInfo?
            if case .track(let snap) = try? await bridge.fetchPlayerSnapshot() {
                latest = snap.track
            } else {
                latest = currentTrack
            }
            guard let track = latest else {
                showToast(l10n.toastNoTrack, isError: true)
                return
            }
            let newEnd = track.position
            let existingStart = currentWindow?.start ?? max(0.0, newEnd - settings.defaultLengthSeconds)
            let newStart = existingStart < newEnd - 2.0
                ? existingStart
                : max(0.0, newEnd - settings.defaultLengthSeconds)

            let saved = await store.saveManualMark(for: track, start: newStart, end: newEnd)
            currentWindow = saved
            isResolvingWindow = false
            let eff = settings.effectiveWindow(from: saved, trackDuration: track.duration)
            stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
            cacheStats = await store.stats()
            showToast(l10n.toastMarkedEnd(TimeFormatting.format(saved.end)))
        }
    }

    func saveManualRange(startText: String, endText: String) -> Bool {
        guard let track = currentTrack else {
            showToast(l10n.toastNoTrack, isError: true)
            return false
        }
        do {
            let s = try TimeFormatting.parse(startText)
            let e = try TimeFormatting.parse(endText)
            guard e > s + 1.0 else {
                showToast(l10n.toastEndMustExceedStart, isError: true)
                return false
            }
            Task {
                let saved = await store.saveManualMark(for: track, start: s, end: e)
                currentWindow = saved
                isResolvingWindow = false
                let eff = settings.effectiveWindow(from: saved, trackDuration: track.duration)
                stateMachine.notifyWindowUpdated(currentPosition: track.position, newWindow: eff)
                cacheStats = await store.stats()
                showToast(l10n.toastSavedRange(TimeFormatting.format(saved.start), TimeFormatting.format(saved.end)))
            }
            return true
        } catch {
            showToast(error.localizedDescription, isError: true)
            return false
        }
    }

    func clearManualMarkForCurrentTrack() {
        Task {
            guard let track = currentTrack else { return }
            let removed = await store.clearManualMark(for: track)
            cacheStats = await store.stats()
            if removed {
                showToast(l10n.toastClearedManual)
                await beginResolution(for: track, forceRefresh: false)
            } else {
                showToast(l10n.toastNoManualMark)
            }
        }
    }

    func forceRedetectOnline() {
        Task {
            guard let track = currentTrack else { return }
            showToast(l10n.toastRedetecting)
            await beginResolution(for: track, forceRefresh: true)
        }
    }

    func syncBoundsToAppleMusicLibrary() {
        Task {
            guard let track = currentTrack else {
                showToast(l10n.toastNoTrack, isError: true)
                return
            }
            let targetWin = effectiveWindow
                ?? settings.effectiveWindow(from: settings.estimateWindow(for: track.duration), trackDuration: track.duration)
            do {
                try await bridge.setTrackBoundsInLibrary(start: targetWin.start, finish: targetWin.end)
                showToast(l10n.toastSyncedLibrary(TimeFormatting.format(targetWin.start), TimeFormatting.format(targetWin.end)))
            } catch {
                showToast(l10n.toastSyncFailed, isError: true)
            }
        }
    }

    func resetBoundsInAppleMusicLibrary() {
        Task {
            guard currentTrack != nil else {
                showToast(l10n.toastNoTrack, isError: true)
                return
            }
            do {
                let dur = try await bridge.resetTrackBoundsInLibrary()
                showToast(l10n.toastResetLibrary(TimeFormatting.formatWhole(dur)))
            } catch {
                showToast(l10n.toastResetFailed(error.localizedDescription), isError: true)
            }
        }
    }

    func clearRemoteCache() {
        Task {
            await store.clearAllRemoteCache()
            cacheStats = await store.stats()
            prefetchedForTrackKey = nil
            prefetchProgress = nil
            showToast(l10n.toastClearedCache)
            if let track = currentTrack, currentWindow?.source != .manual {
                await beginResolution(for: track, forceRefresh: true)
            }
        }
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    private func persistSettings() {
        let snapshot = settings
        Task {
            await store.updateSettings(snapshot)
        }
    }

    func showToast(_ text: String, isError: Bool = false) {
        statusToast = ToastMessage(text: text, isError: isError)
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.statusToast?.text == text {
                    self?.statusToast = nil
                }
            }
        }
    }
}
