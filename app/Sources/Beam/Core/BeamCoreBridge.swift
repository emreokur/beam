import CBeamCore
import Foundation

// MARK: - Codable Models matching Rust core & ~/.config/beam JSON schema

struct CustomItem: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var name: String
    var icon: String?
    var color: String?
    var text: String?
    var isApplescript: Bool?
    var type: String?

    init(
        id: String = UUID().uuidString,
        name: String,
        icon: String? = "🔗",
        color: String? = "#007AFF",
        text: String? = "",
        isApplescript: Bool? = false,
        type: String? = "CUSTOM"
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
        self.text = text
        self.isApplescript = isApplescript
        self.type = type
    }
}

struct CachedApp: Codable, Equatable {
    var name: String
    var localizedName: String
    var url: String
    var isRunning: Bool
}

struct CalendarPersistedState: Codable, Equatable {
    var selectedCalendarIds: [String] = []
    var hasInitializedSelection: Bool = false
}

struct ClipboardPersistedState: Codable, Equatable {
    var saveHistory: Bool = false
}

struct EmojiPersistedState: Codable, Equatable {
    var frequentlyUsedEmojis: [String: Int] = [:]
}

struct BeamConfig: Codable, Equatable {
    var firstTranslationLanguage: String = "en"
    var secondTranslationLanguage: String = "de"
    var thirdTranslationLanguage: String? = nil
    var globalShortcut: String = "option"
    var showWindowOn: String = "screenWithFrontmost"
    var calendarEnabled: Bool = true
    var showAllDayEvents: Bool = true
    var launchAtLogin: Bool = true
    var mediaKeyForwardingEnabled: Bool = true
    var showUpcomingEvent: Bool = true
    var scratchPadColor: String = "SYSTEM"
    var searchFolders: [String] = []
    var searchEngine: String = "google"
    var emojiSkinTone: String = "default"
    var customSearchUrl: String = "https://google.com/search?q=%s"
    var shortcuts: [String: String] = [:]
    var showInAppBrowserBookMarks: Bool = true
    var hasDismissedGettingStarted: Bool = false
    var hyperKeyEnabled: Bool = false
    var customItems: [CustomItem] = []
    var disabledItemIds: [String] = []
}

struct BeamRuntimeState: Codable, Equatable {
    var frequencies: [String: Int] = [:]
    var selectionTimestamps: [String: Int64] = [:]
    var history: [String] = []
    var note: String = ""
    var onboardingStep: String = "v1_start"
    var apps: [CachedApp] = []
    var calendar: CalendarPersistedState? = nil
    var clipboard: ClipboardPersistedState? = nil
    var emoji: EmojiPersistedState? = nil
}

struct FullPersistedState: Codable {
    var config: BeamConfig
    var state: BeamRuntimeState
}

struct CatalogItem: Codable, Identifiable, Equatable {
    var id: String
    var type: String
    var name: String
    var localizedName: String?
    var alias: String?
    var subName: String?
    var icon: String?
    var iconName: String?
    var color: String?
    var url: String?
    var text: String?
    var preventClose: Bool?
    var isApplescript: Bool?
    var isRunning: Bool?
    var isFolder: Bool?
    var bookmarkFolder: String?
    var faviconFallback: String?
    var displayPath: String?
    var score: Double = 0
    var matchTier: UInt8 = 0

    var displayName: String {
        if type == "APPLICATION", let loc = localizedName?.trimmingCharacters(in: .whitespacesAndNewlines), !loc.isEmpty {
            return loc
        }
        return name
    }

    var typeBadge: String? {
        if let subName, !subName.isEmpty { return subName }
        switch type {
        case "APPLICATION": return "Application"
        case "BOOKMARK":
            if let folder = bookmarkFolder, !folder.isEmpty {
                return folder.count > 18 ? String(folder.prefix(17)) + "…" : folder
            }
            return "Bookmark"
        case "USER_SCRIPT": return "Script"
        case "CUSTOM": return "Custom"
        case "PREFERENCE_PANE": return "System Settings"
        default: return nil
        }
    }
}

struct IndexingProgress: Codable, Equatable {
    var isIndexing: Bool = false
    var currentFolder: String = ""
    var completedFolders: Int = 0
    var totalFolders: Int = 0
    var indexedFiles: Int = 0
    var progress: Double = 0
}

