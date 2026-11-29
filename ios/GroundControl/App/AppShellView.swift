import SwiftUI
import Observation

enum ShellTab: String, CaseIterable {
    case sessions
    case schedules
}

@MainActor @Observable
final class ShellModel {
    var tab: ShellTab = .sessions
    let sessionsNav = GNavigator()
    let schedulesNav = GNavigator()

    var currentNav: GNavigator {
        switch tab {
        case .sessions: sessionsNav
        case .schedules: schedulesNav
        }
    }
}

struct AppShellView: View {
    @State private var shell = ShellModel()
    @State private var openSettings: GAction?

    var body: some View {
        ZStack {
            GNavStack(navigator: shell.sessionsNav) {
                TabRoot(tab: .sessions) { SessionsScreen() }
            }
            .opacity(shell.tab == .sessions ? 1 : 0)
            .allowsHitTesting(shell.tab == .sessions)
            GNavStack(navigator: shell.schedulesNav) {
                TabRoot(tab: .schedules) { SchedulesScreen() }
            }
            .opacity(shell.tab == .schedules ? 1 : 0)
            .allowsHitTesting(shell.tab == .schedules)
        }
        .environment(shell)
        .environment(\.gOpenSettings, openSettings ?? .none)
        .onAppear {
            guard openSettings == nil else { return }
            let shell = shell
            openSettings = GAction { shell.currentNav.push(SettingsScreen(), key: "settings") }
        }
    }
}

private struct TabRoot<Content: View>: View {
    let tab: ShellTab
    @ViewBuilder let content: () -> Content
    @Environment(ShellModel.self) private var shell
    @State private var permissions = PermissionsStore.shared

    var body: some View {
        VStack(spacing: 0) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            GTabBar(
                tabs: [
                    GTab(id: ShellTab.sessions.rawValue, label: "Sessions", symbol: GSymbol.sessions, badge: permissions.requests.count),
                    GTab(id: ShellTab.schedules.rawValue, label: "Schedules", symbol: GSymbol.schedules),
                ],
                selection: Binding(
                    get: { shell.tab.rawValue },
                    set: { shell.tab = ShellTab(rawValue: $0) ?? .sessions }
                ),
                onReselect: { _ in shell.currentNav.popToRoot() }
            )
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}
