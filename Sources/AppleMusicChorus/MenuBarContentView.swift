import AppKit
import ChorusCore
import SwiftUI

struct MenuBarContentView: View {
    @ObservedObject var controller: ChorusController
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    @State private var showManualEditor = false
    @State private var manualStartInput = ""
    @State private var manualEndInput = ""
    @State private var showSettings = false
    @State private var recordingAction: HotKeyAction?
    @State private var keyMonitor: Any?

    private var t: L10n { controller.l10n }

    private var hasPadding: Bool {
        controller.settings.leadInSeconds > 0 || controller.settings.tailOutSeconds > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerSection

            if controller.permissionDenied {
                permissionBanner
            }

            nowPlayingCard

            if let track = controller.currentTrack, track.isEligibleForChorus {
                quickActionsRow
                rhythmPaddingRow
                if showManualEditor {
                    manualEditorBox
                }
                libraryActionsRow
            } else {
                rhythmPaddingRow
            }

            if let toast = controller.statusToast {
                toastBanner(toast)
            }

            Divider()

            settingsDisclosure

            Divider()

            footerSection
        }
        .padding(14)
        .frame(width: 368)
        .onDisappear {
            stopRecordingShortcut()
        }
    }

    // MARK: - Header (with EN / 中 switcher)

    private var headerSection: some View {
        HStack(spacing: 8) {
            Image(systemName: controller.settings.enabled ? "music.quarternote.3" : "music.note")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(controller.settings.enabled ? Color.accentColor : Color.secondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(t.appTitle)
                    .font(.system(size: 13, weight: .semibold))
                Text(controller.settings.enabled ? t.cruiseRunning : t.cruisePaused)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // One-click Chinese / English switcher
            Button {
                controller.toggleLanguage()
            } label: {
                Text(controller.settings.language == .zh ? "EN" : "中")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .help(controller.settings.language == .zh ? "Switch to English" : "切换为中文")

            Toggle("", isOn: Binding(
                get: { controller.settings.enabled },
                set: { newValue in
                    if newValue != controller.settings.enabled {
                        controller.toggleEnabled()
                    }
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        }
    }

    // MARK: - Permission Banner

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(t.permissionWarning, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
            Button(t.openAutomationSettings) {
                controller.openAutomationSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Now Playing & Chorus Timeline Card (with One-Click Favorite Heart Button)

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let track = controller.currentTrack {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(track.artist.isEmpty ? t.unknownArtist : track.artist)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    // One-click Favorite (喜爱歌曲) button
                    Button {
                        controller.toggleFavoriteCurrentTrack()
                    } label: {
                        Image(systemName: track.isFavorited ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(track.isFavorited ? Color.pink : Color.secondary)
                            .frame(width: 24, height: 24)
                            .background(
                                (track.isFavorited ? Color.pink.opacity(0.14) : Color.primary.opacity(0.06)),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .help(favoriteHelpText(isFavorited: track.isFavorited))

                    sourceBadge(for: track)
                }

                if track.isEligibleForChorus {
                    ChorusTimelineBar(
                        duration: track.duration,
                        position: track.position,
                        coreWindow: controller.currentWindow,
                        effectiveWindow: controller.effectiveWindow,
                        onSeek: { sec in
                            controller.seekDirectly(to: sec)
                        }
                    )

                    HStack {
                        Text(TimeFormatting.formatWhole(track.position))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let eff = controller.effectiveWindow {
                            let labelPrefix = hasPadding ? t.effectivePlayPrefix : t.chorusPrefix
                            Text("\(labelPrefix) \(TimeFormatting.format(eff.start)) – \(TimeFormatting.format(eff.end))")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.primary)
                        } else if controller.isResolvingWindow {
                            HStack(spacing: 4) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text(t.detectingChorus)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(TimeFormatting.formatWhole(track.duration))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    if let prog = controller.prefetchProgress, prog.total > 0 {
                        HStack(spacing: 5) {
                            if prog.isRunning {
                                ProgressView()
                                    .controlSize(.mini)
                                Text(t.prefetchRunning(prog.ready, prog.total))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            } else {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.teal)
                                Text(t.prefetchDone(prog.ready, prog.total))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                } else {
                    Text(t.shortTrackSkipped)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "play.slash")
                        .foregroundStyle(.secondary)
                    Text(t.noTrackPlaying)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    private func favoriteHelpText(isFavorited: Bool) -> String {
        let base = isFavorited ? t.favoriteRemoveTooltip : t.favoriteAddTooltip
        if let shortcut = controller.settings.binding(for: .toggleFavorite)?.displayString {
            return "\(base) (\(shortcut))"
        }
        return base
    }

    @ViewBuilder
    private func sourceBadge(for track: TrackInfo) -> some View {
        if !track.isEligibleForChorus {
            badgePill(t.badgeNotApplicable, color: .gray)
        } else if controller.isResolvingWindow {
            badgePill(t.badgeDetecting, color: .purple)
        } else if let win = controller.currentWindow {
            let label = win.source.displayName(language: controller.settings.language)
            switch win.source {
            case .manual:   badgePill(label, color: .green)
            case .seed:     badgePill(label, color: .teal)
            case .netease:  badgePill(label, color: .red)
            case .lrclib:   badgePill(label, color: .blue)
            case .estimate: badgePill(label, color: .orange)
            }
        } else {
            badgePill("—", color: .gray)
        }
    }

    private func badgePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }

    // MARK: - Quick Actions

    private var quickActionsRow: some View {
        HStack(spacing: 6) {
            Button {
                controller.jumpToChorusNow()
            } label: {
                Label(t.jumpToChorus, systemImage: "forward.end.fill")
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .help(tooltipWithShortcut(t.jumpTooltip, action: .jumpToChorus))

            Button {
                controller.markCurrentPositionAsStart()
            } label: {
                Text(t.markStart)
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(tooltipWithShortcut(t.markStartTooltip, action: .markStart))

            Button {
                controller.markCurrentPositionAsEnd()
            } label: {
                Text(t.markEnd)
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(tooltipWithShortcut(t.markEndTooltip, action: .markEnd))

            let isAppleMusicRepeatOne = controller.currentTrack?.isRepeatOne == true
            let isLoopHighlighted = controller.settings.loopChorus || isAppleMusicRepeatOne
            Button {
                controller.toggleLoop()
            } label: {
                Image(systemName: "repeat.1")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .tint(isLoopHighlighted ? .accentColor : nil)
            .controlSize(.small)
            .help(
                controller.settings.loopChorus
                    ? t.loopOnTooltip
                    : (isAppleMusicRepeatOne ? t.loopFollowingAppleMusicTooltip : t.loopOffTooltip)
            )
        }
    }

    private func tooltipWithShortcut(_ text: String, action: HotKeyAction) -> String {
        if let sc = controller.settings.binding(for: action)?.displayString {
            return "\(text) (\(sc))"
        }
        return text
    }

    // MARK: - Lead-in / Tail-out Rhythm Padding Controls

    private var rhythmPaddingRow: some View {
        HStack(spacing: 8) {
            paddingControl(
                title: t.leadInTitle,
                help: t.leadInHelp,
                value: controller.settings.leadInSeconds,
                onChange: { controller.setLeadInSeconds($0) }
            )
            paddingControl(
                title: t.tailOutTitle,
                help: t.tailOutHelp,
                value: controller.settings.tailOutSeconds,
                onChange: { controller.setTailOutSeconds($0) }
            )
        }
    }

    private func paddingControl(
        title: String,
        help: String,
        value: Double,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Text(formatSecondsShort(value))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(value > 0 ? Color.accentColor : Color.primary)
                .frame(minWidth: 30, alignment: .trailing)
            Stepper(
                "",
                value: Binding(
                    get: { value },
                    set: { onChange($0) }
                ),
                in: 0...15,
                step: 1.0
            )
            .labelsHidden()
            .controlSize(.mini)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
        .help(help)
    }

    private func formatSecondsShort(_ sec: Double) -> String {
        if sec.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(sec))s"
        }
        return String(format: "%.1fs", sec)
    }

    // MARK: - Inline Manual Input

    private var manualEditorBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t.manualEditorHint)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField(t.startPlaceholder, text: $manualStartInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                Text("–")
                    .foregroundStyle(.secondary)
                TextField(t.endPlaceholder, text: $manualEndInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                Button(t.save) {
                    if controller.saveManualRange(startText: manualStartInput, endText: manualEndInput) {
                        showManualEditor = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Secondary / Library Actions

    private var libraryActionsRow: some View {
        HStack(spacing: 6) {
            Button {
                if !showManualEditor, let win = controller.currentWindow {
                    manualStartInput = TimeFormatting.format(win.start)
                    manualEndInput = TimeFormatting.format(win.end)
                }
                showManualEditor.toggle()
            } label: {
                Label(t.edit, systemImage: "slider.horizontal.3")
                    .font(.system(size: 10.5))
            }
            .buttonStyle(.borderless)

            Spacer()

            Button {
                controller.forceRedetectOnline()
            } label: {
                Label(t.redetect, systemImage: "arrow.clockwise")
                    .font(.system(size: 10.5))
            }
            .buttonStyle(.borderless)
            .help(t.redetectHelp)

            Spacer()

            Menu {
                Button(t.prefetchNow20) {
                    controller.prefetchCurrentPlaylistNow(limit: 20)
                }
                Divider()
                Button(t.writeLibrary) {
                    controller.syncBoundsToAppleMusicLibrary()
                }
                Button(t.resetLibrary) {
                    controller.resetBoundsInAppleMusicLibrary()
                }
                Divider()
                Button(t.clearManualMark, role: .destructive) {
                    controller.clearManualMarkForCurrentTrack()
                }
                .disabled(controller.currentWindow?.source != .manual)
            } label: {
                Label(t.more, systemImage: "ellipsis.circle")
                    .font(.system(size: 10.5))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - Toast Banner

    private func toastBanner(_ toast: ChorusController.ToastMessage) -> some View {
        HStack(spacing: 6) {
            Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(toast.isError ? Color.red : Color.green)
            Text(toast.text)
                .font(.system(size: 11))
                .lineLimit(2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((toast.isError ? Color.red : Color.green).opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Settings Disclosure (including Custom Shortcut Recorder)

    private var settingsDisclosure: some View {
        DisclosureGroup(isExpanded: $showSettings) {
            VStack(alignment: .leading, spacing: 8) {
                // Configurable lookahead prefetch count (0 = off, 1...30 tracks)
                HStack {
                    Text(t.prefetchSettingLabel)
                        .font(.system(size: 11.5))
                    Spacer()
                    Text(controller.settings.prefetchCount == 0 ? t.off : t.nextNTracks(controller.settings.prefetchCount))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(controller.settings.prefetchCount > 0 ? Color.teal : Color.secondary)
                        .frame(minWidth: 48, alignment: .trailing)
                    Stepper(
                        "",
                        value: Binding(
                            get: { controller.settings.prefetchCount },
                            set: { controller.setPrefetchCount($0) }
                        ),
                        in: 0...30,
                        step: 1
                    )
                    .labelsHidden()
                    .controlSize(.mini)
                }

                Toggle(t.fadeToggle, isOn: Binding(
                    get: { controller.settings.fadeEnabled },
                    set: { _ in controller.toggleFade() }
                ))
                .font(.system(size: 11.5))

                Toggle(t.launchAtLoginToggle, isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { newValue in
                        if let err = launchAtLogin.setEnabled(newValue, language: controller.settings.language) {
                            controller.showToast(err, isError: true)
                        } else {
                            controller.showToast(newValue ? t.toastLoginOn : t.toastLoginOff)
                        }
                    }
                ))
                .font(.system(size: 11.5))

                Toggle(t.hotKeysToggle, isOn: Binding(
                    get: { controller.settings.hotKeysEnabled },
                    set: { newValue in
                        controller.setHotKeysEnabled(newValue)
                        if !newValue { stopRecordingShortcut() }
                    }
                ))
                .font(.system(size: 11.5))

                if controller.settings.hotKeysEnabled {
                    customShortcutsBox
                }

                HStack {
                    Text(t.defaultStartLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { controller.settings.defaultStartPercent },
                        set: { controller.setDefaultStartPercent($0) }
                    )) {
                        Text("25%").tag(0.25)
                        Text("32%").tag(0.32)
                        Text("40%").tag(0.40)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                    .controlSize(.mini)
                }

                HStack {
                    Text(t.defaultLengthLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { controller.settings.defaultLengthSeconds },
                        set: { controller.setDefaultLength($0) }
                    )) {
                        Text(t.secondsShort(30)).tag(30.0)
                        Text(t.secondsShort(40)).tag(40.0)
                        Text(t.secondsShort(50)).tag(50.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                    .controlSize(.mini)
                }

                HStack {
                    Text(t.cacheSummary(
                        manual: controller.cacheStats.manualCount,
                        online: controller.cacheStats.cacheHitCount,
                        seed: controller.hotSeedCount
                    ))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button(t.clearOnlineCache) {
                        controller.clearRemoteCache()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                }
                .padding(.top, 2)
            }
            .padding(.top, 6)
        } label: {
            Label(t.settingsHeader, systemImage: "gearshape")
                .font(.system(size: 11.5, weight: .medium))
        }
    }

    private var customShortcutsBox: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(t.shortcutsSectionTitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(t.resetShortcuts) {
                    stopRecordingShortcut()
                    controller.resetHotKeysToDefaults()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 10))
            }

            ForEach(HotKeyAction.allCases) { action in
                let isRec = (recordingAction == action)
                let binding = controller.settings.binding(for: action)

                HStack(spacing: 6) {
                    Text(t.actionName(action))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.primary)
                    Spacer()

                    Button {
                        if isRec {
                            stopRecordingShortcut()
                        } else {
                            startRecordingShortcut(for: action)
                        }
                    } label: {
                        Text(isRec ? t.pressShortcut : (binding?.displayString ?? t.unbound))
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(isRec ? Color.white : (binding == nil ? Color.secondary : Color.primary))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .frame(minWidth: 64)
                            .background(
                                isRec ? Color.accentColor : Color.primary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 5)
                            )
                    }
                    .buttonStyle(.plain)

                    if binding != nil && !isRec {
                        Button {
                            controller.updateHotKey(action: action, binding: nil)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Shortcut Recorder Monitor

    private func startRecordingShortcut(for action: HotKeyAction) {
        stopRecordingShortcut()
        recordingAction = action
        controller.setHotKeyPausedForRecording(true)
        // Activate app so our popover cleanly captures the upcoming keyDown event
        NSApp.activate(ignoringOtherApps: true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Escape cancels recording
            if event.keyCode == 53 {
                stopRecordingShortcut()
                return nil
            }

            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let carbonMods = GlobalHotKeyManager.carbonModifiers(from: flags)
            guard carbonMods != 0 else {
                controller.showToast(t.toastShortcutNeedModifier, isError: true)
                return nil
            }

            let newBinding = HotKeyBinding(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            controller.updateHotKey(action: action, binding: newBinding)
            stopRecordingShortcut()
            return nil
        }
    }

    private func stopRecordingShortcut() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if recordingAction != nil {
            recordingAction = nil
            controller.setHotKeyPausedForRecording(false)
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Text(footerShortcutHint)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            Spacer()
            Button(t.quit) {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
    }

    private var footerShortcutHint: String {
        var hints: [String] = []
        if let jump = controller.settings.binding(for: .jumpToChorus)?.displayString {
            hints.append("\(jump) \(t.jumpToChorus)")
        }
        if let fav = controller.settings.binding(for: .toggleFavorite)?.displayString {
            hints.append("\(fav) \(controller.settings.language == .zh ? "喜爱" : "Fav")")
        }
        if hints.isEmpty, let toggle = controller.settings.binding(for: .toggleCruise)?.displayString {
            hints.append("\(toggle) \(t.actionName(.toggleCruise))")
        }
        return hints.joined(separator: " · ")
    }
}

// MARK: - Interactive Visual Chorus Timeline Bar (Core Chorus + Lead-in / Tail-out Wings)

struct ChorusTimelineBar: View {
    let duration: Double
    let position: Double
    let coreWindow: ChorusWindow?
    let effectiveWindow: ChorusWindow?
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let safeDur = max(1.0, duration)
            let posRatio = max(0, min(1, position / safeDur))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(height: 6)

                if let eff = effectiveWindow {
                    let effStart = max(0, min(1, eff.start / safeDur))
                    let effEnd = max(effStart, min(1, eff.end / safeDur))
                    let effX = effStart * w
                    let effW = max(6, (effEnd - effStart) * w)

                    Capsule()
                        .fill(Color.pink.opacity(0.35))
                        .frame(width: effW, height: 6)
                        .offset(x: effX)
                }

                if let core = coreWindow {
                    let startRatio = max(0, min(1, core.start / safeDur))
                    let endRatio = max(startRatio, min(1, core.end / safeDur))
                    let highlightX = startRatio * w
                    let highlightW = max(6, (endRatio - startRatio) * w)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.pink, Color.accentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: highlightW, height: 6)
                        .offset(x: highlightX)
                }

                Circle()
                    .fill(Color.primary)
                    .frame(width: 10, height: 10)
                    .shadow(radius: 1)
                    .offset(x: max(0, min(w - 10, posRatio * w - 5)))
            }
            .frame(height: 14)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        let ratio = max(0, min(1, value.location.x / w))
                        onSeek(ratio * safeDur)
                    }
            )
        }
        .frame(height: 14)
    }
}
