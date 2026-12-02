import Inject
import SwiftUI
import Observation
import UIKit

@MainActor @Observable
final class PairFlow {
    private(set) var verifying: Pairing?
    var error: String?
    var paused = false

    func submit(_ raw: String) async {
        guard let parsed = Pairing.parse(raw) else {
            error = "That isn't a Ground Control pairing link. It should start with gcremote://pair."
            paused = true
            return
        }
        await connect(parsed)
    }

    func connect(_ candidate: Pairing) async {
        guard verifying == nil else { return }
        verifying = candidate
        error = nil
        paused = true
        do {
            let info = try await PairingStore.verify(candidate)
            GHaptics.success()
            PairingStore.shared.save(candidate.named(info.name))
        } catch {
            GHaptics.error()
            self.error = GError.message(error)
        }
        verifying = nil
    }

    func scanAgain() {
        error = nil
        paused = false
    }
}

struct PairScreen: View {
    @State private var store = PairingStore.shared
    @State private var flow = PairFlow()
    @State private var camera = CameraAccess.current
    @State private var manual = false
    @State private var link = ""
    @Environment(\.scenePhase) private var scenePhase

    @ObserveInjection var inject
    var body: some View {
        GScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s5) {
                    header
                    if let notice = store.notice {
                        noticeBanner(notice)
                    }
                    if manual || camera == .unavailable {
                        manualCard
                    } else {
                        scannerCard
                    }
                    if let error = flow.error {
                        GInlineError(error)
                    }
                    steps
                    footer
                }
                .padding(.horizontal, Theme.Space.s5)
                .padding(.top, Theme.Space.s8)
                .padding(.bottom, Theme.Space.s8)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
        .animation(Theme.Motion.spring, value: manual)
        .animation(Theme.Motion.spring, value: flow.error)
        .animation(Theme.Motion.overlay, value: camera)
        .task {
            if camera == .unknown { camera = await CameraAccess.request() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, camera != .unknown else { return }
            camera = CameraAccess.current
        }
        .onChange(of: store.incoming, initial: true) { _, incoming in
            guard let incoming else { return }
            store.incoming = nil
            let flow = flow
            Task { await flow.connect(incoming) }
        }
        .enableInjection()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s3) {
                GIcon(GSymbol.antenna, size: 18, weight: .semibold)
                    .foregroundStyle(Theme.Color.accentInk)
                    .frame(width: 40, height: 40)
                    .background(Theme.Color.accent, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ground Control")
                        .font(Theme.Font.make(.xxl, .semibold))
                        .tracking(-0.4)
                        .foregroundStyle(Theme.Color.text)
                    Text("Remote")
                        .font(Theme.Font.mono(11, .medium))
                        .foregroundStyle(Theme.Color.textMute)
                }
            }
            Text("Watch your Claude Code sessions, answer permission prompts and kick off new work from your iPhone.")
                .font(Theme.Font.make(.base))
                .foregroundStyle(Theme.Color.textDim)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            GIcon(GSymbol.warning, size: 11)
            Text(text)
                .font(Theme.Font.md)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.Color.warn)
        .padding(.horizontal, Theme.Space.s3)
        .padding(.vertical, 10)
        .background(Theme.Color.warnSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.button)
                .strokeBorder(Theme.Color.warnBorder, lineWidth: Theme.Layout.hairline)
        )
    }

    private var scannerCard: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        return ZStack {
            switch camera {
            case .authorized:
                QRScannerView(active: !flow.paused && flow.verifying == nil) { code in
                    Task { await flow.submit(code) }
                }
                ScannerFrame()
                    .padding(48)
                    .allowsHitTesting(false)
            case .unknown:
                GLoadingState(label: "Starting camera")
            case .denied:
                cameraMessage(
                    title: "Camera access is off",
                    message: "Allow camera access in Settings to scan the pairing code, or paste the pairing link instead."
                ) {
                    GButton("Open Settings", icon: GSymbol.gear, size: .sm) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            _ = await UIApplication.shared.open(url)
                        }
                    }
                }
            case .unavailable:
                EmptyView()
            }
            if let verifying = flow.verifying {
                verifyingOverlay(verifying)
            } else if flow.paused, camera == .authorized {
                Theme.Color.bg.opacity(0.72)
                GButton("Scan again", icon: GSymbol.qr, variant: .secondary) { flow.scanAgain() }
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
        .background(Theme.Color.surfaceLow, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
        .animation(Theme.Motion.fast, value: flow.paused)
        .animation(Theme.Motion.overlay, value: flow.verifying?.address)
    }

    private func cameraMessage<Actions: View>(title: String, message: String, @ViewBuilder actions: () -> Actions) -> some View {
        GEmptyState(icon: GSymbol.camera, title: title, message: message, actions: actions)
    }

    private func verifyingOverlay(_ pairing: Pairing) -> some View {
        ZStack {
            Theme.Color.bg.opacity(0.82)
            VStack(spacing: Theme.Space.s3) {
                GSpinner(size: 22)
                    .foregroundStyle(Theme.Color.accent)
                Text("Connecting to \(pairing.displayName)")
                    .font(Theme.Font.make(.base, .medium))
                    .foregroundStyle(Theme.Color.text)
                Text(pairing.address)
                    .font(Theme.Font.mono(12))
                    .foregroundStyle(Theme.Color.textMute)
            }
        }
        .transition(.opacity)
    }

    private var manualCard: some View {
        GCard(title: "Pairing link") {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                Text("In Ground Control on your Mac, open Settings, then Remote, and copy the pairing link.")
                    .font(Theme.Font.md)
                    .foregroundStyle(Theme.Color.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                GTextField(
                    "gcremote://pair?h=...",
                    text: $link,
                    mono: true,
                    keyboard: .URL,
                    capitalization: .never,
                    autocorrect: false,
                    submitLabel: .go,
                    onSubmit: { Task { await flow.submit(link) } }
                )
                HStack(spacing: Theme.Space.s2) {
                    GButton("Paste", icon: GSymbol.copy) {
                        if let text = UIPasteboard.general.string {
                            link = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                    GButton(
                        "Connect",
                        variant: .primary,
                        full: true,
                        loading: flow.verifying != nil,
                        disabled: link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        UIApplication.dismissKeyboard()
                        await flow.submit(link)
                    }
                }
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            step(1, "Install Tailscale on your Mac and this iPhone, signed in to the same tailnet.")
            step(2, "In Ground Control on your Mac, open Settings, then Remote, and turn on Remote access.")
            step(3, manual || camera == .unavailable ? "Paste the pairing link shown there." : "Point your camera at the pairing code.")
        }
        .padding(.top, Theme.Space.s1)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text("\(number)")
                .font(Theme.Font.mono(11, .semibold))
                .foregroundStyle(Theme.Color.textDim)
                .frame(width: 20, height: 20)
                .background(Theme.Color.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.xs))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.xs)
                        .strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline)
                )
            Text(text)
                .font(Theme.Font.md)
                .foregroundStyle(Theme.Color.textDim)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(spacing: Theme.Space.s2) {
            if camera != .unavailable {
                GButton(
                    manual ? "Scan the code instead" : "Enter pairing link",
                    icon: manual ? GSymbol.qr : GSymbol.link,
                    variant: .ghost,
                    full: true
                ) {
                    UIApplication.dismissKeyboard()
                    flow.error = nil
                    if manual { flow.paused = false }
                    manual.toggle()
                }
            }
            if store.pairing != nil {
                GButton("Cancel", variant: .ghost, full: true) {
                    store.cancelRepair()
                }
            }
        }
    }
}

private struct ScannerFrame: View {
    @ObserveInjection var inject
    var body: some View {
        GeometryReader { geo in
            let length = min(geo.size.width, geo.size.height) * 0.18
            ZStack {
                ForEach(0..<4, id: \.self) { corner in
                    Corner(length: length)
                        .stroke(Theme.Color.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .rotationEffect(.degrees(Double(corner) * 90))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .enableInjection()
    }

    private struct Corner: Shape {
        let length: CGFloat

        func path(in rect: CGRect) -> Path {
            var p = Path()
            let r: CGFloat = 10
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
            p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))
            return p
        }
    }
}
