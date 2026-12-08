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
    }

    static let presets: [Hotkey] = [
        Hotkey(keyCode: UInt32(kVK_Escape), modifiers: UInt32(optionKey), label: "⌥ Esc"),
        Hotkey(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey | cmdKey), label: "⌃⌥⌘ B"),
        Hotkey(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | optionKey | cmdKey), label: "⌃⌥⌘ D"),
    ]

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
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let service = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { service.onToggle?() }
            return noErr
        }, 1, &eventType, selfPtr, &handlerRef)
    }
}
