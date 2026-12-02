import Inject
import SwiftUI

struct GOption<Value: Hashable>: Identifiable {
    var value: Value
    var label: String
    var icon: String?
    var disabled: Bool = false
    var id: Value { value }

    init(_ value: Value, _ label: String, icon: String? = nil, disabled: Bool = false) {
        self.value = value
        self.label = label
        self.icon = icon
        self.disabled = disabled
    }
}

struct GSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [GOption<Value>]
    @Namespace private var ns

    init(selection: Binding<Value>, options: [GOption<Value>]) {
        _selection = selection
        self.options = options
    }

    @ObserveInjection var inject
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let on = option.value == selection
                Button {
                    guard option.value != selection else { return }
                    GHaptics.selection()
                    withAnimation(Theme.Motion.spring) { selection = option.value }
                } label: {
                    HStack(spacing: 6) {
                        if let icon = option.icon { GIcon(icon, size: 11) }
                        Text(option.label)
                            .font(Theme.Font.make(.md, on ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(on ? Theme.Color.text : Theme.Color.textMute)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: Theme.Radius.sm)
                                .fill(Theme.Color.surfaceHi)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.Radius.sm)
                                        .strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline)
                                )
                                .matchedGeometryEffect(id: "segment", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(GPressStyle(pressedOpacity: 0.85))
                .disabled(option.disabled)
            }
        }
        .padding(2)
        .background(Theme.Color.surfaceLow, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.button)
                .strokeBorder(Theme.Color.borderSoft, lineWidth: Theme.Layout.hairline)
        )
        .animation(Theme.Motion.spring, value: selection)
        .enableInjection()
    }
}
