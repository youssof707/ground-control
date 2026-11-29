import SwiftUI

struct GScreen<Content: View>: View {
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        ZStack {
            Theme.Color.bg.ignoresSafeArea()
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .font(Theme.Font.base)
        .foregroundStyle(Theme.Color.text)
        .tint(Theme.Color.accent)
        .monospacedDigit()
        .dynamicTypeSize(.large)
        .preferredColorScheme(.dark)
    }
}

extension EnvironmentValues {
    @Entry var gScreenSize: CGSize = .zero
    @Entry var gOpenSettings: GAction = .none
}

extension UIApplication {
    static func dismissKeyboard() {
        shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

final class GAction: @unchecked Sendable {
    static let none = GAction {}

    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    func callAsFunction() {
        handler()
    }
}
