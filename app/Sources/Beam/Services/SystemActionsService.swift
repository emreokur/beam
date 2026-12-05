import Cocoa
import CoreLocation
import CoreWLAN
import Foundation
import ServiceManagement

enum AppleScriptHelper {
    @discardableResult
    static func runAppleScript(_ source: String) -> NSDictionary? {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error
    }
}

enum ShellHelper {
    static func runWithFloatingOutput(_ command: String) {
        let task = Process()
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-l", "-c", command]

        DispatchQueue.main.async {
            FloatingHUDManager.shared.showShellOutput(initialText: "\(command)\n\n")
        }

        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { h in
            let data = h.availableData
            if let str = String(data: data, encoding: .utf8), !str.isEmpty {
                DispatchQueue.main.async {
                    FloatingHUDManager.shared.appendShellOutput(str)
                }
            }
        }

        task.terminationHandler = { proc in
            handle.readabilityHandler = nil
            DispatchQueue.main.async {
                FloatingHUDManager.shared.finishShellOutput(success: proc.terminationStatus == 0)
            }
        }

        try? task.run()
    }

    static func runDetached(_ command: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-l", "-c", command]
        try? task.run()
    }
}

final class SystemActionsService {
    static let shared = SystemActionsService()

    private var locationManager: CLLocationManager?

    private init() {}

