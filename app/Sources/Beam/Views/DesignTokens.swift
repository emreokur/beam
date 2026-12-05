import AppKit
import SwiftUI

// MARK: - Typography & Continuous Shapes

enum BeamDesign {
    static let searchInputFont = Font.system(size: 22, weight: .regular)
    static let searchInputNSFont = NSFont.systemFont(ofSize: 22, weight: .regular)
    static let secondaryInputNSFont = NSFont.systemFont(ofSize: 19, weight: .regular)

    static let rowTitleFont = Font.system(size: 15, weight: .medium)
    static let rowSubtitleFont = Font.system(size: 13, weight: .regular)
    static let sectionHeaderFont = Font.system(size: 13.5, weight: .semibold)
    static let keycapFont = Font.system(size: 12, weight: .medium)
    static let footerFont = Font.system(size: 13, weight: .medium)
    static let pillFont = Font.system(size: 12.5, weight: .medium)
    static let cardTitleFont = Font.system(size: 16, weight: .semibold)
    static let bodyFont = Font.system(size: 14, weight: .regular)

    static let rowCornerRadius: CGFloat = 15
    static let cardCornerRadius: CGFloat = 16
    static let keycapCornerRadius: CGFloat = 7
    static let iconCornerRadius: CGFloat = 10
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleaned.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 142, 142, 147)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Focused Single-Line Spotlight Input

struct SpotlightSearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusToken: Int
    var font: NSFont = BeamDesign.searchInputNSFont

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SpotlightSearchField
        var lastFocusToken: Int = -1
        var isUpdatingFromSwiftUI = false

        init(_ parent: SpotlightSearchField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard !isUpdatingFromSwiftUI, let tf = obj.object as? NSTextField else { return }
            if parent.text != tf.stringValue {
                parent.text = tf.stringValue
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let tf = NSTextField(string: text)
        tf.delegate = context.coordinator
        tf.isBordered = false
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = font
        tf.textColor = .labelColor
        tf.usesSingleLineMode = true
        tf.lineBreakMode = .byTruncatingHead
        tf.maximumNumberOfLines = 1
        tf.cell?.isScrollable = true
        tf.cell?.wraps = false
        tf.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.placeholderTextColor,
            ]
        )
        return tf
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            context.coordinator.isUpdatingFromSwiftUI = true
            nsView.stringValue = text
            context.coordinator.isUpdatingFromSwiftUI = false
            if let editor = nsView.currentEditor() {
                editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
        }
        nsView.font = font
        nsView.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.placeholderTextColor,
            ]
        )

        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async {
                guard let win = nsView.window, win.isVisible else { return }
                if win.firstResponder !== nsView && win.firstResponder !== nsView.currentEditor() {
                    win.makeFirstResponder(nsView)
                }
                if let editor = nsView.currentEditor() {
                    editor.selectedRange = NSRange(location: (nsView.stringValue as NSString).length, length: 0)
                }
            }
        }
    }
}

// MARK: - macOS 26 Liquid Glass Mode Pills

struct SpotlightModePills: View {
    @ObservedObject var state: AppState

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 6) {
                pillRow
            }
        } else {
            pillRow
        }
    }

    private var pillRow: some View {
        HStack(spacing: 6) {
            modeButton(
                title: "Apps",
                symbol: "app.dashed",
                shortcut: "⌘1",
                isActive: state.widget == .search && state.searchFilter == .apps
            ) {
                state.toggleSearchFilter(.apps)
            }
            modeButton(
                title: "Files",
                symbol: "folder",
                shortcut: "⌘2",
                isActive: state.widget == .search && state.searchFilter == .files
            ) {
                state.toggleSearchFilter(.files)
            }
            modeButton(
                title: "Actions",
                symbol: "bolt.fill",
                shortcut: "⌘3",
                isActive: state.widget == .search && state.searchFilter == .actions
            ) {
                state.toggleSearchFilter(.actions)
            }
            modeButton(
                title: "Clipboard",
                symbol: "clipboard",
                shortcut: "⌘4",
                isActive: state.widget == .clipboard
            ) {
                if state.widget == .clipboard {
                    state.widget = .search
                    state.setQuerySilently("")
                    state.refreshSearch()
                } else {
                    state.showClipboardManager()
                }
            }
        }
    }

    @ViewBuilder
    private func modeButton(
        title: String,
        symbol: String,
        shortcut: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(shortcut)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.82))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("\(title) (\(shortcut))")
        .modifier(LiquidPillModifier(isActive: isActive))
    }
}

