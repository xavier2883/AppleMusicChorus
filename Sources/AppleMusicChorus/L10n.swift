import ChorusCore
import Foundation

struct L10n {
    let lang: AppLanguage

    private var zh: Bool { lang == .zh }

    var appTitle: String { zh ? "Apple Music 副歌助手" : "Apple Music Chorus" }
    var cruiseRunning: String { zh ? "巡航模式运行中" : "Chorus Cruise Active" }
    var cruisePaused: String { zh ? "巡航模式已暂停" : "Chorus Cruise Paused" }

    var permissionWarning: String {
        zh ? "需要“自动化”权限以控制 Apple Music" : "Automation permission required to control Apple Music"
    }
    var openAutomationSettings: String {
        zh ? "打开系统设置 → 自动化" : "Open Settings → Automation"
    }

    var unknownArtist: String { zh ? "未知艺人" : "Unknown Artist" }
    var effectivePlayPrefix: String { zh ? "实播" : "Play" }
    var chorusPrefix: String { zh ? "高潮" : "Chorus" }
    var detectingChorus: String { zh ? "识别高潮区间中…" : "Detecting chorus…" }
    var shortTrackSkipped: String {
        zh ? "当前为电台直播或短音频（< 30秒），已自动跳过副歌巡航。" : "Live radio or short track (< 30s) — chorus cruise skipped."
    }
    var noTrackPlaying: String {
        zh ? "未检测到正在播放的 Apple Music 曲目" : "No Apple Music track currently playing"
    }
    var badgeNotApplicable: String { zh ? "不适用" : "N/A" }
    var badgeDetecting: String { zh ? "识别中" : "Finding" }

    func prefetchRunning(_ ready: Int, _ total: Int) -> String {
        zh ? "后台预缓存后续 \(ready)/\(total) 首…" : "Prefetching next \(ready)/\(total) tracks…"
    }
    func prefetchDone(_ ready: Int, _ total: Int) -> String {
        zh ? "已预缓存后续 \(ready)/\(total) 首 · 切歌秒跳" : "Prefetched next \(ready)/\(total) · Instant jump"
    }

    // Quick actions
    var jumpToChorus: String { zh ? "跳高潮" : "Jump" }
    var jumpTooltip: String { zh ? "立即跳转到副歌起点" : "Jump to chorus start now" }
    var markStart: String { zh ? "设起点" : "Start" }
    var markStartTooltip: String { zh ? "将当前播放位置设为副歌起点" : "Set current position as chorus start" }
    var markEnd: String { zh ? "设终点" : "End" }
    var markEndTooltip: String { zh ? "将当前播放位置设为副歌终点" : "Set current position as chorus end" }
    var loopOnTooltip: String { zh ? "已开启单曲循环副歌" : "Chorus loop enabled" }
    var loopFollowingAppleMusicTooltip: String {
        zh ? "已跟随 Apple Music 单曲循环（自动循环副歌）" : "Following Apple Music Repeat One (looping chorus)"
    }
    var loopOffTooltip: String { zh ? "单曲循环当前副歌" : "Loop current chorus" }
    var favoriteAddTooltip: String { zh ? "添加到 Apple Music「喜爱歌曲」" : "Add to Apple Music Favorite Songs" }
    var favoriteRemoveTooltip: String { zh ? "从「喜爱歌曲」中移除" : "Remove from Favorite Songs" }

    // Padding
    var leadInTitle: String { zh ? "前多播" : "Lead-in" }
    var tailOutTitle: String { zh ? "后多播" : "Tail-out" }
    var leadInHelp: String {
        zh ? "高潮前提前播放的秒数（0–15秒），调节进入高潮的节奏" : "Extra seconds before chorus start (0–15s)"
    }
    var tailOutHelp: String {
        zh ? "高潮后延长播放的秒数（0–15秒），调节结束高潮的节奏" : "Extra seconds after chorus end (0–15s)"
    }

