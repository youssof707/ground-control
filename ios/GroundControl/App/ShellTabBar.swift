import SwiftUI

struct GTabBar: View {
    @Environment(ShellModel.self) private var shell
    @State private var permissions = PermissionsStore.shared
    @State private var sessions = SessionsStore.shared
    @State private var schedules = SchedulesStore.shared

    private static let itemHeight: CGFloat = 46
    private static let inset: CGFloat = 3

    var body: some View {
        let tabs = ShellTab.allCases
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                item(tab)
            }
        }
        .background(alignment: .leading) { indicator(count: tabs.count) }
        .padding(.horizontal, Theme.Space.s4)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity)
        .background(Theme.Color.bg.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { GDivider() }
    }

    private func indicator(count: Int) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width / CGFloat(count)
            let progress = min(max(shell.progress, 0), CGFloat(count - 1))
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .fill(Theme.Color.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.card)
                        .strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline)
                )
                .frame(width: width - Self.inset * 2, height: Self.itemHeight - Self.inset * 2)
                .offset(x: progress * width + Self.inset, y: Self.inset)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func item(_ tab: ShellTab) -> some View {
        let closeness = max(0, 1 - abs(shell.progress - CGFloat(tab.rawValue)))
        let selected = shell.tab == tab
        let waiting = waitingCount(tab)
        return Button {
            shell.select(tab)
        } label: {
            HStack(spacing: 7) {
                GIcon(closeness > 0.5 ? tab.selectedIcon : tab.icon, size: 14, weight: closeness > 0.5 ? .semibold : .medium)
                    .contentTransition(.symbolEffect(.replace))
                Text(tab.title)
                    .font(Theme.Font.make(.md, .semibold))
                    .lineLimit(1)
                if waiting > 0 {
                    GCountBadge(count: waiting, tone: .warn)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .foregroundStyle(Theme.Color.textMute.mix(with: Theme.Color.text, by: closeness))
            .frame(maxWidth: .infinity)
            .frame(height: Self.itemHeight)
            .contentShape(Rectangle())
            .animation(Theme.Motion.spring, value: waiting)
        }
        .buttonStyle(GPressStyle(pressedOpacity: 0.9))
        .accessibilityLabel(waiting > 0 ? "\(tab.title), \(waiting) waiting" : tab.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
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
