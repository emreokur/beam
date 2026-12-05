import SwiftUI

struct CreateItemView: View {
    @ObservedObject var state: AppState

    @State private var name: String = ""
    @State private var icon: String = "🔗"
    @State private var colorHex: String = "#007AFF"
    @State private var textBody: String = ""
    @State private var isApplescript: Bool = false
    @State private var loadedItemId: String? = nil

    private let iconOptions = ["🔗", "⚡️", "🌐", "🤖", "📁", "📝", "🎵", "🚀", "🔧", "💡"]
    private let colorOptions = ["#007AFF", "#34C759", "#FF9500", "#AF52DE", "#FF3B30", "#5AC8FA"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)

                Text(state.editingCustomItem == nil ? "Create Custom Item" : "Edit Custom Item")
                    .font(.system(size: 18, weight: .semibold))

                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            HairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LiquidSectionCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Picker("Item Type", selection: $isApplescript) {
                                Text("Quick Link / URL").tag(false)
                                Text("AppleScript").tag(true)
                            }
                            .pickerStyle(.segmented)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Name")
                                    .font(BeamDesign.sectionHeaderFont)
                                    .foregroundStyle(.secondary)
                                TextField("e.g. GitHub Issues", text: $name)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 14.5))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Icon & Accent")
                                    .font(BeamDesign.sectionHeaderFont)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 6) {
                                    ForEach(iconOptions, id: \.self) { emoji in
                                        Button {
                                            icon = emoji
                                        } label: {
                                            Text(emoji)
                                                .font(.system(size: 18))
                                                .frame(width: 32, height: 32)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                        .fill(icon == emoji ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.06))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    Spacer()

                                    ForEach(colorOptions, id: \.self) { hex in
                                        Button {
                                            colorHex = hex
                                        } label: {
                                            Circle()
                                                .fill(Color(hex: hex))
                                                .frame(width: 20, height: 20)
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(Color.white, lineWidth: colorHex == hex ? 2.5 : 0)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text(isApplescript ? "AppleScript Source" : "URL or URI")
                                    .font(BeamDesign.sectionHeaderFont)
                                    .foregroundStyle(.secondary)

                                if isApplescript {
                                    TextEditor(text: $textBody)
                                        .font(.system(size: 13.5, design: .monospaced))
                                        .frame(height: 150)
                                        .padding(8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(Color.primary.opacity(0.05))
                                        )
                                } else {
                                    TextField("https://example.com or raycast://...", text: $textBody)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 14))
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }

            HairlineDivider()

            HStack {
                if let editing = state.editingCustomItem {
                    Button("Delete Item", role: .destructive) {
                        state.deleteCustomItem(editing.id)
                        goBack()
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()

                Button("Cancel") {
                    goBack()
                }
                .buttonStyle(.bordered)

                Button("Save Item") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || textBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
        }
        .onAppear(perform: syncFromEditingItem)
    }

    private func syncFromEditingItem() {
        let item = state.editingCustomItem
        guard loadedItemId != (item?.id ?? "NEW") else { return }
        loadedItemId = item?.id ?? "NEW"
        if let item {
            name = item.name
            icon = item.icon ?? "🔗"
            colorHex = item.color ?? "#007AFF"
            textBody = item.text ?? ""
            isApplescript = item.isApplescript ?? false
        } else {
            name = ""
            icon = "🔗"
            colorHex = "#007AFF"
            textBody = ""
            isApplescript = false
        }
    }

    private func save() {
        let item = CustomItem(
            id: state.editingCustomItem?.id ?? UUID().uuidString,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: icon,
            color: colorHex,
            text: textBody.trimmingCharacters(in: .whitespacesAndNewlines),
            isApplescript: isApplescript,
            type: "CUSTOM"
        )
        state.saveCustomItem(item)
        state.editingCustomItem = nil
        state.widget = .settings
    }

    private func goBack() {
        state.editingCustomItem = nil
        state.widget = .settings
    }
}
