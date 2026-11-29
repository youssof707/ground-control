import SwiftUI
import Observation

@MainActor @Observable
final class NewSessionModel {
    private(set) var workspaces: [RemoteWorkspace]?
    private(set) var error: String?

    func load() async {
        do {
            workspaces = try await SessionsRepository.workspaces()
            error = nil
        } catch {
            self.error = GError.message(error)
        }
    }
}

struct NewSessionSheet: View {
    let onStarted: (RemoteSessionSummary) -> Void
    @State private var model = NewSessionModel()
    @State private var selected: String?
    @State private var mode: SessionMode = .plan
    @State private var prompt = ""
    @State private var error: String?
    @State private var showAll = false

    private let collapsedCount = 5

    private var canStart: Bool {
        selected != nil && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            section("Workspace") { workspaces }
            section("Mode") {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    GSegmented(selection: $mode, options: [
                        GOption(SessionMode.plan, "Plan", icon: GSymbol.plan),
                        GOption(SessionMode.acceptEdits, "Edit", icon: GSymbol.pencil),
                    ])
                    Text(mode == .plan
                        ? "Claude researches first and proposes a plan for you to approve."
                        : "Claude can edit files right away. Other tools still ask first.")
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textMute)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            section("Prompt") {
                GTextArea("What should Claude work on?", text: $prompt, minLines: 4, maxLines: 8)
            }
            if error != nil {
                GInlineError(error)
            }
            GButton("Start session", icon: GSymbol.play, variant: .primary, size: .lg, full: true, disabled: !canStart, error: $error) {
                guard let cwd = selected else { return }
                UIApplication.dismissKeyboard()
                let session = try await SessionsStore.shared.start(
                    cwd: cwd,
                    prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
                    mode: mode
                )
                onStarted(session)
            }
        }
        .animation(Theme.Motion.fast, value: showAll)
        .task {
            await model.load()
            if selected == nil { selected = model.workspaces?.first?.cwd }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(title)
                .font(Theme.Font.make(.xs, .semibold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Color.textMute)
            content()
        }
    }

    @ViewBuilder
    private var workspaces: some View {
        if let list = model.workspaces {
            if list.isEmpty {
                Text("No workspaces yet. Start a session in a folder on your Mac first, then it shows up here.")
                    .font(Theme.Font.md)
                    .foregroundStyle(Theme.Color.textMute)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Theme.Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
            } else {
                let shown = showAll ? list : Array(list.prefix(collapsedCount))
                VStack(spacing: 6) {
                    ForEach(shown) { workspace in
                        GOptionRow(
                            workspace.folderName,
                            subtitle: abbreviate(workspace.cwd),
                            selected: selected == workspace.cwd
                        ) {
                            selected = workspace.cwd
                        }
                    }
                    if list.count > collapsedCount {
                        GButton(showAll ? "Show fewer" : "Show all \(list.count)", icon: showAll ? GSymbol.chevronUp : GSymbol.chevronDown, variant: .ghost, size: .sm, full: true) {
                            showAll.toggle()
                        }
                    }
                }
            }
        } else if let error = model.error {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                GInlineError(error)
                GButton("Try again", icon: GSymbol.refresh, size: .sm) { await model.load() }
            }
        } else {
            HStack(spacing: Theme.Space.s2) {
                GSpinner(size: 13)
                Text("Loading workspaces")
                    .font(Theme.Font.md)
            }
            .foregroundStyle(Theme.Color.textMute)
            .frame(maxWidth: .infinity, minHeight: 56)
        }
    }

    private func abbreviate(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, parts[0] == "Users" {
            return "~/" + parts.dropFirst(2).joined(separator: "/")
        }
        return path
    }
}
