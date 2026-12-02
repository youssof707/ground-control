import Inject
import SwiftUI

struct RootView: View {
    @State private var pairing = PairingStore.shared
    @Environment(\.scenePhase) private var scenePhase

    @ObserveInjection var inject
    var body: some View {
        GScreen {
            ZStack {
                if let current = pairing.pairing {
                    AppShellView()
                        .id(current.token)
                        .transition(.opacity)
                }
                if pairing.pairing == nil || pairing.repairing {
                    PairScreen()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .animation(Theme.Motion.overlay, value: pairing.pairing?.token)
            .animation(Theme.Motion.overlay, value: pairing.repairing)
        }
        .gOverlayHost()
        .onChange(of: pairing.pairing?.token, initial: true) { old, new in
            if old != new { AppWiring.resetStores() }
            syncStream()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: syncStream()
            case .background: EventStream.shared.stop()
            default: break
            }
        }
        .enableInjection()
    }

    private func syncStream() {
        guard let client = pairing.client else {
            EventStream.shared.stop()
            return
        }
        guard scenePhase != .background else { return }
        EventStream.shared.resume(client: client)
    }
}
