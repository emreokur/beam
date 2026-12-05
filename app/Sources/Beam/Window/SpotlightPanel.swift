import Cocoa
import QuartzCore
import SwiftUI

enum PreferredScreen {
    case frontmost
    case withMouse
}

final class SpotlightPanel: NSPanel, NSWindowDelegate {
    static let shadowInset: CGFloat = 28

    private let rootContainer: NSView = {
        let view = NSView(frame: .zero)
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }()

    private let contentContainer: NSView = {
        let view = NSView(frame: .zero)
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.cornerRadius = 31
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }()

    private var glassViewStorage: AnyObject?
    private var fallbackEffectView: NSVisualEffectView?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.level = .floating
        self.collectionBehavior.insert(.fullScreenAuxiliary)
        self.collectionBehavior.insert(.canJoinAllSpaces)
        self.isMovableByWindowBackground = true
        self.isReleasedWhenClosed = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.delegate = self

        rootContainer.frame = NSRect(origin: .zero, size: contentRect.size)
        self.contentView = rootContainer

        let inset = Self.shadowInset

        if #available(macOS 26.0, *) {
            // Let NSGlassEffectView draw its own native rounded Liquid Glass elevation & specular rim
            // inside the transparent margin rather than a rectangular WindowServer window shadow.
            self.hasShadow = false

            let glassView = NSGlassEffectView(frame: .zero)
            glassView.translatesAutoresizingMaskIntoConstraints = false
            glassView.style = .regular
            glassView.cornerRadius = 31
            glassView.contentView = contentContainer
            rootContainer.addSubview(glassView)
            NSLayoutConstraint.activate([
                glassView.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor, constant: inset),
                glassView.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor, constant: -inset),
                glassView.topAnchor.constraint(equalTo: rootContainer.topAnchor, constant: inset),
                glassView.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor, constant: -inset),
            ])
            self.glassViewStorage = glassView
        } else {
            self.hasShadow = true

            let effectView = NSVisualEffectView(frame: .zero)
            effectView.translatesAutoresizingMaskIntoConstraints = false
            effectView.material = .hudWindow
            effectView.blendingMode = .behindWindow
            effectView.state = .active
            effectView.wantsLayer = true
            effectView.layer?.cornerRadius = 31
            effectView.layer?.cornerCurve = .continuous
            effectView.layer?.masksToBounds = true
            rootContainer.addSubview(effectView)
            NSLayoutConstraint.activate([
                effectView.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor, constant: inset),
                effectView.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor, constant: -inset),
                effectView.topAnchor.constraint(equalTo: rootContainer.topAnchor, constant: inset),
                effectView.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor, constant: -inset),
            ])

            contentContainer.translatesAutoresizingMaskIntoConstraints = false
            effectView.addSubview(contentContainer)
            NSLayoutConstraint.activate([
                contentContainer.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
                contentContainer.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
                contentContainer.topAnchor.constraint(equalTo: effectView.topAnchor),
                contentContainer.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
            ])
            self.fallbackEffectView = effectView
        }
    }

    func setHostedView(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.subviews.forEach { $0.removeFromSuperview() }
        contentContainer.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])
    }

    func updateFrameAndRadius(_ frame: NSRect, cornerRadius: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        self.setFrame(frame, display: true)

        contentContainer.layer?.cornerRadius = cornerRadius
        contentContainer.layer?.cornerCurve = .continuous
        contentContainer.layer?.masksToBounds = true

        if #available(macOS 26.0, *), let glassView = glassViewStorage as? NSGlassEffectView {
            glassView.cornerRadius = cornerRadius
        } else {
            fallbackEffectView?.layer?.cornerRadius = cornerRadius
            fallbackEffectView?.layer?.cornerCurve = .continuous
            fallbackEffectView?.layer?.masksToBounds = true
            self.invalidateShadow()
        }

        self.contentView?.layoutSubtreeIfNeeded()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async {
            guard !SpotlightPanelManager.shared.suppressAutoHide, NSApp.modalWindow == nil else { return }
            SpotlightPanelManager.shared.hideWindow()
        }
    }
}

final class SpotlightPanelManager {
    static let shared = SpotlightPanelManager()

    private let inset = SpotlightPanel.shadowInset
    private let panel = SpotlightPanel(
        contentRect: NSRect(
            x: 0,
            y: 0,
            width: 720 + SpotlightPanel.shadowInset * 2,
            height: 62 + SpotlightPanel.shadowInset * 2
        )
    )
    private let screenDetector = ScreenDetector()
    private var preferredScreen: PreferredScreen = .frontmost
    private var currentSize = NSSize(width: 720, height: 62)
    private var currentCornerRadius: CGFloat = 31

    var suppressAutoHide = false
    var isVisible: Bool { panel.isVisible }

    private init() {}

    @MainActor
    func setRootView<Content: View>(_ rootView: Content) {
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.setHostedView(hosting)
    }

    func setPreferredScreen(_ screen: PreferredScreen) {
        self.preferredScreen = screen
    }

    @MainActor
    func showWindow() {
        guard let screen = getPreferredScreen() else { return }
        let cardX = floor(screen.visibleFrame.midX - currentSize.width / 2)
        let cardTopY = screen.visibleFrame.midY + screen.visibleFrame.height * 0.25
        let cardY = floor(cardTopY - currentSize.height)
        let frame = panelFrame(forCardOrigin: NSPoint(x: cardX, y: cardY), cardSize: currentSize)

        panel.updateFrameAndRadius(frame, cornerRadius: currentCornerRadius)
        panel.setIsVisible(true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: false)
        AppState.shared.onPanelShown()
    }

    @MainActor
    func hideWindow() {
        guard panel.isVisible else { return }
        panel.setIsVisible(false)
        AppState.shared.onPanelHidden()
    }

    @MainActor
    func toggle() {
        if panel.isVisible {
            hideWindow()
        } else {
            showWindow()
        }
    }

    func setSize(_ size: NSSize, cornerRadius: CGFloat) {
        currentSize = size
        currentCornerRadius = cornerRadius
        guard let screen = (panel.isVisible ? panel.screen : nil) ?? getPreferredScreen() else { return }

        let cardX = panel.isVisible
            ? floor(panel.frame.midX - size.width / 2)
            : floor(screen.visibleFrame.midX - size.width / 2)
        let cardTopY = panel.isVisible
            ? (panel.frame.maxY - inset)
            : (screen.visibleFrame.midY + screen.visibleFrame.height * 0.25)
        let cardY = floor(cardTopY - size.height)
        let frame = panelFrame(forCardOrigin: NSPoint(x: cardX, y: cardY), cardSize: size)

        panel.updateFrameAndRadius(frame, cornerRadius: cornerRadius)
    }

    private func panelFrame(forCardOrigin origin: NSPoint, cardSize: NSSize) -> NSRect {
        NSRect(
            x: origin.x - inset,
            y: origin.y - inset,
            width: cardSize.width + inset * 2,
            height: cardSize.height + inset * 2
        )
    }

    private func getPreferredScreen() -> NSScreen? {
        if preferredScreen == .withMouse {
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        }
        if panel.isVisible && panel.isKeyWindow {
            return panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        }
        return screenDetector.detectScreens(containing: AccessibilityElement.frontmostWindowRect())?.currentScreen
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }
}
