import SwiftUI

struct ProcessesView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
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
                    placeholder: "Filter Running Processes",
                    focusToken: state.focusRequestToken,
                    font: BeamDesign.secondaryInputNSFont
                )
                .frame(height: 28)

                Button {
                    state.refreshProcesses()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Refresh Processes")
            }
            .padding(.horizontal, 14)
            .frame(height: 60)

            HairlineDivider()

            if state.processes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "cpu")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary.opacity(0.7))
                    Text("No matching processes")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(state.processes.enumerated()), id: \.element.id) { idx, proc in
                                let isSelected = idx == state.selectedIndex
                                Button {
                                    state.selectedIndex = idx
                                    state.executeSelected()
                                } label: {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                                                .frame(width: 28, height: 28)
                                            Image(systemName: "memorychip")
                                                .font(.system(size: 14))
                                                .foregroundStyle(isSelected ? .white : .secondary)
                                        }

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(proc.processName)
                                                .font(BeamDesign.rowTitleFont)
                                                .foregroundStyle(isSelected ? .white : .primary)
                                                .lineLimit(1)
                                            Text("PID \(proc.pid)")
                                                .font(.system(size: 12))
                                                .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
                                        }

                                        Spacer()

                                        HStack(spacing: 8) {
                                            Text(String(format: "%.1f%% CPU", proc.cpu))
                                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(
                                                    Capsule().fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                                                )

                                            Text("\(proc.mem) MB")
                                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(
                                                    Capsule().fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                                                )
                                        }
                                        .foregroundStyle(isSelected ? .white : .secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 46)
                                    .contentShape(RoundedRectangle(cornerRadius: BeamDesign.rowCornerRadius, style: .continuous))
                                    .background(
                                        RoundedRectangle(cornerRadius: BeamDesign.rowCornerRadius, style: .continuous)
                                            .fill(isSelected ? Color.accentColor : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                                .id(idx)
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: state.selectedIndex) { _, newIdx in
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }
            }

            HairlineDivider()

            HStack {
                Text("\(state.processes.count) processes")
                    .font(BeamDesign.footerFont)
                    .foregroundStyle(.secondary)
                Spacer()
                if !state.processes.isEmpty {
                    Button {
                        state.executeSelected()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Force Kill")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.red)
                            KeycapView(label: "⏎", accent: true)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
        }
    }
}
