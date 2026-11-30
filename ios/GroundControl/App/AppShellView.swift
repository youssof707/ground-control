import SwiftUI
import Observation

enum ShellTab: Int, Hashable, CaseIterable {
    case sessions
    case schedules

    var title: String {
        switch self {
        case .sessions: "Sessions"
        case .schedules: "Schedules"
        }
    }

    var icon: String {
        switch self {
        case .sessions: GSymbol.sessions
        case .schedules: GSymbol.schedules
        }
    }

    var selectedIcon: String {
        switch self {
        case .sessions: GSymbol.sessionsFill
        case .schedules: GSymbol.schedules
        }
    }
}

enum ShellRoute: Hashable {
    case session(String)
    case schedule(String)
    case settings
}

@MainActor @Observable
final class ShellModel {
    var tab: ShellTab? = .sessions
    var progress: CGFloat = 0
    var path: [ShellRoute] = []
    private(set) var topSignals: [ShellTab: Int] = [:]

    func select(_ next: ShellTab) {
        guard tab != next else {
            topSignals[next, default: 0] += 1
            return
        }
        withAnimation(Theme.Motion.page) { tab = next }
    }

    func push(_ route: ShellRoute) {
        guard path.last != route else { return }
        UIApplication.dismissKeyboard()
        path.append(route)
    }

    func back() {
        guard !path.isEmpty else { return }
        UIApplication.dismissKeyboard()
        path.removeLast()
    }
}

struct AppShellView: View {
    @State private var shell = ShellModel()

    var body: some View {
        ShellStack()
            .gOverlayHost()
            .environment(shell)
            .gScreenStyle()
    }
}

private struct ShellStack: View {
    @Environment(ShellModel.self) private var shell

    var body: some View {
        @Bindable var shell = shell
        NavigationStack(path: $shell.path) {
            ShellPage { ShellPager() }
                .background(GNavProbe().frame(width: 0, height: 0))
                .navigationDestination(for: ShellRoute.self) { route in
                    ShellPage { destination(route) }
                        .environment(\.gPushed, true)
                }
        }
    }

    @ViewBuilder
    private func destination(_ route: ShellRoute) -> some View {
        switch route {
        case .session(let id): SessionDetailScreen(sessionId: id)
        case .schedule(let id): ScheduleDetailScreen(scheduleId: id)
        case .settings: SettingsScreen()
        }
    }
}

private struct ShellPager: View {
    @Environment(ShellModel.self) private var shell

    var body: some View {
        @Bindable var shell = shell
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(ShellTab.allCases, id: \.self) { tab in
                    page(tab)
                        .environment(\.gScrollsToTop, shell.tab == tab)
                        .environment(\.gScrollTopSignal, shell.topSignals[tab] ?? 0)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(tab)
                }
            }
            .scrollTargetLayout()
            .background(alignment: .topLeading) {
                GScrollProbe(scrollsToTop: false, topSignal: 0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shell.tab, anchor: .leading)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let width = max(geometry.containerSize.width, 1)
            return geometry.contentOffset.x / width
        } action: { _, value in
            shell.progress = value
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GTabBar()
        }
    }

    @ViewBuilder
    private func page(_ tab: ShellTab) -> some View {
        switch tab {
        case .sessions: SessionsScreen()
        case .schedules: SchedulesScreen()
        }
    }
}

private struct ShellPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Color.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
    }
}