    // Manual editor
    var manualEditorHint: String {
        zh ? "手动设置核心副歌起止时间（支持 0:52 或 52.5）" : "Set core chorus range (e.g. 0:52 or 52.5)"
    }
    var startPlaceholder: String { zh ? "起点" : "Start" }
    var endPlaceholder: String { zh ? "终点" : "End" }
    var save: String { zh ? "保存" : "Save" }

    // Secondary actions
    var edit: String { zh ? "编辑" : "Edit" }
    var redetect: String { zh ? "重识别" : "Re-detect" }
    var redetectHelp: String {
        zh ? "忽略缓存，重新从网易云 / LRCLIB 获取副歌区间" : "Ignore cache and re-query Netease / LRCLIB"
    }
    var more: String { zh ? "更多" : "More" }
    var prefetchNow20: String { zh ? "立即预缓存当前歌单后 20 首" : "Prefetch next 20 playlist tracks now" }
    var writeLibrary: String { zh ? "写入资料库（同步手机起止时间）" : "Write to Library (sync to iPhone)" }
    var resetLibrary: String { zh ? "恢复当前歌曲完整播放" : "Reset track to full playback" }
    var clearManualMark: String { zh ? "清除当前歌曲手动标记" : "Clear manual mark for this track" }

    // Settings
    var settingsHeader: String { zh ? "偏好设置、预缓存与快捷键" : "Settings, Prefetch & Shortcuts" }
    var prefetchSettingLabel: String { zh ? "自动预缓存后续曲目" : "Auto-prefetch next tracks" }
    var off: String { zh ? "关闭" : "Off" }
    func nextNTracks(_ n: Int) -> String { zh ? "后 \(n) 首" : "Next \(n)" }
    var fadeToggle: String { zh ? "平滑淡出 / 淡入切歌" : "Smooth fade-out / fade-in transitions" }
    var launchAtLoginToggle: String { zh ? "开机自动启动" : "Launch at login" }
    var hotKeysToggle: String { zh ? "启用全局快捷键" : "Enable global shortcuts" }
    var shortcutsSectionTitle: String { zh ? "自定义快捷键（点击按键框录制）" : "Custom Shortcuts (click badge to record)" }
    var resetShortcuts: String { zh ? "恢复默认" : "Reset" }
    var pressShortcut: String { zh ? "按下快捷键…" : "Press keys…" }
    var unbound: String { zh ? "未设置" : "None" }
    var defaultStartLabel: String { zh ? "默认估算起点" : "Fallback start" }
    var defaultLengthLabel: String { zh ? "默认估算时长" : "Fallback length" }
    func secondsShort(_ s: Int) -> String { zh ? "\(s)秒" : "\(s)s" }
    func cacheSummary(manual: Int, online: Int, seed: Int) -> String {
        zh ? "缓存：手动 \(manual) · 在线 \(online) · 热歌 \(seed)" : "Cache: Manual \(manual) · Online \(online) · Seed \(seed)"
    }
    var clearOnlineCache: String { zh ? "清在线" : "Clear Online" }
    var quit: String { zh ? "退出" : "Quit" }

    func actionName(_ action: HotKeyAction) -> String {
        switch (action, lang) {
        case (.toggleCruise, .zh):   return "开关副歌巡航"
        case (.toggleCruise, .en):   return "Toggle Cruise"
        case (.jumpToChorus, .zh):   return "立即跳到副歌"
        case (.jumpToChorus, .en):   return "Jump to Chorus"
        case (.toggleFavorite, .zh): return "喜爱当前歌曲"
        case (.toggleFavorite, .en): return "Favorite Track"
        case (.markStart, .zh):      return "设当前为起点"
        case (.markStart, .en):      return "Mark Start"
        case (.markEnd, .zh):        return "设当前为终点"
        case (.markEnd, .en):        return "Mark End"
        }
    }

