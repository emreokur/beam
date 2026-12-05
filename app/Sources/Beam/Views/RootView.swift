import SwiftUI

struct RootView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ZStack {
            Group {
                switch state.widget {
                case .search:
                    SearchView(state: state)
                case .clipboard:
                    ClipboardView(state: state)
                case .emojis:
                    EmojiPickerView(state: state)
                case .scratchpad:
                    ScratchpadView(state: state)
                case .processes:
                    ProcessesView(state: state)
                case .translation:
                    TranslationView(state: state)
                case .calendar:
                    CalendarView(state: state)
                case .createItem:
                    CreateItemView(state: state)
                case .settings:
                    SettingsView(state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let confirmTitle = state.confirmTitle {
                ConfirmModalOverlay(
                    title: confirmTitle,
                    onConfirm: {
                        let action = state.confirmAction
                        state.confirmTitle = nil
                        state.confirmAction = nil
                        action?()
                    },
                    onCancel: {
                        state.confirmTitle = nil
                        state.confirmAction = nil
                    }
                )
                .transition(.opacity)
            }

            if let toast = state.toastMessage {
                VStack {
                    Spacer()
                    ToastBanner(message: toast, isError: state.toastIsError)
                        .padding(.bottom, 54)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: state.panelCornerRadius, style: .continuous))
        .animation(.easeOut(duration: 0.14), value: state.toastMessage)
        .animation(.easeOut(duration: 0.14), value: state.confirmTitle)
    }
}
