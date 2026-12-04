import ChorusCore
import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginManager: ObservableObject {
    @Published private(set) var isEnabled: Bool = false

    init() {
        refresh()
    }

    func refresh() {
        isEnabled = (SMAppService.mainApp.status == .enabled)
    }

    func setEnabled(_ enabled: Bool, language: AppLanguage = .zh) -> String? {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            refresh()
            return language == .zh
                ? "请从打包好的 AppleMusicChorus.app 运行后开启开机自启"
                : "Please run from the packaged AppleMusicChorus.app to enable Launch at Login"
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
            return nil
        } catch {
            refresh()
            return language == .zh
                ? "设置开机自启失败：\(error.localizedDescription)"
                : "Failed to update Launch at Login: \(error.localizedDescription)"
        }
    }
}
