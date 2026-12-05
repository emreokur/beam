import Carbon
import Cocoa
import Foundation

final class HotKeyService {
    static let shared = HotKeyService()

    private var eventHandlerRef: EventHandlerRef?
    private var mainHotKeyRef: EventHotKeyRef?
    private var settingsHotKeyRef: EventHotKeyRef?
    private var customHotKeyRefs: [EventHotKeyRef] = []
    private var hotKeyCallbacks: [UInt32: () -> Void] = [:]
    private var nextHotKeyId: UInt32 = 100

    private var localKeyDownMonitor: Any?
    private var localFlagsMonitor: Any?

    // Hyper Key
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var capsLockMappingApplied = false
    private var f18Down = false

    // Callbacks wired by AppState / SpotlightPanelManager
    var onToggleMain: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onCustomHotkey: ((String) -> Void)?
    var onLocalKeyDown: ((_ keyCode: UInt16, _ characters: String?, _ flags: NSEvent.ModifierFlags) -> Bool)?

    private init() {
        installCarbonHandler()
        installLocalMonitors()
    }

    deinit {
        if capsLockMappingApplied {
            resetCapsLockMapping()
        }
        if let localKeyDownMonitor { NSEvent.removeMonitor(localKeyDownMonitor) }
        if let localFlagsMonitor { NSEvent.removeMonitor(localFlagsMonitor) }
        if let mainHotKeyRef { UnregisterEventHotKey(mainHotKeyRef) }
        if let settingsHotKeyRef { UnregisterEventHotKey(settingsHotKeyRef) }
        for ref in customHotKeyRefs { UnregisterEventHotKey(ref) }
        if let eventHandlerRef { RemoveEventHandler(eventHandlerRef) }
    }

    private func installCarbonHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                let service = Unmanaged<HotKeyService>.fromOpaque(userData).takeUnretainedValue()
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
                guard status == noErr else { return status }
                DispatchQueue.main.async {
                    service.hotKeyCallbacks[hotKeyID.id]?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func installLocalMonitors() {
        localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 36,
               let textInput = event.window?.firstResponder as? NSTextInputClient,
               textInput.hasMarkedText()
            {
                return event
            }
            let handled = self.onLocalKeyDown?(event.keyCode, event.charactersIgnoringModifiers, event.modifierFlags) ?? false
            return handled ? nil : event
        }
    }

    func setGlobalShortcut(_ key: String) {
        if let mainHotKeyRef {
            UnregisterEventHotKey(mainHotKeyRef)
            self.mainHotKeyRef = nil
        }
        let modifiers: UInt32
        switch key {
        case "command": modifiers = UInt32(cmdKey)
        case "control": modifiers = UInt32(controlKey)
        default: modifiers = UInt32(optionKey)
        }
        let hkID = EventHotKeyID(signature: 0x4245_4D31, id: 1) // 'BEM1'
        hotKeyCallbacks[1] = { [weak self] in
            self?.onToggleMain?()
        }
        RegisterEventHotKey(UInt32(kVK_Space), modifiers, hkID, GetApplicationEventTarget(), 0, &mainHotKeyRef)
    }

    func setSettingsHotKeyEnabled(_ enabled: Bool) {
        if let settingsHotKeyRef {
            UnregisterEventHotKey(settingsHotKeyRef)
            self.settingsHotKeyRef = nil
        }
        guard enabled else { return }
        let hkID = EventHotKeyID(signature: 0x534F_4C32, id: 2)
        hotKeyCallbacks[2] = { [weak self] in
            self?.onOpenSettings?()
        }
        RegisterEventHotKey(UInt32(kVK_ANSI_Comma), UInt32(cmdKey), hkID, GetApplicationEventTarget(), 0, &settingsHotKeyRef)
    }

