import AppKit
import ChorusCore
import SwiftUI

@main
struct AppleMusicChorusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = ChorusController()
    @StateObject private var launchAtLogin = LaunchAtLoginManager()

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(
                controller: controller,
                launchAtLogin: launchAtLogin
            )
            .onAppear {
                launchAtLogin.refresh()
            }
        } label: {
            Image(systemName: menuBarSymbolName)
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarSymbolName: String {
        if !controller.settings.enabled {
            return "music.note"
        }
        if controller.currentTrack?.state == .playing {
            return "waveform"
        }
        return "music.quarternote.3"
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep app strictly as a menu bar utility (no Dock icon), even when launched via `swift run`.
        NSApp.setActivationPolicy(.accessory)
    }
}
