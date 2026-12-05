import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class IconCache {
    static let shared = IconCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 400
    }

    func icon(forFile path: String, defaultToFolder: Bool = false) -> NSImage {
        let expanded = (path as NSString).expandingTildeInPath
        let clean = expanded.hasPrefix("file://")
            ? (URL(string: expanded)?.path ?? String(expanded.dropFirst(7)))
            : expanded
        let key = "\(defaultToFolder ? "dir:" : "file:")\(clean)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let img: NSImage
        if defaultToFolder && !FileManager.default.fileExists(atPath: clean) {
            img = NSWorkspace.shared.icon(for: .folder)
        } else {
            img = NSWorkspace.shared.icon(forFile: clean)
        }
        img.size = NSSize(width: 64, height: 64)
        cache.setObject(img, forKey: key)
        return img
    }
}

struct FileIconView: View {
    let path: String
    var size: CGFloat = 28
    var defaultToFolder: Bool = false

    var body: some View {
        Image(nsImage: IconCache.shared.icon(forFile: path, defaultToFolder: defaultToFolder))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}
