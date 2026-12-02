import Inject
import SwiftUI

struct GTopBar<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    var onTitleTap: (() -> Void)?
    var divider: Bool
    let leading: Leading
    let trailing: Trailing
    @Environment(\.gPushed) private var pushed
    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        subtitle: String? = nil,
        onTitleTap: (() -> Void)? = nil,
        divider: Bool = true,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onTitleTap = onTitleTap
        self.divider = divider
        self.leading = leading()
        self.trailing = trailing()
    }

    private var showsBack: Bool {
        Leading.self == EmptyView.self && pushed
    }

    @ObserveInjection var inject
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
                }
            } else {
                leading
            }
            titleBlock
            Spacer(minLength: Theme.Space.s1)
            trailing
        }
        .padding(.leading, Theme.Space.s4)
        .padding(.trailing, Theme.Space.s2)
        .frame(height: Theme.Layout.topBarHeight)
        .frame(maxWidth: .infinity)
        .background(Theme.Color.bg.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            if divider { GDivider() }
        }
        .enableInjection()
    }

    @ViewBuilder
    private var titleBlock: some View {
        if let onTitleTap {
            Button(action: onTitleTap) {
                titleText
                    .contentShape(Rectangle())
            }
            .buttonStyle(GPressStyle(pressedOpacity: 0.6))
            .accessibilityHint("Double tap to rename")
        } else {
            titleText
        }
    }

    private var titleText: some View {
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
    }
}

extension GTopBar where Leading == EmptyView, Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension GTopBar where Leading == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        onTitleTap: (() -> Void)? = nil,
        divider: Bool = true,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            onTitleTap: onTitleTap,
            divider: divider,
            leading: { EmptyView() },
            trailing: trailing
        )
    }
}
