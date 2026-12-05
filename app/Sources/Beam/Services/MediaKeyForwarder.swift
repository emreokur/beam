import Cocoa
import Foundation

final class MediaKeyForwarder {
    static let shared = MediaKeyForwarder()

    private var eventPort: CFMachPort?
    private var eventPortSource: CFRunLoopSource?

    private let nxSysDefined: UInt32 = 14
    private let nxKeyTypePlay = 16
    private let nxKeyTypeNext = 17
    private let nxKeyTypePrevious = 18
    private let nxKeyTypeFast = 19
    private let nxKeyTypeRewind = 20

    private init() {
        let mask = CGEventMask(1 << nxSysDefined)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        eventPort = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let forwarder = Unmanaged<MediaKeyForwarder>.fromOpaque(refcon).takeUnretainedValue()
                return forwarder.handleEvent(type: type, event: event)
            },
            userInfo: selfPtr
        )
        if let eventPort {
            eventPortSource = CFMachPortCreateRunLoopSource(kCFAllocatorSystemDefault, eventPort, 0)
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard let src = eventPortSource else { return }
        if enabled {
            if !CFRunLoopContainsSource(CFRunLoopGetMain(), src, .commonModes) {
                CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
            }
            if let port = eventPort {
                CGEvent.tapEnable(tap: port, enable: true)
            }
        } else {
            if CFRunLoopContainsSource(CFRunLoopGetMain(), src, .commonModes) {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            }
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout, let port = eventPort {
            CGEvent.tapEnable(tap: port, enable: true)
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == nxSysDefined else {
            return Unmanaged.passUnretained(event)
        }
        guard let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }

        let data1 = nsEvent.data1
        let keyCode = Int((UInt32(bitPattern: Int32(truncatingIfNeeded: data1)) & 0xFFFF0000) >> 16)
        guard [nxKeyTypePlay, nxKeyTypeNext, nxKeyTypeFast, nxKeyTypePrevious, nxKeyTypeRewind].contains(keyCode) else {
            return Unmanaged.passUnretained(event)
        }

        let keyFlags = data1 & 0x0000FFFF
        let keyIsPressed = ((keyFlags & 0xFF00) >> 8) == 0xA

        if !keyIsPressed {
            let cmd: String
            switch keyCode {
            case nxKeyTypePlay: cmd = "playpause"
            case nxKeyTypeNext, nxKeyTypeFast: cmd = "next track"
            default: cmd = "previous track"
            }
            forwardCommand(cmd)
        }

        return nil
    }

    private func forwardCommand(_ command: String) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        DispatchQueue.global(qos: .userInitiated).async {
            if running.contains("com.apple.Music") {
                _ = AppleScriptHelper.runAppleScript("tell application \"Music\" to \(command)")
            }
            if running.contains("com.spotify.client") {
                _ = AppleScriptHelper.runAppleScript("tell application \"Spotify\" to \(command)")
            }
            if running.contains("com.sertacozercan.Kaset") {
                _ = AppleScriptHelper.runAppleScript("tell application \"Kaset\" to \(command)")
            }
        }
    }
}
