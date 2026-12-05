import SwiftUI

struct EmojiPickerView: View {
    @ObservedObject var state: AppState

    private var selectedEmoji: EmojiEntry? {
        let rows = state.displayedEmojiRows
        let r = state.selectedIndex / 7
        let c = state.selectedIndex % 7
        guard r >= 0 && r < rows.count && c >= 0 && c < rows[r].count else { return nil }
        return rows[r][c]
    }

    var body: some View {
        let rows = state.displayedEmojiRows
        let hasFavoritesRow = state.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !state.emojiFavorites.isEmpty

        VStack(spacing: 0) {
            header
            HairlineDivider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                            if hasFavoritesRow && rIdx == 0 {
                                Text("Frequently Used")
                                    .font(BeamDesign.sectionHeaderFont)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                            } else if (hasFavoritesRow && rIdx == 1) || (!hasFavoritesRow && rIdx == 0) {
                                Text("Emojis")
                                    .font(BeamDesign.sectionHeaderFont)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.top, hasFavoritesRow ? 4 : 0)
                            }

                            HStack(spacing: 8) {
                                ForEach(0..<7, id: \.self) { cIdx in
                                    let flatIdx = rIdx * 7 + cIdx
                                    if let entry = row[cIdx] {
                                        let isSelected = flatIdx == state.selectedIndex
                                        Button {
                                            state.selectedIndex = flatIdx
                                            state.insertEmoji(at: flatIdx)
                                        } label: {
                                            Text(entry.emoji)
                                                .font(.system(size: 32))
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 54)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                        .fill(isSelected ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.045))
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                        .strokeBorder(
                                                            isSelected ? Color.accentColor : Color.clear,
                                                            lineWidth: 1.5
                                                        )
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .help(entry.description)
                                    } else {
                                        Color.clear
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 54)
                                    }
                                }
                            }
                            .id(rIdx)
                        }
                    }
                    .padding(14)
                }
                .onChange(of: state.selectedIndex) { _, newIdx in
                    let r = newIdx / 7
                    withAnimation(.easeOut(duration: 0.08)) {
                        proxy.scrollTo(r, anchor: .center)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                placeholder: "Search Emojis",
                focusToken: state.focusRequestToken,
                font: BeamDesign.secondaryInputNSFont
            )
            .frame(height: 28)

            Picker(
                "",
                selection: Binding(
                    get: { state.config.emojiSkinTone },
                    set: {
                        state.config.emojiSkinTone = $0
                        state.saveConfig()
                        state.refreshEmojis()
                    }
                )
            ) {
                Text("👍").tag("default")
                Text("👍🏻").tag("light")
                Text("👍🏼").tag("mediumLight")
                Text("👍🏽").tag("medium")
                Text("👍🏾").tag("mediumDark")
                Text("👍🏿").tag("dark")
            }
            .labelsHidden()
            .frame(width: 68)
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
    }

    private var footer: some View {
        HStack {
            if let emoji = selectedEmoji {
                Text("\(emoji.emoji)  \(emoji.description.capitalized)")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
            } else {
                Text("Arrow keys to browse")
                    .font(BeamDesign.footerFont)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("Insert")
                .font(.system(size: 13.5, weight: .semibold))
            KeycapView(label: "⏎", accent: true)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }
}
