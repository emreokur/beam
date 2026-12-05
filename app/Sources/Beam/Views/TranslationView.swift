import SwiftUI

struct TranslationView: View {
    @ObservedObject var state: AppState

    private var activeCodes: [String] {
        var codes = [state.config.firstTranslationLanguage, state.config.secondTranslationLanguage]
        if let third = state.config.thirdTranslationLanguage, !third.isEmpty {
            codes.append(third)
        }
        return codes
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

                SpotlightSearchField(
                    text: $state.query,
                    placeholder: "Enter text to translate…",
                    focusToken: state.focusRequestToken,
                    font: BeamDesign.secondaryInputNSFont
                )
                .frame(height: 28)

                if state.isTranslating {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button("Translate") {
                        state.translateQuery()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 60)

            HairlineDivider()

            HStack(spacing: 12) {
                ForEach(Array(activeCodes.enumerated()), id: \.offset) { idx, code in
                    let isSelected = idx == state.selectedIndex
                    let text = idx < state.translationResults.count ? state.translationResults[idx] : ""

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(languageTitle(for: code))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.accentColor : .primary)
                            Spacer()
                            if !text.isEmpty {
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(text, forType: .string)
                                    state.showToast("Copied translation")
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ScrollView {
                            Text(text.isEmpty ? "Translation appears here" : text)
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: BeamDesign.cardCornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(isSelected ? 0.08 : 0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: BeamDesign.cardCornerRadius, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.accentColor.opacity(0.7) : Color.white.opacity(0.10),
                                lineWidth: isSelected ? 1.5 : 0.75
                            )
                    )
                    .onTapGesture {
                        state.selectedIndex = idx
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HairlineDivider()

            HStack {
                Text("Configure languages in Settings")
                    .font(BeamDesign.footerFont)
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 6) {
                    Text(state.translationResults.isEmpty ? "Translate" : "Copy Selected")
                        .font(.system(size: 13.5, weight: .semibold))
                    KeycapView(label: "⏎", accent: true)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
        }
    }

    private func languageTitle(for code: String) -> String {
        state.languages.first(where: { $0.code == code })?.name ?? code.uppercased()
    }
}