    // MARK: - Launch at Login

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            // Ignored when running outside standard bundle or ad-hoc unsigned
        }
    }

    // MARK: - Files & Apps

    func openFile(_ path: String) {
        let expanded = (path as NSString).expandingTildeInPath
        let url: URL
        if expanded.hasPrefix("http://") || expanded.hasPrefix("https://") || expanded.hasPrefix("ical://") || expanded.hasPrefix("x-apple.systempreferences:") {
            guard let u = URL(string: expanded) else { return }
            NSWorkspace.shared.open(u)
            return
        }
        url = expanded.hasPrefix("file://") ? (URL(string: expanded) ?? URL(fileURLWithPath: expanded)) : URL(fileURLWithPath: expanded)
        NSWorkspace.shared.open(url)
    }

    func revealInFinder(_ path: String) {
        let expanded = (path as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: expanded)
        } else {
            NSWorkspace.shared.selectFile(expanded, inFileViewerRootedAtPath: "")
        }
    }

    // MARK: - Dark Mode & DND

    func toggleDarkMode() {
        _ = AppleScriptHelper.runAppleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
    }

    func toggleDND() {
        guard let controlCenter = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.controlcenter" }) else {
            return
        }
        let target = AXUIElementCreateApplication(controlCenter.processIdentifier)
        var extrasObj: AnyObject?
        guard AXUIElementCopyAttributeValue(target, "AXExtrasMenuBar" as CFString, &extrasObj) == .success,
              let extras = extrasObj
        else { return }
        let menuBar = extras as! AXUIElement
        guard let ccBtn = findAXChild(parent: menuBar, title: "Control Center") else { return }
        AXUIElementPerformAction(ccBtn, kAXPressAction as CFString)
        var winObj: AnyObject?
        if AXUIElementCopyAttributeValue(target, "AXFocusedWindow" as CFString, &winObj) == .success, let winObj {
            let dialog = winObj as! AXUIElement
            if let focus = findAXChild(parent: dialog, title: "Focus") {
                AXUIElementPerformAction(focus, kAXPressAction as CFString)
            } else if let dnd = findAXChild(parent: dialog, title: "Do Not Disturb") {
                AXUIElementPerformAction(dnd, kAXPressAction as CFString)
            }
        }
        AXUIElementPerformAction(ccBtn, kAXPressAction as CFString)
    }

    private func findAXChild(parent: AXUIElement, title: String) -> AXUIElement? {
        var raw: AnyObject?
        guard AXUIElementCopyAttributeValue(parent, "AXChildren" as CFString, &raw) == .success,
              let children = raw as? [AXUIElement]
        else { return nil }
        for child in children {
            var t: AnyObject?
            if AXUIElementCopyAttributeValue(child, "AXTitle" as CFString, &t) == .success,
               let tStr = t as? String,
               tStr == title
            {
                return child
            }
        }
        return nil
    }

    // MARK: - Wi-Fi & Network

    func getLocalIP() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            let addr = ptr.pointee.ifa_addr.pointee
            if (flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK)) == (IFF_UP | IFF_RUNNING),
               addr.sa_family == UInt8(AF_INET)
            {
                let name = String(cString: ptr.pointee.ifa_name)
                if name == "en0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(ptr.pointee.ifa_addr, socklen_t(addr.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                        return String(cString: hostname)
                    }
                }
            }
        }
        return nil
    }

    func getWifiCredentials() throws -> (ssid: String, password: String) {
        if !CLLocationManager.locationServicesEnabled() {
            throw NSError(domain: "BeamWifi", code: 1, userInfo: [NSLocalizedDescriptionKey: "Location Services are turned off in System Settings."])
        }
        if locationManager == nil {
            locationManager = CLLocationManager()
        }
        let status = locationManager!.authorizationStatus
        if status == .notDetermined {
            locationManager?.requestAlwaysAuthorization()
            throw NSError(domain: "BeamWifi", code: 2, userInfo: [NSLocalizedDescriptionKey: "Allow Location access in the prompt, then try again."])
        }
        if status == .denied || status == .restricted {
            throw NSError(domain: "BeamWifi", code: 3, userInfo: [NSLocalizedDescriptionKey: "Enable Location Services for Beam in System Settings."])
        }

        guard let iface = CWWiFiClient.shared().interface(), iface.powerOn() else {
            throw NSError(domain: "BeamWifi", code: 4, userInfo: [NSLocalizedDescriptionKey: "Wi-Fi is turned off."])
        }
        guard let ssid = iface.ssid() else {
            throw NSError(domain: "BeamWifi", code: 5, userInfo: [NSLocalizedDescriptionKey: "Not connected to a Wi-Fi network."])
        }

        var password: NSString?
        let osStatus = CWKeychainFindWiFiPassword(.system, ssid.data(using: .utf8)!, &password)
        guard osStatus == errSecSuccess, let pwd = password as String? else {
            throw NSError(domain: "BeamWifi", code: Int(osStatus), userInfo: [NSLocalizedDescriptionKey: "Could not read Wi-Fi password (OSStatus \(osStatus))."])
        }
        return (ssid, pwd)
    }

    func generateWifiQRImage(ssid: String, password: String) -> NSImage? {
        let payload = "WIFI:T:WPA;S:\(ssid);P:\(password);;"
        guard let data = payload.data(using: .ascii),
              let filter = CIFilter(name: "CIQRCodeGenerator")
        else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }

    // MARK: - Safari Bookmarks & Full Disk Access

    func hasFullDiskAccess() -> Bool {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari/Bookmarks.plist")
        return NSDictionary(contentsOf: file) != nil
    }

    func getSafariBookmarks() -> [ParsedBookmark] {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari/Bookmarks.plist")
        guard let plist = NSDictionary(contentsOf: file) else { return [] }
        return extractSafariBookmarks(dict: plist, folder: nil)
    }

    private func extractSafariBookmarks(dict: NSDictionary, folder: String?) -> [ParsedBookmark] {
        if let children = dict["Children"] as? [NSDictionary] {
            let nextFolder = dict["Title"] as? String ?? folder
            return children.flatMap { extractSafariBookmarks(dict: $0, folder: nextFolder) }
        }
        if let url = dict["URLString"] as? String,
           let uri = dict["URIDictionary"] as? NSDictionary,
           let title = uri["title"] as? String
        {
            return [ParsedBookmark(id: "\(title)_safari_\(url.hashValue)", title: title, url: url, browser: "safari", bookmarkFolder: folder)]
        }
        return []
    }

    // MARK: - Process Killer Helpers

    func listProcessesRaw() -> String {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-eo", "pid,ppid,pcpu,rss,comm"]
        proc.standardOutput = pipe
        try? proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    func killProcess(pid: Int) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/kill")
        proc.arguments = ["-9", "\(pid)"]
        try? proc.run()
    }

    // MARK: - System Preferences Discovery

    func discoverSystemPreferences() -> [CatalogItem] {
        let ignoreSet: Set<String> = [
            "ClassKitPreferencePane.prefPane", "ClassroomSettings.prefPane",
            "DesktopScreenEffectsPref.prefPane", "DigiHubDiscs.prefPane",
            "EnergySaver.prefPane", "EnergySaverPref.prefPane", "Expose.prefPane",
            "PrintAndFax.prefPane", "Spotlight.prefPane", "Sound.prefPane",
            "UniversalAccessPref.prefPane", "TouchID.prefPane", "Displays.prefPane",
            "Battery.prefPane", "Network.prefPane", "Passwords.prefPane",
        ]
        let nameMappings: [String: String] = [
            "Accounts.prefPane": "Users & Groups",
            "AppleIDPrefPane.prefPane": "Apple ID",
            "DateAndTime.prefPane": "Date & Time",
            "DesktopScreenEffectsPref.prefPane": "Desktop & Screen Saver",
            "FamilySharingPrefPane.prefPane": "Family",
            "PrintAndScan.prefPane": "Printers & Scanners",
            "PrivacyAndSecurity.prefPane": "Privacy & Security",
            "SharingPref.prefPane": "Sharing",
            "TouchID.prefPane": "Touch ID",
            "UniversalAccessPref.prefPane": "Accessibility",
        ]

        let dirs = [
            "/System/Library/PreferencePanes",
            "/Library/PreferencePanes",
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/PreferencePanes").path,
        ]

        var items: [CatalogItem] = []
        let fm = FileManager.default
        for dir in dirs {
            guard let files = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for file in files where file.hasSuffix(".prefPane") && !ignoreSet.contains(file) {
                let panePath = "\(dir)/\(file)"
                let plistPath = "\(panePath)/Contents/Info.plist"
                var displayName: String?
                if let dict = NSDictionary(contentsOfFile: plistPath) {
                    displayName = dict["CFBundleDisplayName"] as? String
                }
                let fallback = nameMappings[file] ?? file.replacingOccurrences(of: ".prefPane", with: "")
                let finalName = (displayName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? displayName! : fallback
                items.append(CatalogItem(
                    id: panePath,
                    type: "PREFERENCE_PANE",
                    name: finalName,
                    iconName: "gearshape.fill",
                    url: panePath
                ))
            }
        }

        let manual: [(id: String, name: String, alias: String?, iconName: String, url: String)] = [
            ("wallpaper_settings", "Wallpaper", nil, "photo.on.rectangle", "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"),
            ("siri_settings", "Siri & Spotlight", "spotlight", "magnifyingglass.circle.fill", "/System/Library/PreferencePanes/Spotlight.prefPane"),
            ("wifi_settings", "Wi-Fi", "wifi", "wifi", "x-apple.systempreferences:com.apple.wifi-settings-extension"),
            ("sound_settings", "Sound", nil, "speaker.wave.3.fill", "/System/Library/PreferencePanes/Sound.prefPane"),
            ("accessibility_settings", "Accessibility", nil, "accessibility", "/System/Library/PreferencePanes/UniversalAccessPref.prefPane"),
            ("password_settings", "Touch ID & Password", "passwords", "touchid", "/System/Library/PreferencePanes/TouchID.prefPane"),
            ("display_settings", "Display", "displays", "display", "/System/Library/PreferencePanes/Displays.prefPane"),
            ("battery_settings", "Battery", nil, "battery.100", "x-apple.systempreferences:com.apple.preference.battery"),
            ("network_settings", "Network", nil, "network", "/System/Library/PreferencePanes/Network.prefPane"),
        ]

        for entry in manual {
            items.append(CatalogItem(
                id: entry.id,
                type: "PREFERENCE_PANE",
                name: entry.name,
                alias: entry.alias,
                iconName: entry.iconName,
                url: entry.url
            ))
        }

        return items
    }

    // MARK: - Built-in Beam Base Items

    func buildBaseItems() -> [CatalogItem] {
        var items: [CatalogItem] = [
            CatalogItem(id: "toggle_appearance", type: "CONFIGURATION", name: "Toggle system appearance", alias: "dark", iconName: "circle.lefthalf.filled"),
            CatalogItem(id: "sleep", type: "CONFIGURATION", name: "Sleep", iconName: "moon.zzz.fill"),
            CatalogItem(id: "restart", type: "CONFIGURATION", name: "Restart", iconName: "arrow.clockwise.circle.fill", preventClose: true),
            CatalogItem(id: "shut_down", type: "CONFIGURATION", name: "Shut Down", iconName: "power", preventClose: true),
            CatalogItem(id: "airdrop", type: "CONFIGURATION", name: "AirDrop", iconName: "antenna.radiowaves.left.and.right"),
            CatalogItem(id: "lock", type: "CONFIGURATION", name: "Lock", iconName: "lock.fill"),
            CatalogItem(id: "settings", type: "CONFIGURATION", name: "Beam Settings", alias: "preferences", iconName: "gearshape.2.fill", preventClose: true),
            CatalogItem(id: "create_shorcut", type: "CONFIGURATION", name: "Create Quick Link", iconName: "link.badge.plus", preventClose: true),
            CatalogItem(id: "resize_fullscreen", type: "CONFIGURATION", name: "Resize window to full-screen", iconName: "arrow.up.left.and.arrow.down.right"),
            CatalogItem(id: "resize_right_half", type: "CONFIGURATION", name: "Resize window to right-half", iconName: "rectangle.righthalf.inset.filled"),
            CatalogItem(id: "resize_left_half", type: "CONFIGURATION", name: "Resize window to left-half", iconName: "rectangle.lefthalf.inset.filled"),
            CatalogItem(id: "resize_top_half", type: "CONFIGURATION", name: "Resize window to top-half", iconName: "rectangle.tophalf.inset.filled"),
            CatalogItem(id: "resize_bottom_half", type: "CONFIGURATION", name: "Resize window to bottom-half", iconName: "rectangle.bottomhalf.inset.filled"),
            CatalogItem(id: "resize_top_left", type: "CONFIGURATION", name: "Resize window to top-left", iconName: "rectangle.inset.topleft.filled"),
            CatalogItem(id: "resize_top_right", type: "CONFIGURATION", name: "Resize window to top-right", iconName: "rectangle.inset.topright.filled"),
            CatalogItem(id: "resize_bottom_left", type: "CONFIGURATION", name: "Resize window to bottom-left", iconName: "rectangle.inset.bottomleft.filled"),
            CatalogItem(id: "resize_bottom_right", type: "CONFIGURATION", name: "Resize window to bottom-right", iconName: "rectangle.inset.bottomright.filled"),
            CatalogItem(id: "resize_left_third", type: "CONFIGURATION", name: "Resize window to left third", iconName: "rectangle.split.3x1"),
            CatalogItem(id: "resize_center_third", type: "CONFIGURATION", name: "Resize window to center third", iconName: "rectangle.split.3x1"),
            CatalogItem(id: "resize_right_third", type: "CONFIGURATION", name: "Resize window to right third", iconName: "rectangle.split.3x1"),
            CatalogItem(id: "resize_left_two_thirds", type: "CONFIGURATION", name: "Resize window to left two-thirds", iconName: "rectangle.split.3x1"),
            CatalogItem(id: "resize_right_two_thirds", type: "CONFIGURATION", name: "Resize window to right two-thirds", iconName: "rectangle.split.3x1"),
            CatalogItem(id: "move_next_screen", type: "CONFIGURATION", name: "Move window to next screen", iconName: "arrow.right.square.fill"),
            CatalogItem(id: "move_previous_screen", type: "CONFIGURATION", name: "Move window to previous screen", iconName: "arrow.left.square.fill"),
            CatalogItem(id: "move_to_previous_space", type: "CONFIGURATION", name: "Move window to previous space", iconName: "arrow.left.circle"),
            CatalogItem(id: "move_to_next_space", type: "CONFIGURATION", name: "Move window to next space", iconName: "arrow.right.circle"),
            CatalogItem(id: "move_center", type: "CONFIGURATION", name: "Move window to center", iconName: "rectangle.center.inset.filled"),
            CatalogItem(id: "scratchpad", type: "CONFIGURATION", name: "Scratchpad", iconName: "note.text", preventClose: true),
            CatalogItem(id: "emoji_picker", type: "CONFIGURATION", name: "Emoji Picker", iconName: "face.smiling", preventClose: true),
            CatalogItem(id: "agenda", type: "CONFIGURATION", name: "Agenda", iconName: "calendar", preventClose: true),
            CatalogItem(id: "clipboard_manager", type: "CONFIGURATION", name: "Clipboard Manager", iconName: "doc.on.clipboard", preventClose: true),
            CatalogItem(id: "process_manager", type: "CONFIGURATION", name: "Kill process", iconName: "xmark.octagon.fill", preventClose: true),
            CatalogItem(id: "file_search", type: "CONFIGURATION", name: "File Search", iconName: "folder.fill", preventClose: true),
            CatalogItem(id: "downloads_folder", type: "CONFIGURATION", name: "Downloads", url: ("~/Downloads" as NSString).expandingTildeInPath),
            CatalogItem(id: "desktop_folder", type: "CONFIGURATION", name: "Desktop", url: ("~/Desktop" as NSString).expandingTildeInPath),
            CatalogItem(id: "applications_folder", type: "CONFIGURATION", name: "Applications", alias: "application", url: "/Applications"),
            CatalogItem(id: "pictures_folder", type: "CONFIGURATION", name: "Pictures", url: ("~/Pictures" as NSString).expandingTildeInPath),
            CatalogItem(id: "developer_folder", type: "CONFIGURATION", name: "Developer", url: ("~/Developer" as NSString).expandingTildeInPath),
            CatalogItem(id: "documents_folder", type: "CONFIGURATION", name: "Documents", url: ("~/Documents" as NSString).expandingTildeInPath),
            CatalogItem(id: "start_google_meet", type: "CONFIGURATION", name: "Start Google Meet", iconName: "video.fill"),
            CatalogItem(id: "generate_nano_id", type: "CONFIGURATION", name: "Generate Nano ID", iconName: "number.square"),
            CatalogItem(id: "generate_uuid", type: "CONFIGURATION", name: "Generate UUID", iconName: "key.fill"),
            CatalogItem(id: "generate_lorem_ipsum", type: "CONFIGURATION", name: "Generate Lorem Ipsum", iconName: "text.alignleft"),
            CatalogItem(id: "quit_beam", type: "CONFIGURATION", name: "Quit/Exit Beam", alias: "exit", iconName: "power.circle"),
            CatalogItem(id: "paste_as_json", type: "CONFIGURATION", name: "Paste as JSON", iconName: "curlybraces"),
            CatalogItem(id: "kill_all_apps", type: "CONFIGURATION", name: "Kill all apps", iconName: "flame.fill"),
            CatalogItem(id: "copy_wifi_password", type: "CONFIGURATION", name: "Copy Wi-Fi Password to Clipboard", alias: "wifi", iconName: "wifi.circle.fill"),
            CatalogItem(id: "reveal_wifi_password", type: "CONFIGURATION", name: "Reveal Wi-Fi Password", alias: "wifi", iconName: "qrcode"),
            CatalogItem(id: "empty_trash", type: "CONFIGURATION", name: "Empty Trash", alias: "trash", iconName: "trash.fill", preventClose: true),
            CatalogItem(id: "hide_notch", type: "CONFIGURATION", name: "Hide/Restore Notch", iconName: "macbook"),
            CatalogItem(id: "toggle_dnd", type: "CONFIGURATION", name: "Toggle Do Not Disturb", alias: "dnd focus", iconName: "moon.fill"),
        ]
        items.append(contentsOf: discoverSystemPreferences())
        return items
    }
}
