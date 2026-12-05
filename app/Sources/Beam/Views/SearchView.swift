import SwiftUI

struct SearchView: View {
    @ObservedObject var state: AppState
    @State private var hoveredIndex: Int? = nil

    var body: some View {
        VStack(spacing: 0) {
            searchHeader

            if state.isSearchExpanded {
                HairlineDivider()

                if let temp = state.temporaryResult {
                    temporaryResultCard(temp)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                }

                bodyContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                HairlineDivider()
                footerBar
            }
        }
    }

    // MARK: - Top Capsule Search Bar (62pt)

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            if state.searchFilter != .all {
                Button {
                    state.clearSearchFilter()
                } label: {
                    HStack(spacing: 5) {
                        Text(state.searchFilter.title)
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color.accentColor.opacity(0.24))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }

            SpotlightSearchField(
                text: $state.query,
                placeholder: state.searchFilter.placeholder,
                focusToken: state.focusRequestToken,
                font: BeamDesign.searchInputNSFont
            )
            .frame(height: 30)

            SpotlightModePills(state: state)
        }
        .padding(.horizontal, 16)
        .frame(height: 62)
    }

    // MARK: - Temporary Result (Calculator / Units / Timezones)

    @ViewBuilder
    private func temporaryResultCard(_ result: TemporaryResult) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result.clipboardText, forType: .string)
            state.showToast("Copied to clipboard")
        } label: {
            Group {
                switch result {
                case .text(let value, let secondary):
                    HStack(alignment: .center, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor.opacity(0.18))
                                .frame(width: 42, height: 42)
                            Image(systemName: "equal.square.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Color.accentColor)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(value)
                                .font(.system(size: 30, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if let secondary, !secondary.isEmpty {
                                Text(secondary)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()
                        KeycapView(label: "⏎ Copy")
                    }

                case .comparison(let left, let right, let footer):
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(left.label)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Text(left.value)
                                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "arrow.right")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.secondary)

                            VStack(alignment: .trailing, spacing: 2) {
                                Text(right.label)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Text(right.value)
                                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        }

                        if let footer, !footer.isEmpty {
                            Text(footer)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: BeamDesign.cardCornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: BeamDesign.cardCornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Body Content

    @ViewBuilder
    private var bodyContent: some View {
        if state.query.isEmpty && state.searchFilter == .all && !state.groupedCalendarEvents.isEmpty {
            calendarPreviewList
        } else if state.searchResults.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: state.searchFilter == .files ? "doc.text.magnifyingglass" : "magnifyingglass")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary.opacity(0.7))
                Text(state.query.isEmpty ? "Type to search…" : "No matching results")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            resultsList
        }
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(state.searchResults.enumerated()), id: \.offset) { idx, item in
                        resultRow(item: item, index: idx, isSelected: idx == state.selectedIndex)
                            .id(idx)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .onChange(of: state.selectedIndex) { _, newIdx in
                withAnimation(.easeOut(duration: 0.08)) {
                    proxy.scrollTo(newIdx, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func resultRow(item: CatalogItem, index: Int, isSelected: Bool) -> some View {
        let isHovered = hoveredIndex == index
        Button {
            state.selectedIndex = index
            state.runCatalogItem(item, meta: NSEvent.modifierFlags.contains(.command))
        } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottom) {
                    CatalogIconView(item: item, size: 28)
                    if item.isRunning == true {
                        Circle()
                            .fill(isSelected ? Color.white : Color.accentColor)
                            .frame(width: 4.5, height: 4.5)
                            .offset(y: 6)
                    }
                }
                .frame(width: 30, height: 30)

                Text(item.displayName)
                    .font(BeamDesign.rowTitleFont)
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)

                if let shortcut = state.config.shortcuts[item.id], !shortcut.isEmpty {
                    Text(shortcut)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.08))
                        )
                }

                Spacer(minLength: 10)

                if let rightLabel = rightSubtitle(for: item) {
                    Text(rightLabel)
                        .font(BeamDesign.rowSubtitleFont)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .contentShape(RoundedRectangle(cornerRadius: BeamDesign.rowCornerRadius, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: BeamDesign.rowCornerRadius, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor
                            : (isHovered ? Color.primary.opacity(0.07) : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hoveredIndex = index
            } else if hoveredIndex == index {
                hoveredIndex = nil
            }
        }
    }

    private func rightSubtitle(for item: CatalogItem) -> String? {
        if let displayPath = item.displayPath, !displayPath.isEmpty {
            return displayPath
        }
        return item.typeBadge
    }

    // MARK: - Inline Calendar Agenda (When Empty + Authorized)

    private var calendarPreviewList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(state.groupedCalendarEvents) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(group.title)
                            .font(BeamDesign.sectionHeaderFont)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)

                        ForEach(group.events) { ev in
                            Button {
                                state.openCalendarEvent(ev)
                            } label: {
                                HStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(Color(hex: ev.colorHex))
                                        .frame(width: 4, height: 26)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ev.title)
                                            .font(BeamDesign.rowTitleFont)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(eventTimeString(ev))
                                            .font(BeamDesign.rowSubtitleFont)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    if ev.meetingLink != nil {
                                        Text("Join")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule()
                                                    .fill(Color.accentColor.opacity(0.15))
                                            )
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color.primary.opacity(0.045))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func eventTimeString(_ ev: CalendarEventItem) -> String {
        if ev.isAllDay { return "All Day · \(ev.calendarTitle)" }
        let df = DateFormatter()
        df.timeStyle = .short
        return "\(df.string(from: ev.startDate)) – \(df.string(from: ev.endDate)) · \(ev.calendarTitle)"
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button {
                state.showSettings()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                    Text("Settings")
                        .font(BeamDesign.footerFont)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
            }
            .buttonStyle(.plain)
            .help("Open Settings (⌘,)")

            if state.indexingProgress.isIndexing {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Indexing \(Int(state.indexingProgress.progress * 100))% (\(state.indexingProgress.indexedFiles))")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else if !state.isAccessibilityTrusted || !state.hasFullDiskAccess {
                Button {
                    state.showSettings()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                        Text(!state.isAccessibilityTrusted ? "Enable Accessibility" : "Full Disk Access")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(Color.orange.opacity(0.14))
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if let item = state.currentSearchItem {
                if (item.type == "FILE" || item.type == "APPLICATION"), let url = item.url, !url.isEmpty {
                    Button {
                        SystemActionsService.shared.revealInFinder(url)
                        SpotlightPanelManager.shared.hideWindow()
                    } label: {
                        HStack(spacing: 5) {
                            Text("Reveal in Finder")
                                .font(BeamDesign.footerFont)
                                .foregroundStyle(.secondary)
                            KeycapView(label: "⇧")
                            KeycapView(label: "⏎")
                        }
                    }
                    .buttonStyle(.plain)
                } else if item.type == "CUSTOM",
                          let custom = state.config.customItems.first(where: { $0.id == item.id })
                {
                    Button {
                        state.editingCustomItem = custom
                        state.widget = .createItem
                    } label: {
                        HStack(spacing: 5) {
                            Text("Edit")
                                .font(BeamDesign.footerFont)
                                .foregroundStyle(.secondary)
                            KeycapView(label: "⌘E")
                        }
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    state.executeSelected()
                } label: {
                    HStack(spacing: 6) {
                        Text(primaryActionLabel(for: item))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        KeycapView(label: "⏎", accent: true)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private func primaryActionLabel(for item: CatalogItem) -> String {
        switch item.type {
        case "FILE", "APPLICATION", "BOOKMARK":
            return "Open"
        case "CONFIGURATION", "USER_SCRIPT", "CUSTOM":
            return "Run"
        case "SEARCH_WEB":
            return "Search"
        default:
            return "Open"
        }
    }
}
