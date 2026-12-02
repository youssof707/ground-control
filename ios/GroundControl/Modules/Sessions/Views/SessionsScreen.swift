import Inject
import SwiftUI

struct SessionsScreen: View {
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var newOpen = false
    @State private var newCwd: String?
    @State private var actionError: String?
    @State private var renaming: RemoteSessionSummary?
    @State private var babysitting: RemoteSessionSummary?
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

    @ObserveInjection var inject
    var body: some View {
        Group {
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
                if SchedulesStore.shared.defaults == nil { await SchedulesStore.shared.loadDefaults() }
            }
            .gSheet(isPresented: $newOpen, title: "New session", fullHeight: true) { dismiss in
                NewSessionSheet(initialCwd: newCwd) { session in
                    dismiss()
                    shell.push(.session(session.id))
                }
            }
            .gRenameSession($renaming)
            .gBabysit($babysitting)
        }
        .enableInjection()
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
        let sections = SessionSection.build(sessions)
        let collapsed = collapsed
        let order = sections.flatMap { section in
            ["s:" + section.id] + (collapsed.contains(section.id) ? [] : section.sessions.map { "r:" + $0.id })
        }
        return GRefreshableScroll(action: refresh) {
            LazyVStack(alignment: .leading, spacing: Theme.Space.s3) {
                if let error = store.error ?? actionError {
                    GInlineError(error)
                        .padding(.horizontal, Theme.Space.s1)
                }
                ForEach(sections) { section in
                    card(section, folded: collapsed.contains(section.id))
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, Theme.Space.s3)
            .padding(.bottom, Theme.Space.s6)
            .animation(Theme.Motion.list, value: order)
            .animation(Theme.Motion.spring, value: store.error ?? actionError)
        }
    }

    private func card(_ section: SessionSection, folded: Bool) -> some View {
        SectionCard {
            SectionCardHeader(
                title: section.title,
                count: section.sessions.count,
                collapsed: folded,
                tone: tone(section),
                onToggle: { toggleSection(section.id) },
                newLabel: "New session in \(section.title)",
                onNew: section.cwd.map { cwd in { openNew(cwd) } }
            )
            if !folded {
                ForEach(section.sessions) {
                    row($0, divider: true)
                }
            }
        }
    }

    private func tone(_ section: SessionSection) -> GTone? {
        if section.sessions.contains(where: needsYou) { return .warn }
        if section.sessions.contains(where: \.isRunning) { return .ok }
        if section.sessions.contains(where: { $0.liveTasks > 0 }) { return .tasks }
        return nil
    }

    private func row(_ session: RemoteSessionSummary, divider: Bool) -> some View {
        Button {
            shell.push(.session(session.id))
        } label: {
            SessionRow(
                session: session,
                needsYou: needsYou(session),
                pendingToolName: permissions.requests(for: session.id).first?.toolName,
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
            Button {
                babysitting = session
            } label: {
                Label(session.isBabysat ? "Edit babysitter" : "Babysitter", systemImage: GSymbol.babysit)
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
                delete(session)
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

    private func delete(_ session: RemoteSessionSummary) {
        actionError = nil
        let id = session.id
        Task {
            do {
                try await store.delete(id)
                GHaptics.success()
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

    private func refresh() async {
        async let sessions: Void = store.load()
        async let requests: Void = permissions.load()
        _ = await (sessions, requests)
    }
}

struct SessionRow: View {
    let session: RemoteSessionSummary
    var needsYou: Bool
    var pendingToolName: String?
    var divider = false

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                Text(session.displayTitle)
                    .font(Theme.Font.make(.base, .medium))
                    .foregroundStyle(needsYou ? Theme.Color.text : Theme.Color.textDim)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            }
            if hasPill {
                pills
            }
        }
        .padding(.leading, 35)
        .padding(.trailing, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surface)
        .overlay(alignment: .top) {
            if divider {
                GDivider().padding(.leading, 35)
            }
        }
        .contentShape(Rectangle())
        .animation(Theme.Motion.spring, value: needsYou)
        .animation(Theme.Motion.spring, value: session.status)
        .animation(Theme.Motion.spring, value: session.liveTasks)
        .animation(Theme.Motion.spring, value: session.isBabysat)
        .enableInjection()
    }

    private var pills: some View {
        HStack(spacing: 6) {
            statusPill
            if session.isBabysat {
                GPill("Babysitting", tone: .babysit, icon: GSymbol.babysit)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        if needsYou {
            GPill(waitingLabel, tone: .warn, dot: true)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        } else if session.isRunning {
            GPill(session.mode == .plan ? "Planning" : "Running", tone: .ok, dot: true, pulse: true)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        } else if session.status == .errored {
            GPill("Errored", tone: .danger, dot: true)
        } else if session.status == .usageLimit {
            GPill("Usage limit", tone: .danger, dot: true)
        } else if session.liveTasks > 0 {
            GPill(session.liveTasks == 1 ? "1 task" : "\(session.liveTasks) tasks", tone: .tasks, dot: true)
                .contentTransition(.numericText(value: Double(session.liveTasks)))
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        }
    }

    private var hasPill: Bool {
        needsYou || session.isRunning || session.status == .errored || session.status == .usageLimit || session.liveTasks > 0 || session.isBabysat
    }

    private var waitingLabel: String {
        guard let pendingToolName else { return "Waiting for input" }
        if pendingToolName == "ExitPlanMode" { return "Planning complete" }
        return "Waiting for input · \(pendingToolName)"
    }
}
