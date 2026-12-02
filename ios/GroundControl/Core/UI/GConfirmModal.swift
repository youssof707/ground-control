import Inject
import SwiftUI
import Observation

@MainActor
@Observable
final class GBusyFlag {
    var value = false
}

struct GConfirmModal: View {
    let title: String
    let message: String?
    var confirmLabel: String
    var cancelLabel: String
    var destructive: Bool
    var icon: String
    let flag: GBusyFlag
    let onClose: () -> Void
    let onConfirm: () async throws -> Void
    @State private var error: String?

    init(
        title: String,
        message: String? = nil,
        confirmLabel: String = "Confirm",
        cancelLabel: String = "Cancel",
        destructive: Bool = true,
        icon: String = GSymbol.warning,
        flag: GBusyFlag? = nil,
        onClose: @escaping () -> Void,
        onConfirm: @escaping () async throws -> Void
    ) {
        self.title = title
        self.message = message
        self.confirmLabel = confirmLabel
        self.cancelLabel = cancelLabel
        self.destructive = destructive
        self.icon = icon
        self.flag = flag ?? GBusyFlag()
        self.onClose = onClose
        self.onConfirm = onConfirm
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let tone: GTone = destructive ? .danger : .accent
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.modal)
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: Theme.Space.s3) {
                    GIcon(icon, size: 13)
                        .foregroundStyle(tone.fg)
                        .frame(width: 32, height: 32)
                        .background(tone.soft, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.button)
                                .strokeBorder(tone.border, lineWidth: Theme.Layout.hairline)
                        )
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title)
                            .font(Theme.Font.make(.lg, .semibold))
                            .foregroundStyle(Theme.Color.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if let message {
                            Text(message)
                                .font(Theme.Font.md)
                                .foregroundStyle(Theme.Color.textDim)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.Space.s4)
                .padding(.top, Theme.Space.s4)
                if error != nil {
                    GInlineError(error)
                        .padding(.horizontal, Theme.Space.s4)
                        .padding(.top, Theme.Space.s3)
                }
                VStack(spacing: Theme.Space.s2) {
                    GButton(confirmLabel, variant: destructive ? .danger : .primary, full: true, error: $error) {
                        flag.value = true
                        defer { flag.value = false }
                        try await onConfirm()
                        onClose()
                    }
                    GButton(cancelLabel, full: true, disabled: flag.value, action: { onClose() })
                }
                .padding(Theme.Space.s4)
                .padding(.top, Theme.Space.s1)
            }
            .frame(maxWidth: 400)
            .background(Theme.Color.win, in: shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
            .gShadow(Theme.Shadow.lg)
            .animation(Theme.Motion.spring, value: error)
            .onAppear { if destructive { GHaptics.warning() } }
        }
        .enableInjection()
    }
}

extension View {
    func gConfirm(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        confirmLabel: String = "Confirm",
        cancelLabel: String = "Cancel",
        destructive: Bool = true,
        onConfirm: @escaping () async throws -> Void
    ) -> some View {
        modifier(GConfirmPresenter(
            isPresented: isPresented,
            title: title,
            message: message,
            confirmLabel: confirmLabel,
            cancelLabel: cancelLabel,
            destructive: destructive,
            onConfirm: onConfirm
        ))
    }
}

struct GConfirmPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String?
    let confirmLabel: String
    let cancelLabel: String
    let destructive: Bool
    let onConfirm: () async throws -> Void
    @State private var flag = GBusyFlag()

    func body(content: Content) -> some View {
        let flag = flag
        let title = title
        let message = message
        let confirmLabel = confirmLabel
        let cancelLabel = cancelLabel
        let destructive = destructive
        let onConfirm = onConfirm
        content.modifier(
            GPresenter(isPresented: $isPresented, allowBackdrop: { !flag.value }) { close in
                AnyView(
                    GConfirmModal(
                        title: title,
                        message: message,
                        confirmLabel: confirmLabel,
                        cancelLabel: cancelLabel,
                        destructive: destructive,
                        flag: flag,
                        onClose: close,
                        onConfirm: onConfirm
                    )
                )
            }
        )
    }
}
