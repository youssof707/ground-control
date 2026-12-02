import Inject
import SwiftUI

@MainActor
enum GSheetMemory {
    static var fitted: [String: CGFloat] = [:]
}

struct GSheet<Content: View>: View {
    let title: String?
    let screenHeight: CGFloat
    let fullHeight: Bool
    let onFitted: (CGFloat) -> Void
    let onClose: () -> Void
    let content: Content
    @State private var applied: CGFloat
    @State private var settled = false
    @State private var headerHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    private static var largeOnlyRatio: CGFloat { 0.85 }

    init(
        title: String? = nil,
        screenHeight: CGFloat,
        initialHeight: CGFloat,
        fullHeight: Bool = false,
        onFitted: @escaping (CGFloat) -> Void = { _ in },
        onClose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.screenHeight = screenHeight
        self.fullHeight = fullHeight
        self.onFitted = onFitted
        self.onClose = onClose
        self.content = content()
        _applied = State(initialValue: initialHeight)
    }

    private var fits: Bool {
        screenHeight <= 0 || applied <= screenHeight * Self.largeOnlyRatio
    }

    private var detent: PresentationDetent {
        !fullHeight && fits ? .height(applied) : .large
    }

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: 0) {
            header
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { value in
                    headerHeight = value
                    fit()
                }
            ScrollView {
                content
                    .padding(.horizontal, Theme.Space.s4 + 2)
                    .padding(.top, Theme.Space.s1)
                    .padding(.bottom, Theme.Space.s5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { value in
                        contentHeight = value
                        fit()
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .gScreenStyle()
        .presentationDetents([detent])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Color.win)
        .enableInjection()
    }

    @ViewBuilder
    private var header: some View {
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
            .padding(.top, Theme.Space.s4)
            .padding(.bottom, Theme.Space.s1)
        } else {
            Color.clear.frame(height: Theme.Space.s5)
        }
    }

    private func fit() {
        guard !fullHeight, headerHeight > 0, contentHeight > 0 else { return }
        let target = ceil(headerHeight + contentHeight)
        guard abs(target - applied) >= 1 else {
            settled = true
            return
        }
        onFitted(target)
        guard settled else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                applied = target
                settled = true
            }
            return
        }
        withAnimation(Theme.Motion.spring) { applied = target }
    }
}

private struct GSheetPresenter<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let title: String?
    let fullHeight: Bool
    let build: (_ dismiss: @escaping () -> Void) -> SheetContent
    @Environment(GOverlayController.self) private var overlay: GOverlayController?
    @State private var id = UUID()
    @State private var screenHeight: CGFloat = 0

    private var memoryKey: String { title ?? "" }

    private var initialHeight: CGFloat {
        if let remembered = GSheetMemory.fitted[memoryKey] { return remembered }
        return screenHeight > 0 ? (screenHeight * 0.75).rounded() : 600
    }

    func body(content: Content) -> some View {
        let binding = $isPresented
        let close: () -> Void = { binding.wrappedValue = false }
        let key = memoryKey
        content
            .onGeometryChange(for: CGFloat.self) { proxy in
                (proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom).rounded()
            } action: { screenHeight = $0 }
            .sheet(isPresented: $isPresented) {
                GSheet(
                    title: title,
                    screenHeight: screenHeight,
                    initialHeight: initialHeight,
                    fullHeight: fullHeight,
                    onFitted: { GSheetMemory.fitted[key] = $0 },
                    onClose: close
                ) { build(close) }
            }
            .onChange(of: isPresented, initial: true) { _, value in
                if value { UIApplication.dismissKeyboard() }
                overlay?.trackSheet(id, presented: value)
            }
            .onDisappear { overlay?.trackSheet(id, presented: false) }
    }
}

extension View {
    func gSheet<Content: View>(
        isPresented: Binding<Bool>,
        title: String? = nil,
        fullHeight: Bool = false,
        @ViewBuilder content: @escaping (_ dismiss: @escaping () -> Void) -> Content
    ) -> some View {
        modifier(GSheetPresenter(isPresented: isPresented, title: title, fullHeight: fullHeight, build: content))
    }
}
