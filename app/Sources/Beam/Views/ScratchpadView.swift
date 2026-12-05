import SwiftUI

struct ScratchpadView: View {
    @ObservedObject var state: AppState

    private var backgroundTint: Color {
        switch state.config.scratchPadColor {
        case "BLUE":
            return Color.blue.opacity(0.14)
        case "ORANGE":
            return Color.orange.opacity(0.14)
        default:
            return Color.clear
        }
    }

    private var colorTitle: String {
        switch state.config.scratchPadColor {
        case "BLUE": return "Blue"
        case "ORANGE": return "Orange"
        default: return "System"
        }
    }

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

                Text("Scratchpad")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    state.rotateScratchPadColor()
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(colorDot)
                            .frame(width: 9, height: 9)
                        Text(colorTitle)
                            .font(.system(size: 13, weight: .medium))
                        KeycapView(label: "⇥")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(Color.primary.opacity(0.07))
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            HairlineDivider()

            TextEditor(
                text: Binding(
                    get: { state.runtimeState.note },
                    set: {
                        state.runtimeState.note = $0
                        state.saveState()
                    }
                )
            )
            .font(.system(size: 16, weight: .regular))
            .lineSpacing(4)
            .scrollContentBackground(.hidden)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(backgroundTint)

            HairlineDivider()

            HStack {
                Text("\(state.runtimeState.note.count) characters · Auto-saved")
                    .font(BeamDesign.footerFont)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") {
                    state.requestConfirm("Clear scratchpad contents?") {
                        state.runtimeState.note = ""
                        state.saveState()
                    }
                }
                .buttonStyle(.plain)
                .font(BeamDesign.footerFont)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
        }
    }

    private var colorDot: Color {
        switch state.config.scratchPadColor {
        case "BLUE": return .blue
        case "ORANGE": return .orange
        default: return .secondary
        }
    }
}
