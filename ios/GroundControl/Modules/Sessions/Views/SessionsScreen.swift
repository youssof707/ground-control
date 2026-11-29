import SwiftUI

struct SessionsScreen: View {
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var newOpen = false
    @Environment(GNavigator.self) private var nav
    @Environment(\.gOpenSettings) private var openSettings

    var body: some View {
        let nav = nav
        VStack(spacing: 0) {
            GTopBar(title: "Sessions") {
                HStack(spacing: Theme.Space.s1) {
                    GConnectionDot()
                        .padding(.trailing, Theme.Space.s1)
                    GButton("New", icon: GSymbol.plus, variant: .primary, size: .sm) { newOpen = true }
                    GIconButton(GSymbol.gear, label: "Settings") { openSettings() }
                }
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            if !store.loaded { await store.load() }
            if !permissions.loaded { await permissions.load() }
        }
        .gSheet(isPresented: $newOpen, title: "New session") { dismiss in
            NewSessionSheet { session in
                dismiss()
                nav.push(SessionDetailScreen(sessionId: session.id), key: session.id)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !store.loaded && store.sessions.isEmpty {
            GLoadingState(label: "Loading sessions")
        } else if let error = store.error, store.sessions.isEmpty {
            GEmptyState(icon: GSymbol.warning, title: "Couldn't load sessions", message: error, tone: .danger) {
                GButton("Try again", icon: GSymbol.refresh) { await refresh() }
            }
        } else if store.sessions.isEmpty {
            GRefreshableScroll(action: refresh) {
                GEmptyState(
                    icon: GSymbol.sessions,
                    title: "No sessions yet",
                    message: "Start one here, or on your Mac. New sessions show up instantly."
                ) {
                    GButton("New session", icon: GSymbol.plus, variant: .primary) { newOpen = true }
                }
                .padding(.top, 120)
            }
        } else {
            list
        }
    }

    private var list: some View {
        let waiting = store.sessions.filter(needsYou)
        let rest = store.sessions.filter { !needsYou($0) }
        return GRefreshableScroll(action: refresh) {
            LazyVStack(alignment: .leading, spacing: Theme.Space.s2) {
                if let error = store.error {
                    GInlineError(error)
                        .padding(.bottom, Theme.Space.s1)
                }
                if !waiting.isEmpty {
                    sectionLabel("Needs you", count: waiting.count, tone: .warn)
                    ForEach(waiting) { row($0) }
                    sectionLabel("Recent", count: nil, tone: .neutral)
                        .padding(.top, Theme.Space.s3)
                }
                ForEach(rest) { row($0) }
            }
            .padding(.horizontal, Theme.Space.s3)
            .padding(.top, Theme.Space.s3)
            .padding(.bottom, Theme.Space.s6)
            .animation(Theme.Motion.fast, value: store.sessions.map(\.id))
        }
    }

    private func row(_ session: RemoteSessionSummary) -> some View {
        Button {
            nav.push(SessionDetailScreen(sessionId: session.id), key: session.id)
        } label: {
            SessionRow(
                session: session,
                pendingCount: pendingCount(session),
                pendingToolName: permissions.requests(for: session.id).first?.toolName
            )
        }
        .buttonStyle(GRowPressStyle())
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
        .padding(.horizontal, Theme.Space.s1)
        .padding(.bottom, 2)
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

    var body: some View {
        let needsYou = pendingCount > 0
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
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(RelativeTime.past(session.updatedDate, now: context.date))
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                }
                .fixedSize()
                Spacer(minLength: Theme.Space.s1)
                if session.isScheduled {
                    GIcon(GSymbol.clock, size: 10.5, weight: .medium)
                        .foregroundStyle(Theme.Color.textMute)
                        .accessibilityLabel("Scheduled")
                }
                if needsYou {
                    GPill(
                        pendingCount == 1 ? "1 request" : "\(pendingCount) requests",
                        tone: .warn,
                        icon: GSymbol.warning
                    )
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(needsYou ? Theme.Color.warnBorder : Theme.Color.border, lineWidth: Theme.Layout.hairline)
        )
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
    }
}
