import Inject
import SwiftUI

enum GOptionIndicator { case radio, checkbox, check }

struct GOptionRow<Detail: View>: View {
    let title: String
    var subtitle: String?
    var mono: Bool
    var selected: Bool
    var indicator: GOptionIndicator
    var tone: GTone
    var disabled: Bool
    let detail: Detail
    let action: () -> Void

    init(
        _ title: String,
        subtitle: String? = nil,
        mono: Bool = false,
        selected: Bool,
        indicator: GOptionIndicator = .radio,
        tone: GTone = .accent,
        disabled: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder detail: () -> Detail
    ) {
        self.title = title
        self.subtitle = subtitle
        self.mono = mono
        self.selected = selected
        self.indicator = indicator
        self.tone = tone
        self.disabled = disabled
        self.action = action
        self.detail = detail()
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.button + 2)
            Button(action: action) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: Theme.Space.s3) {
                        mark
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title)
                                .font(mono ? Theme.Font.mono(13, .medium) : Theme.Font.make(.base, .medium))
                                .foregroundStyle(Theme.Color.text)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            if let subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(Theme.Font.make(.sm))
                                    .foregroundStyle(Theme.Color.textMute)
                                    .multilineTextAlignment(.leading)
                                    .lineSpacing(1.5)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    detail
                }
                .padding(.horizontal, Theme.Space.s3)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? tone.soft : Theme.Color.surfaceLow, in: shape)
                .overlay(shape.strokeBorder(selected ? tone.border : Theme.Color.borderSoft, lineWidth: selected ? 1 : Theme.Layout.hairline))
                .contentShape(shape)
            }
            .buttonStyle(GRowPressStyle(radius: Theme.Radius.button + 2))
            .disabled(disabled)
            .opacity(disabled ? 0.5 : 1)
            .animation(Theme.Motion.fast, value: selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
        .enableInjection()
    }

    @ViewBuilder
    private var mark: some View {
        switch indicator {
        case .radio:
            ZStack {
                Circle().strokeBorder(selected ? tone.fg : Theme.Color.borderStrong, lineWidth: 1.5)
                if selected { Circle().fill(tone.fg).frame(width: 8, height: 8) }
            }
            .frame(width: 18, height: 18)
        case .checkbox:
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(selected ? tone.fg : Color.clear)
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(selected ? tone.fg : Theme.Color.borderStrong, lineWidth: 1.5)
                if selected { GIcon(GSymbol.check, size: 10, weight: .bold).foregroundStyle(Theme.Color.accentInk) }
            }
            .frame(width: 18, height: 18)
        case .check:
            ZStack {
                if selected { GIcon(GSymbol.check, size: 12, weight: .bold).foregroundStyle(tone.fg) }
            }
            .frame(width: 18, height: 18)
        }
    }
}

extension GOptionRow where Detail == EmptyView {
    init(
        _ title: String,
        subtitle: String? = nil,
        mono: Bool = false,
        selected: Bool,
        indicator: GOptionIndicator = .radio,
        tone: GTone = .accent,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            title, subtitle: subtitle, mono: mono, selected: selected, indicator: indicator,
            tone: tone, disabled: disabled, action: action, detail: { EmptyView() }
        )
    }
}
