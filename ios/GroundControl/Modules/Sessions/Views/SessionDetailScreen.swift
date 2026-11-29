import SwiftUI

struct SessionDetailScreen: View {
    let sessionId: String
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var draft = ""
    @State private var composerError: String?
    @State private var actionError: String?
    @State private var atBottom = true
    @State private var expanded: Set<String> = []
    @State private var height: CGFloat = 700
    @FocusState private var focused: Bool
    @Environment(GNavigator.self) private var nav

    private var session: RemoteSessionSummary? { store.session(sessionId) }
    private var items: [RemoteTranscriptItem]? { store.transcripts[sessionId] }
    private var pending: [RemotePermissionRequest] { permissions.requests(for: sessionId) }
    private var isRemoved: Bool { store.removed.contains(sessionId) }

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
            } else {
                transcript
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomArea
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .animation(Theme.Motion.fast, value: pending.map(\.requestId))
        .animation(Theme.Motion.fast, value: actionError)
        .task {
            store.watch(sessionId)
            if session == nil, !store.loaded { await store.load() }
            await store.loadTranscript(sessionId)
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
                        try await store.interrupt(sessionId)
                    }
                    .padding(.leading, Theme.Space.s1)
                }
            }
        }
    }

    private var removedState: some View {
        GEmptyState(
            icon: GSymbol.sessions,
            title: "Session deleted",
            message: "This session was deleted on your Mac."
        ) {
            GButton("Back to sessions", icon: GSymbol.chevronLeft) { nav.pop() }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var transcript: some View {
        if let items {
            let visible = items.filter { $0.kind != .unknown }
            if visible.isEmpty && session?.isRunning != true {
                GEmptyState(
                    icon: GSymbol.sessions,
                    title: "No messages yet",
                    message: "Send a message to get Claude started."
                )
                .frame(maxHeight: .infinity)
                .onTapGesture { UIApplication.dismissKeyboard() }
            } else {
                thread(visible)
            }
        } else if let error = store.transcriptErrors[sessionId] {
            GEmptyState(icon: GSymbol.warning, title: "Couldn't load the conversation", message: error, tone: .danger) {
                GButton("Try again", icon: GSymbol.refresh) { await store.loadTranscript(sessionId) }
            }
            .frame(maxHeight: .infinity)
        } else {
            GLoadingState(label: "Loading conversation")
                .frame(maxHeight: .infinity)
        }
    }

    private func thread(_ visible: [RemoteTranscriptItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                        TranscriptItemView(item: item, expanded: expanded.contains(item.id)) {
                            withAnimation(Theme.Motion.fast) {
                                if expanded.contains(item.id) { expanded.remove(item.id) } else { expanded.insert(item.id) }
                            }
                        }
                        .padding(.top, TranscriptItemView.spacing(previous: index > 0 ? visible[index - 1] : nil, current: item))
                    }
                    if let session, session.isRunning {
                        working(session)
                            .padding(.top, visible.isEmpty ? 0 : 16)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 18)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 80
            } action: { _, value in
                atBottom = value
            }
            .onChange(of: visible.count) { _, _ in scroll(proxy, force: false) }
            .onChange(of: visible.last?.text) { _, _ in scroll(proxy, force: false) }
            .onChange(of: session?.isRunning) { _, _ in scroll(proxy, force: false) }
            .onChange(of: focused) { _, isFocused in
                guard isFocused else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(320))
                    withAnimation(Theme.Motion.fast) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !atBottom {
                    Button {
                        withAnimation(Theme.Motion.fast) { proxy.scrollTo("bottom", anchor: .bottom) }
                    } label: {
                        GIcon(GSymbol.arrowDown, size: 12)
                            .foregroundStyle(Theme.Color.textDim)
                            .frame(width: 36, height: 36)
                            .background(Theme.Color.surfaceHi, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
                            .gShadow(Theme.Shadow.md)
                    }
                    .buttonStyle(GPressStyle())
                    .accessibilityLabel("Scroll to latest")
                    .padding(Theme.Space.s3)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .animation(Theme.Motion.fast, value: atBottom)
        }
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

    private func scroll(_ proxy: ScrollViewProxy, force: Bool) {
        guard force || atBottom else { return }
        withAnimation(Theme.Motion.fast) { proxy.scrollTo("bottom", anchor: .bottom) }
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
                error: $composerError
            ) {
                let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                try await store.send(sessionId, text: text)
                if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
                atBottom = true
            }
        }
        .padding(.horizontal, Theme.Space.s3)
        .padding(.top, Theme.Space.s2)
        .padding(.bottom, Theme.Space.s2)
        .background(Theme.Color.bg)
        .overlay(alignment: .top) { GDivider() }
    }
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
            .padding(8)
        }
        .background(Theme.Color.surface, in: shape)
        .overlay(shape.strokeBorder(focused.wrappedValue ? Theme.Color.borderStrong : Theme.Color.border, lineWidth: Theme.Layout.hairline))
        .contentShape(shape)
        .onTapGesture { focused.wrappedValue = true }
        .animation(Theme.Motion.fast, value: focused.wrappedValue)
    }
}
