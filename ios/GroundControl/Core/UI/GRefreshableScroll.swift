import SwiftUI

struct GRefreshableScroll<Content: View>: View {
    let action: () async -> Void
    @ViewBuilder let content: () -> Content

    init(action: @escaping () async -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.action = action
        self.content = content
    }

    var body: some View {
        ScrollView {
            content()
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await action() }
    }
}
