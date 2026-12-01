import SwiftUI

struct GPressFeel: ViewModifier {
    let pressed: Bool
    let scale: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed ? scale : 1)
            .animation(pressed ? Theme.Motion.press : Theme.Motion.pressRelease, value: pressed)
    }
}

extension View {
    func gPressFeel(_ pressed: Bool, scale: CGFloat) -> some View {
        modifier(GPressFeel(pressed: pressed, scale: scale))
    }
}

struct GPressStyle: ButtonStyle {
    var pressedOpacity: Double = 0.75

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? pressedOpacity : 1)
            .gPressFeel(configuration.isPressed, scale: 0.96)
    }
}

struct GRowPressStyle: ButtonStyle {
    var radius: CGFloat = Theme.Radius.card
    var scales = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .fill(Theme.Color.sheen.opacity(configuration.isPressed ? (scales ? 0.035 : 0.06) : 0))
                    .allowsHitTesting(false)
            }
            .gPressFeel(configuration.isPressed, scale: scales ? 0.98 : 1)
    }
}
