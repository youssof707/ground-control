import SwiftUI

struct GPressStyle: ButtonStyle {
    var pressedOpacity: Double = 0.6

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? pressedOpacity : 1)
            .animation(Theme.Motion.fast, value: configuration.isPressed)
    }
}

struct GRowPressStyle: ButtonStyle {
    var radius: CGFloat = Theme.Radius.card

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .fill(Theme.Color.sheen.opacity(configuration.isPressed ? 0.035 : 0))
                    .allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(Theme.Motion.fast, value: configuration.isPressed)
    }
}
