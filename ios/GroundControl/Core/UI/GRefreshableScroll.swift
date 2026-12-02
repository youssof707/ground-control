import Inject
import SwiftUI

struct GRefreshableScroll<Content: View>: View {
    let action: () async -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.gScrollsToTop) private var scrollsToTop
    @Environment(\.gScrollTopSignal) private var topSignal

    init(action: @escaping () async -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.action = action
        self.content = content
    }

    @ObserveInjection var inject
    var body: some View {
        ScrollView {
            content()
                .background(alignment: .topLeading) {
                    GScrollProbe(scrollsToTop: scrollsToTop, topSignal: topSignal)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await action() }
        .enableInjection()
    }
}