enum TemporaryResult: Equatable {
    struct ComparisonSide: Codable, Equatable {
        var label: String
        var value: String
    }

    case text(value: String, secondary: String?)
    case comparison(left: ComparisonSide, right: ComparisonSide, footer: String?)

    var clipboardText: String {
        switch self {
        case .text(let value, _):
            return value
        case .comparison(let left, let right, let footer):
            let extra = footer.map { " | \($0)" } ?? ""
            return "\(left.value) \(left.label) = \(right.value) \(right.label)\(extra)"
        }
    }
}

private struct RawTemporaryResult: Codable {
    var kind: String
    var value: String?
    var secondary: String?
    var left: TemporaryResult.ComparisonSide?
    var right: TemporaryResult.ComparisonSide?
    var footer: String?
}

struct ParsedBookmark: Codable {
    var id: String
    var title: String
    var url: String
    var browser: String
    var bookmarkFolder: String?
}

struct ClipboardEntry: Codable, Identifiable, Equatable {
    var id: Int64
    var text: String
    var url: String?
    var bundle: String?
    var datetime: Int64
}

struct EmojiEntry: Codable, Identifiable, Equatable {
    var id: String { "\(baseEmoji)_\(emoji)" }
    var emoji: String
    var baseEmoji: String
    var description: String
    var category: String
}

struct EmojiSearchResponse: Codable {
    var favorites: [EmojiEntry]
    var emojis: [EmojiEntry]
}

struct LanguageEntry: Codable, Identifiable, Equatable {
    var id: String { code }
    var code: String
    var name: String
}

struct ProcessEntry: Codable, Identifiable, Equatable {
    var id: Int
    var pid: Int
    var cpu: Double
    var mem: Int64
    var type: String
    var path: String
    var processName: String
}

// MARK: - Rust FFI Bridge

