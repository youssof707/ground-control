import Inject
import SwiftUI

struct RenameSessionModal: View {
    let session: RemoteSessionSummary
    let onClose: () -> Void
    @State private var title: String
    @State private var error: String?
    @State private var saving = false
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    init(session: RemoteSessionSummary, onClose: @escaping () -> Void) {
        self.session = session
        self.onClose = onClose
        _title = State(initialValue: session.displayTitle)
    }

    private var trimmed: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var unchanged: Bool {
        trimmed == session.displayTitle
    }

    @ObserveInjection var inject
    var body: some View {
        GModal(title: "Rename session", onClose: onClose) {
            HStack(spacing: Theme.Space.s2) {
                GButton("Cancel", disabled: saving) { onClose() }
                GButton("Save", variant: .primary, loading: saving, disabled: trimmed.isEmpty, action: save)
            }
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                TextField("", text: $title, selection: $selection, prompt: Text("Session name").foregroundStyle(Theme.Color.textFaint))
                    .textFieldStyle(.plain)
                    .font(Theme.Font.input)
                    .foregroundStyle(Theme.Color.text)
                    .tint(Theme.Color.accent)
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit { Task { try? await save() } }
                    .gFieldChrome(focused: focused, invalid: trimmed.isEmpty, minHeight: 44)
                    .contentShape(Rectangle())
                    .onTapGesture { focused = true }
                    .accessibilityLabel("Session name")
                if error != nil {
                    GInlineError(error)
                }
            }
        }
        .animation(Theme.Motion.spring, value: error)
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            focused = true
            selection = TextSelection(range: title.startIndex..<title.endIndex)
        }
        .enableInjection()
    }

    private func save() async throws {
        guard !trimmed.isEmpty, !saving else { return }
        guard !unchanged else {
            onClose()
            return
        }
        error = nil
        saving = true
        defer { saving = false }
        do {
            try await SessionsStore.shared.rename(session.id, title: trimmed)
            GHaptics.success()
            onClose()
        } catch {
            GHaptics.error()
            self.error = GError.message(error)
        }
    }
}

private struct RenameSessionPresenter: ViewModifier {
    @Binding var session: RemoteSessionSummary?

    func body(content: Content) -> some View {
        let binding = $session
        let target = session
        return content.modifier(
            GPresenter(
                isPresented: Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } }),
                allowBackdrop: { true }
            ) { close in
                AnyView(
                    Group {
                        if let target {
                            RenameSessionModal(session: target, onClose: close)
                        }
                    }
                )
            }
        )
    }
}

extension View {
    func gRenameSession(_ session: Binding<RemoteSessionSummary?>) -> some View {
        modifier(RenameSessionPresenter(session: session))
    }
}
