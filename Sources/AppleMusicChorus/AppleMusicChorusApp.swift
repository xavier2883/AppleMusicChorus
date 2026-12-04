import AppKit
import ChorusCore
import SwiftUI

/// Holds app-wide controllers without `@Published` properties so `AppleMusicChorusApp.body`
/// does not re-evaluate on every 0.65s playback position poll.
@MainActor
final class AppRuntime: ObservableObject {
    let controller = ChorusController()
    let launchAtLogin = LaunchAtLoginManager()
}

/// Observes only the menu bar icon symbol so the status bar item redraws exclusively
/// when the icon genuinely transitions between paused / idle / playing.
private struct MenuBarIconLabel: View {
    @ObservedObject var iconModel: MenuBarIconModel

    var body: some View {
        Image(systemName: iconModel.symbolName)
            .symbolRenderingMode(.hierarchical)
    }
}

@main
struct AppleMusicChorusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var runtime = AppRuntime()

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(
                controller: runtime.controller,
                launchAtLogin: runtime.launchAtLogin
            )
            .onAppear {
                runtime.launchAtLogin.refresh()
            }
        } label: {
            MenuBarIconLabel(iconModel: runtime.controller.iconModel)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep app strictly as a menu bar utility (no Dock icon), even when launched via `swift run`.
        NSApp.setActivationPolicy(.accessory)
    }
}
