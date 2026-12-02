import Inject
import SwiftUI

enum GCardPadding { case none, sm, md }

struct GCard<Actions: View, Content: View>: View {
    let title: String?
    var padding: GCardPadding
    var tone: Color?
    var busy: Bool
    let hasActions: Bool
    let actions: Actions
    let content: Content

    init(
        title: String? = nil,
        padding: GCardPadding = .md,
        tone: Color? = nil,
        busy: Bool = false,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.padding = padding
        self.tone = tone
        self.busy = busy
        self.hasActions = Actions.self != EmptyView.self
        self.actions = actions()
        self.content = content()
    }

    private var inset: CGFloat {
        switch padding {
        case .none: 0
        case .sm: Theme.Space.s3
        case .md: 14
        }
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
            VStack(spacing: 0) {
                if title != nil || hasActions {
                    HStack(spacing: Theme.Space.s2) {
                        if let title {
                            Text(title)
                                .font(Theme.Font.make(.xs, .semibold))
                                .tracking(0.8)
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.Color.textMute)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        actions
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Theme.Color.borderSoft).frame(height: Theme.Layout.hairline)
                    }
                }
                content
                    .padding(inset)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.Color.surface, in: shape)
            .overlay(shape.strokeBorder(tone ?? Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .clipShape(shape)
            .opacity(busy ? 0.6 : 1)
            .animation(Theme.Motion.fast, value: busy)
        }
        .enableInjection()
    }
}

extension GCard where Actions == EmptyView {
    init(
        title: String? = nil,
        padding: GCardPadding = .md,
        tone: Color? = nil,
        busy: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title: title, padding: padding, tone: tone, busy: busy, actions: { EmptyView() }, content: content)
    }
}

struct GDivider: View {
    @ObserveInjection var inject
    var body: some View {
        Rectangle().fill(Theme.Color.borderSoft).frame(height: Theme.Layout.hairline)
        .enableInjection()
    }
}

struct GFlushRow: ViewModifier {
    var accent: Color?
    var tinted: Bool
    var divider: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.Space.s4)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    Theme.Color.surface
                    if let accent, tinted {
                        accent.opacity(0.06)
                    }
                }
            }
            .overlay(alignment: .leading) {
                if let accent {
                    Rectangle().fill(accent).frame(width: 3)
                }
            }
            .overlay(alignment: .bottom) {
                if divider {
                    GDivider().padding(.leading, Theme.Space.s4)
                }
            }
            .contentShape(Rectangle())
    }
}

extension View {
    func gFlushRow(accent: Color? = nil, tinted: Bool = false, divider: Bool) -> some View {
        modifier(GFlushRow(accent: accent, tinted: tinted, divider: divider))
    }
}
