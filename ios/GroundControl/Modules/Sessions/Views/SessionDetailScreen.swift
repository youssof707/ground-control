import SwiftUI

struct SessionDetailScreen: View {
    let sessionId: String
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var draft = ""
    @State private var composerError: String?
    @State private var actionError: String?
    @State private var atBottom = true
    @State private var interacting = false
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var expanded: Set<String> = []
    @State private var height: CGFloat = 700
    @State private var seenRequests: Set<String> = []
    @State private var primed = false
    @FocusState private var focused: Bool
    @Environment(ShellModel.self) private var shell

    private static let bottomSlack: CGFloat = 80

    private var session: RemoteSessionSummary? { store.session(sessionId) }
    private var items: [RemoteTranscriptItem]? { store.transcripts[sessionId] }
    private var pending: [RemotePermissionRequest] { permissions.requests(for: sessionId) }
    private var isRemoved: Bool { store.removed.contains(sessionId) }

    private enum Phase: Hashable { case loading, failed, empty, thread }

    private var visible: [RemoteTranscriptItem] {
        (items ?? []).filter { $0.kind != .unknown }
    }

    private var phase: Phase {
        if items != nil {
            return visible.isEmpty && session?.isRunning != true ? .empty : .thread
        }
        return store.transcriptErrors[sessionId] != nil ? .failed : .loading
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let actionError {
                GInlineError(actionError)
                    .padding(.horizontal, Theme.Space.s3)
                    .padding(.top, Theme.Space.s2)
            }
            if isRemoved {
                removedState
                    .transition(.opacity)
            } else {
                transcript
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(Theme.Motion.overlay, value: phase)
                    .safeAreaInset(edge: .bottom, spacing: 0) { bottomArea }
                    .transition(.opacity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .animation(Theme.Motion.spring, value: pending.map(\.requestId))
        .animation(Theme.Motion.spring, value: actionError)
        .animation(Theme.Motion.spring, value: composerError)
        .animation(Theme.Motion.overlay, value: isRemoved)
        .onChange(of: pending.map(\.requestId)) { _, ids in announce(ids) }
        .task {
            store.watch(sessionId)
            if session == nil, !store.loaded { await store.load() }
            await store.loadTranscript(sessionId)
        }
        .task {
            if !permissions.loaded { await permissions.load() }
            seenRequests.formUnion(pending.map(\.requestId))
            primed = true
        }
        .onDisappear { store.unwatch(sessionId) }
    }

    private var topBar: some View {
        GTopBar(title: session?.displayTitle ?? "Session", subtitle: session?.folderName) {
            HStack(spacing: Theme.Space.s1) {
                if let session {
                    GStatusPill(
                        status: pending.isEmpty ? session.status : .awaitingPermission,
                        mode: session.mode,
                        pendingToolName: pending.first?.toolName
                    )
                }
                if session?.isRunning == true {
                    GIconButton(GSymbol.stop, label: "Interrupt", size: .sm, variant: .danger, error: $actionError) {
                        do {
                            try await store.interrupt(sessionId)
                        } catch {
                            GHaptics.error()
                            throw error
                        }
                        GHaptics.medium()
                    }
                    .padding(.leading, Theme.Space.s1)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(Theme.Motion.spring, value: session?.isRunning == true)
        }
    }

    private var removedState: some View {
        GEmptyState(
            icon: GSymbol.sessions,
            title: "Session deleted",
            message: "This session was deleted on your Mac."
        ) {
            GButton("Back to sessions", icon: GSymbol.chevronLeft) { shell.back() }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var transcript: some View {
        switch phase {
        case .thread:
            thread(visible)
                .transition(.opacity)
        case .empty:
            GEmptyState(
                icon: GSymbol.sessions,
                title: "No messages yet",
                message: "Send a message to get Claude started."
            )
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { UIApplication.dismissKeyboard() }
            .transition(.opacity)
        case .failed:
            GEmptyState(
                icon: GSymbol.warning,
                title: "Couldn't load the conversation",
                message: store.transcriptErrors[sessionId],
                tone: .danger
            ) {
                GButton("Try again", icon: GSymbol.refresh) { await store.loadTranscript(sessionId) }
            }
            .frame(maxHeight: .infinity)
            .transition(.opacity)
        case .loading:
            GLoadingState(label: "Loading conversation")
                .frame(maxHeight: .infinity)
                .transition(.opacity)
        }
    }

    private func thread(_ visible: [RemoteTranscriptItem]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                    TranscriptItemView(item: item, expanded: expanded.contains(item.id)) {
                        withAnimation(Theme.Motion.spring) {
                            if expanded.contains(item.id) { expanded.remove(item.id) } else { expanded.insert(item.id) }
                        }
                    }
                    .padding(.top, TranscriptItemView.spacing(previous: index > 0 ? visible[index - 1] : nil, current: item))
                    .transition(.opacity.combined(with: .offset(y: 6)))
                }
                if let session, session.isRunning {
                    working(session)
                        .padding(.top, visible.isEmpty ? 0 : 16)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .animation(Theme.Motion.list, value: visible.map(\.id))
            .animation(Theme.Motion.list, value: session?.isRunning == true)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .onScrollPhaseChange { _, phase in
            interacting = phase == .interacting || phase == .tracking || phase == .decelerating
        }
        .onScrollGeometryChange(for: ThreadEdge.self) { geo in
            ThreadEdge(
                inset: geo.contentInsets.bottom,
                distance: geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height - geo.contentOffset.y
            )
        } action: { old, new in
            if new.inset > old.inset, old.distance <= Self.bottomSlack, !interacting {
                atBottom = true
                withAnimation(Theme.Motion.spring) { position.scrollTo(edge: .bottom) }
                return
            }
            atBottom = new.distance <= Self.bottomSlack
        }
        .overlay(alignment: .bottomTrailing) {
            if !atBottom {
                Button {
                    GHaptics.light()
                    atBottom = true
                    withAnimation(Theme.Motion.spring) { position.scrollTo(edge: .bottom) }
                } label: {
                    GIcon(GSymbol.arrowDown, size: 12)
                        .foregroundStyle(Theme.Color.textDim)
                        .frame(width: 36, height: 36)
                        .background(Theme.Color.surfaceHi, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
                        .gShadow(Theme.Shadow.md)
                        .contentShape(Circle())
                }
                .buttonStyle(GPressStyle())
                .accessibilityLabel("Scroll to latest")
                .padding(Theme.Space.s3)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .animation(Theme.Motion.spring, value: atBottom)
    }

    private func working(_ session: RemoteSessionSummary) -> some View {
        HStack(spacing: 10) {
            GTypingDots(color: Theme.Color.ok)
            Text(session.mode == .plan ? "Planning" : "Working")
                .font(Theme.Font.make(.sm, .medium))
                .foregroundStyle(Theme.Color.textMute)
        }
        .frame(minHeight: 24)
    }

    private func announce(_ ids: [String]) {
        let fresh = Set(ids).subtracting(seenRequests)
        seenRequests.formUnion(ids)
        guard primed, !fresh.isEmpty else { return }
        GHaptics.warning()
    }

    private func send() async throws {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        do {
            try await store.send(sessionId, text: text)
        } catch {
            GHaptics.error()
            throw error
        }
        GHaptics.light()
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
        atBottom = true
        withAnimation(Theme.Motion.spring) { position.scrollTo(edge: .bottom) }
    }

    private var bottomArea: some View {
        VStack(spacing: Theme.Space.s2) {
            if let request = pending.first {
                PermissionCard(
                    request: request,
                    position: pending.count > 1 ? (1, pending.count) : nil,
                    maxBodyHeight: max(120, height * (focused ? 0.18 : 0.34))
                )
                .id(request.requestId)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if composerError != nil {
                GInlineError(composerError)
            }
            SessionComposer(
                text: $draft,
                focused: $focused,
                placeholder: session?.isRunning == true ? "Message Claude while it works" : "Reply to Claude",
                error: $composerError,
                onSend: send
            )
        }
        .padding(.horizontal, Theme.Space.s3)
        .padding(.top, Theme.Space.s2)
        .padding(.bottom, Theme.Space.s2)
        .background(Theme.Color.bg.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { GDivider() }
    }
}

private struct ThreadEdge: Equatable {
    var inset: CGFloat
    var distance: CGFloat
}

struct SessionComposer: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let placeholder: String
    var error: Binding<String?>
    let onSend: () async throws -> Void

    private var empty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        ZStack(alignment: .bottomTrailing) {
            TextField(
                "",
                text: $text,
                prompt: Text(placeholder).foregroundStyle(Theme.Color.textFaint),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .lineLimit(1...6)
            .font(Theme.Font.input)
            .lineSpacing(4)
            .foregroundStyle(Theme.Color.text)
            .tint(Theme.Color.accent)
            .focused(focused)
            .padding(EdgeInsets(top: 13, leading: 14, bottom: 13, trailing: 52))
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
            GIconButton(GSymbol.send, label: "Send", size: .sm, variant: .accent, disabled: empty, error: error) {
                try await onSend()
            }
            .clipShape(Circle())
            .scaleEffect(empty ? 0.9 : 1)
            .animation(Theme.Motion.spring, value: empty)
            .padding(8)
        }
        .background(Theme.Color.surface, in: shape)
        .overlay(shape.strokeBorder(focused.wrappedValue ? Theme.Color.borderStrong : Theme.Color.border, lineWidth: Theme.Layout.hairline))
        .contentShape(shape)
        .onTapGesture { focused.wrappedValue = true }
        .animation(Theme.Motion.fast, value: focused.wrappedValue)
    }
}
