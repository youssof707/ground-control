import SwiftUI

struct GTopBar<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    let leading: Leading
    let trailing: Trailing
    @Environment(\.gPushed) private var pushed
    @Environment(\.dismiss) private var dismiss
    @Environment(ShellModel.self) private var shell: ShellModel?
    @State private var permissions = PermissionsStore.shared

    init(
        title: String,
        subtitle: String? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leading = leading()
        self.trailing = trailing()
    }

    private var showsBack: Bool {
        Leading.self == EmptyView.self && pushed
    }

    private var showsMenu: Bool {
        Leading.self == EmptyView.self && !pushed && shell != nil
    }

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            if Leading.self == EmptyView.self {
                if showsBack {
                    Button {
                        dismiss()
                    } label: {
                        GIcon(GSymbol.chevronLeft, size: 16)
                            .foregroundStyle(Theme.Color.textDim)
                            .frame(width: 40, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GPressStyle())
                    .accessibilityLabel("Back")
                    .padding(.leading, -8)
                } else if showsMenu, let shell {
                    let waiting = shell.section == .sessions ? 0 : permissions.requests.count
                    GIconButton(GSymbol.menu, label: waiting > 0 ? "Menu, \(waiting) waiting" : "Menu") {
                        shell.drawer.toggle()
                    }
                    .overlay(alignment: .topTrailing) {
                        if waiting > 0 {
                            GCountBadge(count: waiting, tone: .warn)
                                .offset(x: 3, y: 1)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                        }
                    }
                    .animation(Theme.Motion.spring, value: waiting)
                    .padding(.leading, -Theme.Space.s2)
                }
            } else {
                leading
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.Font.make(showsBack ? .lg : .xl, .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(Theme.Color.text)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.Font.make(.sm))
                        .foregroundStyle(Theme.Color.textMute)
                        .lineLimit(1)
                }
            }
            .padding(.leading, showsBack ? -4 : 0)
            Spacer(minLength: Theme.Space.s1)
            trailing
        }
        .padding(.leading, Theme.Space.s4)
        .padding(.trailing, Theme.Space.s2)
        .frame(height: Theme.Layout.topBarHeight)
        .frame(maxWidth: .infinity)
        .background(Theme.Color.bg.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { GDivider() }
    }
}

extension GTopBar where Leading == EmptyView, Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension GTopBar where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: trailing)
    }
}
