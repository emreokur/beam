import Cocoa
import Combine
import Foundation

enum WidgetMode: Equatable {
    case search
    case clipboard
    case emojis
    case scratchpad
    case processes
    case translation
    case calendar
    case createItem
    case settings
}

enum SearchFilter: String, Equatable {
    case all
    case apps
    case files
    case actions

    var title: String {
        switch self {
        case .all: return "All"
        case .apps: return "Apps"
        case .files: return "Files"
        case .actions: return "Actions"
        }
    }

    var placeholder: String {
        switch self {
        case .all: return "Beam Search"
        case .apps: return "Search Applications"
        case .files: return "Search Files"
        case .actions: return "Search Actions"
        }
    }
}

struct CalendarDayGroup: Identifiable {
    var id: Date { date }
    let date: Date
    let title: String
    let events: [CalendarEventItem]
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var widget: WidgetMode = .search {
        didSet { updatePanelSize() }
    }
    @Published var searchFilter: SearchFilter = .all {
        didSet { updatePanelSize() }
    }
    @Published var query: String = "" {
        didSet {
            guard !suppressQuerySideEffects else { return }
            onQueryChanged()
        }
    }
    @Published var selectedIndex: Int = 0
    @Published var searchResults: [CatalogItem] = []
    @Published var temporaryResult: TemporaryResult? = nil
    @Published var indexingProgress = IndexingProgress()

    @Published var config: BeamConfig = BeamConfig()
    @Published var runtimeState: BeamRuntimeState = BeamRuntimeState()

    @Published var clipboardItems: [ClipboardEntry] = []
    @Published var filteredClipboardItems: [ClipboardEntry] = []

    @Published var emojiFavorites: [EmojiEntry] = []
    @Published var emojiResults: [EmojiEntry] = []

    @Published var processes: [ProcessEntry] = []
    @Published var calendars: [CalendarInfo] = []
    @Published var events: [CalendarEventItem] = []
    @Published var calendarAuthStatus: String = "notDetermined"
    @Published var isAccessibilityTrusted: Bool = false
    @Published var hasFullDiskAccess: Bool = false

    @Published var translationResults: [String] = []
    @Published var isTranslating: Bool = false

    @Published var editingCustomItem: CustomItem? = nil
    @Published var confirmTitle: String? = nil
    @Published var confirmAction: (() -> Void)? = nil
    @Published var toastMessage: String? = nil
    @Published var toastIsError: Bool = false
    @Published var focusRequestToken: Int = 0

    let languages: [LanguageEntry]

    private var suppressQuerySideEffects = false
    private var cachedApps: [CatalogItem] = []
    private var cachedBookmarks: [CatalogItem] = []
    private var cachedScripts: [CatalogItem] = []
    private var baseItems: [CatalogItem] = []
    private var searchTask: Task<Void, Never>?
    private var indexingPollTimer: Timer?
    private var toastDismissTask: Task<Void, Never>?
    private var historyPointer: Int = 0
    private var isBootstrapped = false

