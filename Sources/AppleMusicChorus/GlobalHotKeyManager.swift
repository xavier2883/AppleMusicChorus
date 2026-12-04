import AppKit
import Carbon
import ChorusCore
import Foundation

/// Registers customizable system-wide shortcuts via Carbon RegisterEventHotKey
/// (works globally without requiring macOS Accessibility permission).
@MainActor
final class GlobalHotKeyManager {
    private static let signature: OSType = 0x414D4348 // 'AMCH'
    private static weak var sharedInstance: GlobalHotKeyManager?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var onAction: ((HotKeyAction) -> Void)?
    private var currentBindings: [String: HotKeyBinding] = ChorusSettings.defaultHotKeyBindings
    private var isEnabled = true
    private var isPausedForRecording = false

    func configure(
        enabled: Bool,
        bindings: [String: HotKeyBinding],
        handler: @escaping (HotKeyAction) -> Void
    ) {
        self.onAction = handler
        self.isEnabled = enabled
        self.currentBindings = bindings
        Self.sharedInstance = self
        installHandlerIfNeeded()
        reloadRegistrations()
    }

    func update(enabled: Bool, bindings: [String: HotKeyBinding]) {
        self.isEnabled = enabled
        self.currentBindings = bindings
        reloadRegistrations()
    }

    func setPausedForRecording(_ paused: Bool) {
        self.isPausedForRecording = paused
        reloadRegistrations()
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr,
                  hotKeyID.signature == GlobalHotKeyManager.signature,
                  let action = HotKeyAction.from(numericID: hotKeyID.id) else {
                return noErr
            }
            Task { @MainActor in
                GlobalHotKeyManager.sharedInstance?.onAction?(action)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
    }

    private func reloadRegistrations() {
        unregisterAll()
        guard isEnabled, !isPausedForRecording else { return }

        for action in HotKeyAction.allCases {
            guard let binding = currentBindings[action.rawValue] else { continue }
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: Self.signature, id: action.numericID)
            let status = RegisterEventHotKey(
                binding.keyCode,
                binding.carbonModifiers,
                hkID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
            }
        }
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option)  { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.shift)   { mods |= UInt32(shiftKey) }
        return mods
    }
}
