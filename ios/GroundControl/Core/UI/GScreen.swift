import Inject
import SwiftUI

struct GScreen<Content: View>: View {
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    @ObserveInjection var inject
    var body: some View {
        ZStack {
            Theme.Color.bg.ignoresSafeArea()
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gScreenStyle()
        .enableInjection()
    }
}

extension View {
    func gScreenStyle() -> some View {
        font(Theme.Font.base)
            .foregroundStyle(Theme.Color.text)
            .tint(Theme.Color.accent)
            .monospacedDigit()
            .dynamicTypeSize(.large)
            .preferredColorScheme(.dark)
    }
}

extension EnvironmentValues {
    @Entry var gScreenSize: CGSize = .zero
    @Entry var gPushed = false
}

extension UIApplication {
    static func dismissKeyboard() {
        shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
