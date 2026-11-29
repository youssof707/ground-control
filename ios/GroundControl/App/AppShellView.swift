import SwiftUI
import Observation

enum ShellSection: Hashable {
    case sessions
    case schedules
    case settings
}

enum ShellRoute: Hashable {
    case session(String)
}

@MainActor @Observable
final class ShellModel {
    var section: ShellSection = .sessions
    var path: [ShellRoute] = []
    let drawer = GDrawer()
    var newSessionRequested = false
    var isPresentingOverlay = false

    init() {
        drawer.gate = { [weak self] in
            guard let self else { return false }
            return self.path.isEmpty && !self.isPresentingOverlay
        }
    }

    func select(_ next: ShellSection) {
        withoutAnimation {
            path = []
            section = next
        }
        drawer.close()
    }

    func openSession(_ id: String) {
        withoutAnimation {
            section = .sessions
            path = [.session(id)]
        }
        drawer.close()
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

    func requestNewSession() {
        select(.sessions)
        newSessionRequested = true
    }

    private func withoutAnimation(_ body: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, body)
    }
}

struct AppShellView: View {
    @State private var shell = ShellModel()

    var body: some View {
        GDrawerView(drawer: shell.drawer) {
            SidebarView()
                .environment(shell)
                .gScreenStyle()
        } main: {
            ShellStack()
                .gOverlayHost()
                .environment(shell)
                .gScreenStyle()
        }
        .ignoresSafeArea()
    }
}

private struct ShellStack: View {
    @Environment(ShellModel.self) private var shell

    var body: some View {
        @Bindable var shell = shell
        NavigationStack(path: $shell.path) {
            ShellPage { root }
                .background(GNavProbe().frame(width: 0, height: 0))
                .navigationDestination(for: ShellRoute.self) { route in
                    switch route {
                    case .session(let id):
                        ShellPage { SessionDetailScreen(sessionId: id) }
                            .environment(\.gPushed, true)
                    }
                }
        }
        .background(ShellOverlayProbe())
    }

    @ViewBuilder
    private var root: some View {
        switch shell.section {
        case .sessions: SessionsScreen()
        case .schedules: SchedulesScreen()
        case .settings: SettingsScreen()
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

private struct ShellOverlayProbe: View {
    @Environment(GOverlayController.self) private var overlay: GOverlayController?
    @Environment(ShellModel.self) private var shell

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: overlay?.isPresenting ?? false, initial: true) { _, presenting in
                shell.isPresentingOverlay = presenting
            }
    }
}
