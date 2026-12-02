import Inject
import SwiftUI

struct SessionDetailScreen: View {
    let sessionId: String
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var renaming: RemoteSessionSummary?
    @State private var babysitting: RemoteSessionSummary?
    @State private var actionError: String?
    @State private var showingTasks = false

    private var session: RemoteSessionSummary? { store.session(sessionId) }
    private var pending: [RemotePermissionRequest] { permissions.requests(for: sessionId) }

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: 0) {
            topBar
            SessionGitBar(sessionId: sessionId)
            statusRow
            SessionConversation(sessionId: sessionId, actionError: $actionError)
        }
        .gRenameSession($renaming)
        .gBabysit($babysitting)
        .enableInjection()
    }

    private var topBar: some View {
        GTopBar(
            title: session?.displayTitle ?? "Session",
            subtitle: session?.folderName,
            onTitleTap: session.map { summary in { renaming = summary } },
            divider: false
        ) {
            HStack(spacing: Theme.Space.s1) {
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

    private var statusRow: some View {
        HStack(spacing: Theme.Space.s2) {
            if let session {
                GStatusPill(
                    status: pending.isEmpty ? session.status : .awaitingPermission,
                    mode: session.mode,
                    pendingToolName: pending.first?.toolName
                )
                if session.isBabysat {
                    Button {
                        babysitting = session
                    } label: {
                        GPill("Babysitting", tone: .babysit, icon: GSymbol.babysit)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GPressStyle(pressedOpacity: 0.6))
                    .accessibilityLabel("Edit babysitter")
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
                if session.liveTasks > 0 {
                    Button {
                        showingTasks = true
                    } label: {
                        GPill(session.liveTasks == 1 ? "1 task" : "\(session.liveTasks) tasks", tone: .tasks, dot: true)
                            .contentTransition(.numericText(value: Double(session.liveTasks)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GPressStyle(pressedOpacity: 0.6))
                    .accessibilityLabel("Show background tasks")
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.s4)
        .padding(.bottom, Theme.Space.s2)
        .frame(maxWidth: .infinity)
        .background(Theme.Color.bg)
        .overlay(alignment: .bottom) { GDivider() }
        .animation(Theme.Motion.spring, value: session?.isBabysat == true)
        .animation(Theme.Motion.spring, value: session?.liveTasks ?? 0)
        .gSheet(isPresented: $showingTasks, title: "Background tasks") { _ in
            BackgroundTasksSheet(sessionId: sessionId, liveCount: session?.liveTasks ?? 0)
        }
    }
}

@MainActor
enum ComposerDraftMemory {
    static var text: [String: String] = [:]
    static var images: [String: [PendingImage]] = [:]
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
    @State private var lastEdge: ThreadEdge?
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var expanded: Set<String> = []
    @State private var height: CGFloat = 700
    @State private var seenRequests: Set<String> = []
    @State private var primed = false
    @State private var focused = false
    @State private var models = ModelSwitchStore.shared
    @State private var pickingModel = false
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
        self._draft = State(initialValue: ComposerDraftMemory.text[sessionId] ?? "")
        self._images = State(initialValue: ComposerDraftMemory.images[sessionId] ?? [])
    }

    private var session: RemoteSessionSummary? { store.session(sessionId) }
    private var items: [RemoteTranscriptItem]? { store.transcripts[sessionId] }
    private var pending: [RemotePermissionRequest] { permissions.requests(for: sessionId) }
    private var isRemoved: Bool { store.removed.contains(sessionId) }
    private var queue: RemoteSessionQueue { store.queue(sessionId) }
    private var running: Bool { session?.isRunning == true }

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

    @ObserveInjection var inject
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
        .animation(Theme.Motion.spring, value: queue.items.isEmpty)
        .animation(Theme.Motion.overlay, value: isRemoved)
        .onChange(of: pending.map(\.requestId)) { _, ids in announce(ids) }
        .onChange(of: draft) { _, text in ComposerDraftMemory.text[sessionId] = text.isEmpty ? nil : text }
        .onChange(of: images.map(\.id)) { ComposerDraftMemory.images[sessionId] = images.isEmpty ? nil : images }
        .task {
            store.watch(sessionId)
            if session == nil, !store.loaded { await store.load() }
            await store.loadTranscript(sessionId)
        }
        .task { await store.loadQueue(sessionId) }
        .task {
            if !permissions.loaded { await permissions.load() }
            seenRequests.formUnion(pending.map(\.requestId))
            primed = true
        }
        .onDisappear { store.unwatch(sessionId) }
        .gSheet(isPresented: $pickingModel, title: "Model") { dismiss in
            ModelPickerSheet(
                sessionId: sessionId,
                current: RemoteModelChoice(model: session.flatMap { models.label(for: $0) }),
                message: modelMessage
            ) { value in
                pickModel(value)
                dismiss()
            }
        }
        .enableInjection()
    }

    private var awaitingAnswer: Bool {
        pending.contains(where: ModelSwitchStore.defers)
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty
    }

    private var activeTurn: Bool {
        session?.status == .running || session?.status == .awaitingPermission
    }

    private var modelMessage: String {
        if awaitingAnswer { return "Applies once you respond to Claude. Nothing is sent until then." }
        if hasDraft { return "Applies to your next message. The current response keeps its model." }
        if activeTurn { return "Applies to this session only. Picking a model stops the current response and continues with it automatically." }
        return "Applies to this session only."
    }

    private func pickModel(_ value: String?) {
        let deferred = awaitingAnswer || hasDraft
        models.pick(sessionId, model: value, deferred: deferred, resume: activeTurn && !deferred)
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
        .onScrollPhaseChange { old, phase, context in
            scrollPhase = phase
            guard phase == .idle else { return }
            let edge = ThreadEdge(context.geometry)
            if edge.overscrolled {
                position.scrollTo(y: edge.maxOffset)
                return
            }
            guard settled else { return }
            if old == .animating, atBottom {
                if abs(edge.distance) > 0.5 { position.scrollTo(y: edge.maxOffset) }
                return
            }
            atBottom = edge.distance <= Self.bottomSlack
        }
        .onScrollGeometryChange(for: ThreadEdge.self) { ThreadEdge($0) } action: { old, new in
            lastEdge = new
            if new.overscrolled, !Self.userDriven(scrollPhase) {
                position.scrollTo(y: new.maxOffset)
                return
            }
            if Self.userDriven(scrollPhase) {
                atBottom = new.distance <= Self.bottomSlack
                return
            }
            guard atBottom, scrollPhase != .animating, abs(new.distance) > 0.5 else { return }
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
            if atBottom {
                if let lastEdge { position.scrollTo(y: lastEdge.maxOffset) } else { position.scrollTo(edge: .bottom) }
            }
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
        try await submit { text, attachments in
            try await store.send(sessionId, text: text, images: attachments)
        }
    }

    private func enqueue() async throws {
        try await submit { text, attachments in
            try await store.enqueue(sessionId, text: text, images: attachments)
        }
    }

    private func submit(_ deliver: (String, [RemoteImageAttachment]) async throws -> Void) async throws {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let sending = images
        guard !text.isEmpty || !sending.isEmpty else { return }
        do {
            try await deliver(text, sending.map(\.attachment))
        } catch {
            GHaptics.error()
            throw error
        }
        GHaptics.light()
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
        let sent = Set(sending.map(\.id))
        withAnimation(Theme.Motion.spring) { images.removeAll { sent.contains($0.id) } }
        atBottom = true
        position.scrollTo(edge: .bottom)
    }

    private func editQueued(_ item: RemoteQueuedMessage) async throws {
        let taken = try await store.takeQueued(sessionId, messageId: item.id)
        let existing = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !taken.text.isEmpty {
            draft = existing.isEmpty ? taken.text : "\(draft.trimmingCharacters(in: .newlines))\n\n\(taken.text)"
        }
        focused = true
        let room = max(PendingImage.maxCount - images.count, 0)
        var restored: [PendingImage] = []
        for attachment in taken.images.prefix(room) {
            if let image = await PendingImage.restore(attachment) { restored.append(image) }
        }
        withAnimation(Theme.Motion.spring) { images.append(contentsOf: restored) }
        if restored.count < taken.images.count {
            composerError = taken.images.count > room
                ? "Only \(PendingImage.maxCount) images fit in a message. Some were left out."
                : "Couldn't restore every image from that message."
        }
    }

    private func sendQueuedNow(_ item: RemoteQueuedMessage) async throws {
        try await store.sendQueuedNow(sessionId, messageId: item.id)
        atBottom = true
        position.scrollTo(edge: .bottom)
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
            if !queue.items.isEmpty {
                QueuedMessagesTray(
                    queue: queue,
                    onEdit: editQueued,
                    onSendNow: sendQueuedNow,
                    onRemove: { try await store.removeQueued(sessionId, messageId: $0.id) },
                    onReorder: { try await store.reorderQueued(sessionId, ids: $0) }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if composerError != nil {
                GInlineError(composerError)
            }
            if let session {
                SessionModelBar(session: session, awaitingAnswer: awaitingAnswer) {
                    pickingModel = true
                }
            }
            SessionComposer(
                text: $draft,
                images: $images,
                focused: $focused,
                placeholder: running ? "Queue a follow-up for Claude" : "Reply to Claude",
                running: running,
                error: $composerError,
                onSend: send,
                onQueue: enqueue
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
    var maxOffset: CGFloat

    init(_ geo: ScrollGeometry) {
        inset = geo.contentInsets.bottom
        let end = geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height
        distance = end - geo.contentOffset.y
        maxOffset = max(-geo.contentInsets.top, end)
    }

    var overscrolled: Bool { distance < -0.5 }
}

struct SessionComposer: View {
    @Binding var text: String
    @Binding var images: [PendingImage]
    @Binding var focused: Bool
    let placeholder: String
    let running: Bool
    var error: Binding<String?>
    let onSend: () async throws -> Void
    let onQueue: () async throws -> Void
    @State private var importing = 0

    private var intake: ImageAttachmentIntake {
        ImageAttachmentIntake(images: $images, importing: $importing, error: error)
    }

    private var empty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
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
                    .padding(EdgeInsets(top: 13, leading: 48, bottom: 13, trailing: running ? 100 : 52))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
                    HStack(alignment: .bottom) {
                        ImageAttachMenu(intake: intake)
                        Spacer(minLength: 0)
                        Group {
                            if running {
                                QueueSendButton(disabled: empty || importing > 0, onQueue: onQueue, onSendNow: onSend, error: error)
                                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .trailing)))
                            } else {
                                GIconButton(GSymbol.send, label: "Send", size: .sm, variant: .accent, disabled: empty || importing > 0, error: error) {
                                    try await onSend()
                                }
                                .clipShape(Circle())
                                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .trailing)))
                            }
                        }
                        .scaleEffect(empty ? 0.9 : 1, anchor: .trailing)
                        .animation(Theme.Motion.spring, value: empty)
                        .animation(Theme.Motion.spring, value: running)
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
        .enableInjection()
    }
}
