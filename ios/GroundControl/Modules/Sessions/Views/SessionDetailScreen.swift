import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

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
    @State private var interacting = false
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var expanded: Set<String> = []
    @State private var height: CGFloat = 700
    @State private var seenRequests: Set<String> = []
    @State private var primed = false
    @FocusState private var focused: Bool
    @Environment(ShellModel.self) private var shell

    private static var bottomSlack: CGFloat { 80 }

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
            .animation(Theme.Motion.list, value: units.map(\.id))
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
}

struct SessionComposer: View {
    @Binding var text: String
    @Binding var images: [PendingImage]
    var focused: FocusState<Bool>.Binding
    let placeholder: String
    var error: Binding<String?>
    let onSend: () async throws -> Void
    @State private var pickingPhotos = false
    @State private var pickingFiles = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var importing = 0

    private var empty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty
    }

    private var remaining: Int {
        max(PendingImage.maxCount - images.count - importing, 0)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        VStack(alignment: .leading, spacing: 0) {
            if !images.isEmpty || importing > 0 {
                attachments
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            ZStack(alignment: .bottom) {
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
                .padding(EdgeInsets(top: 13, leading: 48, bottom: 13, trailing: 52))
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
                HStack(alignment: .bottom) {
                    attachMenu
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
        .overlay(shape.strokeBorder(focused.wrappedValue ? Theme.Color.borderStrong : Theme.Color.border, lineWidth: Theme.Layout.hairline))
        .contentShape(shape)
        .onTapGesture { focused.wrappedValue = true }
        .animation(Theme.Motion.fast, value: focused.wrappedValue)
        .animation(Theme.Motion.spring, value: images.map(\.id))
        .animation(Theme.Motion.spring, value: importing)
        .pasteDestination(for: PastedImage.self) { pasted in
            add(pasted.map(\.data))
        }
        .photosPicker(
            isPresented: $pickingPhotos,
            selection: $photoSelection,
            maxSelectionCount: max(remaining, 1),
            matching: .images
        )
        .fileImporter(isPresented: $pickingFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            add(urls.compactMap(Self.read))
        }
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            photoSelection = []
            loadPhotos(items)
        }
    }

    private var attachMenu: some View {
        Menu {
            Button {
                pickingPhotos = true
            } label: {
                Label("Photo Library", systemImage: GSymbol.photos)
            }
            Button {
                pickingFiles = true
            } label: {
                Label("Choose File", systemImage: GSymbol.folder)
            }
            PasteButton(payloadType: PastedImage.self) { pasted in
                add(pasted.map(\.data))
            }
        } label: {
            GIcon(GSymbol.paperclip, size: 14)
                .foregroundStyle(remaining == 0 ? Theme.Color.textFaint : Theme.Color.textDim)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .disabled(remaining == 0)
        .accessibilityLabel("Attach images")
    }

    private var attachments: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s2) {
                ForEach(images) { image in
                    thumbnail(image)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
                ForEach(0..<importing, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .fill(Theme.Color.surfaceHi)
                        .frame(width: 56, height: 56)
                        .overlay { GSpinner(size: 13) }
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func thumbnail(_ image: PendingImage) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
        return Image(uiImage: image.thumbnail)
            .resizable()
            .scaledToFill()
            .frame(width: 56, height: 56)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .overlay(alignment: .topTrailing) {
                Button {
                    GHaptics.light()
                    images.removeAll { $0.id == image.id }
                } label: {
                    GIcon(GSymbol.xmark, size: 8, weight: .bold)
                        .foregroundStyle(Theme.Color.text)
                        .frame(width: 20, height: 20)
                        .background(Theme.Color.shade.opacity(0.7), in: Circle())
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(GPressStyle())
                .offset(x: 8, y: -8)
                .accessibilityLabel("Remove image")
            }
            .padding(.top, 4)
            .padding(.trailing, 4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Attached image")
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        let items = Array(items.prefix(remaining))
        importing += items.count
        Task {
            var loaded: [Data] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) { loaded.append(data) }
            }
            importing -= items.count
            add(loaded, expected: items.count)
        }
    }

    private func add(_ data: [Data], expected: Int? = nil) {
        guard !data.isEmpty else {
            if (expected ?? 0) > 0 { error.wrappedValue = "Couldn't read that image." }
            return
        }
        let room = max(PendingImage.maxCount - images.count - importing, 0)
        let accepted = Array(data.prefix(room))
        let overflow = data.count > room
        let missing = (expected ?? data.count) > data.count
        guard !accepted.isEmpty else {
            error.wrappedValue = "You can attach up to \(PendingImage.maxCount) images."
            return
        }
        importing += accepted.count
        Task {
            var made: [PendingImage] = []
            for item in accepted {
                if let image = await PendingImage.make(from: item) { made.append(image) }
            }
            importing -= accepted.count
            images.append(contentsOf: made)
            if made.count < accepted.count || missing {
                error.wrappedValue = "Couldn't read that image."
            } else if overflow {
                error.wrappedValue = "You can attach up to \(PendingImage.maxCount) images."
            } else {
                GHaptics.light()
            }
        }
    }

    private static func read(_ url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
}
