import Cocoa
import Foundation
import Security

final class ClipboardService {
    static let shared = ClipboardService()

    private let maxItems = 1000
    private let keychainAccount = "@beam.clipboard_history_v2"
    private let keychainService = "Beam"
    private let supportedImageExtensions = Set(["png", "jpg", "jpeg"])
    private let supportedPasteboardTypes: [(type: NSPasteboard.PasteboardType, ext: String)] = [
        (.png, "png"),
        (NSPasteboard.PasteboardType("public.jpeg"), "jpeg"),
        (.tiff, "tiff"),
    ]

    private var timer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var frontmostAppBundleURL: String?
    private var workspaceObserver: NSObjectProtocol?

    private var imagesDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/beam/images_pasteboard", isDirectory: true)
    }

    var onNewItem: ((ClipboardEntry) -> Void)?

    private init() {}

    func startMonitoring() {
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        lastChangeCount = NSPasteboard.general.changeCount

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               let bundle = app.bundleIdentifier,
               let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
            {
                self?.frontmostAppBundleURL = url.path
            }
        }

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            self?.checkPasteboard()
        }
    }

    private func checkPasteboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        for (pbType, ext) in supportedPasteboardTypes {
            if let data = pb.data(forType: pbType) {
                let fileName = "img_\(UUID().uuidString).\(ext)"
                let dest = imagesDirectory.appendingPathComponent(fileName)
                if (try? data.write(to: dest, options: .atomic)) != nil {
                    onNewItem?(ClipboardEntry(
                        id: nowMs,
                        text: fileName,
                        url: dest.path,
                        bundle: frontmostAppBundleURL,
                        datetime: nowMs
                    ))
                    return
                }
            }
        }

        if let data = pb.data(forType: .fileURL),
           let url = URL(dataRepresentation: data, relativeTo: nil)
        {
            let fileName = url.lastPathComponent
            let ext = url.pathExtension.lowercased()
            let destPath: String
            if supportedImageExtensions.contains(ext) {
                let destName = "img_\(UUID().uuidString).\(ext)"
                let dest = imagesDirectory.appendingPathComponent(destName)
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                    destPath = dest.path
                } else {
                    destPath = url.path
                }
            } else {
                let tempDest = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: tempDest)
                if (try? FileManager.default.copyItem(at: url, to: tempDest)) != nil {
                    destPath = tempDest.path
                } else {
                    destPath = url.path
                }
            }
            onNewItem?(ClipboardEntry(
                id: nowMs,
                text: fileName,
                url: destPath,
                bundle: frontmostAppBundleURL,
                datetime: nowMs
            ))
            return
        }

        if let text = pb.string(forType: .string), !text.isEmpty {
            onNewItem?(ClipboardEntry(
                id: nowMs,
                text: text,
                url: nil,
                bundle: frontmostAppBundleURL,
                datetime: nowMs
            ))
        }
    }

    // MARK: - Paste / Insert

    func pasteText(_ content: String) {
        DispatchQueue.main.async {
            SpotlightPanelManager.shared.hideWindow()
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(content, forType: .string)
            self.lastChangeCount = pb.changeCount
            self.postCommandV()
        }
    }

    func pasteImage(at path: String) {
        DispatchQueue.main.async {
            SpotlightPanelManager.shared.hideWindow()
            let fileURL = URL(fileURLWithPath: path)
            guard let data = try? Data(contentsOf: fileURL) else { return }
            let ext = fileURL.pathExtension.lowercased()
            let type: NSPasteboard.PasteboardType
            switch ext {
            case "png": type = .png
            case "jpg", "jpeg": type = NSPasteboard.PasteboardType("public.jpeg")
            case "tif", "tiff": type = .tiff
            default: return
            }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.declareTypes([type], owner: nil)
            pb.setData(data, forType: type)
            self.lastChangeCount = pb.changeCount
            self.postCommandV()
        }
    }

    func insertText(_ content: String) {
        DispatchQueue.main.async {
            SpotlightPanelManager.shared.hideWindow()
            let source = CGEventSource(stateID: .hidSystemState)
            let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            var utf16 = Array(content.utf16)
            down?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            up?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    private func postCommandV() {
        let down = CGEvent(keyboardEventSource: nil, virtualKey: 0x09, keyDown: true)
        down?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: nil, virtualKey: 0x09, keyDown: false)
        up?.post(tap: .cghidEventTap)
    }

    // MARK: - Keychain Persistence & Image Cleanup

    func loadSavedHistory() -> [ClipboardEntry] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let items = try? JSONDecoder().decode([ClipboardEntry].self, from: data)
        else { return [] }
        return Array(items.prefix(maxItems))
    }

    func saveHistory(_ items: [ClipboardEntry]) {
        guard let data = try? JSONEncoder().encode(Array(items.prefix(maxItems))) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        SecItemAdd(attrs as CFDictionary, nil)
    }

    func removeManagedImageIfNeeded(_ path: String?) {
        guard let path, path.hasPrefix(imagesDirectory.path + "/") else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    func cleanupOrphanedImages(referencedItems: [ClipboardEntry]) {
        let referenced = Set(referencedItems.compactMap(\.url))
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: imagesDirectory.path) else { return }
        for file in files {
            let full = imagesDirectory.appendingPathComponent(file).path
            if !referenced.contains(full) {
                try? FileManager.default.removeItem(atPath: full)
            }
        }
    }
}
