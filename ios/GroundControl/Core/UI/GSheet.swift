import SwiftUI

struct GSheet<Content: View>: View {
    let title: String?
    let onClose: () -> Void
    let content: Content
    @State private var dragY: CGFloat = 0
    @Environment(\.gScreenSize) private var screen

    init(title: String? = nil, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.title = title
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        let limit = max(200, (screen.height > 0 ? screen.height : 800) * 0.9 - 80)
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Capsule()
                    .fill(Theme.Color.borderStrong)
                    .frame(width: 36, height: 4)
                    .padding(.top, 8)
                    .padding(.bottom, title == nil ? 12 : 2)
                if let title {
                    HStack {
                        Text(title)
                            .font(Theme.Font.make(.lg, .semibold))
                            .foregroundStyle(Theme.Color.text)
                        Spacer(minLength: 0)
                        GIconButton(GSymbol.xmark, label: "Close", action: onClose)
                    }
                    .padding(.leading, Theme.Space.s4 + 2)
                    .padding(.trailing, Theme.Space.s2)
                    .padding(.bottom, Theme.Space.s1)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(drag)
            GFitScroll(maxHeight: limit) {
                content
                    .padding(.horizontal, Theme.Space.s4 + 2)
                    .padding(.top, Theme.Space.s1)
                    .padding(.bottom, Theme.Space.s5)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.sheet, topTrailingRadius: Theme.Radius.sheet)
                .fill(Theme.Color.win)
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.sheet, topTrailingRadius: Theme.Radius.sheet)
                        .strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline)
                )
                .gShadow(Theme.Shadow.lg)
                .ignoresSafeArea(edges: .bottom)
        }
        .offset(y: dragY)
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { dragY = max(0, $0.translation.height) }
            .onEnded { value in
                if dragY > 110 || value.predictedEndTranslation.height > 320 {
                    onClose()
                } else {
                    withAnimation(Theme.Motion.spring) { dragY = 0 }
                }
            }
    }
}

extension View {
    func gSheet<Content: View>(
        isPresented: Binding<Bool>,
        title: String? = nil,
        @ViewBuilder content: @escaping (_ dismiss: @escaping () -> Void) -> Content
    ) -> some View {
        modifier(
            GPresenter(isPresented: isPresented, kind: .sheet, allowBackdrop: { true }) { close in
                AnyView(GSheet(title: title, onClose: close) { content(close) })
            }
        )
    }
}
