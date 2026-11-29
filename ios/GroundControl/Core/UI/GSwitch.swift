import SwiftUI

struct GSwitch: View {
    let isOn: Bool
    var disabled: Bool
    var error: Binding<String?>?
    let onChange: (Bool) async throws -> Void
    @State private var loading = false
    @State private var shown: Bool?

    init(isOn: Bool, disabled: Bool = false, error: Binding<String?>? = nil, onChange: @escaping (Bool) async throws -> Void) {
        self.isOn = isOn
        self.disabled = disabled
        self.error = error
        self.onChange = onChange
    }

    init(isOn: Binding<Bool>, disabled: Bool = false) {
        self.init(isOn: isOn.wrappedValue, disabled: disabled) { isOn.wrappedValue = $0 }
    }

    var body: some View {
        let on = shown ?? isOn
        Button {
            guard !loading else { return }
            loading = true
            error?.wrappedValue = nil
            let next = !isOn
            shown = next
            Task {
                do {
                    try await onChange(next)
                } catch {
                    self.error?.wrappedValue = GError.message(error)
                }
                shown = nil
                loading = false
            }
        } label: {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(on ? Theme.Color.accent : Theme.Color.surfaceHi)
                    .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.Color.border, lineWidth: Theme.Layout.hairline))
                ZStack {
                    Circle()
                        .fill(on ? Theme.Color.accentInk : Theme.Color.textDim)
                    if loading {
                        GSpinner(size: 9)
                            .foregroundStyle(on ? Theme.Color.accent : Theme.Color.surface)
                    }
                }
                .frame(width: 16, height: 16)
                .offset(x: on ? 18 : 3)
            }
            .frame(width: 37, height: 22)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled || loading)
        .opacity(disabled && !loading ? 0.5 : 1)
        .animation(Theme.Motion.fast, value: on)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(on ? "On" : "Off")
    }
}
