import SwiftUI

struct SessionsScreen: View {
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var newOpen = false
    @State private var newCwd: String?
    @State private var actionError: String?
    @State private var renaming: RemoteSessionSummary?
    @State private var deleting: RemoteSessionSummary?
    @AppStorage("sessions.collapsedSections") private var collapsedRaw = ""
    @Environment(ShellModel.self) private var shell

    private enum Phase: Hashable { case loading, failed, empty, list }

    private var sessions: [RemoteSessionSummary] {
        store.sessions.filter { !$0.isScheduled }
    }

    private var phase: Phase {
        let sessions = sessions
        if !store.loaded && sessions.isEmpty { return .loading }
        if store.error != nil && sessions.isEmpty { return .failed }
        return sessions.isEmpty ? .empty : .list
    }

    var body: some View {
        let shell = shell
        VStack(spacing: 0) {
            GTopBar(title: "Sessions") {
                HStack(spacing: Theme.Space.s1) {
                    GConnectionDot()
                        .padding(.trailing, Theme.Space.s1)
                    GIconButton(GSymbol.gear, label: "Settings") { shell.push(.settings) }
                    GButton("New", icon: GSymbol.plus, variant: .primary, size: .sm) { openNew(nil) }
                }
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(Theme.Motion.overlay, value: phase)
        }
        .task {
            if !store.loaded { await store.load() }
            if !permissions.loaded { await permissions.load() }
        }
        .gSheet(isPresented: $newOpen, title: "New session") { dismiss in
            NewSessionSheet(initialCwd: newCwd) { session in
                dismiss()
                shell.push(.session(session.id))
            }
        }
        .gRenameSession($renaming)
        .gConfirm(
            isPresented: deleteBinding,
            title: "Delete \(deleting?.displayTitle ?? "session")?",
            message: "It stops if it's running, and is removed from your Mac.",
            confirmLabel: "Delete"
        ) {
            guard let session = deleting else { return }
            do {
                try await store.delete(session.id)
            } catch {
                GHaptics.error()
                throw error
            }
            GHaptics.success()
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }

    private var collapsed: Set<String> {
        Set(collapsedRaw.split(separator: "\n").map(String.init))
    }

    private func openNew(_ cwd: String?) {
        newCwd = cwd
        newOpen = true
    }

    private func toggleSection(_ id: String) {
        var next = collapsed
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        withAnimation(Theme.Motion.spring) {
            collapsedRaw = next.sorted().joined(separator: "\n")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            GLoadingState(label: "Loading sessions")
                .transition(.opacity)
        case .failed:
            GEmptyState(icon: GSymbol.warning, title: "Couldn't load sessions", message: store.error, tone: .danger) {
                GButton("Try again", icon: GSymbol.refresh) { await refresh() }
            }
            .transition(.opacity)
        case .empty:
            GRefreshableScroll(action: refresh) {
                GEmptyState(
                    icon: GSymbol.sessions,
                    title: "No sessions yet",
                    message: "Start one here, or on your Mac. New sessions show up instantly."
                ) {
                    GButton("New session", icon: GSymbol.plus, variant: .primary) { openNew(nil) }
                }
                .padding(.top, 120)
            }
            .transition(.opacity)
        case .list:
            list
                .transition(.opacity)
        }
    }

    private var list: some View {
        let sessions = sessions
        let waiting = sessions.filter(needsYou)
        let sections = SessionSection.build(sessions.filter { !needsYou($0) })
        let collapsed = collapsed
        let order = waiting.map { "w:" + $0.id } + sections.flatMap { section in
            ["s:" + section.id] + (collapsed.contains(section.id) ? [] : section.sessions.map { "r:" + $0.id })
        }
        return GRefreshableScroll(action: refresh) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let error = store.error ?? actionError {
                    GInlineError(error)
                        .padding(.horizontal, Theme.Space.s4)
                        .padding(.bottom, Theme.Space.s3)
                }
                if !waiting.isEmpty {
                    sectionLabel("Needs you", count: waiting.count, tone: .warn)
                        .transition(.opacity)
                    ForEach(waiting) { row($0, showsFolder: true, divider: $0.id != waiting.last?.id) }
                }
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    let folded = collapsed.contains(section.id)
                    SessionSectionHeader(section: section, collapsed: folded, onToggle: { toggleSection(section.id) }, onNew: { openNew($0) })
                        .padding(.horizontal, Theme.Space.s3)
                        .padding(.bottom, folded ? 0 : Theme.Space.s1)
                        .padding(.top, index > 0 || !waiting.isEmpty ? Theme.Space.s5 : 0)
                        .transition(.opacity)
                    if !folded {
                        ForEach(section.sessions) {
                            row($0, showsFolder: section.kind != .folder, divider: $0.id != section.sessions.last?.id)
                        }
                    }
                }
            }
            .padding(.top, Theme.Space.s3)
            .padding(.bottom, Theme.Space.s6)
            .animation(Theme.Motion.list, value: order)
            .animation(Theme.Motion.spring, value: store.error ?? actionError)
        }
    }

    private func row(_ session: RemoteSessionSummary, showsFolder: Bool, divider: Bool) -> some View {
        Button {
            shell.push(.session(session.id))
        } label: {
            SessionRow(
                session: session,
                pendingCount: pendingCount(session),
                pendingToolName: permissions.requests(for: session.id).first?.toolName,
                showsFolder: showsFolder,
                divider: divider
            )
        }
        .buttonStyle(GRowPressStyle(radius: 0, scales: false))
        .contentShape(.contextMenuPreview, Rectangle())
        .contextMenu {
            Button {
                shell.push(.session(session.id))
            } label: {
                Label("Open", systemImage: GSymbol.chevronRight)
            }
            Button {
                renaming = session
            } label: {
                Label("Rename", systemImage: GSymbol.pencil)
            }
            if session.isRunning {
                Button(role: .destructive) {
                    interrupt(session)
                } label: {
                    Label("Interrupt", systemImage: GSymbol.stop)
                }
            }
            Divider()
            Button(role: .destructive) {
                deleting = session
            } label: {
                Label("Delete", systemImage: GSymbol.trash)
            }
        }
        .transition(.opacity)
    }

    private func interrupt(_ session: RemoteSessionSummary) {
        actionError = nil
        let id = session.id
        Task {
            do {
                try await store.interrupt(id)
                GHaptics.medium()
            } catch {
                GHaptics.error()
                actionError = GError.message(error)
            }
        }
    }

    private func pendingCount(_ session: RemoteSessionSummary) -> Int {
        permissions.loaded ? permissions.requests(for: session.id).count : session.pendingPermissions
    }

    private func needsYou(_ session: RemoteSessionSummary) -> Bool {
        pendingCount(session) > 0 || session.status == .awaitingPermission
    }

    private func sectionLabel(_ text: String, count: Int?, tone: GTone) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .font(Theme.Font.make(.xs, .semibold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(tone == .warn ? Theme.Color.warn : Theme.Color.textMute)
            if let count {
                GCountBadge(count: count, tone: tone)
            }
        }
        .padding(.horizontal, Theme.Space.s4)
        .padding(.bottom, Theme.Space.s2)
    }

    private func refresh() async {
        async let sessions: Void = store.load()
        async let requests: Void = permissions.load()
        _ = await (sessions, requests)
    }
}

