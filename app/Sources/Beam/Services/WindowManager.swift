import Cocoa
import Foundation

enum Quarter { case topLeft, topRight, bottomLeft, bottomRight }
enum Third { case left, center, right }
enum TwoThirds { case left, right }
enum ScreenHalf { case top, bottom, left, right }

private enum LastWindowAction {
    case leftHalf, leftThird, leftTwoThirds
    case rightHalf, rightThird, rightTwoThirds
    case top, bottom, bottomLeft, bottomRight, topLeft, topRight, fullScreen, center
}

final class WindowManager {
    static let shared = WindowManager()
    private let screenDetector = ScreenDetector()
    private var lastActions: [Int: LastWindowAction] = [:]

    private init() {}

    func moveHalf(_ half: ScreenHalf) {
        guard let window = AccessibilityElement.frontmostWindow(),
              let usable = screenDetector.detectScreens(using: window),
              let id = window.getIdentifier()
        else { NSSound.beep(); return }

        let frame = AccessibilityElement.normalizeCoordinatesOf(usable.frameOfCurrentScreen)
        var origin = frame.origin
        var size = frame.size

        switch half {
        case .top:
            size = CGSize(width: frame.width, height: frame.height / 2)
            lastActions[id] = .top
        case .bottom:
            origin.y += frame.height / 2
            size = CGSize(width: frame.width, height: frame.height / 2)
            lastActions[id] = .bottom
        case .right:
            let wHalf = frame.width / 2
            let wThird = frame.width / 3
            let wTwoThirds = wThird * 2
            switch lastActions[id] {
            case .rightHalf:
                origin.x += wTwoThirds
                size.width = wThird
                lastActions[id] = .rightThird
            case .rightThird:
                origin.x += wThird
                size.width = wTwoThirds
                lastActions[id] = .rightTwoThirds
            default:
                origin.x += wHalf
                size.width = wHalf
                lastActions[id] = .rightHalf
            }
        case .left:
            let wHalf = frame.width / 2
            let wThird = frame.width / 3
            let wTwoThirds = wThird * 2
            switch lastActions[id] {
            case .leftHalf:
                size.width = wThird
                lastActions[id] = .leftThird
            case .leftThird:
                size.width = wTwoThirds
                lastActions[id] = .leftTwoThirds
            default:
                size.width = wHalf
                lastActions[id] = .leftHalf
            }
        }
        window.setRectOf(CGRect(origin: origin, size: size))
    }

    func moveQuarter(_ corner: Quarter) {
        guard let window = AccessibilityElement.frontmostWindow(),
              let usable = screenDetector.detectScreens(using: window),
              let id = window.getIdentifier()
        else { NSSound.beep(); return }

        let frame = AccessibilityElement.normalizeCoordinatesOf(usable.frameOfCurrentScreen)
        var origin = frame.origin
        switch corner {
        case .topLeft:
            lastActions[id] = .topLeft
        case .topRight:
            origin.x += frame.width / 2
            lastActions[id] = .topRight
        case .bottomLeft:
            origin.y += frame.height / 2
            lastActions[id] = .bottomLeft
        case .bottomRight:
            origin.x += frame.width / 2
            origin.y += frame.height / 2
            lastActions[id] = .bottomRight
        }
        window.setRectOf(CGRect(origin: origin, size: CGSize(width: frame.width / 2, height: frame.height / 2)))
    }

    func moveThird(_ third: Third) {
        guard let window = AccessibilityElement.frontmostWindow(),
              let usable = screenDetector.detectScreens(using: window),
              let id = window.getIdentifier()
        else { NSSound.beep(); return }

        let frame = AccessibilityElement.normalizeCoordinatesOf(usable.frameOfCurrentScreen)
        var origin = frame.origin
        switch third {
        case .left:
            lastActions[id] = .leftThird
        case .center:
            origin.x += frame.width / 3
            lastActions[id] = .center
        case .right:
            origin.x += (frame.width / 3) * 2
            lastActions[id] = .rightThird
        }
        window.setRectOf(CGRect(origin: origin, size: CGSize(width: frame.width / 3, height: frame.height)))
    }

    func moveTwoThirds(_ twoThirds: TwoThirds) {
        guard let window = AccessibilityElement.frontmostWindow(),
              let usable = screenDetector.detectScreens(using: window),
              let id = window.getIdentifier()
        else { NSSound.beep(); return }

        let frame = AccessibilityElement.normalizeCoordinatesOf(usable.frameOfCurrentScreen)
        var origin = frame.origin
        switch twoThirds {
        case .left:
            lastActions[id] = .leftTwoThirds
        case .right:
            origin.x += frame.width / 3
            lastActions[id] = .rightTwoThirds
        }
        window.setRectOf(CGRect(origin: origin, size: CGSize(width: (frame.width / 3) * 2, height: frame.height)))
    }

    func fullscreen() {
        guard let window = AccessibilityElement.frontmostWindow(),
              let usable = screenDetector.detectScreens(using: window),
              let id = window.getIdentifier()
        else { NSSound.beep(); return }

        let frame = AccessibilityElement.normalizeCoordinatesOf(usable.frameOfCurrentScreen)
        lastActions[id] = .fullScreen
        window.setRectOf(frame)
    }

    func moveToNextScreen() { moveToAdjacentScreen(next: true) }
    func moveToPrevScreen() { moveToAdjacentScreen(next: false) }

    private func moveToAdjacentScreen(next: Bool) {
        guard let window = AccessibilityElement.frontmostWindow(),
              let usable = screenDetector.detectScreens(using: window),
              let id = window.getIdentifier(),
              let target = next ? usable.adjacentScreens?.next : usable.adjacentScreens?.prev
        else { NSSound.beep(); return }

        let frame = AccessibilityElement.normalizeCoordinatesOf(target.visibleFrame)
        lastActions[id] = nil
        window.setRectOf(frame)
    }

    func center() {
        guard let window = AccessibilityElement.frontmostWindow(),
              let usable = screenDetector.detectScreens(using: window),
              let id = window.getIdentifier()
        else { NSSound.beep(); return }

        let frame = AccessibilityElement.normalizeCoordinatesOf(usable.frameOfCurrentScreen)
        let wRect = window.rectOfElement()
        let origin = CGPoint(
            x: frame.origin.x + (frame.width - wRect.width) / 2,
            y: frame.origin.y + (frame.height - wRect.height) / 2
        )
        window.setRectOf(CGRect(origin: origin, size: wRect.size))
        lastActions[id] = .center
    }

    func moveFrontmostToPreviousSpace() { moveFrontmostToSpace(keyCode: 123) }
    func moveFrontmostToNextSpace() { moveFrontmostToSpace(keyCode: 124) }

    private func moveFrontmostToSpace(keyCode: Int) {
        Task { @MainActor in
            SpotlightPanelManager.shared.hideWindow()
        }
        guard let window = AccessibilityElement.frontmostWindow() else { NSSound.beep(); return }

        let originalMouse = CGEvent(source: nil)?.location
        defer {
            if let originalMouse { CGWarpMouseCursorPosition(originalMouse) }
        }

        let wFrame = window.rectOfElement()
        let titleBar = CGPoint(x: wFrame.origin.x + wFrame.width / 2, y: wFrame.origin.y + 5)
        CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: titleBar, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(100_000)
        _ = AppleScriptHelper.runAppleScript("tell application \"System Events\" to key code \(keyCode) using control down")
        usleep(300_000)
        CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: titleBar, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
}