    // Toasts
    var toastCruiseOn: String { zh ? "副歌巡航已开启" : "Chorus cruise enabled" }
    var toastCruiseOff: String { zh ? "副歌巡航已暂停" : "Chorus cruise paused" }
    var toastLoopOn: String { zh ? "已开启单曲循环副歌" : "Chorus loop enabled" }
    var toastLoopOff: String { zh ? "已关闭单曲循环副歌" : "Chorus loop disabled" }
    var toastNoTrack: String { zh ? "未检测到播放中的歌曲" : "No track currently playing" }
    var toastFavorited: String { zh ? "已添加到 Apple Music「喜爱歌曲」" : "Added to Favorite Songs" }
    var toastUnfavorited: String { zh ? "已从「喜爱歌曲」中移除" : "Removed from Favorite Songs" }
    func toastFavoriteFailed(_ err: String) -> String {
        zh ? "喜爱操作失败（请确认歌曲可加入资料库）：\(err)" : "Failed to update Favorite: \(err)"
    }
    func toastJumped(_ t: String) -> String { zh ? "已跳转至 \(t)" : "Jumped to \(t)" }
    func toastJumpFailed(_ err: String) -> String { zh ? "跳转失败：\(err)" : "Jump failed: \(err)" }
    func toastSeekFailed(_ err: String) -> String { zh ? "定位失败：\(err)" : "Seek failed: \(err)" }
    func toastMarkedStart(_ t: String) -> String { zh ? "已设副歌起点：\(t)" : "Chorus start set: \(t)" }
    func toastMarkedEnd(_ t: String) -> String { zh ? "已设副歌终点：\(t)" : "Chorus end set: \(t)" }
    var toastEndMustExceedStart: String { zh ? "结束时间必须大于开始时间" : "End time must be after start time" }
    func toastSavedRange(_ s: String, _ e: String) -> String { zh ? "已保存 \(s) ~ \(e)" : "Saved \(s) ~ \(e)" }
    var toastClearedManual: String { zh ? "已清除手动标记，重新匹配中…" : "Manual mark cleared, re-matching…" }
    var toastNoManualMark: String { zh ? "当前歌曲没有手动标记" : "No manual mark on this track" }
    var toastRedetecting: String { zh ? "正在重新从网易云 / LRCLIB 识别…" : "Re-detecting via Netease / LRCLIB…" }
    func toastSyncedLibrary(_ s: String, _ e: String) -> String {
        zh ? "已写入资料库（\(s) ~ \(e)）" : "Written to Library (\(s) ~ \(e))"
    }
    var toastSyncFailed: String {
        zh ? "写入失败：请先将歌曲加入资料库" : "Write failed: add track to your Library first"
    }
    func toastResetLibrary(_ dur: String) -> String {
        zh ? "已恢复完整播放（0:00 ~ \(dur)）" : "Restored full playback (0:00 ~ \(dur))"
    }
    func toastResetFailed(_ err: String) -> String { zh ? "恢复失败：\(err)" : "Reset failed: \(err)" }
    var toastClearedCache: String { zh ? "已清空在线识别缓存" : "Cleared online chorus cache" }
    func toastPrefetching(_ n: Int) -> String {
        zh ? "正在后台预缓存歌单后 \(n) 首…" : "Prefetching next \(n) playlist tracks…"
    }
    var toastNoUpcoming: String {
        zh ? "当前播放列表没有后续可预缓存曲目" : "No upcoming tracks found in current playlist"
    }
    func toastPrefetchDone(_ ready: Int, _ total: Int) -> String {
        zh ? "已预缓存后续 \(ready)/\(total) 首，切歌可秒跳" : "Prefetched \(ready)/\(total) upcoming tracks"
    }
    var toastLoginOn: String { zh ? "已开启开机自启动" : "Launch at login enabled" }
    var toastLoginOff: String { zh ? "已关闭开机自启动" : "Launch at login disabled" }
    var toastShortcutsReset: String { zh ? "已恢复默认快捷键" : "Shortcuts reset to defaults" }
    var toastShortcutNeedModifier: String {
        zh ? "快捷键需包含至少一个修饰键（⌘ / ⌃ / ⌥ / ⇧）" : "Shortcut must include a modifier key (⌘ / ⌃ / ⌥ / ⇧)"
    }
}
