import CoreServices
import Foundation

final class FileWatcherService {
    static let shared = FileWatcherService()

    private var eventStream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "com.emreokur.beam.filesearch.fsevents", qos: .utility)

    private init() {}

    func startWatching(paths: [String]) {
        stopWatching()
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            { _, info, numEvents, eventPaths, eventFlags, _ in
                guard let info else { return }
                let watcher = Unmanaged<FileWatcherService>.fromOpaque(info).takeUnretainedValue()
                let cfPaths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as NSArray
                guard let paths = cfPaths as? [String] else { return }
                let flags = Array(UnsafeBufferPointer(start: eventFlags, count: numEvents))
                watcher.handleEvents(paths: paths, flags: flags)
            },
            &context,
            existing as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes)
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

    private func handleEvents(paths: [String], flags: [FSEventStreamEventFlags]) {
        let fm = FileManager.default
        for (path, flag) in zip(paths, flags) {
            let name = (path as NSString).lastPathComponent
            if name.hasPrefix(".") { continue }

            let isRemoved = flag & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved) != 0
            let isRenamed = flag & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed) != 0

            if isRemoved || (isRenamed && !fm.fileExists(atPath: path)) {
                BeamCoreBridge.removeFile(path: path)
            } else if fm.fileExists(atPath: path) {
                var isDir: ObjCBool = false
                fm.fileExists(atPath: path, isDirectory: &isDir)
                let parent = (path as NSString).deletingLastPathComponent
                BeamCoreBridge.upsertFile(path: path, name: name, isFolder: isDir.boolValue, parentPath: parent)
            }
        }
    }
}
