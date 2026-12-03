import Inject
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

@MainActor
enum WorkspaceSectionMemory {
    static var collapsedHeight: CGFloat?
}

struct NewSessionSheet: View {
    var initialCwd: String?
    let onStarted: (RemoteSessionSummary) -> Void
    @State private var model = NewSessionModel()
    @State private var selected: String?
    @State private var mode: SessionMode = .plan
    @State private var prompt = ""
    @State private var promptFocused = false
    @State private var images: [PendingImage] = []
    @State private var importing = 0
    @State private var error: String?
    @State private var showAll = false

    private let collapsedCount = 5

    private enum WorkspacesPhase: Hashable { case loading, failed, loaded }

    private var workspacesPhase: WorkspacesPhase {
        if model.workspaces != nil { return .loaded }
        return model.error == nil ? .loading : .failed
    }

    private var intake: ImageAttachmentIntake {
        ImageAttachmentIntake(images: $images, importing: $importing, error: $error)
    }

    private var canStart: Bool {
        selected != nil
            && importing == 0
            && (!prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty)
    }

    @ObserveInjection var inject
    var body: some View {
        form
            .background(GScrollProbe(scrollsToTop: true, topSignal: 0, bottomSignal: bottomSignal))
            .onChange(of: promptFocused) { _, focused in
                if focused { bottomSignal += 1 }
            }
            .enableInjection()
    }

    @State private var bottomSignal = 0

    private var form: some View {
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
            section("Prompt") { promptField }
            if error != nil {
                GInlineError(error)
            }
            GButton("Start session", icon: GSymbol.play, variant: .primary, size: .lg, full: true, disabled: !canStart, error: $error) {
                guard let cwd = selected else { return }
                UIApplication.dismissKeyboard()
                let session: RemoteSessionSummary
                do {
                    session = try await SessionsStore.shared.start(
                        cwd: cwd,
                        prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
                        images: images.map(\.attachment),
                        mode: mode
                    )
                } catch {
                    GHaptics.error()
                    throw error
                }
                GHaptics.success()
                onStarted(session)
            }
        }
        .animation(Theme.Motion.spring, value: error)
        .animation(Theme.Motion.overlay, value: workspacesPhase)
        .animation(Theme.Motion.spring, value: images.map(\.id))
        .animation(Theme.Motion.spring, value: importing)
        .task {
            if selected == nil { selected = initialCwd }
            await model.load()
            if selected == nil { selected = model.workspaces?.first?.cwd }
            if let selected, let index = model.workspaces?.firstIndex(where: { $0.cwd == selected }), index >= collapsedCount {
                showAll = true
            }
        }
    }

    private var promptField: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !images.isEmpty || importing > 0 {
                ImageAttachmentStrip(images: $images, importing: importing, insets: EdgeInsets(top: 10, leading: 0, bottom: 2, trailing: 0))
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            GPasteTextView(text: $prompt, focused: $promptFocused, placeholder: "What should Claude work on?", lines: 4...8) { pasted in
                intake.add(pasted)
            }
            .padding(.top, 11)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            ImageAttachMenu(intake: intake)
                .padding(.leading, -8)
                .padding(.vertical, 2)
        }
        .gFieldChrome(focused: promptFocused)
        .contentShape(Rectangle())
        .onTapGesture { promptFocused = true }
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
            loaded(list)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { height in
                    guard !showAll, !list.isEmpty else { return }
                    WorkspaceSectionMemory.collapsedHeight = height
                }
        } else {
            ZStack(alignment: .top) {
                reservedSpace
                if let error = model.error {
                    VStack(alignment: .leading, spacing: Theme.Space.s2) {
                        GInlineError(error)
                        GButton("Try again", icon: GSymbol.refresh, size: .sm) { await model.load() }
                    }
                    .transition(.opacity)
                } else {
                    HStack(spacing: Theme.Space.s2) {
                        GSpinner(size: 13)
                        Text("Loading workspaces")
                            .font(Theme.Font.md)
                    }
                    .foregroundStyle(Theme.Color.textMute)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .transition(.opacity)
                }
            }
        }
    }

    @ViewBuilder
    private var reservedSpace: some View {
        if let height = WorkspaceSectionMemory.collapsedHeight {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: height)
        } else {
            VStack(spacing: 6) {
                ForEach(0..<collapsedCount, id: \.self) { _ in
                    GOptionRow("Workspace", selected: false) {}
                }
            }
            .hidden()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func loaded(_ list: [RemoteWorkspace]) -> some View {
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
                        selected: selected == workspace.cwd
                    ) {
                        guard selected != workspace.cwd else { return }
                        GHaptics.selection()
                        selected = workspace.cwd
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                }
                if list.count > collapsedCount {
                    GButton(showAll ? "Show fewer" : "Show all \(list.count)", icon: showAll ? GSymbol.chevronUp : GSymbol.chevronDown, variant: .ghost, size: .sm, full: true) {
                        withAnimation(Theme.Motion.spring) { showAll.toggle() }
                    }
                }
            }
        }
    }
}
