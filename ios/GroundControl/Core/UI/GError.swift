import Inject
import SwiftUI

enum GError {
    static func message(_ error: Error, fallback: String = "Something went wrong.") -> String {
        if let localized = error as? LocalizedError, let text = localized.errorDescription, !text.isEmpty {
            return text
        }
        return fallback
    }
}

struct GInlineError: View {
    let message: String?

    init(_ message: String?) {
        self.message = message
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            if let message, !message.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    GIcon(GSymbol.warning, size: 11)
                        .foregroundStyle(Theme.Color.danger)
                    Text(message)
                        .font(Theme.Font.make(.md))
                        .foregroundStyle(Theme.Color.danger)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.Space.s3)
                .padding(.vertical, 10)
                .background(Theme.Color.dangerSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .strokeBorder(Theme.Color.dangerBorder, lineWidth: Theme.Layout.hairline)
                )
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .enableInjection()
    }
}
