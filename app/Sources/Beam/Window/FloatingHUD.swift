import Cocoa
import SwiftUI

final class FloatingHUDManager {
    static let shared = FloatingHUDManager()

    private var hudWindow: NSPanel?
    private var shellWindow: NSPanel?
    private var shellState = ShellOutputState()
    private var dismissWorkItem: DispatchWorkItem?

    private init() {}

    func showWifiQR(ssid: String, password: String, image: NSImage?) {
        dismissWorkItem?.cancel()
        let content = WifiQRHUDView(ssid: ssid, password: password, image: image) { [weak self] in
            self?.hudWindow?.orderOut(nil)
        }
        let panel = makeFloatingPanel(width: 320, height: 360, cornerRadius: 24)
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        setContent(hosting, in: panel)
        panel.center()
        panel.orderFrontRegardless()
        hudWindow = panel

        let work = DispatchWorkItem { [weak self] in
            self?.hudWindow?.orderOut(nil)
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: work)
    }

    private static let shadowInset: CGFloat = 20

    func showShellOutput(initialText: String) {
        shellState.output = initialText
        shellState.statusColor = .secondary
        if shellWindow == nil {
            let panel = makeFloatingPanel(width: 520, height: 260, cornerRadius: 20)
            let view = ShellOutputHUDView(state: shellState) { [weak self] in
                self?.shellWindow?.orderOut(nil)
            }
            let hosting = NSHostingView(rootView: view)
            hosting.sizingOptions = []
            setContent(hosting, in: panel)
            if let screen = NSScreen.main {
                let x = screen.visibleFrame.maxX - 540 - Self.shadowInset
                let y = screen.visibleFrame.minY + 24 - Self.shadowInset
                panel.setFrameOrigin(NSPoint(x: x, y: y))
            }
            shellWindow = panel
        }
        shellWindow?.orderFrontRegardless()
    }

    func appendShellOutput(_ text: String) {
        shellState.output += text
    }

    func finishShellOutput(success: Bool) {
        shellState.statusColor = success ? .green : .red
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.shellWindow?.orderOut(nil)
        }
    }

    private func makeFloatingPanel(width: CGFloat, height: CGFloat, cornerRadius: CGFloat) -> NSPanel {
        let inset = Self.shadowInset
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width + inset * 2, height: height + inset * 2),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let root = NSView(frame: NSRect(x: 0, y: 0, width: width + inset * 2, height: height + inset * 2))
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = root

        let container = NSView(frame: .zero)
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.layer?.cornerRadius = cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        container.identifier = NSUserInterfaceItemIdentifier("hudContainer")

        if #available(macOS 26.0, *) {
            panel.hasShadow = false
            let glass = NSGlassEffectView(frame: .zero)
            glass.translatesAutoresizingMaskIntoConstraints = false
            glass.cornerRadius = cornerRadius
            glass.style = .regular
            glass.contentView = container
            root.addSubview(glass)
            NSLayoutConstraint.activate([
                glass.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
                glass.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
                glass.topAnchor.constraint(equalTo: root.topAnchor, constant: inset),
                glass.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
            ])
        } else {
            panel.hasShadow = true
            let fx = NSVisualEffectView(frame: .zero)
            fx.translatesAutoresizingMaskIntoConstraints = false
            fx.material = .hudWindow
            fx.blendingMode = .behindWindow
            fx.state = .active
            fx.wantsLayer = true
            fx.layer?.cornerRadius = cornerRadius
            fx.layer?.cornerCurve = .continuous
            fx.layer?.masksToBounds = true
            root.addSubview(fx)
            NSLayoutConstraint.activate([
                fx.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
                fx.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
                fx.topAnchor.constraint(equalTo: root.topAnchor, constant: inset),
                fx.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
            ])
            container.translatesAutoresizingMaskIntoConstraints = false
            fx.addSubview(container)
            NSLayoutConstraint.activate([
                container.leadingAnchor.constraint(equalTo: fx.leadingAnchor),
                container.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
                container.topAnchor.constraint(equalTo: fx.topAnchor),
                container.bottomAnchor.constraint(equalTo: fx.bottomAnchor),
            ])
        }
        return panel
    }

    private func setContent(_ view: NSView, in panel: NSPanel) {
        guard let container = findContainer(in: panel.contentView) else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        container.subviews.forEach { $0.removeFromSuperview() }
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    private func findContainer(in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view.identifier?.rawValue == "hudContainer" { return view }
        if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView, let cv = glass.contentView {
            return cv
        }
        for sub in view.subviews {
            if let found = findContainer(in: sub) {
                return found
            }
        }
        return nil
    }
}

private final class ShellOutputState: ObservableObject {
    @Published var output: String = ""
    @Published var statusColor: Color = .secondary
}

private struct WifiQRHUDView: View {
    let ssid: String
    let password: String
    let image: NSImage?
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Wi-Fi Credentials")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: 210, height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            VStack(spacing: 4) {
                Text("SSID: \(ssid)")
                    .font(.system(size: 14, weight: .medium))
                Text("Password copied to clipboard")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ShellOutputHUDView: View {
    @ObservedObject var state: ShellOutputState
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(state.statusColor)
                    .frame(width: 9, height: 9)
                Text("Script Output")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            ScrollView {
                Text(state.output)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