struct SessionRow: View {
    let session: RemoteSessionSummary
    var pendingCount: Int
    var pendingToolName: String?
    var showsFolder = true
    var divider = false

    var body: some View {
        let needsYou = pendingCount > 0
        content(needsYou: needsYou)
            .gFlushRow(accent: needsYou ? Theme.Color.warn : nil, tinted: needsYou, divider: divider)
    }

    private func content(needsYou: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: Theme.Space.s3) {
                Text(session.displayTitle)
                    .font(Theme.Font.make(.base, .semibold))
                    .foregroundStyle(Theme.Color.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                GStatusPill(status: needsYou ? .awaitingPermission : session.status, mode: session.mode, pendingToolName: pendingToolName)
            }
            HStack(spacing: 6) {
                if showsFolder {
                    GIcon(GSymbol.folder, size: 10, weight: .medium)
                        .foregroundStyle(Theme.Color.textFaint)
                    Text(session.folderName)
                        .font(Theme.Font.mono(11.5))
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("·")
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textFaint)
                }
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let label = RelativeTime.past(session.updatedDate, now: context.date)
                    Text(label)
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                        .animation(Theme.Motion.spring, value: label)
                }
                .fixedSize()
                Spacer(minLength: Theme.Space.s1)
                if needsYou {
                    GPill(
                        pendingCount == 1 ? "1 request" : "\(pendingCount) requests",
                        tone: .warn,
                        icon: GSymbol.warning
                    )
                    .contentTransition(.numericText(value: Double(pendingCount)))
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
        }
        .animation(Theme.Motion.spring, value: pendingCount)
        .animation(Theme.Motion.spring, value: session.status)
    }
}
