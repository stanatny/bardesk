import AppKit
import Carbon.HIToolbox

/// 全局热键服务（Carbon RegisterEventHotKey，不需要辅助功能权限）
final class HotkeyService {
    static let shared = HotkeyService()

    /// 可选的回桌键预设
    struct Hotkey: Equatable, Identifiable {
        let keyCode: UInt32
        let modifiers: UInt32
        let label: String
        var id: String { label }
        var menuKey: String { keyCode == UInt32(kVK_ANSI_A) ? "a" : "l" }
        var menuModifiers: NSEvent.ModifierFlags {
            modifiers & UInt32(cmdKey) == 0 ? [.control, .option] : [.control, .option, .command]
        }
    }

    static let presets: [Hotkey] = [
        Hotkey(keyCode: UInt32(kVK_Escape), modifiers: UInt32(optionKey), label: "⌥ Esc"),
        Hotkey(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey | cmdKey), label: "⌃⌥⌘ B"),
        Hotkey(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | optionKey | cmdKey), label: "⌃⌥⌘ D"),
    ]

    static let awayPresets: [Hotkey] = [
        Hotkey(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥ L"),
        Hotkey(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(controlKey | optionKey | cmdKey), label: "⌃⌥⌘ L"),
        Hotkey(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | optionKey | cmdKey), label: "⌃⌥⌘ A"),
    ]

    var onAway: (() -> Void)?
    private var awayRef: EventHotKeyRef?

    func registerAway(_ hotkey: Hotkey) -> Bool {
        unregisterAway()
        installHandlerIfNeeded()
        let id = EventHotKeyID(signature: 0x6272_646B, id: 2)
        let status = RegisterEventHotKey(hotkey.keyCode, hotkey.modifiers, id, GetApplicationEventTarget(), 0, &awayRef)
        if status != noErr { Log.error("away shortcut registration failed, status=\(status)") }
        return status == noErr
    }

    func unregisterAway() {
        if let ref = awayRef { UnregisterEventHotKey(ref); awayRef = nil }
    }

    var onToggle: (() -> Void)?
    private(set) var current: Hotkey = HotkeyService.presets[0]
    private(set) var registrationFailed = false

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    func register(_ hotkey: Hotkey) -> Bool {
        unregister()
        current = hotkey
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x6272_646B, id: 1)  // 'brdk'
        let status = RegisterEventHotKey(hotkey.keyCode, hotkey.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status != noErr {
            // 热键被其他应用占用，记录英文日志并提示用户
            Log.error(String(format: "hotkey registration failed, status=%d", status))
            registrationFailed = true
            return false
        }
        registrationFailed = false
        hotKeyRef = ref
        return true
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private var isHandlerInstalled = false

    private func installHandlerIfNeeded() {
        guard !isHandlerInstalled else { return }
        isHandlerInstalled = true
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID) == noErr, hotKeyID.signature == 0x6272_646B,
                  hotKeyID.id == 1 || hotKeyID.id == 2 else { return OSStatus(eventNotHandledErr) }
            let service = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
            let action = hotKeyID.id == 2 ? service.onAway : service.onToggle
            DispatchQueue.main.async { action?() }
            return noErr
        }, 1, &eventType, selfPtr, &handlerRef)
    }
}