    private let homeDir = FileManager.default.homeDirectoryForCurrentUser.path
    private let username = NSUserName()
    private let macOSVersion: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }()

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dbPath = appSupport.appendingPathComponent("Beam/filesearch.db").path
        _ = BeamCoreBridge.initialize(username: username, homeDir: homeDir, dbPath: dbPath)
        self.languages = BeamCoreBridge.getLanguages()
    }

    // MARK: - Bootstrap

    func bootstrap() {
        guard !isBootstrapped else { return }
        isBootstrapped = true

        let loaded = BeamCoreBridge.loadFullState()
        self.config = loaded.config
        self.runtimeState = loaded.state

        if !loaded.state.apps.isEmpty {
            self.cachedApps = loaded.state.apps.map { app in
                CatalogItem(
                    id: "file://\(app.url)",
                    type: "APPLICATION",
                    name: app.name,
                    localizedName: app.localizedName,
                    alias: Self.initials(for: app.name),
                    url: app.url,
                    isRunning: false
                )
            }
        }

        self.baseItems = SystemActionsService.shared.buildBaseItems()
        self.cachedScripts = ScriptsService.shared.loadScripts()
        ScriptsService.shared.onScriptsChanged = { [weak self] items in
            self?.cachedScripts = items
            self?.syncCatalogToRust()
        }
        ScriptsService.shared.startWatching()

        ApplicationSearcher.shared.onApplicationsChanged = { [weak self] in
            self?.refreshApplications()
        }

        // Apply system side-effects
        SystemActionsService.shared.setLaunchAtLogin(config.launchAtLogin)
        HotKeyService.shared.setGlobalShortcut(config.globalShortcut)
        HotKeyService.shared.updateCustomHotkeys(config.shortcuts)
        HotKeyService.shared.setHyperKeyEnabled(config.hyperKeyEnabled)
        MediaKeyForwarder.shared.setEnabled(config.mediaKeyForwardingEnabled)
        SpotlightPanelManager.shared.setPreferredScreen(config.showWindowOn == "screenWithCursor" ? .withMouse : .frontmost)

        wireServiceCallbacks()
        syncCatalogToRust()
        refreshApplications()
        refreshPermissionsAndBookmarks()
        refreshCalendar()
        setupClipboard()
        setupFileIndexing()
        refreshSearch()
        updatePanelSize()
    }

    private func wireServiceCallbacks() {
        HotKeyService.shared.onToggleMain = { [weak self] in
            SpotlightPanelManager.shared.toggle()
            self?.focusRequestToken += 1
        }
        HotKeyService.shared.onOpenSettings = { [weak self] in
            self?.showSettings()
        }
        HotKeyService.shared.onCustomHotkey = { [weak self] itemId in
            self?.executeHotkeyItem(id: itemId)
        }
        HotKeyService.shared.onLocalKeyDown = { [weak self] keyCode, chars, flags in
            self?.handleKeyDown(keyCode: keyCode, characters: chars, flags: flags) ?? false
        }

        StatusBarService.shared.onOpenBeam = {
            SpotlightPanelManager.shared.showWindow()
        }
        StatusBarService.shared.onOpenSettings = { [weak self] in
            SpotlightPanelManager.shared.showWindow()
            self?.showSettings()
        }
        StatusBarService.shared.onReindexFiles = { [weak self] in
            self?.reindexAllFolders()
            self?.showToast("Re-indexing folders…")
        }
        StatusBarService.shared.updateUpcomingEventMonitor(
            enabled: config.calendarEnabled && config.showUpcomingEvent,
            selectedCalendarIds: runtimeState.calendar?.selectedCalendarIds
        )
    }

    // MARK: - Persistence

    func saveConfig() {
        BeamCoreBridge.saveConfig(config)
        syncCatalogToRust()
        HotKeyService.shared.updateCustomHotkeys(config.shortcuts)
        StatusBarService.shared.updateUpcomingEventMonitor(
            enabled: config.calendarEnabled && config.showUpcomingEvent,
            selectedCalendarIds: runtimeState.calendar?.selectedCalendarIds
        )
    }

    func saveState() {
        BeamCoreBridge.saveState(runtimeState)
    }

    func reloadConfigFromDisk() {
        let loaded = BeamCoreBridge.loadFullState()
        self.config = loaded.config
        self.runtimeState = loaded.state
        SystemActionsService.shared.setLaunchAtLogin(config.launchAtLogin)
        HotKeyService.shared.setGlobalShortcut(config.globalShortcut)
        HotKeyService.shared.updateCustomHotkeys(config.shortcuts)
        HotKeyService.shared.setHyperKeyEnabled(config.hyperKeyEnabled)
        MediaKeyForwarder.shared.setEnabled(config.mediaKeyForwardingEnabled)
        SpotlightPanelManager.shared.setPreferredScreen(config.showWindowOn == "screenWithCursor" ? .withMouse : .frontmost)
        syncCatalogToRust()
        showToast("Config reloaded")
    }

    // MARK: - Window Show / Hide & Sizing

    var isSearchExpanded: Bool {
        if widget != .search { return true }
        if !query.isEmpty || searchFilter != .all { return true }
        if config.calendarEnabled && calendarAuthStatus == "authorized" && !groupedCalendarEvents.isEmpty {
            return true
        }
        return false
    }

    var panelCornerRadius: CGFloat {
        if widget == .settings { return 28 }
        return isSearchExpanded ? 30 : 31
    }

    func updatePanelSize() {
        let size: NSSize
        if widget == .settings {
            size = NSSize(width: 780, height: 540)
        } else if isSearchExpanded {
            size = NSSize(width: 720, height: 520)
        } else {
            size = NSSize(width: 720, height: 62)
        }
        SpotlightPanelManager.shared.setSize(size, cornerRadius: panelCornerRadius)
    }

    func onPanelShown() {
        HotKeyService.shared.setSettingsHotKeyEnabled(true)
        refreshApplications()
        refreshPermissionsAndBookmarks()
        refreshCalendar()
        focusRequestToken += 1
        updatePanelSize()
    }

    func onPanelHidden() {
        HotKeyService.shared.setSettingsHotKeyEnabled(false)
        widget = .search
        searchFilter = .all
        editingCustomItem = nil
        confirmTitle = nil
        confirmAction = nil
        if temporaryResult == nil {
            setQuerySilently("")
        }
        selectedIndex = 0
        historyPointer = 0
        translationResults = []
        refreshSearch()
    }

    func setQuerySilently(_ value: String) {
        suppressQuerySideEffects = true
        query = value
        suppressQuerySideEffects = false
    }

    // MARK: - Search & Catalog

    private nonisolated static func initials(for name: String) -> String {
        name.split(separator: " ").compactMap { $0.first.map(String.init) }.joined().lowercased()
    }

    func syncCatalogToRust() {
        let customCatalog: [CatalogItem] = config.customItems.map { ci in
            CatalogItem(
                id: ci.id,
                type: "CUSTOM",
                name: ci.name,
                icon: ci.icon,
                color: ci.color,
                text: ci.text,
                isApplescript: ci.isApplescript
            )
        }
        var all = cachedApps + baseItems + customCatalog + cachedScripts
        if config.showInAppBrowserBookMarks {
            all.append(contentsOf: cachedBookmarks)
        }
        BeamCoreBridge.setCatalog(all)
        refreshSearch()
    }

    func refreshApplications() {
        DispatchQueue.global(qos: .userInitiated).async {
            let apps = ApplicationSearcher.shared.getAllApplications()
            let mapped = apps.map { app in
                CatalogItem(
                    id: "file://\(app.url)",
                    type: "APPLICATION",
                    name: app.name,
                    localizedName: app.localizedName,
                    alias: Self.initials(for: app.name),
                    url: app.url,
                    isRunning: app.isRunning
                )
            }
            DispatchQueue.main.async {
                self.cachedApps = mapped
                self.runtimeState.apps = apps
                self.saveState()
                self.syncCatalogToRust()
            }
        }
    }

    func refreshPermissionsAndBookmarks() {
        isAccessibilityTrusted = AXIsProcessTrusted()
        let fda = SystemActionsService.shared.hasFullDiskAccess()
        hasFullDiskAccess = fda
        DispatchQueue.global(qos: .utility).async {
            var allBookmarks: [CatalogItem] = []
            if fda {
                for b in SystemActionsService.shared.getSafariBookmarks() {
                    allBookmarks.append(CatalogItem(
                        id: b.id,
                        type: "BOOKMARK",
                        name: b.title,
                        url: b.url,
                        bookmarkFolder: b.bookmarkFolder,
                        faviconFallback: b.browser
                    ))
                }
            }
            for b in BeamCoreBridge.parseChromiumBookmarks(homeDir: self.homeDir) {
                allBookmarks.append(CatalogItem(
                    id: b.id,
                    type: "BOOKMARK",
                    name: b.title,
                    url: b.url,
                    bookmarkFolder: b.bookmarkFolder,
                    faviconFallback: b.browser
                ))
            }
            var seen = Set<String>()
            let deduped = allBookmarks.filter { seen.insert($0.id).inserted }
            DispatchQueue.main.async {
                self.cachedBookmarks = deduped
                self.syncCatalogToRust()
            }
        }
    }

    private func onQueryChanged() {
        selectedIndex = 0
        switch widget {
        case .search:
            evaluateTemporaryResult()
            refreshSearch()
            updatePanelSize()
        case .clipboard:
            filterClipboard()
        case .emojis:
            refreshEmojis()
        case .processes:
            refreshProcesses()
        case .calendar:
            break
        default:
            break
        }
    }

    private func evaluateTemporaryResult() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard widget == .search, searchFilter == .all, !trimmed.isEmpty else {
            temporaryResult = nil
            return
        }
        if trimmed.lowercased() == "ip" {
            if let ip = SystemActionsService.shared.getLocalIP() {
                temporaryResult = .text(value: ip, secondary: "Local IP")
                return
            }
        }
        temporaryResult = BeamCoreBridge.evaluateQuery(trimmed)
    }

    func refreshSearch() {
        searchTask?.cancel()
        let q = query
        let flt = searchFilter.rawValue
        let disabled = config.disabledItemIds
        let freq = runtimeState.frequencies
        let ts = runtimeState.selectionTimestamps
        let temp = temporaryResult

        searchTask = Task {
            let results = await Task.detached(priority: .userInitiated) {
                BeamCoreBridge.searchUnified(
                    query: q,
                    filter: flt,
                    disabledIds: disabled,
                    frequencies: freq,
                    timestamps: ts,
                    limit: 75
                )
            }.value

            guard !Task.isCancelled else { return }

            var finalList: [CatalogItem] = []
            if flt == "all" && Self.isLikelyURL(q) {
                finalList.append(CatalogItem(
                    id: "open_url",
                    type: "CONFIGURATION",
                    name: "Open URL",
                    iconName: "globe",
                    url: q.hasPrefix("http") ? q : "https://\(q)"
                ))
            }
            if flt == "all", temp != nil {
                finalList.append(CatalogItem(id: "temporary", type: "TEMPORARY_RESULT", name: ""))
            }
            finalList.append(contentsOf: results)
            self.searchResults = finalList
            if self.selectedIndex >= finalList.count {
                self.selectedIndex = max(0, finalList.count - 1)
            }
        }
    }

    private static func isLikelyURL(_ q: String) -> Bool {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return false }
        if t.hasPrefix("http://") || t.hasPrefix("https://") { return t.count > 8 }
        let host = t.split(separator: "/").first.map(String.init) ?? t
        guard let dot = host.lastIndex(of: "."), !host.hasPrefix(".") else { return false }
        let tld = host[host.index(after: dot)...]
        return tld.count >= 2 && tld.allSatisfy(\.isLetter)
    }

    func toggleSearchFilter(_ filter: SearchFilter) {
        if widget != .search {
            widget = .search
            searchFilter = filter
        } else {
            searchFilter = (searchFilter == filter) ? .all : filter
        }
        selectedIndex = 0
        evaluateTemporaryResult()
        refreshSearch()
        focusRequestToken += 1
        updatePanelSize()
    }

    func clearSearchFilter() {
        searchFilter = .all
        selectedIndex = 0
        evaluateTemporaryResult()
        refreshSearch()
        updatePanelSize()
    }

    var currentSearchItem: CatalogItem? {
        guard selectedIndex >= 0 && selectedIndex < searchResults.count else { return nil }
        return searchResults[selectedIndex]
    }

    // MARK: - File Indexing & Watchers

    private func setupFileIndexing() {
        let folders = config.searchFolders
        guard !folders.isEmpty else { return }
        if !BeamCoreBridge.hasIndexedContent() {
            indexFolders(folders)
        } else {
            FileWatcherService.shared.startWatching(paths: folders)
        }
    }

    func addSearchFolder(_ folder: String) {
        guard !config.searchFolders.contains(folder) else { return }
        config.searchFolders.append(folder)
        saveConfig()
        indexFolders([folder], fullWatchList: config.searchFolders)
    }

    func removeSearchFolder(_ folder: String) {
        config.searchFolders.removeAll { $0 == folder }
        let remainingFolders = config.searchFolders
        saveConfig()
        DispatchQueue.global(qos: .utility).async {
            BeamCoreBridge.removeIndexedPath(folder)
            FileWatcherService.shared.startWatching(paths: remainingFolders)
        }
    }

    func reindexAllFolders() {
        BeamCoreBridge.clearIndex()
        guard !config.searchFolders.isEmpty else {
            indexingProgress = IndexingProgress()
            return
        }
        indexFolders(config.searchFolders)
    }

    private func indexFolders(_ folders: [String], fullWatchList: [String]? = nil) {
        let watchTargets = fullWatchList ?? folders
        indexingProgress.isIndexing = true
        indexingProgress.totalFolders = folders.count
        indexingProgress.currentFolder = folders.first ?? ""
        startPollingIndexingProgress()

        DispatchQueue.global(qos: .utility).async {
            BeamCoreBridge.indexPaths(folders)
            FileWatcherService.shared.startWatching(paths: watchTargets)
            DispatchQueue.main.async {
                self.stopPollingIndexingProgress()
                self.indexingProgress = BeamCoreBridge.getIndexingProgress()
                self.indexingProgress.isIndexing = false
                if self.widget == .search && (!self.query.isEmpty || self.searchFilter == .files) {
                    self.refreshSearch()
                }
            }
        }
    }

    private func startPollingIndexingProgress() {
        indexingPollTimer?.invalidate()
        indexingPollTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            let progress = BeamCoreBridge.getIndexingProgress()
            Task { @MainActor in
                self?.indexingProgress = progress
            }
        }
    }

    private func stopPollingIndexingProgress() {
        indexingPollTimer?.invalidate()
        indexingPollTimer = nil
    }

    // MARK: - Item Execution

    func executeSelected(meta: Bool = false, shift: Bool = false) {
        if confirmTitle != nil {
            let act = confirmAction
            confirmTitle = nil
            confirmAction = nil
            act?()
            return
        }

        switch widget {
        case .clipboard:
            guard selectedIndex >= 0 && selectedIndex < filteredClipboardItems.count else { return }
            let entry = filteredClipboardItems[selectedIndex]
            popClipboardToTop(entry)
            if meta, let url = URL(string: entry.text), entry.text.hasPrefix("http") {
                NSWorkspace.shared.open(url)
                SpotlightPanelManager.shared.hideWindow()
            } else if let url = entry.url, Self.isImagePath(url) {
                ClipboardService.shared.pasteImage(at: url)
            } else {
                ClipboardService.shared.pasteText(entry.text)
            }
        case .emojis:
            insertEmoji(at: selectedIndex)
        case .processes:
            guard selectedIndex >= 0 && selectedIndex < processes.count else { return }
            let proc = processes[selectedIndex]
            SystemActionsService.shared.killProcess(pid: proc.id)
            SpotlightPanelManager.shared.hideWindow()
            showToast("Killed \(proc.processName)")
        case .translation:
            guard selectedIndex >= 0 && selectedIndex < translationResults.count else { return }
            let text = translationResults[selectedIndex]
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            SpotlightPanelManager.shared.hideWindow()
            showToast("Translation copied")
        case .calendar:
            let evs = filteredCalendarEvents
            if selectedIndex >= 0 && selectedIndex < evs.count {
                openCalendarEvent(evs[selectedIndex])
            } else if let ical = URL(string: "ical://") {
                NSWorkspace.shared.open(ical)
            }
            SpotlightPanelManager.shared.hideWindow()
        case .search:
            executeSearchEnter(meta: meta, shift: shift)
        default:
            break
        }
    }

    private func executeSearchEnter(meta: Bool, shift: Bool) {
        if searchFilter == .all && query.isEmpty {
            if calendarAuthStatus == "notDetermined" {
                CalendarService.shared.requestAccess { [weak self] _ in
                    self?.refreshCalendar()
                }
                SpotlightPanelManager.shared.hideWindow()
                return
            }
            if !isAccessibilityTrusted {
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                AXIsProcessTrustedWithOptions(opts)
                SpotlightPanelManager.shared.hideWindow()
                return
            }
            if !config.hasDismissedGettingStarted {
                config.hasDismissedGettingStarted = true
                saveConfig()
                if let u = URL(string: "https://github.com/emreokur/beam") {
                    NSWorkspace.shared.open(u)
                }
                SpotlightPanelManager.shared.hideWindow()
                return
            }
            if let ev = upcomingEvent {
                openCalendarEvent(ev)
                SpotlightPanelManager.shared.hideWindow()
                return
            }
            return
        }

        if shift, let item = currentSearchItem, item.type == "FILE", let url = item.url {
            SystemActionsService.shared.revealInFinder(url)
            SpotlightPanelManager.shared.hideWindow()
            return
        }

        if !query.isEmpty {
            runtimeState.history.append(query)
            if runtimeState.history.count > 100 {
                runtimeState.history.removeFirst(runtimeState.history.count - 100)
            }
            saveState()

            if shift {
                translateQuery()
                return
            }

            if searchResults.isEmpty || meta {
                openBrowserSearch(query: query)
                SpotlightPanelManager.shared.hideWindow()
                return
            }
        }

        guard let item = currentSearchItem else { return }
        if item.type == "TEMPORARY_RESULT", let temp = temporaryResult {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(temp.clipboardText, forType: .string)
            SpotlightPanelManager.shared.hideWindow()
            showToast("Copied to clipboard")
            return
        }

        recordSelection(item: item)
        runCatalogItem(item, meta: meta)
    }

    func executeHotkeyItem(id: String) {
        let allCustom = config.customItems.map {
            CatalogItem(id: $0.id, type: "CUSTOM", name: $0.name, text: $0.text, isApplescript: $0.isApplescript)
        }
        let pool = cachedApps + baseItems + allCustom + cachedScripts + cachedBookmarks
        guard let item = pool.first(where: { $0.id == id }) else { return }
        runCatalogItem(item, meta: false)
    }

    func runCatalogItem(_ item: CatalogItem, meta: Bool) {
        let shouldShowWindow = ["emoji_picker", "clipboard_manager", "process_manager", "scratchpad", "settings", "create_shorcut", "file_search", "agenda"].contains(item.id)
        if item.preventClose != true && !shouldShowWindow {
            SpotlightPanelManager.shared.hideWindow()
        }

        switch item.type {
        case "APPLICATION", "FILE", "BOOKMARK":
            if let url = item.url {
                SystemActionsService.shared.openFile(url)
            }
        case "PREFERENCE_PANE":
            if let url = item.url {
                if url.hasPrefix("x-apple.systempreferences:") {
                    ShellHelper.runDetached("open \"\(url)\"")
                } else {
                    SystemActionsService.shared.openFile(url)
                }
            }
        case "USER_SCRIPT":
            if let content = item.text {
                if item.isApplescript == true {
                    _ = AppleScriptHelper.runAppleScript(content)
                } else {
                    ShellHelper.runWithFloatingOutput(content)
                }
            }
        case "CUSTOM":
            guard let text = item.text, !text.isEmpty else { return }
            if item.isApplescript == true {
                _ = AppleScriptHelper.runAppleScript(text)
            } else if let url = URL(string: text) {
                NSWorkspace.shared.open(url)
            }
        case "CONFIGURATION":
            runBuiltInAction(item, meta: meta)
        default:
            break
        }
    }

    private func runBuiltInAction(_ item: CatalogItem, meta: Bool) {
        switch item.id {
        case "open_url":
            if let url = item.url { SystemActionsService.shared.openFile(url) }
        case "toggle_appearance":
            SystemActionsService.shared.toggleDarkMode()
        case "toggle_dnd":
            SystemActionsService.shared.toggleDND()
        case "sleep":
            _ = AppleScriptHelper.runAppleScript("tell application \"Finder\" to sleep")
        case "restart":
            requestConfirm("Restart Computer") {
                _ = AppleScriptHelper.runAppleScript("tell application \"Finder\" to restart")
            }
        case "shut_down":
            requestConfirm("Shut Down") {
                _ = AppleScriptHelper.runAppleScript("tell application \"Finder\" to shut down")
            }
        case "airdrop":
            _ = AppleScriptHelper.runAppleScript("tell application \"Finder\" to activate\ntell application \"System Events\" to tell process \"Finder\" to click menu item \"AirDrop\" of menu 1 of menu bar item \"Go\" of menu bar 1")
        case "lock":
            _ = AppleScriptHelper.runAppleScript("tell application \"System Events\" to keystroke \"q\" using {control down, command down}")
        case "settings":
            showSettings()
        case "create_shorcut":
            editingCustomItem = nil
            setQuerySilently("")
            widget = .createItem
            focusRequestToken += 1
        case "scratchpad":
            showScratchpad()
        case "emoji_picker":
            showEmojiPicker()
        case "agenda":
            setQuerySilently("")
            widget = .calendar
            refreshCalendar()
        case "clipboard_manager":
            showClipboardManager()
        case "process_manager":
            showProcessManager()
        case "file_search":
            setQuerySilently("")
            widget = .search
            searchFilter = .files
            refreshSearch()
            focusRequestToken += 1
        case "resize_fullscreen": WindowManager.shared.fullscreen()
        case "resize_right_half": WindowManager.shared.moveHalf(.right)
        case "resize_left_half": WindowManager.shared.moveHalf(.left)
        case "resize_top_half": WindowManager.shared.moveHalf(.top)
        case "resize_bottom_half": WindowManager.shared.moveHalf(.bottom)
        case "resize_top_left": WindowManager.shared.moveQuarter(.topLeft)
        case "resize_top_right": WindowManager.shared.moveQuarter(.topRight)
        case "resize_bottom_left": WindowManager.shared.moveQuarter(.bottomLeft)
        case "resize_bottom_right": WindowManager.shared.moveQuarter(.bottomRight)
        case "resize_left_third": WindowManager.shared.moveThird(.left)
        case "resize_center_third": WindowManager.shared.moveThird(.center)
        case "resize_right_third": WindowManager.shared.moveThird(.right)
        case "resize_left_two_thirds": WindowManager.shared.moveTwoThirds(.left)
        case "resize_right_two_thirds": WindowManager.shared.moveTwoThirds(.right)
        case "move_next_screen": WindowManager.shared.moveToNextScreen()
        case "move_previous_screen": WindowManager.shared.moveToPrevScreen()
        case "move_to_previous_space": WindowManager.shared.moveFrontmostToPreviousSpace()
        case "move_to_next_space": WindowManager.shared.moveFrontmostToNextSpace()
        case "move_center": WindowManager.shared.center()
        case "downloads_folder", "desktop_folder", "applications_folder", "pictures_folder", "developer_folder", "documents_folder":
            if let url = item.url {
                let expanded = (url as NSString).expandingTildeInPath
                if FileManager.default.fileExists(atPath: expanded) {
                    SystemActionsService.shared.openFile(expanded)
                } else {
                    showToast("Folder not found: \(url)", isError: true)
                }
            }
        case "start_google_meet":
            if let u = URL(string: "https://meet.google.com/new") {
                NSWorkspace.shared.open(u)
            }
        case "generate_nano_id":
            ClipboardService.shared.pasteText(BeamCoreBridge.generateNanoID())
            showToast("Generated and pasted")
        case "generate_uuid":
            ClipboardService.shared.pasteText(BeamCoreBridge.generateUUID())
            showToast("Generated and pasted")
        case "generate_lorem_ipsum":
            ClipboardService.shared.pasteText(BeamCoreBridge.generateLorem())
            showToast("Generated")
        case "quit_beam", "quit_sol":
            NSApplication.shared.terminate(nil)
        case "paste_as_json":
            let str = NSPasteboard.general.string(forType: .string) ?? ""
            let formatted = BeamCoreBridge.formatJSON(str)
            if formatted.isEmpty {
                ClipboardService.shared.pasteText(str)
                showToast("Not valid JSON", isError: true)
            } else {
                ClipboardService.shared.pasteText(formatted)
                showToast("Pasted formatted JSON")
            }
        case "kill_all_apps":
            _ = AppleScriptHelper.runAppleScript("""
            tell application "System Events"
              set allApps to displayed name of (every process whose background only is false) as list
            end tell
            set exclusions to {"Finder", "Beam", "beam"}
            repeat with thisApp in allApps
              if (thisApp as text) is not in exclusions then
                try
                  tell application (thisApp as text) to quit
                end try
              end if
            end repeat
            """)
        case "copy_wifi_password":
            do {
                let creds = try SystemActionsService.shared.getWifiCredentials()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(creds.password, forType: .string)
                showToast("Wi-Fi password copied")
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        case "reveal_wifi_password":
            do {
                let creds = try SystemActionsService.shared.getWifiCredentials()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(creds.password, forType: .string)
                let qr = SystemActionsService.shared.generateWifiQRImage(ssid: creds.ssid, password: creds.password)
                FloatingHUDManager.shared.showWifiQR(ssid: creds.ssid, password: creds.password, image: qr)
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        case "empty_trash":
            requestConfirm("Empty Trash") {
                _ = AppleScriptHelper.runAppleScript("tell application \"Finder\" to empty trash")
                self.showToast("Trash emptied")
            }
        case "hide_notch":
            NotchHelper.shared.hideNotch()
            showToast("Toggled notch wallpaper")
        default:
            break
        }
    }

    private func recordSelection(item: CatalogItem) {
        runtimeState.frequencies[item.id] = (runtimeState.frequencies[item.id] ?? 0) + 1
        runtimeState.selectionTimestamps[item.id] = Int64(Date().timeIntervalSince1970 * 1000)
        saveState()
    }

    private func openBrowserSearch(query: String) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let template: String
        switch config.searchEngine {
        case "bing": template = "https://bing.com/search?q=%s"
        case "duckduckgo": template = "https://duckduckgo.com/?q=%s"
        case "perplexity": template = "https://perplexity.ai/search/new?q=%s"
        case "custom": template = config.customSearchUrl
        default: template = "https://google.com/search?q=%s"
        }
        let finalStr = template.replacingOccurrences(of: "%s", with: encoded)
        if let url = URL(string: finalStr) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Sub-Widgets Navigation

    func showSettings() {
        setQuerySilently("")
        widget = .settings
        SpotlightPanelManager.shared.showWindow()
    }

    func showClipboardManager() {
        setQuerySilently("")
        searchFilter = .all
        if widget == .clipboard {
            widget = .search
        } else {
            widget = .clipboard
            filterClipboard()
        }
        selectedIndex = 0
        focusRequestToken += 1
        SpotlightPanelManager.shared.showWindow()
    }

    func showEmojiPicker() {
        setQuerySilently("")
        if widget == .emojis {
            widget = .search
        } else {
            widget = .emojis
            refreshEmojis()
        }
        selectedIndex = 0
        focusRequestToken += 1
        SpotlightPanelManager.shared.showWindow()
    }

    func showScratchpad() {
        if widget == .scratchpad {
            widget = .search
        } else {
            widget = .scratchpad
        }
        focusRequestToken += 1
        SpotlightPanelManager.shared.showWindow()
    }

    func showProcessManager() {
        setQuerySilently("")
        widget = .processes
        refreshProcesses()
        selectedIndex = 0
        focusRequestToken += 1
    }

    func translateQuery() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        widget = .translation
        translationResults = []
        isTranslating = true
        selectedIndex = 0

        let l1 = config.firstTranslationLanguage
        let l2 = config.secondTranslationLanguage
        let l3 = config.thirdTranslationLanguage

        Task {
            let results = await TranslatorService.googleTranslate(lang1: l1, lang2: l2, lang3: l3, text: text)
            self.translationResults = results
            self.isTranslating = false
        }
    }

    // MARK: - Clipboard

    private func setupClipboard() {
        let saveHist = runtimeState.clipboard?.saveHistory ?? false
        if saveHist {
            clipboardItems = ClipboardService.shared.loadSavedHistory()
            ClipboardService.shared.cleanupOrphanedImages(referencedItems: clipboardItems)
        } else {
            ClipboardService.shared.cleanupOrphanedImages(referencedItems: [])
        }
        filterClipboard()

        ClipboardService.shared.onNewItem = { [weak self] item in
            guard let self else { return }
            if item.url == nil, let idx = self.clipboardItems.firstIndex(where: { $0.text == item.text }) {
                let existing = self.clipboardItems.remove(at: idx)
                self.clipboardItems.insert(existing, at: 0)
            } else {
                self.clipboardItems.insert(item, at: 0)
                if self.clipboardItems.count > 1000 {
                    let removed = self.clipboardItems.removeLast()
                    ClipboardService.shared.removeManagedImageIfNeeded(removed.url)
                }
            }
            self.persistClipboardIfNeeded()
            if self.widget == .clipboard {
                self.filterClipboard()
            }
        }
        ClipboardService.shared.startMonitoring()
    }

    func filterClipboard() {
        if widget != .clipboard || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            filteredClipboardItems = clipboardItems
        } else {
            filteredClipboardItems = BeamCoreBridge.searchClipboard(items: clipboardItems, query: query)
        }
        if selectedIndex >= filteredClipboardItems.count {
            selectedIndex = max(0, filteredClipboardItems.count - 1)
        }
    }

    func deleteClipboardItem(at index: Int) {
        guard index >= 0 && index < filteredClipboardItems.count else { return }
        let target = filteredClipboardItems[index]
        ClipboardService.shared.removeManagedImageIfNeeded(target.url)
        clipboardItems.removeAll { $0.id == target.id && $0.datetime == target.datetime }
        filterClipboard()
        persistClipboardIfNeeded()
    }

    func popClipboardToTop(_ entry: ClipboardEntry) {
        clipboardItems.removeAll { $0.id == entry.id && $0.datetime == entry.datetime }
        clipboardItems.insert(entry, at: 0)
        persistClipboardIfNeeded()
    }

    func setSaveClipboardHistory(_ enabled: Bool) {
        runtimeState.clipboard = ClipboardPersistedState(saveHistory: enabled)
        if !enabled {
            ClipboardService.shared.saveHistory([])
        } else {
            ClipboardService.shared.saveHistory(clipboardItems)
        }
        saveState()
    }

    private func persistClipboardIfNeeded() {
        if runtimeState.clipboard?.saveHistory == true {
            ClipboardService.shared.saveHistory(clipboardItems)
        }
    }

    static func isImagePath(_ path: String?) -> Bool {
        guard let path else { return false }
        let lower = path.lowercased()
        return lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".tif") || lower.hasSuffix(".tiff")
    }

    // MARK: - Emojis

    func refreshEmojis() {
        let favs = runtimeState.emoji?.frequentlyUsedEmojis ?? [:]
        let resp = BeamCoreBridge.searchEmojis(
            query: query,
            skinTone: config.emojiSkinTone,
            macOSVersion: macOSVersion,
            favorites: favs
        )
        emojiFavorites = resp.favorites
        emojiResults = resp.emojis
        selectedIndex = 0
    }

    var displayedEmojiRows: [[EmojiEntry?]] {
        let rowSize = 7
        var rows: [[EmojiEntry?]] = []
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !emojiFavorites.isEmpty {
            var favRow: [EmojiEntry?] = emojiFavorites.prefix(rowSize).map { Optional($0) }
            while favRow.count < rowSize { favRow.append(nil) }
            rows.append(favRow)
        }
        var idx = 0
        while idx < emojiResults.count {
            let end = min(idx + rowSize, emojiResults.count)
            var row: [EmojiEntry?] = emojiResults[idx..<end].map { Optional($0) }
            while row.count < rowSize { row.append(nil) }
            rows.append(row)
            idx += rowSize
        }
        return rows
    }

    func insertEmoji(at flatIndex: Int) {
        let rowSize = 7
        let rows = displayedEmojiRows
        let r = flatIndex / rowSize
        let c = flatIndex % rowSize
        guard r >= 0 && r < rows.count, c >= 0 && c < rows[r].count, let entry = rows[r][c] else { return }

        var favs = runtimeState.emoji?.frequentlyUsedEmojis ?? [:]
        let key = "cp:" + entry.baseEmoji.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-")
        favs[key] = (favs[key] ?? 0) + 1
        runtimeState.emoji = EmojiPersistedState(frequentlyUsedEmojis: favs)
        saveState()
        ClipboardService.shared.insertText(entry.emoji)
    }

    // MARK: - Processes

    func refreshProcesses() {
        let raw = SystemActionsService.shared.listProcessesRaw()
        processes = BeamCoreBridge.parseProcesses(psOutput: raw, query: query)
        selectedIndex = 0
    }

    // MARK: - Calendar

    func refreshCalendar() {
        calendarAuthStatus = CalendarService.shared.authorizationStatusString
        guard calendarAuthStatus == "authorized" else {
            calendars = []
            events = []
            return
        }
        let fetchedCals = CalendarService.shared.getCalendars()
        calendars = fetchedCals

        if runtimeState.calendar == nil || runtimeState.calendar?.hasInitializedSelection == false {
            runtimeState.calendar = CalendarPersistedState(
                selectedCalendarIds: fetchedCals.map(\.id),
                hasInitializedSelection: true
            )
            saveState()
        }

        let selected = runtimeState.calendar?.selectedCalendarIds
        events = CalendarService.shared.getEvents(selectedCalendarIds: selected)
        StatusBarService.shared.updateUpcomingEventMonitor(
            enabled: config.calendarEnabled && config.showUpcomingEvent,
            selectedCalendarIds: selected
        )
    }

    func toggleCalendarSelection(_ id: String) {
        var state = runtimeState.calendar ?? CalendarPersistedState()
        if state.selectedCalendarIds.contains(id) {
            state.selectedCalendarIds.removeAll { $0 == id }
        } else {
            state.selectedCalendarIds.append(id)
        }
        state.hasInitializedSelection = true
        runtimeState.calendar = state
        saveState()
        refreshCalendar()
    }

    var upcomingEvent: CalendarEventItem? {
        let now = Date()
        let endOfDay = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: now) ?? now
        return events.first { ev in
            if ev.isAllDay || ev.isDeclined || ev.status == 3 { return false }
            if now >= ev.startDate && now <= ev.endDate { return true }
            return ev.startDate >= now && ev.startDate <= endOfDay
        }
    }

    var filteredCalendarEvents: [CalendarEventItem] {
        events.filter { ev in
            if !query.isEmpty {
                return ev.title.localizedCaseInsensitiveContains(query)
            }
            return ev.status != 3 && !ev.isDeclined
        }
    }

    var groupedCalendarEvents: [CalendarDayGroup] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let df = DateFormatter()
        df.doesRelativeDateFormatting = true
        df.dateStyle = .medium
        df.timeStyle = .none

        var dict: [Date: [CalendarEventItem]] = [:]
        for ev in events {
            if !config.showAllDayEvents && ev.isAllDay { continue }
            let day = cal.startOfDay(for: ev.startDate)
            if day < today { continue }
            dict[day, default: []].append(ev)
        }

        return dict.keys.sorted().map { day in
            CalendarDayGroup(date: day, title: df.string(from: day), events: dict[day] ?? [])
        }
    }

    func openCalendarEvent(_ ev: CalendarEventItem) {
        if let link = ev.meetingLink, let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        } else {
            CalendarService.shared.focusDate(ev.startDate)
        }
    }

    // MARK: - Custom Items, Shortcuts, Scratchpad

    func rotateScratchPadColor() {
        switch config.scratchPadColor {
        case "SYSTEM": config.scratchPadColor = "BLUE"
        case "BLUE": config.scratchPadColor = "ORANGE"
        default: config.scratchPadColor = "SYSTEM"
        }
        saveConfig()
    }

    func saveCustomItem(_ item: CustomItem) {
        if let idx = config.customItems.firstIndex(where: { $0.id == item.id }) {
            config.customItems[idx] = item
        } else {
            config.customItems.append(item)
        }
        saveConfig()
        editingCustomItem = nil
        widget = .search
    }

    func deleteCustomItem(_ id: String) {
        config.customItems.removeAll { $0.id == id }
        saveConfig()
    }

    func toggleItemDisabled(_ id: String) {
        if config.disabledItemIds.contains(id) {
            config.disabledItemIds.removeAll { $0 == id }
        } else {
            config.disabledItemIds.append(id)
            config.shortcuts.removeValue(forKey: id)
        }
        saveConfig()
    }

    func setItemShortcut(_ id: String, shortcut: String) {
        let cleaned = shortcut.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !cleaned.isEmpty {
            let duplicate = config.shortcuts.contains { $0.key != id && $0.value == cleaned }
            if duplicate {
                showToast("Shortcut already exists", isError: true)
                return
            }
            config.shortcuts[id] = cleaned
        } else {
            config.shortcuts.removeValue(forKey: id)
        }
        saveConfig()
    }

    func restoreDefaultShortcuts() {
        config.shortcuts = [
            "resize_fullscreen": "control+option+return",
            "lock": "command+option+q",
            "resize_right_half": "control+option+right",
            "resize_left_half": "control+option+left",
            "resize_top_half": "control+option+up",
            "resize_bottom_half": "control+option+down",
            "resize_top_left": "control+option+u",
            "resize_top_right": "control+option+i",
            "resize_bottom_left": "control+option+j",
            "resize_bottom_right": "control+option+k",
            "move_next_screen": "control+option+command+right",
            "move_previous_screen": "control+option+command+left",
            "scratchpad": "command+shift+space",
            "emoji_picker": "command+control+space",
            "clipboard_manager": "command+option+v",
        ]
        saveConfig()
    }

    var allConfigurableItems: [CatalogItem] {
        let customCatalog = config.customItems.map {
            CatalogItem(id: $0.id, type: "CUSTOM", name: $0.name, icon: $0.icon, color: $0.color, text: $0.text, isApplescript: $0.isApplescript)
        }
        return cachedApps + baseItems + customCatalog + cachedScripts
    }

    // MARK: - Confirm & Toast

    func requestConfirm(_ title: String, action: @escaping () -> Void) {
        confirmTitle = title
        confirmAction = action
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastDismissTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Keyboard Handling inside Panel

    private func handleKeyDown(keyCode: UInt16, characters: String?, flags: NSEvent.ModifierFlags) -> Bool {
        let cmd = flags.contains(.command)
        let shift = flags.contains(.shift)
        let ctrl = flags.contains(.control)

        // Do not intercept typing/nav when Settings or CreateItem text fields are open unless Escape
        if widget == .settings || widget == .createItem {
            if keyCode == 53 { // Esc
                widget = .search
                setQuerySilently("")
                refreshSearch()
                focusRequestToken += 1
                return true
            }
            return false
        }

        // Scratchpad only handles Tab (color rotate) and Esc
        if widget == .scratchpad {
            if keyCode == 48 { // Tab
                rotateScratchPadColor()
                return true
            }
            if keyCode == 53 { // Esc
                SpotlightPanelManager.shared.hideWindow()
                return true
            }
            return false
        }

        // Cmd+1..4 Spotlight mode pills
        if cmd, let ch = characters, ["1", "2", "3", "4"].contains(ch) {
            switch ch {
            case "1": toggleSearchFilter(.apps)
            case "2": toggleSearchFilter(.files)
            case "3": toggleSearchFilter(.actions)
            case "4": showClipboardManager()
            default: break
            }
            return true
        }

        // Ctrl+J/N -> Down, Ctrl+K/P -> Up
        if ctrl && (keyCode == 38 || keyCode == 45) {
            return handleKeyDown(keyCode: 125, characters: nil, flags: [])
        }
        if ctrl && (keyCode == 40 || keyCode == 35) {
            return handleKeyDown(keyCode: 126, characters: nil, flags: [])
        }

        // Cmd+E edit custom item
        if cmd && keyCode == 14 && widget == .search,
           let item = currentSearchItem, item.type == "CUSTOM",
           let custom = config.customItems.first(where: { $0.id == item.id })
        {
            editingCustomItem = custom
            widget = .createItem
            return true
        }

        // Delete (Backspace) with Shift
        if keyCode == 51 && shift {
            if widget == .search, let item = currentSearchItem, item.type == "CUSTOM" {
                deleteCustomItem(item.id)
                return true
            }
            if widget == .clipboard {
                deleteClipboardItem(at: selectedIndex)
                return true
            }
        }

        switch keyCode {
        case 36: // Enter
            executeSelected(meta: cmd, shift: shift)
            return true

        case 53: // Esc
            if confirmTitle != nil {
                confirmTitle = nil
                confirmAction = nil
                return true
            }
            if widget == .search && searchFilter != .all {
                clearSearchFilter()
                setQuerySilently("")
                refreshSearch()
                return true
            }
            if widget == .search || widget == .clipboard || widget == .emojis {
                SpotlightPanelManager.shared.hideWindow()
            } else {
                widget = .search
                setQuerySilently("")
                refreshSearch()
                focusRequestToken += 1
            }
            return true

        case 126: // Up
            if widget == .emojis {
                selectedIndex = max(0, selectedIndex - 7)
                return true
            }
            if widget == .search && selectedIndex == 0 && query.isEmpty && !runtimeState.history.isEmpty {
                let idx = max(0, runtimeState.history.count - 1 - historyPointer)
                query = runtimeState.history[idx]
                historyPointer = min(runtimeState.history.count, historyPointer + 1)
                return true
            }
            selectedIndex = max(0, selectedIndex - 1)
            return true

        case 125: // Down
            switch widget {
            case .search:
                selectedIndex = max(0, min(searchResults.count - 1, selectedIndex + 1))
            case .clipboard:
                selectedIndex = max(0, min(filteredClipboardItems.count - 1, selectedIndex + 1))
            case .processes:
                selectedIndex = max(0, min(processes.count - 1, selectedIndex + 1))
            case .calendar:
                selectedIndex = max(0, min(filteredCalendarEvents.count - 1, selectedIndex + 1))
            case .translation:
                let count = max(1, translationResults.count)
                selectedIndex = (selectedIndex + 1) % count
            case .emojis:
                let rows = displayedEmojiRows
                let r = selectedIndex / 7
                let c = selectedIndex % 7
                if r + 1 < rows.count && rows[r + 1][c] != nil {
                    selectedIndex += 7
                } else {
                    selectedIndex = c
                }
            default:
                break
            }
            return true

        case 123: // Left
            if widget == .emojis {
                selectedIndex = max(0, selectedIndex - 1)
                return true
            }
            if widget == .translation {
                selectedIndex = max(0, selectedIndex - 1)
                return true
            }
            return false

        case 124: // Right
            if widget == .emojis {
                let total = displayedEmojiRows.flatMap { $0 }.compactMap { $0 }.count
                if total > 0 {
                    selectedIndex = min(total - 1, selectedIndex + 1)
                }
                return true
            }
            if widget == .translation && !translationResults.isEmpty {
                selectedIndex = (selectedIndex + 1) % translationResults.count
                return true
            }
            return false

        default:
            return false
        }
    }
}
