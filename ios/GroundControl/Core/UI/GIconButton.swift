import Inject
import SwiftUI

enum GIconButtonSize { case sm, md }
enum GIconButtonVariant { case ghost, outline, accent, danger }

struct GIconButton: View {
    let icon: String
    let label: String
    var size: GIconButtonSize
    var variant: GIconButtonVariant
    var loading: Bool
    var active: Bool
    var disabled: Bool
    var error: Binding<String?>?
    let action: () async throws -> Void
    @State private var tracking = false

    init(
        _ icon: String,
        label: String,
        size: GIconButtonSize = .md,
        variant: GIconButtonVariant = .ghost,
        loading: Bool = false,
        active: Bool = false,
        disabled: Bool = false,
        error: Binding<String?>? = nil,
        action: @escaping () async throws -> Void
    ) {
        self.icon = icon
        self.label = label
        self.size = size
        self.variant = variant
        self.loading = loading
        self.active = active
        self.disabled = disabled
        self.error = error
        self.action = action
    }

    private var busy: Bool { loading || tracking }

    @ObserveInjection var inject
    var body: some View {
        Button(action: run) {
            if busy {
                GSpinner(size: 13)
            } else {
                GIcon(icon, size: size == .sm ? 12 : 14)
            }
        }
        .buttonStyle(GIconButtonStyle(size: size, variant: variant, active: active, disabled: disabled))
        .disabled(disabled || busy)
        .animation(Theme.Motion.fast, value: busy)
        .accessibilityLabel(label)
        .enableInjection()
    }

    private func run() {
        guard !busy else { return }
        error?.wrappedValue = nil
        tracking = true
        Task {
            do {
                try await action()
            } catch {
                self.error?.wrappedValue = GError.message(error)
            }
            tracking = false
        }
    }
}

struct GIconButtonStyle: ButtonStyle {
    let size: GIconButtonSize
    let variant: GIconButtonVariant
    let active: Bool
    var disabled: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let dim: CGFloat = size == .sm ? 32 : 38
        let lit = configuration.isPressed || active
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
        return configuration.label
            .foregroundStyle(foreground(lit))
            .frame(width: dim, height: dim)
            .background(background(lit, pressed: configuration.isPressed), in: shape)
            .overlay(shape.strokeBorder(borderColor, lineWidth: Theme.Layout.hairline))
            .contentShape(shape)
            .opacity(disabled ? 0.45 : 1)
            .animation(Theme.Motion.fast, value: lit)
            .animation(Theme.Motion.fast, value: disabled)
            .gPressFeel(configuration.isPressed, scale: 0.92)
    }

    private func foreground(_ lit: Bool) -> Color {
        switch variant {
        case .accent: Theme.Color.accentInk
        case .danger: Theme.Color.danger
        case .ghost, .outline: lit ? Theme.Color.text : Theme.Color.textDim
        }
    }

    private func background(_ lit: Bool, pressed: Bool) -> Color {
        switch variant {
        case .accent: pressed ? Theme.Color.accentHi : Theme.Color.accent
        case .danger: pressed ? Theme.Color.danger.opacity(0.24) : Theme.Color.dangerSoft
        case .outline: lit ? Theme.Color.surfaceHi : Theme.Color.surface
        case .ghost: lit ? Theme.Color.surface : .clear
        }
    }

    private var borderColor: Color {
        switch variant {
        case .outline: Theme.Color.border
        case .danger: Theme.Color.dangerBorder
        default: .clear
        }
    }
}
