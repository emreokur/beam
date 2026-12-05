import CoreServices
import Foundation

final class ScriptsService {
    static let shared = ScriptsService()

    private var eventStream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "com.emreokur.beam.scripts.fsevents", qos: .utility)
    var onScriptsChanged: (([CatalogItem]) -> Void)?

    private var scriptsDir: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/beam/scripts")
            .path
    }

    private init() {}

    func startWatching() {
        stopWatching()
        try? FileManager.default.createDirectory(atPath: scriptsDir, withIntermediateDirectories: true)

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            { _, info, _, _, _, _ in
                guard let info else { return }
                let svc = Unmanaged<ScriptsService>.fromOpaque(info).takeUnretainedValue()
                let items = svc.loadScripts()
                DispatchQueue.main.async {
                    svc.onScriptsChanged?(items)
                }
            },
            &context,
            [scriptsDir] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        ) else { return }

        eventStream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stopWatching() {
        guard let stream = eventStream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        eventStream = nil
    }

    func loadScripts() -> [CatalogItem] {
        try? FileManager.default.createDirectory(atPath: scriptsDir, withIntermediateDirectories: true)
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: scriptsDir) else { return [] }
        var items: [CatalogItem] = []

        for file in files.sorted() {
            guard file.hasSuffix(".sh") || file.hasSuffix(".applescript") else { continue }
            let fullPath = (scriptsDir as NSString).appendingPathComponent(file)
            guard let content = try? String(contentsOfFile: fullPath, encoding: .utf8) else { continue }

            var name = (file as NSString).deletingPathExtension
            var icon = "💻"
            for line in content.components(separatedBy: .newlines).prefix(15) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if let range = trimmed.range(of: #"^#\s*name:\s*(.+)$"#, options: [.regularExpression, .caseInsensitive]) {
                    let match = String(trimmed[range])
                    if let colon = match.firstIndex(of: ":") {
                        name = String(match[match.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    }
                } else if let range = trimmed.range(of: #"^#\s*icon:\s*(.+)$"#, options: [.regularExpression, .caseInsensitive]) {
                    let match = String(trimmed[range])
                    if let colon = match.firstIndex(of: ":") {
                        icon = String(match[match.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    }
                }
            }

            items.append(CatalogItem(
                id: "script-\(file)",
                type: "USER_SCRIPT",
                name: name,
                icon: icon,
                url: fullPath,
                text: content,
                isApplescript: file.hasSuffix(".applescript")
            ))
        }
        return items
    }
}
