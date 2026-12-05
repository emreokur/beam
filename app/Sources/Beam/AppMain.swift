import Cocoa
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let state = AppState.shared
        state.bootstrap()

        SpotlightPanelManager.shared.setRootView(RootView(state: state))
        SpotlightPanelManager.shared.showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SpotlightPanelManager.shared.showWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotKeyService.shared.setHyperKeyEnabled(false)
    }
}

@main
struct BeamAppLauncher {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
