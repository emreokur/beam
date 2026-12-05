import AppKit
import SwiftUI

struct ClipboardView: View {
    @ObservedObject var state: AppState

    private var selectedEntry: ClipboardEntry? {
        guard state.selectedIndex >= 0 && state.selectedIndex < state.filteredClipboardItems.count else {
            return nil
        }
        return state.filteredClipboardItems[state.selectedIndex]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            HairlineDivider()

            if state.filteredClipboardItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clipboard")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary.opacity(0.7))
                    Text(state.clipboardItems.isEmpty ? "Clipboard history is empty" : "No matching clipboard entries")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Copy text, images, or files to capture them here.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary.opacity(0.8))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    leftList
                        .frame(width: 310)
                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: 0.75)
                    rightPreview
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)
            }

            HairlineDivider()
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                state.widget = .search
                state.setQuerySilently("")
                state.refreshSearch()
                state.focusRequestToken += 1
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)

            SpotlightSearchField(
                text: $state.query,
                placeholder: "Search Clipboard History",
                focusToken: state.focusRequestToken,
                font: BeamDesign.secondaryInputNSFont
            )
            .frame(height: 28)

            SpotlightModePills(state: state)
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
    }

    private var leftList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(state.filteredClipboardItems.enumerated()), id: \.element.id) { idx, entry in
                        let isSelected = idx == state.selectedIndex
                        Button {
                            state.selectedIndex = idx
                            state.executeSelected(meta: NSEvent.modifierFlags.contains(.command))
                        } label: {
                            HStack(spacing: 10) {
                                if let bundle = entry.bundle, !bundle.isEmpty {
                                    FileIconView(path: bundle, size: 22)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                } else {
                                    Image(systemName: AppState.isImagePath(entry.url) ? "photo" : "doc.on.clipboard")
                                        .font(.system(size: 15))
                                        .foregroundStyle(isSelected ? .white : .secondary)
                                        .frame(width: 22, height: 22)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.text.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(isSelected ? .white : .primary)
                                        .lineLimit(1)

                                    Text(relativeTime(entry.datetime))
                                        .font(.system(size: 12))
                                        .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
                                }

                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 46)
                            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(isSelected ? Color.accentColor : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(idx)
                    }
                }
                .padding(8)
            }
            .onChange(of: state.selectedIndex) { _, newIdx in
                withAnimation(.easeOut(duration: 0.08)) {
                    proxy.scrollTo(newIdx, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private var rightPreview: some View {
        if let entry = selectedEntry {
            VStack(alignment: .leading, spacing: 10) {
                if let urlStr = entry.url, AppState.isImagePath(urlStr), let nsImage = loadImage(urlStr) {
                    Spacer()
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: 300)
                    Spacer()
                } else {
                    ScrollView {
                        Text(entry.text)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                }

                HStack {
                    if let urlStr = entry.url, !urlStr.isEmpty {
                        Text(urlStr)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("\(entry.text.count) characters")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(fullTimestamp(entry.datetime))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
        } else {
            Spacer()
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Toggle(
                "Save History",
                isOn: Binding(
                    get: { state.runtimeState.clipboard?.saveHistory ?? false },
                    set: { state.setSaveClipboardHistory($0) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 13, weight: .medium))

            Spacer()

            if selectedEntry != nil {
                Button {
                    state.deleteClipboardItem(at: state.selectedIndex)
                } label: {
                    HStack(spacing: 5) {
                        Text("Delete")
                            .font(BeamDesign.footerFont)
                            .foregroundStyle(.secondary)
                        KeycapView(label: "⇧⌫")
                    }
                }
                .buttonStyle(.plain)

                Button {
                    state.executeSelected(meta: true)
                } label: {
                    HStack(spacing: 5) {
                        Text("Open URL")
                            .font(BeamDesign.footerFont)
                            .foregroundStyle(.secondary)
                        KeycapView(label: "⌘⏎")
                    }
                }
                .buttonStyle(.plain)

                Button {
                    state.executeSelected()
                } label: {
                    HStack(spacing: 6) {
                        Text("Paste")
                            .font(.system(size: 13.5, weight: .semibold))
                        KeycapView(label: "⏎", accent: true)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private func loadImage(_ pathOrUrl: String) -> NSImage? {
        if pathOrUrl.hasPrefix("file://"), let u = URL(string: pathOrUrl) {
            return NSImage(contentsOf: u)
        }
        return NSImage(contentsOfFile: pathOrUrl)
    }

    private func relativeTime(_ ms: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: date, relativeTo: Date())
    }

    private func fullTimestamp(_ ms: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }
}
