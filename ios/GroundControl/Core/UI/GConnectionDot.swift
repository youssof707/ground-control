import SwiftUI

struct GConnectionDot: View {
    @State private var stream = EventStream.shared

    var body: some View {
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

    private var label: String {
        switch stream.phase {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .reconnecting: "Reconnecting"
        case .idle: "Offline"
        }
    }
}
