import Inject
import SwiftUI

struct RecentlyDeletedScreen: View {
    @State private var store = SessionsStore.shared
    @State private var error: String?
    @Environment(ShellModel.self) private var shell

    private enum Phase: Hashable { case loading, failed, empty, list }

    private var phase: Phase {
        if !store.deletedLoaded && store.deleted.isEmpty { return .loading }
        if store.deletedError != nil && store.deleted.isEmpty { return .failed }
        return store.deleted.isEmpty ? .empty : .list
    }

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: 0) {
            GTopBar(title: "Recently deleted")
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(Theme.Motion.overlay, value: phase)
        }
        .task { await store.loadDeleted() }
        .onChange(of: store.sessions.map(\.id)) {
            Task { await store.loadDeleted() }
        }
        .enableInjection()
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            GLoadingState(label: "Loading deleted sessions")
                .transition(.opacity)
        case .failed:
            GEmptyState(icon: GSymbol.warning, title: "Couldn't load deleted sessions", message: store.deletedError, tone: .danger) {
                GButton("Try again", icon: GSymbol.refresh) { await store.loadDeleted() }
            }
            .transition(.opacity)
        case .empty:
            GRefreshableScroll(action: store.loadDeleted) {
                GEmptyState(
                    icon: GSymbol.trash,
                    title: "Nothing deleted",
                    message: "Sessions you delete show up here until you quit Ground Control on your Mac."
                )
                .padding(.top, 120)
            }
            .transition(.opacity)
        case .list:
            list
                .transition(.opacity)
        }
    }

    private var list: some View {
        let entries = store.deleted
        return GRefreshableScroll(action: store.loadDeleted) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let message = error ?? store.deletedError {
                    GInlineError(message)
                        .padding(.horizontal, Theme.Space.s4)
                        .padding(.bottom, Theme.Space.s3)
                }
                ForEach(entries) { entry in
                    row(entry, divider: entry.id != entries.last?.id)
                }
                Text("Cleared when you quit Ground Control on your Mac.")
                    .font(Theme.Font.sm)
                    .foregroundStyle(Theme.Color.textMute)
                    .padding(.horizontal, Theme.Space.s4)
                    .padding(.top, Theme.Space.s3)
            }
            .padding(.top, Theme.Space.s3)
            .padding(.bottom, Theme.Space.s6)
            .animation(Theme.Motion.list, value: entries.map(\.id))
            .animation(Theme.Motion.spring, value: error ?? store.deletedError)
        }
    }

    private func row(_ entry: RemoteDeletedSession, divider: Bool) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.displayTitle)
                    .font(Theme.Font.make(.base, .semibold))
                    .foregroundStyle(Theme.Color.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    GIcon(GSymbol.folder, size: 10, weight: .medium)
                        .foregroundStyle(Theme.Color.textFaint)
                    Text(entry.folderName)
                        .font(Theme.Font.mono(11.5))
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("·")
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textFaint)
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text("deleted \(RelativeTime.past(entry.deletedDate, now: context.date))")
                            .font(Theme.Font.sm)
                            .foregroundStyle(Theme.Color.textMute)
                            .lineLimit(1)
                    }
                    .fixedSize()
                }
                if entry.worktreeDeleted {
                    Text("Its worktree was deleted and won't come back.")
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textMute)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            GButton("Restore", icon: GSymbol.refresh, size: .sm) { await restore(entry) }
        }
        .gFlushRow(divider: divider)
        .transition(.opacity)
    }

    private func restore(_ entry: RemoteDeletedSession) async {
        error = nil
        do {
            try await store.restore(entry)
            GHaptics.success()
            shell.push(.session(entry.sessionId))
        } catch {
            GHaptics.error()
            self.error = GError.message(error)
            await store.loadDeleted()
        }
    }
}
