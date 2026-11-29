import SwiftUI

struct SidebarView: View {
    @Environment(ShellModel.self) private var shell
    @State private var store = SessionsStore.shared
    @State private var permissions = PermissionsStore.shared
    @State private var pairing = PairingStore.shared
    @State private var stream = EventStream.shared

    private static let sessionLimit = 15
    private static let rowRadius = Theme.Radius.button + 2

    var body: some View {
        VStack(spacing: 0) {
            header
            destinations
            sessionList
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.Color.win.ignoresSafeArea())
        .task {
            if !store.loaded { await store.load() }
            if !permissions.loaded { await permissions.load() }
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s2) {
            Text("Ground Control")
                .font(Theme.Font.make(.xl, .semibold))
                .tracking(-0.2)
                .foregroundStyle(Theme.Color.text)
                .lineLimit(1)
            GConnectionDot()
            Spacer(minLength: Theme.Space.s1)
            GIconButton(GSymbol.plus, label: "New session", size: .sm, variant: .accent) {
                shell.requestNewSession()
            }
        }
        .padding(.leading, Theme.Space.s4)
        .padding(.trailing, Theme.Space.s3)
        .frame(height: Theme.Layout.topBarHeight)
    }

    private var destinations: some View {
        VStack(spacing: 2) {
            destination(.sessions, label: "Sessions", icon: GSymbol.sessions, badge: permissions.requests.count)
            destination(.schedules, label: "Schedules", icon: GSymbol.schedules, badge: 0)
        }
        .padding(.horizontal, Theme.Space.s2)
        .padding(.top, Theme.Space.s1)
        .padding(.bottom, Theme.Space.s2)
    }

    private func destination(_ section: ShellSection, label: String, icon: String, badge: Int) -> some View {
        let selected = shell.section == section && shell.path.isEmpty
        return SidebarRow(selected: selected, minHeight: 44) {
            shell.select(section)
        } content: {
            GIcon(icon, size: 14, weight: selected ? .semibold : .medium)
                .foregroundStyle(selected ? Theme.Color.text : Theme.Color.textMute)
                .frame(width: 22)
            Text(label)
                .font(Theme.Font.make(.base, selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.Color.text : Theme.Color.textDim)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s1)
            if badge > 0 {
                GCountBadge(count: badge, tone: .warn)
            }
        }
        .accessibilityLabel(badge > 0 ? "\(label), \(badge) waiting" : label)
    }

    private var sessionList: some View {
        let waiting = Array(store.sessions.filter(needsYou).prefix(Self.sessionLimit))
        let recent = Array(store.sessions.filter { !needsYou($0) }.prefix(max(0, Self.sessionLimit - waiting.count)))
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if !waiting.isEmpty {
                    sectionLabel("Needs you", count: waiting.count, tone: .warn)
                    ForEach(waiting) { sessionRow($0) }
                }
                if !recent.isEmpty {
                    sectionLabel("Recent", count: nil, tone: .neutral)
                        .padding(.top, waiting.isEmpty ? 0 : Theme.Space.s3)
                    ForEach(recent) { sessionRow($0) }
                }
                if store.loaded && store.sessions.isEmpty {
                    Text("No sessions yet")
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textFaint)
                        .padding(.horizontal, Theme.Space.s3)
                        .padding(.top, Theme.Space.s2)
                }
            }
            .padding(.horizontal, Theme.Space.s2)
            .padding(.top, Theme.Space.s2)
            .padding(.bottom, Theme.Space.s4)
            .animation(Theme.Motion.list, value: (waiting + recent).map(\.id))
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .top) { GDivider() }
    }

    private func sessionRow(_ session: RemoteSessionSummary) -> some View {
        let selected = shell.section == .sessions && shell.path.last == .session(session.id)
        let style = GStatusStyle(
            status: needsYou(session) ? .awaitingPermission : session.status,
            mode: session.mode,
            pendingToolName: permissions.requests(for: session.id).first?.toolName
        )
        return SidebarRow(selected: selected, minHeight: 40) {
            shell.openSession(session.id)
        } content: {
            GDot(color: style.tone.dot, ring: style.pulse ? style.tone.soft : nil, pulse: style.pulse)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(session.displayTitle)
                .font(Theme.Font.make(.md, selected ? .semibold : .regular))
                .foregroundStyle(selected ? Theme.Color.text : Theme.Color.textDim)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s1)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(RelativeTime.past(session.updatedDate, now: context.date))
                    .font(Theme.Font.xs)
                    .foregroundStyle(Theme.Color.textMute)
                    .lineLimit(1)
            }
            .fixedSize()
        }
        .accessibilityLabel("\(session.displayTitle), \(style.label)")
    }

    private var footer: some View {
        let selected = shell.section == .settings
        return VStack(spacing: 0) {
            GDivider()
            SidebarRow(selected: selected, minHeight: 52) {
                shell.select(.settings)
            } content: {
                GIcon(GSymbol.mac, size: 14, weight: .medium)
                    .foregroundStyle(Theme.Color.accent)
                    .frame(width: 32, height: 32)
                    .background(Theme.Color.accentSoft, in: RoundedRectangle(cornerRadius: Self.rowRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: Self.rowRadius)
                            .strokeBorder(Theme.Color.accentBorder, lineWidth: Theme.Layout.hairline)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(pairing.pairing?.displayName ?? "Your Mac")
                        .font(Theme.Font.make(.base, .semibold))
                        .foregroundStyle(Theme.Color.text)
                        .lineLimit(1)
                    Text(phaseText)
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                }
                Spacer(minLength: Theme.Space.s1)
                GIcon(GSymbol.gear, size: 13, weight: .medium)
                    .foregroundStyle(Theme.Color.textMute)
            }
            .accessibilityLabel("Settings, \(pairing.pairing?.displayName ?? "Your Mac"), \(phaseText)")
            .padding(.horizontal, Theme.Space.s2)
            .padding(.vertical, Theme.Space.s2)
        }
    }

    private var phaseText: String {
        switch stream.phase {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .reconnecting: "Reconnecting"
        case .idle: "Offline"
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
        .padding(.horizontal, Theme.Space.s3)
        .padding(.top, Theme.Space.s2)
        .padding(.bottom, Theme.Space.s1)
    }
}

private struct SidebarRow<Content: View>: View {
    let selected: Bool
    let minHeight: CGFloat
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button + 2)
        Button(action: action) {
            HStack(spacing: Theme.Space.s3) {
                content()
            }
            .padding(.horizontal, Theme.Space.s3)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .background(selected ? Theme.Color.surface : Color.clear, in: shape)
            .overlay(shape.strokeBorder(selected ? Theme.Color.border : Color.clear, lineWidth: Theme.Layout.hairline))
            .contentShape(shape)
        }
        .buttonStyle(GRowPressStyle(radius: Theme.Radius.button + 2))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
