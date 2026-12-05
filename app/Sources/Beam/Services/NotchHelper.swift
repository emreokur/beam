import AVFoundation
import Cocoa
import UniformTypeIdentifiers

final class NotchHelper {
    static let shared = NotchHelper()
    private var currentImageName = ""

    private var myAppPath: URL? {
        let appName = (Bundle.main.infoDictionary?["CFBundleName"] as? String) ?? "Beam"
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(appName)
    }

    func hideNotch() {
        let workspace = NSWorkspace.shared
        let appName = (Bundle.main.infoDictionary?["CFBundleName"] as? String) ?? "Beam"
        for screen in NSScreen.screens {
            guard let path = workspace.desktopImageURL(for: screen) else { continue }

            if let myAppPath, path.path.contains("/\(appName)/processed/") {
                currentImageName = path.lastPathComponent
                let orig = myAppPath.appendingPathComponent("original").appendingPathComponent(currentImageName)
                try? workspace.setDesktopImageURL(orig, for: screen, options: [:])
                continue
            }

            if let myAppPath, path.path.contains("/\(appName)/original/") {
                currentImageName = path.lastPathComponent
                let processed = myAppPath.appendingPathComponent("processed").appendingPathComponent(currentImageName)
                if FileManager.default.fileExists(atPath: processed.path) {
                    try? workspace.setDesktopImageURL(processed, for: screen, options: [:])
                    continue
                }
            }

            guard let currentWallpaper = NSImage(contentsOf: path) else { continue }
            guard let cgImg = addBlackBar(on: currentWallpaper, screen: screen) else { continue }
            let imageName = UUID().uuidString
            guard let destProcessed = saveDestination(isProcessed: true, imageName: imageName, ext: "jpg"),
                  let destOriginal = saveDestination(isProcessed: false, imageName: imageName, ext: "jpg")
            else { continue }

            saveCGImage(cgImg, to: destProcessed)
            if let tiff = currentWallpaper.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let jpg = rep.representation(using: .jpeg, properties: [:])
            {
                try? jpg.write(to: destOriginal)
            }
            try? workspace.setDesktopImageURL(destProcessed, for: screen, options: [:])
        }
    }

    private func addBlackBar(on image: NSImage, screen: NSScreen) -> CGImage? {
        let visSize = NSSize(
            width: screen.visibleFrame.size.width * screen.backingScaleFactor,
            height: screen.visibleFrame.size.height * screen.backingScaleFactor
        )
        let fullSize = NSSize(
            width: screen.frame.size.width * screen.backingScaleFactor,
            height: screen.frame.size.height * screen.backingScaleFactor
        )
        let barHeight = fullSize.height - visSize.height
        var rect = CGRect(origin: .zero, size: visSize)
        guard let rawCG = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let x = floor(CGFloat(rawCG.width) / 2 - visSize.width / 2)
        let y = floor(CGFloat(rawCG.height) / 2 - visSize.height / 2)
        let cropped = rawCG.cropping(to: CGRect(x: max(0, x), y: max(0, y), width: min(CGFloat(rawCG.width), visSize.width), height: min(CGFloat(rawCG.height), visSize.height))) ?? rawCG

        guard let ctx = CGContext(
            data: nil,
            width: Int(fullSize.width),
            height: Int(fullSize.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        ctx.draw(cropped, in: CGRect(origin: .zero, size: visSize))
        ctx.setFillColor(.black)
        ctx.fill(CGRect(x: 0, y: fullSize.height - barHeight, width: fullSize.width, height: barHeight))
        return ctx.makeImage()
    }

    private func saveDestination(isProcessed: Bool, imageName: String, ext: String) -> URL? {
        guard let dir = myAppPath?.appendingPathComponent(isProcessed ? "processed" : "original") else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(imageName).\(ext)")
    }

    private func saveCGImage(_ image: CGImage, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}
