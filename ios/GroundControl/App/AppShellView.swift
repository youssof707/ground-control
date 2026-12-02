import Inject
import SwiftUI
import Observation

enum ShellTab: Int, Hashable, CaseIterable, Identifiable {
    case sessions
    case schedules

    var id: Self { self }

    var title: String {
        switch self {
        case .sessions: "Sessions"
        case .schedules: "Schedules"
        }
    }

    var icon: String {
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
    case recentlyDeleted
}

@MainActor @Observable
final class ShellModel {
    var tab: ShellTab? = .sessions
    var progress: CGFloat = 0
    var path: [ShellRoute] = []
    private(set) var topSignals: [ShellTab: Int] = [:]

    var highlighted: ShellTab {
        let index = Int(progress.rounded())
        return ShellTab(rawValue: min(max(index, 0), ShellTab.allCases.count - 1)) ?? .sessions
    }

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

    @ObserveInjection var inject
    var body: some View {
        ShellStack()
            .gOverlayHost()
            .environment(shell)
            .gScreenStyle()
        .enableInjection()
    }
}

private struct ShellStack: View {
    @Environment(ShellModel.self) private var shell

    @ObserveInjection var inject
    var body: some View {
        Group {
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
        .enableInjection()
    }

    @ViewBuilder
    private func destination(_ route: ShellRoute) -> some View {
        switch route {
        case .session(let id): SessionDetailScreen(sessionId: id)
        case .schedule(let id): ScheduleDetailScreen(scheduleId: id)
        case .settings: SettingsScreen()
        case .recentlyDeleted: RecentlyDeletedScreen()
        }
    }
}

private struct ShellPager: View {
    @Environment(ShellModel.self) private var shell
    @State private var permissions = PermissionsStore.shared
    @State private var sessions = SessionsStore.shared
    @State private var schedules = SchedulesStore.shared
    @State private var barHeight: CGFloat = 0

    @ObserveInjection var inject
    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let page = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            pager(page: page, insets: insets)
                .ignoresSafeArea()
        }
        .overlay(alignment: .bottom) {
            GSystemTabBar(
                tabs: ShellTab.allCases,
                selected: shell.highlighted,
                badges: Dictionary(uniqueKeysWithValues: ShellTab.allCases.map { ($0, waitingCount($0)) }),
                onSelect: { shell.select($0) }
            )
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
        }
        .enableInjection()
    }

    private func pager(page: CGSize, insets: EdgeInsets) -> some View {
        @Bindable var shell = shell
        return ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(ShellTab.allCases) { tab in
                    content(tab)
                        .safeAreaPadding(.top, insets.top)
                        .safeAreaPadding(.bottom, insets.bottom + barHeight)
                        .safeAreaPadding(.leading, insets.leading)
                        .safeAreaPadding(.trailing, insets.trailing)
                        .environment(\.gScrollsToTop, shell.tab == tab)
                        .environment(\.gScrollTopSignal, shell.topSignals[tab] ?? 0)
                        .frame(width: page.width, height: page.height)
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
        .scrollEdgeEffectHidden(true, for: .all)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let width = max(geometry.containerSize.width, 1)
            return geometry.contentOffset.x / width
        } action: { _, value in
            shell.progress = value
        }
    }

    @ViewBuilder
    private func content(_ tab: ShellTab) -> some View {
        switch tab {
        case .sessions: SessionsScreen()
        case .schedules: SchedulesScreen()
        }
    }

    private func waitingCount(_ tab: ShellTab) -> Int {
        permissions.requests.reduce(0) { count, request in
            let scheduled = isScheduled(request.sessionId)
            return count + ((tab == .schedules) == scheduled ? 1 : 0)
        }
    }

    private func isScheduled(_ sessionId: String) -> Bool {
        if let session = sessions.session(sessionId) { return session.isScheduled }
        return schedules.schedule(forSession: sessionId) != nil
    }
}

private struct GSystemTabBar: UIViewRepresentable {
    let tabs: [ShellTab]
    let selected: ShellTab
    let badges: [ShellTab: Int]
    let onSelect: (ShellTab) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UITabBar {
        let bar = UITabBar()
        bar.items = tabs.map { tab in
            UITabBarItem(title: tab.title, image: UIImage(systemName: tab.icon), tag: tab.rawValue)
        }
        bar.tintColor = UIColor(Theme.Color.accent)
        bar.delegate = context.coordinator
        return bar
    }

    func updateUIView(_ bar: UITabBar, context: Context) {
        context.coordinator.onSelect = onSelect
        for item in bar.items ?? [] {
            guard let tab = ShellTab(rawValue: item.tag) else { continue }
            let count = badges[tab] ?? 0
            let value = count > 0 ? "\(count)" : nil
            if item.badgeValue != value { item.badgeValue = value }
            if tab == selected, bar.selectedItem !== item { bar.selectedItem = item }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITabBar, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.window?.bounds.width ?? 390
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: fitted.height)
    }

    final class Coordinator: NSObject, UITabBarDelegate {
        var onSelect: (ShellTab) -> Void = { _ in }

        func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
            guard let tab = ShellTab(rawValue: item.tag) else { return }
            onSelect(tab)
        }
    }
}

private struct ShellPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @ObserveInjection var inject
    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Color.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        .enableInjection()
    }
}
