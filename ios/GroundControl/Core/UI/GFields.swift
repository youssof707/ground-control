import Inject
import SwiftUI
import UIKit

struct GFieldChrome: ViewModifier {
    var focused: Bool
    var invalid: Bool
    var minHeight: CGFloat = 42
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.field)
        let line = invalid ? Theme.Color.danger : (focused ? Theme.Color.accentBorder : Theme.Color.border)
        content
            .padding(.horizontal, 12)
            .frame(minHeight: minHeight)
            .background(enabled ? Theme.Color.surfaceLow : Theme.Color.bg, in: shape)
            .overlay(shape.strokeBorder(line, lineWidth: focused ? 1 : Theme.Layout.hairline))
            .animation(Theme.Motion.fast, value: focused)
    }
}

extension View {
    func gFieldChrome(focused: Bool, invalid: Bool = false, minHeight: CGFloat = 42) -> some View {
        modifier(GFieldChrome(focused: focused, invalid: invalid, minHeight: minHeight))
    }
}

struct GFieldLabel: View {
    let text: String?

    init(_ text: String?) {
        self.text = text
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            if let text {
                Text(text)
                    .font(Theme.Font.make(.sm, .medium))
                    .foregroundStyle(Theme.Color.textDim)
            }
        }
        .enableInjection()
    }
}

struct GTextField: View {
    let placeholder: String
    @Binding var text: String
    var label: String?
    var invalid: Bool
    var mono: Bool
    var keyboard: UIKeyboardType
    var capitalization: TextInputAutocapitalization
    var autocorrect: Bool
    var submitLabel: SubmitLabel
    var onSubmit: (() -> Void)?
    @FocusState private var focused: Bool

    init(
        _ placeholder: String,
        text: Binding<String>,
        label: String? = nil,
        invalid: Bool = false,
        mono: Bool = false,
        keyboard: UIKeyboardType = .default,
        capitalization: TextInputAutocapitalization = .sentences,
        autocorrect: Bool = true,
        submitLabel: SubmitLabel = .done,
        onSubmit: (() -> Void)? = nil
    ) {
        self.placeholder = placeholder
        _text = text
        self.label = label
        self.invalid = invalid
        self.mono = mono
        self.keyboard = keyboard
        self.capitalization = capitalization
        self.autocorrect = autocorrect
        self.submitLabel = submitLabel
        self.onSubmit = onSubmit
    }

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GFieldLabel(label)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.Color.textFaint))
                .textFieldStyle(.plain)
                .font(mono ? Theme.Font.mono(14) : Theme.Font.input)
                .foregroundStyle(Theme.Color.text)
                .tint(Theme.Color.accent)
                .keyboardType(keyboard)
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled(!autocorrect)
                .submitLabel(submitLabel)
                .focused($focused)
                .onSubmit { onSubmit?() }
                .gFieldChrome(focused: focused, invalid: invalid, minHeight: 44)
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
        }
        .enableInjection()
    }
}

struct GTextArea: View {
    let placeholder: String
    @Binding var text: String
    var label: String?
    var minLines: Int
    var maxLines: Int
    var invalid: Bool
    @FocusState private var focused: Bool

    init(
        _ placeholder: String,
        text: Binding<String>,
        label: String? = nil,
        minLines: Int = 3,
        maxLines: Int = 8,
        invalid: Bool = false
    ) {
        self.placeholder = placeholder
        _text = text
        self.label = label
        self.minLines = minLines
        self.maxLines = maxLines
        self.invalid = invalid
    }

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GFieldLabel(label)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.Color.textFaint), axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(minLines...max(minLines, maxLines))
                .font(Theme.Font.input)
                .lineSpacing(3)
                .foregroundStyle(Theme.Color.text)
                .tint(Theme.Color.accent)
                .focused($focused)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .gFieldChrome(focused: focused, invalid: invalid)
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
        }
        .enableInjection()
    }
}
