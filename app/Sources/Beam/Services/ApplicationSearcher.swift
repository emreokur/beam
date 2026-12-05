import Cocoa
import CoreServices

final class ApplicationSearcher {
    static let shared = ApplicationSearcher()

    private let searchDepth = 4
    private let fileManager = FileManager()
    private let isAliasResourceKey: Set<URLResourceKey> = [.isAliasFileKey]
    private let resourceKeys: Set<URLResourceKey> = [
        .isExecutableKey,
        .isApplicationKey,
        .isSymbolicLinkKey,
    ]

    private var eventStream: FSEventStreamRef?
    private var isWatchingFolders = false
    private var watchedDirectories: [String] = []
    private var wakeObserver: NSObjectProtocol?
    private var debounceWorkItem: DispatchWorkItem?
    var onApplicationsChanged: (() -> Void)?

    private var fixedUrls: [URL] = [
        URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
        URL(fileURLWithPath: "/System/Library/CoreServices/Applications/Keychain Access.app"),
    ]

    private let ignoredPatterns: Set<String> = [
        "Audio MIDI Setup.app",
        "Script Editor.app",
        "Grapher.app",
        "Airport Utility.app",
        "ColorSync Utility.app",
        "Bluetooth File Exchange.app",
        "Tips",
        "Siri.app",
        ".DS_Store",
        ".localized",
        "Icon",
        "en_US.strings",
        "Tips.app",
    ]

    private init() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stopWatchingFolders()
            self?.startWatchingFolders()
        }
        startWatchingFolders()
    }

    deinit {
        stopWatchingFolders()
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func startWatchingFolders() {
        guard !isWatchingFolders else { return }
        let dirs = getApplicationDirectories()
        watchedDirectories = dirs.map(\.path)
        guard !watchedDirectories.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, numEvents, _, eventFlags, _ in
            guard let info else { return }
            let myself = Unmanaged<ApplicationSearcher>.fromOpaque(info).takeUnretainedValue()
            for i in 0..<numEvents {
                let flags = eventFlags[i]
                if (flags & UInt32(kFSEventStreamEventFlagItemCreated) != 0)
                    || (flags & UInt32(kFSEventStreamEventFlagItemRemoved) != 0)
                    || (flags & UInt32(kFSEventStreamEventFlagItemRenamed) != 0)
                    || (flags & UInt32(kFSEventStreamEventFlagItemInodeMetaMod) != 0)
                {
                    myself.processFileChanges()
                    break
                }
            }
        }

        eventStream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            watchedDirectories as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            5.0,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents)
        )

        if let eventStream {
            let queue = DispatchQueue(label: "com.emreokur.beam.apps.fsevents", qos: .utility)
            FSEventStreamSetDispatchQueue(eventStream, queue)
            FSEventStreamStart(eventStream)
            isWatchingFolders = true
        }
    }

    func stopWatchingFolders() {
        if let eventStream, isWatchingFolders {
            FSEventStreamStop(eventStream)
            FSEventStreamInvalidate(eventStream)
            FSEventStreamRelease(eventStream)
            self.eventStream = nil
            isWatchingFolders = false
        }
        watchedDirectories.removeAll()
    }

    private func processFileChanges() {
        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async {
                self?.onApplicationsChanged?()
            }
        }
        debounceWorkItem = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    private func getApplicationDirectories() -> [URL] {
        var directories: [URL] = []
        for mask: FileManager.SearchPathDomainMask in [.localDomainMask, .systemDomainMask, .userDomainMask] {
            if let url = try? fileManager.url(for: .applicationDirectory, in: mask, appropriateFor: nil, create: false) {
                directories.append(url)
            }
        }
        return directories
    }

    func getAllApplications() -> [CachedApp] {
        var appUrls = fixedUrls
        let runningApps = NSWorkspace.shared.runningApplications
        for dir in getApplicationDirectories() {
            appUrls.append(contentsOf: getApplicationUrlsAt(dir))
        }

        var applications = [String: CachedApp]()

        for var url in appUrls {
            if let aliasVals = try? url.resourceValues(forKeys: isAliasResourceKey),
               aliasVals.isAliasFile == true
            {
                guard let resolved = try? URL(resolvingAliasFileAt: url) else { continue }
                url = resolved
            }

            guard fileManager.fileExists(atPath: url.path),
                  let vals = try? url.resourceValues(forKeys: resourceKeys),
                  vals.isExecutable == true,
                  vals.isApplication == true
            else { continue }

            let name = url.deletingPathExtension().lastPathComponent
            if name.lowercased() == "beam" { continue }

            var localizedName = name
            if let mdItem = MDItemCreateWithURL(nil, url as CFURL),
               let displayName = MDItemCopyAttribute(mdItem, kMDItemDisplayName) as? String
            {
                localizedName = displayName.hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName
            }

            let filePath = url.path
            applications[url.absoluteString] = CachedApp(
                name: name,
                localizedName: localizedName,
                url: filePath,
                isRunning: false
            )
        }

        for runningApp in runningApps {
            if let bundleURL = runningApp.bundleURL?.absoluteString,
               var app = applications[bundleURL]
            {
                app.isRunning = true
                applications[bundleURL] = app
            }
        }

        return Array(applications.values)
    }

    private func getApplicationUrlsAt(_ url: URL, depth: Int = 0) -> [URL] {
        guard fileManager.fileExists(atPath: url.path), depth <= searchDepth else { return [] }
        if ignoredPatterns.contains(url.lastPathComponent) { return [] }
        if url.pathExtension == "app" { return [url] }

        var resolvedUrl = url
        if let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
           vals.isSymbolicLink == true
        {
            resolvedUrl = url.resolvingSymlinksInPath()
            guard fileManager.fileExists(atPath: resolvedUrl.path),
                  !ignoredPatterns.contains(resolvedUrl.lastPathComponent)
            else { return [] }
            if resolvedUrl.pathExtension == "app" { return [resolvedUrl] }
        }

        guard resolvedUrl.hasDirectoryPath else { return [] }
        guard let contents = try? fileManager.contentsOfDirectory(
            at: resolvedUrl,
            includingPropertiesForKeys: [],
            options: [.skipsSubdirectoryDescendants, .skipsPackageDescendants]
        ) else { return [] }

        return contents.flatMap { getApplicationUrlsAt($0, depth: depth + 1) }
    }
}