    func updateCustomHotkeys(_ shortcutMap: [String: String]) {
        for ref in customHotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        customHotKeyRefs.removeAll()
        hotKeyCallbacks = hotKeyCallbacks.filter { $0.key < 100 }
        nextHotKeyId = 100

        for (itemId, rawShortcut) in shortcutMap {
            let trimmed = rawShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let (keyCode, modifiers) = parseShortcut(trimmed) else { continue }
            let id = nextHotKeyId
            nextHotKeyId += 1
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: 0x534F_4C33, id: id)
            hotKeyCallbacks[id] = { [weak self] in
                self?.onCustomHotkey?(itemId)
            }
            if RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr,
               let ref
            {
                customHotKeyRefs.append(ref)
            }
        }
    }

    private func parseShortcut(_ shortcut: String) -> (UInt32, UInt32)? {
        var modifiers: UInt32 = 0
        var keyCode: UInt32?
        for comp in shortcut.split(separator: "+") {
            let token = comp.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch token {
            case "⌘", "cmd", "command": modifiers |= UInt32(cmdKey)
            case "⌃", "control", "ctrl": modifiers |= UInt32(controlKey)
            case "⌥", "option", "alt": modifiers |= UInt32(optionKey)
            case "⇧", "shift": modifiers |= UInt32(shiftKey)
            default: keyCode = virtualKeyCode(for: token)
            }
        }
        guard let code = keyCode else { return nil }
        return (code, modifiers)
    }

    private func virtualKeyCode(for token: String) -> UInt32? {
        switch token {
        case "space", "␣": return UInt32(kVK_Space)
        case "return", "enter", "↩": return UInt32(kVK_Return)
        case "up", "↑": return UInt32(kVK_UpArrow)
        case "down", "↓": return UInt32(kVK_DownArrow)
        case "left", "←": return UInt32(kVK_LeftArrow)
        case "right", "→": return UInt32(kVK_RightArrow)
        case "a": return UInt32(kVK_ANSI_A)
        case "b": return UInt32(kVK_ANSI_B)
        case "c": return UInt32(kVK_ANSI_C)
        case "d": return UInt32(kVK_ANSI_D)
        case "e": return UInt32(kVK_ANSI_E)
        case "f": return UInt32(kVK_ANSI_F)
        case "g": return UInt32(kVK_ANSI_G)
        case "h": return UInt32(kVK_ANSI_H)
        case "i": return UInt32(kVK_ANSI_I)
        case "j": return UInt32(kVK_ANSI_J)
        case "k": return UInt32(kVK_ANSI_K)
        case "l": return UInt32(kVK_ANSI_L)
        case "m": return UInt32(kVK_ANSI_M)
        case "n": return UInt32(kVK_ANSI_N)
        case "o": return UInt32(kVK_ANSI_O)
        case "p": return UInt32(kVK_ANSI_P)
        case "q": return UInt32(kVK_ANSI_Q)
        case "r": return UInt32(kVK_ANSI_R)
        case "s": return UInt32(kVK_ANSI_S)
        case "t": return UInt32(kVK_ANSI_T)
        case "u": return UInt32(kVK_ANSI_U)
        case "v": return UInt32(kVK_ANSI_V)
        case "w": return UInt32(kVK_ANSI_W)
        case "x": return UInt32(kVK_ANSI_X)
        case "y": return UInt32(kVK_ANSI_Y)
        case "z": return UInt32(kVK_ANSI_Z)
        case "0": return UInt32(kVK_ANSI_0)
        case "1": return UInt32(kVK_ANSI_1)
        case "2": return UInt32(kVK_ANSI_2)
        case "3": return UInt32(kVK_ANSI_3)
        case "4": return UInt32(kVK_ANSI_4)
        case "5": return UInt32(kVK_ANSI_5)
        case "6": return UInt32(kVK_ANSI_6)
        case "7": return UInt32(kVK_ANSI_7)
        case "8": return UInt32(kVK_ANSI_8)
        case "9": return UInt32(kVK_ANSI_9)
        case ",": return UInt32(kVK_ANSI_Comma)
        case ".": return UInt32(kVK_ANSI_Period)
        case "/": return UInt32(kVK_ANSI_Slash)
        default: return nil
        }
    }

    // MARK: - Hyper Key (Caps Lock -> Cmd+Ctrl+Opt+Shift)

    func setHyperKeyEnabled(_ enabled: Bool) {
        if enabled {
            setupCapsLockMonitoring()
        } else {
            resetCapsLockMonitoring()
        }
    }

    private func setupCapsLockMonitoring() {
        guard eventTap == nil else { return }
        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let mgr = Unmanaged<HotKeyService>.fromOpaque(refcon).takeUnretainedValue()
                return mgr.handleCapsLockEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        setCapsLockMapping()
    }

    private func resetCapsLockMonitoring() {
        if capsLockMappingApplied {
            resetCapsLockMapping()
            capsLockMappingApplied = false
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
            self.eventTap = nil
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes)
            runLoopSource = nil
        }
    }

    private func setCapsLockMapping() {
        let mapping: [[String: Any]] = [[
            "HIDKeyboardModifierMappingSrc": 0x7_0000_0039,
            "HIDKeyboardModifierMappingDst": 0x7_0000_006D,
        ]]
        executeHidutil(payload: ["UserKeyMapping": mapping])
        capsLockMappingApplied = true
    }

    private func resetCapsLockMapping() {
        executeHidutil(payload: ["UserKeyMapping": []])
    }

    private func executeHidutil(payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        proc.arguments = ["property", "--set", json]
        try? proc.run()
        proc.waitUntilExit()
    }

    private func handleCapsLockEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let code = UInt8(event.getIntegerValueField(.keyboardEventKeycode))
        if (type == .keyDown || type == .keyUp) && code == UInt8(kVK_F18) {
            f18Down = (type == .keyDown)
            return nil
        }
        if f18Down && code != UInt8(kVK_F18) {
            event.flags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
        }
        return Unmanaged.passUnretained(event)
    }
}
