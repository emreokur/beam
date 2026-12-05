import Cocoa

struct UsableScreens {
    let currentScreen: NSScreen
    let adjacentScreens: AdjacentScreens?
    let frameOfCurrentScreen: CGRect
    let numScreens: Int

    init(currentScreen: NSScreen, adjacentScreens: AdjacentScreens? = nil, numScreens: Int) {
        self.currentScreen = currentScreen
        self.adjacentScreens = adjacentScreens
        self.frameOfCurrentScreen = currentScreen.visibleFrame
        self.numScreens = numScreens
    }
}

struct AdjacentScreens {
    let prev: NSScreen
    let next: NSScreen
}

final class ScreenDetector {
    func detectScreens(using frontmostWindowElement: AccessibilityElement?) -> UsableScreens? {
        detectScreens(containing: frontmostWindowElement?.rectOfElement())
    }

    func detectScreens(containing windowRect: CGRect?) -> UsableScreens? {
        let screens = NSScreen.screens
        guard let firstScreen = screens.first,
              let windowRect,
              Self.isUsableWindowRect(windowRect)
        else { return nil }

        var normalizedRect = windowRect
        normalizedRect.origin.y = firstScreen.frame.maxY - windowRect.maxY
        guard Self.isUsableWindowRect(normalizedRect),
              let sourceScreen = screenContaining(normalizedRect, screens: screens)
        else { return nil }

        let adjacentScreens = screens.count == 1
            ? AdjacentScreens(prev: firstScreen, next: firstScreen)
            : adjacent(toFrameOfScreen: sourceScreen.frame, screens: order(screens: screens))
        return UsableScreens(currentScreen: sourceScreen, adjacentScreens: adjacentScreens, numScreens: screens.count)
    }

    static func isUsableWindowRect(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && !rect.isEmpty
            && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.width.isFinite && rect.height.isFinite
            && rect.maxX.isFinite && rect.maxY.isFinite
    }

    private func screenContaining(_ rect: CGRect, screens: [NSScreen]) -> NSScreen? {
        var result: NSScreen?
        var largestArea: CGFloat = 0
        for screen in screens {
            let intersection = rect.intersection(screen.frame)
            guard !intersection.isNull, !intersection.isEmpty else { continue }
            let area = intersection.width * intersection.height
            if area > largestArea {
                largestArea = area
                result = screen
            }
        }
        return result
    }

    private func adjacent(toFrameOfScreen frame: CGRect, screens: [NSScreen]) -> AdjacentScreens? {
        if screens.count == 2 {
            if let other = screens.first(where: { !$0.frame.equalTo(frame) }) {
                return AdjacentScreens(prev: other, next: other)
            }
        } else if screens.count > 2,
                  let idx = screens.firstIndex(where: { $0.frame.equalTo(frame) })
        {
            let nextIdx = idx == screens.count - 1 ? 0 : idx + 1
            let prevIdx = idx == 0 ? screens.count - 1 : idx - 1
            return AdjacentScreens(prev: screens[prevIdx], next: screens[nextIdx])
        }
        return nil
    }

    private func order(screens: [NSScreen]) -> [NSScreen] {
        screens
            .sorted { $0.frame.origin.y < $1.frame.origin.y }
            .sorted { $0.frame.origin.x < $1.frame.origin.x }
    }
}
