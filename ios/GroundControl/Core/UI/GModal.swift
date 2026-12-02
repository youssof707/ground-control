import Inject
import SwiftUI

struct GModal<Footer: View, Content: View>: View {
    let title: String?
    let meta: String?
    let onClose: () -> Void
    let footer: Footer
    let hasFooter: Bool
    let content: Content
    @Environment(\.gScreenSize) private var screen

    init(
        title: String? = nil,
        meta: String? = nil,
        onClose: @escaping () -> Void,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.meta = meta
        self.onClose = onClose
        self.hasFooter = Footer.self != EmptyView.self
        self.footer = footer()
        self.content = content()
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let limit = max(200, (screen.height > 0 ? screen.height : 800) * 0.86 - 150)
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.modal)
            VStack(spacing: 0) {
                if let title {
                    HStack(alignment: .top, spacing: Theme.Space.s3) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .font(Theme.Font.make(.lg, .semibold))
                                .foregroundStyle(Theme.Color.text)
                                .fixedSize(horizontal: false, vertical: true)
                            if let meta {
                                Text(meta)
                                    .font(Theme.Font.md)
                                    .foregroundStyle(Theme.Color.textMute)
                            }
                        }
                        .padding(.top, 8)
                        Spacer(minLength: 0)
                        GIconButton(GSymbol.xmark, label: "Close", action: onClose)
                    }
                    .padding(.leading, Theme.Space.s4)
                    .padding(.trailing, Theme.Space.s2)
                    .padding(.top, Theme.Space.s2)
                    .padding(.bottom, Theme.Space.s2)
                }
                GFitScroll(maxHeight: limit) {
                    content
                        .padding(.horizontal, Theme.Space.s4)
                        .padding(.top, title == nil ? Theme.Space.s4 : Theme.Space.s1)
                        .padding(.bottom, Theme.Space.s4)
                }
                if hasFooter {
                    footer
                        .padding(.horizontal, Theme.Space.s4)
                        .padding(.vertical, Theme.Space.s3)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .overlay(alignment: .top) { GDivider() }
                }
            }
            .frame(maxWidth: 440)
            .background(Theme.Color.win, in: shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .gShadow(Theme.Shadow.lg)
        }
        .enableInjection()
    }
}

extension GModal where Footer == EmptyView {
    init(title: String? = nil, meta: String? = nil, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(title: title, meta: meta, onClose: onClose, footer: { EmptyView() }, content: content)
    }
}

extension View {
    func gModal<Content: View>(
        isPresented: Binding<Bool>,
        title: String? = nil,
        meta: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(
            GPresenter(isPresented: isPresented, allowBackdrop: { true }) { close in
                AnyView(GModal(title: title, meta: meta, onClose: close, content: content))
            }
        )
    }
}
