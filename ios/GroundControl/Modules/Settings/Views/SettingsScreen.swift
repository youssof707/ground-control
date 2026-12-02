import Inject
import SwiftUI

struct SettingsScreen: View {
    @State private var pairing = PairingStore.shared
    @State private var stream = EventStream.shared
    @State private var info: RemoteInfo?
    @State private var infoError: String?
    @State private var confirmUnpair = false
    @Environment(ShellModel.self) private var shell

    @ObserveInjection var inject
    var body: some View {
        VStack(spacing: 0) {
            GTopBar(title: "Settings")
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s4) {
                    if let current = pairing.pairing {
                        macCard(current)
                        connectionCard
                        sessionsCard
                        pairingCard(current)
                    }
                    Text(appVersion)
                        .font(Theme.Font.mono(11))
                        .foregroundStyle(Theme.Color.textFaint)
                        .frame(maxWidth: .infinity)
                        .padding(.top, Theme.Space.s2)
                }
                .padding(Theme.Space.s3)
                .padding(.bottom, Theme.Space.s6)
            }
        }
        .task(id: pairing.pairing?.token) { await loadInfo() }
        .gConfirm(
            isPresented: $confirmUnpair,
            title: "Unpair from \(pairing.pairing?.displayName ?? "your Mac")?",
            message: "This iPhone will stop receiving updates. To reconnect, scan the pairing code in Ground Control settings again.",
            confirmLabel: "Unpair"
        ) {
            EventStream.shared.stop()
            pairing.unpair()
        }
        .enableInjection()
    }

    private func macCard(_ current: Pairing) -> some View {
        GCard(title: "Connected Mac") {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                HStack(spacing: Theme.Space.s3) {
                    GIcon(GSymbol.mac, size: 16, weight: .medium)
                        .foregroundStyle(Theme.Color.accent)
                        .frame(width: 38, height: 38)
                        .background(Theme.Color.accentSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.button + 2))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.button + 2)
                                .strokeBorder(Theme.Color.accentBorder, lineWidth: Theme.Layout.hairline)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(info?.name ?? current.displayName)
                            .font(Theme.Font.make(.lg, .semibold))
                            .foregroundStyle(Theme.Color.text)
                            .lineLimit(1)
                        Text(current.address)
                            .font(Theme.Font.mono(12))
                            .foregroundStyle(Theme.Color.textMute)
                            .textSelection(.enabled)
                    }
                }
                GDivider()
                row("Tailscale IP", info?.tailnetIp ?? current.host, mono: true)
                row("Ground Control", info.map { "v\($0.version)" } ?? (infoError == nil ? "..." : "Unknown"), mono: true)
            }
            .animation(Theme.Motion.overlay, value: info?.version)
            .animation(Theme.Motion.overlay, value: infoError)
        }
    }

    private var connectionCard: some View {
        GCard(title: "Connection") {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                HStack(spacing: Theme.Space.s2) {
                    GConnectionDot()
                    Text(statusText)
                        .font(Theme.Font.make(.base, .medium))
                        .foregroundStyle(Theme.Color.text)
                    Spacer(minLength: 0)
                    if let since = stream.connectedAt, stream.phase == .connected {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text("since \(RelativeTime.past(since, now: context.date))")
                                .font(Theme.Font.sm)
                                .foregroundStyle(Theme.Color.textMute)
                        }
                    }
                }
                if stream.phase != .connected, let error = stream.lastError {
                    Text(error)
                        .font(Theme.Font.sm)
                        .foregroundStyle(Theme.Color.textMute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                GButton("Reconnect", icon: GSymbol.refresh, size: .sm, disabled: pairing.client == nil) {
                    guard let client = pairing.client else { return }
                    EventStream.shared.restart(client: client)
                    await loadInfo()
                }
            }
        }
    }

    private var sessionsCard: some View {
        GCard(title: "Sessions") {
            Button {
                shell.push(.recentlyDeleted)
            } label: {
                HStack(spacing: Theme.Space.s3) {
                    GIcon(GSymbol.trash, size: 13, weight: .medium)
                        .foregroundStyle(Theme.Color.textMute)
                    Text("Recently deleted")
                        .font(Theme.Font.make(.base, .medium))
                        .foregroundStyle(Theme.Color.text)
                    Spacer(minLength: Theme.Space.s3)
                    GIcon(GSymbol.chevronRight, size: 11, weight: .semibold)
                        .foregroundStyle(Theme.Color.textFaint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(GRowPressStyle(radius: Theme.Radius.button, scales: false))
        }
    }

    private func pairingCard(_ current: Pairing) -> some View {
        GCard(title: "Pairing") {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                Text("Pair with a different Mac, or scan a fresh code after resetting pairing in Ground Control.")
                    .font(Theme.Font.md)
                    .foregroundStyle(Theme.Color.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Space.s2) {
                    GButton("Pair again", icon: GSymbol.qr, size: .sm) { pairing.beginRepair() }
                    GButton("Unpair", icon: GSymbol.unlink, variant: .danger, size: .sm) { confirmUnpair = true }
                }
            }
        }
    }

    private func row(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(Theme.Font.md)
                .foregroundStyle(Theme.Color.textMute)
            Spacer(minLength: Theme.Space.s3)
            Text(value)
                .font(mono ? Theme.Font.mono(12.5) : Theme.Font.md)
                .foregroundStyle(Theme.Color.textDim)
                .lineLimit(1)
                .textSelection(.enabled)
        }
    }

    private var statusText: String {
        switch stream.phase {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .reconnecting: "Reconnecting"
        case .idle: "Not connected"
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Ground Control for iPhone \(version) (\(build))"
    }

    private func loadInfo() async {
        guard pairing.client != nil else { return }
        do {
            info = try await SettingsRepository.info()
            infoError = nil
        } catch {
            infoError = GError.message(error)
        }
    }
}
