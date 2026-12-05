import AppKit
import Carbon
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case items = "Items"
    case translation = "Translation"
    case calendars = "Calendars"
    case scripts = "Scripts"
    case about = "About"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .items: return "square.grid.2x2"
        case .translation: return "globe"
        case .calendars: return "calendar"
        case .scripts: return "terminal"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State private var selectedTab: SettingsTab = .general
    @State private var itemSearchQuery: String = ""
    @State private var recordingItemId: String? = nil
    @State private var loadedScripts: [CatalogItem] = []

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                sidebar
                    .frame(width: 186)

                Rectangle()
                    .fill(Color.primary.opacity(0.10))
                    .frame(width: 0.75)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        tabHeader
                        tabBody
                    }
                    .padding(18)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let itemId = recordingItemId {
                ShortcutRecorderOverlay(
                    itemName: state.allConfigurableItems.first(where: { $0.id == itemId })?.displayName ?? "Item",
                    currentShortcut: state.config.shortcuts[itemId] ?? "",
                    onSave: { newShortcut in
                        state.setItemShortcut(itemId, shortcut: newShortcut)
                        recordingItemId = nil
                    },
                    onCancel: {
                        recordingItemId = nil
                    }
                )
            }
        }
        .onAppear {
            loadedScripts = ScriptsService.shared.loadScripts()
            state.refreshPermissionsAndBookmarks()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                state.widget = .search
                state.setQuerySilently("")
                state.refreshSearch()
                state.focusRequestToken += 1
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Back to Search")
                        .font(.system(size: 13.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .padding(.bottom, 8)

            ForEach(SettingsTab.allCases) { tab in
                let isSelected = tab == selectedTab
                Button {
                    selectedTab = tab
                    if tab == .scripts {
                        loadedScripts = ScriptsService.shared.loadScripts()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 18)
                        Text(tab.rawValue)
                            .font(.system(size: 14.5, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(isSelected ? .white : .primary)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? Color.accentColor : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack {
                Text("v2.0 · Rust + Swift")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
        }
        .padding(14)
    }

    private var tabHeader: some View {
        HStack {
            Text(selectedTab.rawValue)
                .font(.system(size: 21, weight: .semibold))
            Spacer()
        }
    }

    @ViewBuilder
    private var tabBody: some View {
        switch selectedTab {
        case .general:
            generalTab
        case .items:
            itemsTab
        case .translation:
            translationTab
        case .calendars:
            calendarsTab
        case .scripts:
            scriptsTab
        case .about:
            aboutTab
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            LiquidSectionCard {
                VStack(spacing: 12) {
                    settingRow("Global Shortcut") {
                        Picker(
                            "",
                            selection: Binding(
                                get: { state.config.globalShortcut },
                                set: {
                                    state.config.globalShortcut = $0
                                    state.saveConfig()
                                    HotKeyService.shared.setGlobalShortcut($0)
                                }
                            )
                        ) {
                            Text("⌥ Space").tag("option")
                            Text("⌘ Space").tag("command")
                            Text("⌃ Space").tag("control")
                        }
                        .labelsHidden()
                        .frame(width: 140)
                    }

                    HairlineDivider()

                    settingRow("Show Window On") {
                        Picker(
                            "",
                            selection: Binding(
                                get: { state.config.showWindowOn },
                                set: {
                                    state.config.showWindowOn = $0
                                    state.saveConfig()
                                    SpotlightPanelManager.shared.setPreferredScreen($0 == "screenWithCursor" ? .withMouse : .frontmost)
                                }
                            )
                        ) {
                            Text("Screen with Frontmost App").tag("screenWithFrontmost")
                            Text("Screen with Cursor").tag("screenWithCursor")
                        }
                        .labelsHidden()
                        .frame(width: 220)
                    }

                    HairlineDivider()

                    settingRow("Launch at Login") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { state.config.launchAtLogin },
                                set: {
                                    state.config.launchAtLogin = $0
                                    state.saveConfig()
                                    SystemActionsService.shared.setLaunchAtLogin($0)
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    HairlineDivider()

                    settingRow("Forward Media Keys to Apple Music / Spotify") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { state.config.mediaKeyForwardingEnabled },
                                set: {
                                    state.config.mediaKeyForwardingEnabled = $0
                                    state.saveConfig()
                                    MediaKeyForwarder.shared.setEnabled($0)
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    HairlineDivider()

                    settingRow("Caps Lock Hyper Key (⌘⌃⌥⇧)") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { state.config.hyperKeyEnabled },
                                set: {
                                    state.config.hyperKeyEnabled = $0
                                    state.saveConfig()
                                    HotKeyService.shared.setHyperKeyEnabled($0)
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    HairlineDivider()

                    settingRow("Show Browser Bookmarks") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { state.config.showInAppBrowserBookMarks },
                                set: {
                                    state.config.showInAppBrowserBookMarks = $0
                                    state.saveConfig()
                                    state.refreshPermissionsAndBookmarks()
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
            }

            // Search Engine
            LiquidSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Web Search")
                        .font(BeamDesign.sectionHeaderFont)
                        .foregroundStyle(.secondary)

                    settingRow("Default Search Engine") {
                        Picker(
                            "",
                            selection: Binding(
                                get: { state.config.searchEngine },
                                set: {
                                    state.config.searchEngine = $0
                                    state.saveConfig()
                                }
                            )
                        ) {
                            Text("Google").tag("google")
                            Text("DuckDuckGo").tag("duckduckgo")
                            Text("Bing").tag("bing")
                            Text("Custom URL").tag("custom")
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }

                    if state.config.searchEngine == "custom" {
                        TextField(
                            "https://google.com/search?q=%s",
                            text: Binding(
                                get: { state.config.customSearchUrl },
                                set: {
                                    state.config.customSearchUrl = $0
                                    state.saveConfig()
                                }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13.5))
                    }
                }
            }

            // File Search Folders & Live Indexing Progress
            LiquidSectionCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("File Search Folders")
                                .font(BeamDesign.sectionHeaderFont)
                            Text("Folders indexed by the Rust SQLite file engine")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button {
                            pickFolder()
                        } label: {
                            Label("Add Folder", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            state.reindexAllFolders()
                        } label: {
                            Label("Re-index", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(state.config.searchFolders.isEmpty || state.indexingProgress.isIndexing)
                    }

                    // Live Indexing Status Bar
                    VStack(alignment: .leading, spacing: 6) {
                        if state.indexingProgress.isIndexing {
                            HStack {
                                Text("Indexing \(folderDisplayName(state.indexingProgress.currentFolder))…")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(
                                    "\(Int(state.indexingProgress.progress * 100))% · \(state.indexingProgress.completedFolders)/\(state.indexingProgress.totalFolders) folders · \(state.indexingProgress.indexedFiles) files"
                                )
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                            }
                            ProgressView(value: min(max(state.indexingProgress.progress, 0.02), 1.0))
                                .progressViewStyle(.linear)
                                .tint(Color.accentColor)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.green)
                                Text(
                                    state.indexingProgress.indexedFiles > 0
                                        ? "Index ready · \(state.indexingProgress.indexedFiles) files indexed across \(state.config.searchFolders.count) folder(s)"
                                        : "Index ready · \(state.config.searchFolders.count) watched folder(s)"
                                )
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )

                    if state.config.searchFolders.isEmpty {
                        Text("No folders configured yet. Add ~/Documents, ~/Downloads, or ~/Desktop to search local files.")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(state.config.searchFolders, id: \.self) { folder in
                                HStack(spacing: 10) {
                                    FileIconView(path: folder, size: 20, defaultToFolder: true)
                                    Text(folder)
                                        .font(.system(size: 13.5))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        state.removeSearchFolder(folder)
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .font(.system(size: 15))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Remove folder from File Search")
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.primary.opacity(0.045))
                                )
                            }
                        }
                    }
                }
            }

            // Permissions
            LiquidSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("macOS Permissions")
                        .font(BeamDesign.sectionHeaderFont)
                        .foregroundStyle(.secondary)

                    permissionRow(
                        title: "Accessibility (Window Management & Paste)",
                        granted: state.isAccessibilityTrusted,
                        actionTitle: "Open Settings"
                    ) {
                        SystemActionsService.shared.openFile("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                    }

                    HairlineDivider()

                    permissionRow(
                        title: "Full Disk Access (Safari Bookmarks & Deep Search)",
                        granted: state.hasFullDiskAccess,
                        actionTitle: "Open Settings"
                    ) {
                        SystemActionsService.shared.openFile("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
                    }

                    HairlineDivider()

                    permissionRow(
                        title: "Calendars",
                        granted: state.calendarAuthStatus == "authorized",
                        actionTitle: "Grant"
                    ) {
                        CalendarService.shared.requestAccess { _ in
                            state.refreshCalendar()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Items Tab

    private var itemsTab: some View {
        let filteredItems = state.allConfigurableItems.filter { item in
            let q = itemSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return item.displayName.localizedCaseInsensitiveContains(q)
                || item.type.localizedCaseInsensitiveContains(q)
        }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField("Filter items, actions, or scripts…", text: $itemSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14))

                Button {
                    state.editingCustomItem = nil
                    state.widget = .createItem
                } label: {
                    Label("New Custom Item", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                Button("Reset Shortcuts") {
                    state.requestConfirm("Restore default keyboard shortcuts?") {
                        state.restoreDefaultShortcuts()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            LiquidSectionCard {
                LazyVStack(spacing: 6) {
                    ForEach(filteredItems, id: \.id) { item in
                        let isDisabled = state.config.disabledItemIds.contains(item.id)
                        let shortcut = state.config.shortcuts[item.id] ?? ""

                        HStack(spacing: 10) {
                            CatalogIconView(item: item, size: 22)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.displayName)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(isDisabled ? .secondary : .primary)
                                if let badge = item.typeBadge {
                                    Text(badge)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            if item.type == "CUSTOM",
                               let custom = state.config.customItems.first(where: { $0.id == item.id })
                            {
                                Button("Edit") {
                                    state.editingCustomItem = custom
                                    state.widget = .createItem
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            Button {
                                recordingItemId = item.id
                            } label: {
                                Text(shortcut.isEmpty ? "Record Shortcut" : shortcut)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(shortcut.isEmpty ? .secondary : .primary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.primary.opacity(0.08))
                                    )
                            }
                            .buttonStyle(.plain)

                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { !isDisabled },
                                    set: { _ in state.toggleItemDisabled(item.id) }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)

                        if item.id != filteredItems.last?.id {
                            HairlineDivider()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Translation Tab

    private var translationTab: some View {
        LiquidSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Google Translate Target Languages")
                    .font(BeamDesign.sectionHeaderFont)
                    .foregroundStyle(.secondary)

                settingRow("First Language") {
                    Picker(
                        "",
                        selection: Binding(
                            get: { state.config.firstTranslationLanguage },
                            set: {
                                state.config.firstTranslationLanguage = $0
                                state.saveConfig()
                            }
                        )
                    ) {
                        ForEach(state.languages) { lang in
                            Text(lang.name).tag(lang.code)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }

                HairlineDivider()

                settingRow("Second Language") {
                    Picker(
                        "",
                        selection: Binding(
                            get: { state.config.secondTranslationLanguage },
                            set: {
                                state.config.secondTranslationLanguage = $0
                                state.saveConfig()
                            }
                        )
                    ) {
                        ForEach(state.languages) { lang in
                            Text(lang.name).tag(lang.code)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }

                HairlineDivider()

                settingRow("Third Language (Optional)") {
                    Picker(
                        "",
                        selection: Binding(
                            get: { state.config.thirdTranslationLanguage ?? "" },
                            set: {
                                state.config.thirdTranslationLanguage = $0.isEmpty ? nil : $0
                                state.saveConfig()
                            }
                        )
                    ) {
                        Text("None").tag("")
                        ForEach(state.languages) { lang in
                            Text(lang.name).tag(lang.code)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }
            }
        }
    }

    // MARK: - Calendars Tab

    private var calendarsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            LiquidSectionCard {
                VStack(spacing: 12) {
                    settingRow("Show Calendar Agenda") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { state.config.calendarEnabled },
                                set: {
                                    state.config.calendarEnabled = $0
                                    state.saveConfig()
                                    state.updatePanelSize()
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    HairlineDivider()

                    settingRow("Show All-Day Events") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { state.config.showAllDayEvents },
                                set: {
                                    state.config.showAllDayEvents = $0
                                    state.saveConfig()
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }

                    HairlineDivider()

                    settingRow("Show Upcoming Event in Menu Bar") {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { state.config.showUpcomingEvent },
                                set: {
                                    state.config.showUpcomingEvent = $0
                                    state.saveConfig()
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
            }

            LiquidSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Visible Calendars")
                            .font(BeamDesign.sectionHeaderFont)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Refresh") {
                            state.refreshCalendar()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if state.calendarAuthStatus != "authorized" {
                        Button("Grant Calendar Access") {
                            CalendarService.shared.requestAccess { _ in
                                state.refreshCalendar()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    } else if state.calendars.isEmpty {
                        Text("No calendars found.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(state.calendars) { cal in
                            let selectedIds = state.runtimeState.calendar?.selectedCalendarIds ?? []
                            let isEnabled = selectedIds.contains(cal.id)
                            Toggle(
                                cal.title,
                                isOn: Binding(
                                    get: { isEnabled },
                                    set: { _ in state.toggleCalendarSelection(cal.id) }
                                )
                            )
                            .font(.system(size: 14))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Scripts Tab

    private var scriptsTab: some View {
        let scriptsPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/beam/scripts")
            .path

        return VStack(alignment: .leading, spacing: 14) {
            LiquidSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("User Scripts")
                        .font(BeamDesign.sectionHeaderFont)
                    Text("Place executable `.sh` or `.applescript` files in `~/.config/beam/scripts`. Add `# name: My Script` and `# icon: ⚡️` on top lines.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button {
                            try? FileManager.default.createDirectory(atPath: scriptsPath, withIntermediateDirectories: true)
                            SystemActionsService.shared.openFile(scriptsPath)
                        } label: {
                            Label("Open Scripts Folder", systemImage: "folder")
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            loadedScripts = ScriptsService.shared.loadScripts()
                            state.syncCatalogToRust()
                            state.showToast("Reloaded \(loadedScripts.count) script(s)")
                        } label: {
                            Label("Reload Scripts", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            LiquidSectionCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Detected Scripts (\(loadedScripts.count))")
                        .font(BeamDesign.sectionHeaderFont)
                        .foregroundStyle(.secondary)

                    if loadedScripts.isEmpty {
                        Text("No scripts found in `~/.config/beam/scripts`.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(loadedScripts, id: \.id) { script in
                            HStack(spacing: 10) {
                                CatalogIconView(item: script, size: 22)
                                Text(script.name)
                                    .font(.system(size: 14, weight: .medium))
                                Spacer()
                                Text(script.url ?? "")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
        }
    }

    // MARK: - About Tab

    private var aboutTab: some View {
        let configDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/beam")
            .path

        return VStack(alignment: .leading, spacing: 14) {
            LiquidSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable()
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Beam")
                                .font(.system(size: 19, weight: .semibold))
                            Text("Native Rust Core + SwiftUI Liquid Glass Launcher")
                                .font(.system(size: 13.5))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HairlineDivider()

                    HStack(spacing: 10) {
                        Button("Open Config Folder") {
                            SystemActionsService.shared.openFile(configDir)
                        }
                        .buttonStyle(.bordered)

                        Button("Reload config.json") {
                            state.reloadConfigFromDisk()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func settingRow<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.primary)
            Spacer()
            control()
        }
    }

    private func permissionRow(title: String, granted: Bool, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(granted ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.system(size: 14))
            }
            Spacer()
            if granted {
                Text("Granted")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private func folderDisplayName(_ path: String) -> String {
        if path.isEmpty { return "folder" }
        return (path as NSString).lastPathComponent
    }

    private func pickFolder() {
        SpotlightPanelManager.shared.suppressAutoHide = true
        defer {
            SpotlightPanelManager.shared.suppressAutoHide = false
            SpotlightPanelManager.shared.showWindow()
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Add to File Search"

        if panel.runModal() == .OK, let url = panel.url {
            state.addSearchFolder(url.path)
        }
    }
}

// MARK: - Native Shortcut Recorder Modal

private struct ShortcutRecorderOverlay: View {
    let itemName: String
    let currentShortcut: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var captured: String = ""
    @State private var monitor: Any? = nil

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(spacing: 16) {
                Text("Shortcut for \(itemName)")
                    .font(.system(size: 16, weight: .semibold))

                Text("Press your desired modifier + key combination")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)

                Text(captured.isEmpty ? (currentShortcut.isEmpty ? "Listening…" : currentShortcut) : captured)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .frame(width: 240, height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5)
                    )

                HStack(spacing: 10) {
                    Button("Clear") {
                        onSave("")
                    }
                    .buttonStyle(.bordered)

                    Button("Cancel", action: onCancel)
                        .buttonStyle(.bordered)

                    Button("Save") {
                        onSave(captured.isEmpty ? currentShortcut : captured)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(22)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.regularMaterial)
                    .shadow(color: Color.black.opacity(0.3), radius: 18, y: 8)
            )
        }
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 { // Escape
                    onCancel()
                    return nil
                }
                if let combo = formatShortcut(event: event) {
                    captured = combo
                }
                return nil
            }
        }
        .onDisappear {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }
    }

    private func formatShortcut(event: NSEvent) -> String? {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard !flags.isEmpty else { return nil }

        guard let keyToken = token(for: event.keyCode, characters: event.charactersIgnoringModifiers) else {
            return nil
        }

        var parts: [String] = []
        if flags.contains(.command) { parts.append("⌘") }
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        parts.append(keyToken)
        return parts.joined(separator: "+")
    }

    private func token(for keyCode: UInt16, characters: String?) -> String? {
        switch Int(keyCode) {
        case kVK_Space: return "space"
        case kVK_Return: return "return"
        case kVK_UpArrow: return "up"
        case kVK_DownArrow: return "down"
        case kVK_LeftArrow: return "left"
        case kVK_RightArrow: return "right"
        default:
            guard let ch = characters?.lowercased(), ch.count == 1 else { return nil }
            let valid = "abcdefghijklmnopqrstuvwxyz0123456789,./"
            return valid.contains(ch) ? ch : nil
        }
    }
}