enum BeamCoreBridge {
    private static let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        return enc
    }()

    private static let decoder = JSONDecoder()

    private static func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String {
        guard let ptr else { return "" }
        defer { beam_core_free_string(ptr) }
        return String(cString: ptr)
    }

    private static func encodeJSON<T: Encodable>(_ value: T) -> String {
        guard let data = try? encoder.encode(value),
              let str = String(data: data, encoding: .utf8)
        else { return "{}" }
        return str
    }

    @discardableResult
    static func initialize(username: String, homeDir: String, dbPath: String) -> Bool {
        username.withCString { u in
            homeDir.withCString { h in
                dbPath.withCString { d in
                    beam_core_init(u, h, d)
                }
            }
        }
    }

    static func loadFullState() -> FullPersistedState {
        let json = takeString(beam_core_load_full_state())
        if let data = json.data(using: .utf8),
           let decoded = try? decoder.decode(FullPersistedState.self, from: data)
        {
            return decoded
        }
        return FullPersistedState(config: BeamConfig(), state: BeamRuntimeState())
    }

    @discardableResult
    static func saveConfig(_ config: BeamConfig) -> Bool {
        let json = encodeJSON(config)
        return json.withCString { beam_core_save_config($0) }
    }

    @discardableResult
    static func saveState(_ state: BeamRuntimeState) -> Bool {
        let json = encodeJSON(state)
        return json.withCString { beam_core_save_state($0) }
    }

    @discardableResult
    static func setCatalog(_ items: [CatalogItem]) -> Bool {
        let json = encodeJSON(items)
        return json.withCString { beam_core_set_catalog($0) }
    }

    static func searchUnified(
        query: String,
        filter: String,
        disabledIds: [String],
        frequencies: [String: Int],
        timestamps: [String: Int64],
        limit: Int = 80
    ) -> [CatalogItem] {
        let disabledJSON = encodeJSON(disabledIds)
        let freqJSON = encodeJSON(frequencies)
        let tsJSON = encodeJSON(timestamps)

        let raw = query.withCString { q in
            filter.withCString { f in
                disabledJSON.withCString { d in
                    freqJSON.withCString { fr in
                        tsJSON.withCString { ts in
                            takeString(beam_core_search_unified(q, f, d, fr, ts, Int32(limit)))
                        }
                    }
                }
            }
        }

        guard let data = raw.data(using: .utf8),
              let items = try? decoder.decode([CatalogItem].self, from: data)
        else { return [] }
        return items
    }

    static func recentFiles(limit: Int = 50) -> [CatalogItem] {
        let raw = takeString(beam_core_recent_files(Int32(limit)))
        guard let data = raw.data(using: .utf8),
              let items = try? decoder.decode([CatalogItem].self, from: data)
        else { return [] }
        return items
    }

    static func indexPaths(_ paths: [String]) {
        let json = encodeJSON(paths)
        json.withCString { beam_core_index_paths($0) }
    }

    static func getIndexingProgress() -> IndexingProgress {
        let raw = takeString(beam_core_get_indexing_progress())
        guard let data = raw.data(using: .utf8),
              let progress = try? decoder.decode(IndexingProgress.self, from: data)
        else { return IndexingProgress() }
        return progress
    }

    static func removeIndexedPath(_ path: String) {
        path.withCString { beam_core_remove_indexed_path($0) }
    }

    static func clearIndex() {
        beam_core_clear_index()
    }

    static func upsertFile(path: String, name: String, isFolder: Bool, parentPath: String) {
        path.withCString { p in
            name.withCString { n in
                parentPath.withCString { par in
                    beam_core_upsert_file(p, n, isFolder, par)
                }
            }
        }
    }

    static func removeFile(path: String) {
        path.withCString { beam_core_remove_file($0) }
    }

    static func hasIndexedContent() -> Bool {
        beam_core_has_indexed_content()
    }

    static func evaluateQuery(_ query: String) -> TemporaryResult? {
        let raw = query.withCString { takeString(beam_core_evaluate_query($0)) }
        guard raw != "null",
              let data = raw.data(using: .utf8),
              let decoded = try? decoder.decode(RawTemporaryResult.self, from: data)
        else { return nil }

        if decoded.kind == "text", let val = decoded.value {
            return .text(value: val, secondary: decoded.secondary)
        }
        if decoded.kind == "comparison", let left = decoded.left, let right = decoded.right {
            return .comparison(left: left, right: right, footer: decoded.footer)
        }
        return nil
    }

    static func parseChromiumBookmarks(homeDir: String) -> [ParsedBookmark] {
        let raw = homeDir.withCString { takeString(beam_core_parse_chromium_bookmarks($0)) }
        guard let data = raw.data(using: .utf8),
              let list = try? decoder.decode([ParsedBookmark].self, from: data)
        else { return [] }
        return list
    }

    static func searchClipboard(items: [ClipboardEntry], query: String) -> [ClipboardEntry] {
        let json = encodeJSON(items)
        let raw = json.withCString { j in
            query.withCString { q in
                takeString(beam_core_search_clipboard(j, q))
            }
        }
        guard let data = raw.data(using: .utf8),
              let list = try? decoder.decode([ClipboardEntry].self, from: data)
        else { return items }
        return list
    }

    static func searchEmojis(
        query: String,
        skinTone: String,
        macOSVersion: String,
        favorites: [String: Int]
    ) -> EmojiSearchResponse {
        let favJSON = encodeJSON(favorites)
        let raw = query.withCString { q in
            skinTone.withCString { st in
                macOSVersion.withCString { ver in
                    favJSON.withCString { fj in
                        takeString(beam_core_search_emojis(q, st, ver, fj))
                    }
                }
            }
        }
        guard let data = raw.data(using: .utf8),
              let resp = try? decoder.decode(EmojiSearchResponse.self, from: data)
        else { return EmojiSearchResponse(favorites: [], emojis: []) }
        return resp
    }

    static func getLanguages() -> [LanguageEntry] {
        let raw = takeString(beam_core_get_languages())
        guard let data = raw.data(using: .utf8),
              let map = try? decoder.decode([String: LanguageEntry].self, from: data)
        else { return [] }
        return map.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func parseProcesses(psOutput: String, query: String) -> [ProcessEntry] {
        let raw = psOutput.withCString { ps in
            query.withCString { q in
                takeString(beam_core_parse_processes(ps, q))
            }
        }
        guard let data = raw.data(using: .utf8),
              let list = try? decoder.decode([ProcessEntry].self, from: data)
        else { return [] }
        return list
    }

    static func generateUUID() -> String { takeString(beam_core_generate_uuid()) }
    static func generateNanoID() -> String { takeString(beam_core_generate_nanoid()) }
    static func generateLorem() -> String { takeString(beam_core_generate_lorem()) }
    static func formatJSON(_ input: String) -> String {
        input.withCString { takeString(beam_core_format_json($0)) }
    }
}
