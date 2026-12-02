import Inject
import SwiftUI

struct GFitScroll<Content: View>: View {
    let maxHeight: CGFloat
    var indicators: Bool
    @ViewBuilder var content: () -> Content
    @State private var height: CGFloat = 0

    init(maxHeight: CGFloat, indicators: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.maxHeight = maxHeight
        self.indicators = indicators
        self.content = content
    }

    @ObserveInjection var inject
    var body: some View {
        ScrollView {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(indicators ? .automatic : .hidden)
        .frame(height: min(height, maxHeight))
        .opacity(height > 0 ? 1 : 0)
        .enableInjection()
    }
}
