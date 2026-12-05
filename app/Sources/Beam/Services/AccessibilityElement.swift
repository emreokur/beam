import Carbon
import Cocoa
import Foundation

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError

private let kAXEnhancedUserInterface: String = "AXEnhancedUserInterface"

final class AccessibilityElement {
    private let underlyingElement: AXUIElement

    required init(_ axUIElement: AXUIElement) {
        self.underlyingElement = axUIElement
    }

    static func frontmostApplication() -> AccessibilityElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return AccessibilityElement(AXUIElementCreateApplication(app.processIdentifier))
    }

    static func frontmostWindow() -> AccessibilityElement? {
        guard let appElement = frontmostApplication() else { return nil }
        if let focused = appElement.withAttribute(NSAccessibility.Attribute.focusedWindow as CFString) {
            return focused
        }
        return appElement.allWindows().first
    }

    static func frontmostWindowRect() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }

        let appElement = AccessibilityElement(AXUIElementCreateApplication(app.processIdentifier))
        if let window = appElement.withAttribute(NSAccessibility.Attribute.focusedWindow as CFString) {
            let rect = window.rectOfElement()
            if ScreenDetector.isUsableWindowRect(rect) { return rect }
        }
        return frontmostWindowRectFromCGWindowList(pid: app.processIdentifier)
    }

    func allWindows() -> [AccessibilityElement] {
        guard let app = application() else { return [] }
        var rawValue: AnyObject?
        if AXUIElementCopyAttributeValue(app.underlyingElement, NSAccessibility.Attribute.windows as CFString, &rawValue) == .success,
           let list = rawValue as? [AXUIElement]
        {
            return list.map { AccessibilityElement($0) }
        }
        return []
    }

    func getIdentifier() -> Int? {
        var identifier: CGWindowID = 0
        _ = _AXUIElementGetWindow(underlyingElement, &identifier)
        if identifier != 0 { return Int(identifier) }

        if let windowInfo = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] {
            let pid = getPid()
            let rect = rectOfElement()
            let matching = windowInfo.filter { dict in
                guard dict[kCGWindowOwnerPID as String] as? pid_t == pid,
                      let bounds = dict[kCGWindowBounds as String] as? [String: CGFloat]
                else { return false }
                return bounds["X"] == rect.origin.x
                    && bounds["Y"] == rect.origin.y
                    && bounds["Width"] == rect.width
                    && bounds["Height"] == rect.height
            }
            if let first = matching.first {
                return first[kCGWindowNumber as String] as? Int
            }
        }
        return nil
    }

    private func role() -> String? {
        return rawValue(for: .role) as? String
    }

    private func application() -> AccessibilityElement? {
        if role() == kAXApplicationRole { return self }
        return AccessibilityElement(AXUIElementCreateApplication(getPid()))
    }

    func withAttribute(_ attribute: CFString) -> AccessibilityElement? {
        var copied: AnyObject?
        if AXUIElementCopyAttributeValue(underlyingElement, attribute, &copied) == .success,
           let copied
        {
            return AccessibilityElement(copied as! AXUIElement)
        }
        return nil
    }

    func rectOfElement() -> CGRect {
        guard let position: CGPoint = value(for: .position),
              let size: CGSize = value(for: .size)
        else {
            return AccessibilityElement.frontmostWindowRectFromCGWindowList(pid: getPid()) ?? .null
        }
        return CGRect(origin: position, size: size)
    }

    static func frontmostWindowRectFromCGWindowList(pid: pid_t) -> CGRect? {
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: AnyObject]] else { return nil }

        for info in windowInfo {
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let y = bounds["Y"],
                  let w = bounds["Width"], let h = bounds["Height"]
            else { continue }
            let rect = CGRect(x: x, y: y, width: w, height: h)
            if ScreenDetector.isUsableWindowRect(rect) { return rect }
        }
        return nil
    }

    func getPid() -> pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(underlyingElement, &pid)
        return pid
    }

    func set(position: CGPoint) {
        if let value = AXValue.from(value: position, type: .cgPoint) {
            AXUIElementSetAttributeValue(underlyingElement, kAXPositionAttribute as CFString, value)
        }
    }

    func set(size: CGSize) {
        if let value = AXValue.from(value: size, type: .cgSize) {
            AXUIElementSetAttributeValue(underlyingElement, kAXSizeAttribute as CFString, value)
        }
    }

    private func rawValue(for attribute: NSAccessibility.Attribute) -> AnyObject? {
        var raw: AnyObject?
        let err = AXUIElementCopyAttributeValue(underlyingElement, attribute.rawValue as CFString, &raw)
        return err == .success ? raw : nil
    }

    private func value<T>(for attribute: NSAccessibility.Attribute) -> T? {
        if let raw = rawValue(for: attribute), CFGetTypeID(raw) == AXValueGetTypeID() {
            return (raw as! AXValue).toValue()
        }
        return nil
    }

    static func normalizeCoordinatesOf(_ rect: CGRect) -> CGRect {
        var normalized = rect
        if let primary = NSScreen.screens.first {
            normalized.origin.y = primary.frame.height - rect.maxY
        }
        return normalized
    }

    func setRectOf(_ rect: CGRect) {
        let app = application()
        var enhanced: Bool?
        if let app {
            enhanced = app.isEnhancedUserInterfaceEnabled()
            if enhanced == true {
                AXUIElementSetAttributeValue(app.underlyingElement, kAXEnhancedUserInterface as CFString, kCFBooleanFalse)
            }
        }
        set(size: rect.size)
        set(position: rect.origin)
        set(size: rect.size)
        if let app, enhanced == true {
            AXUIElementSetAttributeValue(app.underlyingElement, kAXEnhancedUserInterface as CFString, kCFBooleanTrue)
        }
    }

    func isEnhancedUserInterfaceEnabled() -> Bool? {
        var raw: AnyObject?
        let err = AXUIElementCopyAttributeValue(underlyingElement, kAXEnhancedUserInterface as CFString, &raw)
        if err == .success, let raw, CFGetTypeID(raw) == CFBooleanGetTypeID() {
            return CFBooleanGetValue((raw as! CFBoolean))
        }
        return nil
    }
}

private extension AXValue {
    func toValue<T>() -> T? {
        let ptr = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { ptr.deallocate() }
        return AXValueGetValue(self, AXValueGetType(self), ptr) ? ptr.pointee : nil
    }

    static func from<T>(value: T, type: AXValueType) -> AXValue? {
        var mutable = value
        return withUnsafePointer(to: &mutable) { AXValueCreate(type, $0) }
    }
}
