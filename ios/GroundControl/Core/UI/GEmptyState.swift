import Inject
import SwiftUI

struct GEmptyState<Actions: View>: View {
    let icon: String
    let title: String
    var message: String?
    var tone: GTone
    let actions: Actions

    init(icon: String, title: String, message: String? = nil, tone: GTone = .neutral, @ViewBuilder actions: () -> Actions) {
        self.icon = icon
        self.title = title
        self.message = message
        self.tone = tone
        self.actions = actions()
    }

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            GIcon(icon, size: 18, weight: .medium)
                .foregroundStyle(tone == .neutral ? Theme.Color.textDim : tone.fg)
                .frame(width: 46, height: 46)
                .background(tone == .neutral ? Theme.Color.surface : tone.soft, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.card)
                        .strokeBorder(tone == .neutral ? Theme.Color.border : tone.border, lineWidth: Theme.Layout.hairline)
                )
                .padding(.bottom, Theme.Space.s1)
            Text(title)
                .font(Theme.Font.make(.lg, .semibold))
                .foregroundStyle(Theme.Color.text)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(Theme.Font.md)
                    .foregroundStyle(Theme.Color.textMute)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions
                .padding(.top, Theme.Space.s2)
        }
        .frame(maxWidth: 320)
        .padding(.horizontal, Theme.Space.s6)
        .frame(maxWidth: .infinity)
        .enableInjection()
    }
}

extension GEmptyState where Actions == EmptyView {
    init(icon: String, title: String, message: String? = nil, tone: GTone = .neutral) {
        self.init(icon: icon, title: title, message: message, tone: tone, actions: { EmptyView() })
    }
}

struct GLoadingState: View {
    var label: String?

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            GSpinner(size: 20)
                .foregroundStyle(Theme.Color.textMute)
            if let label {
                Text(label)
                    .font(Theme.Font.md)
                    .foregroundStyle(Theme.Color.textMute)
            }
        }
        .frame(maxWidth: .infinity)
        .enableInjection()
    }
}
