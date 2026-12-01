import SwiftUI

struct SessionDetailScreen: View {
    let sessionId: String
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var renaming: RemoteSessionSummary?
    @State private var actionError: String?

    private var session: RemoteSessionSummary? { store.session(sessionId) }
    private var pending: [RemotePermissionRequest] { permissions.requests(for: sessionId) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            SessionConversation(sessionId: sessionId, actionError: $actionError)
        }
        .gRenameSession($renaming)
    }

    private var topBar: some View {
        GTopBar(
            title: session?.displayTitle ?? "Session",
            subtitle: session?.folderName,
            onTitleTap: session.map { summary in { renaming = summary } }
        ) {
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
}

struct SessionConversation<Header: View>: View {
    let sessionId: String
    @Binding var actionError: String?
    var backLabel: String
    let header: Header
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var draft = ""
    @State private var images: [PendingImage] = []
    @State private var composerError: String?
    @State private var atBottom = true
    @State private var scrollPhase: ScrollPhase = .idle
    @State private var settled = false
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var expanded: Set<String> = []
    @State private var height: CGFloat = 700
    @State private var seenRequests: Set<String> = []
    @State private var primed = false
    @State private var focused = false
    @Environment(ShellModel.self) private var shell

    private static var bottomSlack: CGFloat { 80 }

    private static func userDriven(_ phase: ScrollPhase) -> Bool {
        phase == .tracking || phase == .interacting || phase == .decelerating
    }

    init(
        sessionId: String,
        actionError: Binding<String?>,
        backLabel: String = "Back to sessions",
        @ViewBuilder header: () -> Header
    ) {
        self.sessionId = sessionId
        self._actionError = actionError
        self.backLabel = backLabel
        self.header = header()
    }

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
            if !focused {
                header
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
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
        .animation(Theme.Motion.spring, value: focused)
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

    private var removedState: some View {
        GEmptyState(
            icon: GSymbol.sessions,
            title: "Session deleted",
            message: "This session was deleted on your Mac."
        ) {
            GButton(backLabel, icon: GSymbol.chevronLeft) { shell.back() }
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

    private func toggle(_ id: String) {
        withAnimation(Theme.Motion.spring) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    @ViewBuilder
    private func unitView(_ unit: TranscriptUnit) -> some View {
        switch unit {
        case .item(let item):
            TranscriptItemView(item: item, expanded: expanded.contains(item.id)) { toggle(item.id) }
        case .run(let id, let items):
            ToolRunView(
                items: items,
                expanded: expanded.contains(id),
                isExpanded: { expanded.contains($0) },
                onToggle: { toggle(id) },
                onToggleItem: { toggle($0) }
            )
        }
    }

    private func thread(_ visible: [RemoteTranscriptItem]) -> some View {
        let units = TranscriptUnit.build(visible)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(units.enumerated()), id: \.element.id) { index, unit in
                    unitView(unit)
                        .padding(.top, TranscriptItemView.spacing(previous: index > 0 ? units[index - 1].kind : nil, current: unit.kind))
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
            .animation(settled ? Theme.Motion.list : nil, value: units.map(\.id))
            .animation(settled ? Theme.Motion.list : nil, value: session?.isRunning == true)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(atBottom ? .bottom : nil, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .onScrollPhaseChange { _, phase, context in
            scrollPhase = phase
            if phase == .idle, settled {
                atBottom = ThreadEdge(context.geometry).distance <= Self.bottomSlack
            }
        }
        .onScrollGeometryChange(for: ThreadEdge.self) { ThreadEdge($0) } action: { old, new in
            if Self.userDriven(scrollPhase) {
                atBottom = new.distance <= Self.bottomSlack
                return
            }
            guard atBottom, scrollPhase != .animating, new.distance > 0.5 else { return }
            if new.inset > old.inset, settled {
                withAnimation(Theme.Motion.spring) { position.scrollTo(edge: .bottom) }
            } else {
                position.scrollTo(edge: .bottom)
            }
        }
        .task {
            await Task.yield()
            position.scrollTo(edge: .bottom)
            try? await Task.sleep(for: .milliseconds(150))
            if atBottom { position.scrollTo(edge: .bottom) }
            settled = true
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
        let sending = images
        guard !text.isEmpty || !sending.isEmpty else { return }
        do {
            try await store.send(sessionId, text: text, images: sending.map(\.attachment))
        } catch {
            GHaptics.error()
            throw error
        }
        GHaptics.light()
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
        let sent = Set(sending.map(\.id))
        withAnimation(Theme.Motion.spring) { images.removeAll { sent.contains($0.id) } }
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
                images: $images,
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

extension SessionConversation where Header == EmptyView {
    init(sessionId: String, actionError: Binding<String?>) {
        self.init(sessionId: sessionId, actionError: actionError) { EmptyView() }
    }
}

private struct ThreadEdge: Equatable {
    var inset: CGFloat
    var distance: CGFloat

    init(_ geo: ScrollGeometry) {
        inset = geo.contentInsets.bottom
        distance = geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height - geo.contentOffset.y
    }
}

struct SessionComposer: View {
    @Binding var text: String
    @Binding var images: [PendingImage]
    @Binding var focused: Bool
    let placeholder: String
    var error: Binding<String?>
    let onSend: () async throws -> Void
    @State private var importing = 0

    private var intake: ImageAttachmentIntake {
        ImageAttachmentIntake(images: $images, importing: $importing, error: error)
    }

    private var empty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        VStack(alignment: .leading, spacing: 0) {
            if !images.isEmpty || importing > 0 {
                ImageAttachmentStrip(images: $images, importing: importing)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            ZStack(alignment: .bottom) {
                GPasteTextView(text: $text, focused: $focused, placeholder: placeholder) { pasted in
                    intake.add(pasted)
                }
                .padding(EdgeInsets(top: 13, leading: 48, bottom: 13, trailing: 52))
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
                HStack(alignment: .bottom) {
                    ImageAttachMenu(intake: intake)
                    Spacer(minLength: 0)
                    GIconButton(GSymbol.send, label: "Send", size: .sm, variant: .accent, disabled: empty || importing > 0, error: error) {
                        try await onSend()
                    }
                    .clipShape(Circle())
                    .scaleEffect(empty ? 0.9 : 1)
                    .animation(Theme.Motion.spring, value: empty)
                }
                .padding(8)
            }
        }
        .background(Theme.Color.surface, in: shape)
        .overlay(shape.strokeBorder(focused ? Theme.Color.borderStrong : Theme.Color.border, lineWidth: Theme.Layout.hairline))
        .contentShape(shape)
        .onTapGesture { focused = true }
        .animation(Theme.Motion.fast, value: focused)
        .animation(Theme.Motion.spring, value: images.map(\.id))
        .animation(Theme.Motion.spring, value: importing)
    }
}
