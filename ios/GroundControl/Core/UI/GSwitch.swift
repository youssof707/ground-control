import Inject
import SwiftUI

struct GSwitch: View {
    let isOn: Bool
    var disabled: Bool
    var error: Binding<String?>?
    let onChange: (Bool) async throws -> Void
    @State private var inFlight = false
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

    private var value: Bool { shown ?? isOn }

    @ObserveInjection var inject
    var body: some View {
        Toggle("", isOn: Binding(get: { value }, set: commit))
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(Theme.Color.accent)
            .disabled(disabled)
            .allowsHitTesting(!inFlight)
        .enableInjection()
    }

    private func commit(_ next: Bool) {
        guard !inFlight, next != value else { return }
        inFlight = true
        shown = next
        error?.wrappedValue = nil
        Task {
            do {
                try await onChange(next)
                shown = nil
            } catch {
                GHaptics.error()
                self.error?.wrappedValue = GError.message(error)
                withAnimation(Theme.Motion.spring) { shown = nil }
            }
            inFlight = false
        }
    }
}
