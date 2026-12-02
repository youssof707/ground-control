import Inject
import SwiftUI

struct GConnectionDot: View {
    @State private var stream = EventStream.shared

    @ObserveInjection var inject
    var body: some View {
        Group {
            let tone: GTone = switch stream.phase {
            case .connected: .ok
            case .connecting, .reconnecting: .warn
            case .idle: .muted
            }
            GDot(color: tone.dot, ring: stream.phase == .connected ? nil : tone.soft, pulse: stream.phase != .connected && stream.phase != .idle, size: 7)
                .id(stream.phase)
                .frame(width: 14, height: 14)
                .accessibilityLabel(label)
        }
        .enableInjection()
    }

    private var label: String {
        switch stream.phase {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .reconnecting: "Reconnecting"
        case .idle: "Offline"
        }
    }
}