private struct LiquidPillModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(
                    isActive ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                    in: .capsule
                )
        } else {
            content
                .background(
                    Capsule()
                        .fill(isActive ? Color.accentColor : Color.primary.opacity(0.08))
                )
        }
    }
}

// MARK: - Keycaps & Badges

struct KeycapView: View {
    let label: String
    var accent: Bool = false

    var body: some View {
        Text(label)
            .font(BeamDesign.keycapFont)
            .foregroundStyle(accent ? Color.white : Color.primary.opacity(0.85))
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: BeamDesign.keycapCornerRadius, style: .continuous)
                    .fill(accent ? Color.accentColor : Color.primary.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: BeamDesign.keycapCornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(accent ? 0.25 : 0.14), lineWidth: 0.75)
            )
    }
}

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(height: 0.75)
    }
}

// MARK: - Catalog Item Icon

struct CatalogIconView: View {
    let item: CatalogItem
    var size: CGFloat = 28

    var body: some View {
        Group {
            if (item.type == "APPLICATION" || item.type == "FILE" || item.type == "PREFERENCE_PANE"),
               let url = item.url, !url.isEmpty
            {
                FileIconView(path: url, size: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else if let symbol = item.iconName, !symbol.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(symbolBackgroundColor)
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.52, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: size, height: size)
            } else if let emoji = item.icon, !emoji.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(emojiBackgroundColor)
                    Text(emoji)
                        .font(.system(size: size * 0.62))
                }
                .frame(width: size, height: size)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(Color.secondary.opacity(0.25))
                    Image(systemName: fallbackSymbol)
                        .font(.system(size: size * 0.52, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                .frame(width: size, height: size)
            }
        }
    }

    private var symbolBackgroundColor: Color {
        if let colorHex = item.color, !colorHex.isEmpty {
            return Color(hex: colorHex)
        }
        switch item.type {
        case "CONFIGURATION":
            return Color.blue.opacity(0.85)
        case "BOOKMARK":
            return Color.indigo.opacity(0.85)
        case "USER_SCRIPT":
            return Color.purple.opacity(0.85)
        case "CUSTOM":
            return Color.teal.opacity(0.85)
        case "SEARCH_WEB":
            return Color.blue
        default:
            return Color.accentColor
        }
    }

    private var emojiBackgroundColor: Color {
        if let colorHex = item.color, !colorHex.isEmpty {
            return Color(hex: colorHex).opacity(0.24)
        }
        return Color.primary.opacity(0.08)
    }

    private var fallbackSymbol: String {
        switch item.type {
        case "BOOKMARK": return "bookmark.fill"
        case "USER_SCRIPT": return "terminal.fill"
        case "CONFIGURATION": return "gearshape.fill"
        case "CUSTOM": return "bolt.fill"
        default: return "sparkles"
        }
    }
}

// MARK: - Section Card & Overlays

struct LiquidSectionCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: BeamDesign.cardCornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: BeamDesign.cardCornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
            )
    }
}

struct ToastBanner: View {
    let message: String
    let isError: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isError ? Color.orange : Color.green)
            Text(message)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(.regularMaterial)
                .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
        )
    }
}

struct ConfirmModalOverlay: View {
    let title: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(spacing: 16) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.accentColor)

                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)

                HStack(spacing: 10) {
                    Button("Cancel", action: onCancel)
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                    Button("Confirm", action: onConfirm)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
            .padding(22)
            .frame(maxWidth: 340)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.regularMaterial)
                    .shadow(color: Color.black.opacity(0.3), radius: 18, y: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.2), lineWidth: 0.75)
            )
        }
    }
}
