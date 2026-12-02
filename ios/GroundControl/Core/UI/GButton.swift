import Inject
import SwiftUI

enum GButtonVariant { case primary, secondary, ghost, danger, warn }
enum GButtonSize { case sm, md, lg }

struct GButton: View {
    let title: String
    var icon: String?
    var variant: GButtonVariant
    var size: GButtonSize
    var full: Bool
    var loading: Bool?
    var disabled: Bool
    var error: Binding<String?>?
    let action: () async throws -> Void
    @State private var tracking = false

    init(
        _ title: String,
        icon: String? = nil,
        variant: GButtonVariant = .secondary,
        size: GButtonSize = .md,
        full: Bool = false,
        loading: Bool? = nil,
        disabled: Bool = false,
        error: Binding<String?>? = nil,
        action: @escaping () async throws -> Void
    ) {
        self.title = title
        self.icon = icon
        self.variant = variant
        self.size = size
        self.full = full
        self.loading = loading
        self.disabled = disabled
        self.error = error
        self.action = action
    }

    private var busy: Bool { loading ?? tracking }

    @ObserveInjection var inject
    var body: some View {
        Button(action: run) {
            HStack(spacing: size == .lg ? 9 : 7) {
                if busy {
                    GSpinner(size: size == .lg ? 15 : 12)
                } else if let icon {
                    GIcon(icon, size: size == .sm ? 10.5 : 12)
                }
                Text(title)
                    .lineLimit(1)
            }
        }
        .buttonStyle(GButtonStyle(variant: variant, size: size, full: full))
        .disabled(disabled || busy)
        .opacity(busy ? 0.85 : (disabled ? 0.5 : 1))
        .animation(Theme.Motion.fast, value: busy)
        .animation(Theme.Motion.fast, value: disabled)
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

struct GButtonStyle: ButtonStyle {
    let variant: GButtonVariant
    let size: GButtonSize
    let full: Bool

    func makeBody(configuration: Configuration) -> some View {
        GButtonChrome(configuration: configuration, variant: variant, size: size, full: full)
    }

    struct GButtonChrome: View {
        let configuration: ButtonStyleConfiguration
        let variant: GButtonVariant
        let size: GButtonSize
        let full: Bool

        private var height: CGFloat {
            switch size {
            case .sm: 32
            case .md: 40
            case .lg: 48
            }
        }

        private var padding: CGFloat {
            switch size {
            case .sm: 12
            case .md: 14
            case .lg: 18
            }
        }

        private var foreground: Color {
            switch variant {
            case .primary, .warn: Theme.Color.accentInk
            case .secondary: Theme.Color.text
            case .ghost: configuration.isPressed ? Theme.Color.text : Theme.Color.textDim
            case .danger: Theme.Color.onDanger
            }
        }

        private var background: Color {
            let pressed = configuration.isPressed
            switch variant {
            case .primary: return pressed ? Theme.Color.accentHi : Theme.Color.accent
            case .warn: return pressed ? Theme.Color.warnHi : Theme.Color.warn
            case .secondary: return pressed ? Theme.Color.surfaceHi : Theme.Color.surface
            case .ghost: return pressed ? Theme.Color.surface : .clear
            case .danger: return pressed ? Theme.Color.dangerHi : Theme.Color.danger
            }
        }

        private var border: Color {
            switch variant {
            case .secondary: configuration.isPressed ? Theme.Color.borderStrong : Theme.Color.border
            default: .clear
            }
        }

        @ObserveInjection var inject
        var body: some View {
            Group {
                let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
                configuration.label
                    .font(Theme.Font.make(size == .sm ? .sm : (size == .lg ? .base : .md), .medium))
                    .foregroundStyle(foreground)
                    .padding(.horizontal, padding)
                    .frame(maxWidth: full ? .infinity : nil)
                    .frame(height: height)
                    .background(background, in: shape)
                    .overlay(shape.strokeBorder(border, lineWidth: Theme.Layout.hairline))
                    .contentShape(shape)
                    .animation(Theme.Motion.fast, value: configuration.isPressed)
                    .gPressFeel(configuration.isPressed, scale: 0.97)
            }
            .enableInjection()
        }
    }
}
