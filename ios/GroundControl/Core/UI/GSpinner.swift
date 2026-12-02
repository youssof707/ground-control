import Inject
import SwiftUI

struct GSpinner: View {
    var size: CGFloat
    @State private var spin = false

    init(size: CGFloat = 14) {
        self.size = size
    }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let line = max(1.5, size * 0.12)
            ZStack {
                Circle()
                    .stroke(.foreground.opacity(0.25), lineWidth: line)
                Circle()
                    .trim(from: 0.75, to: 1)
                    .stroke(.foreground, style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
            .frame(width: size - line, height: size - line)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .animation(.linear(duration: 0.7).repeatForever(autoreverses: false), value: spin)
            .frame(width: size, height: size)
            .onAppear { spin = true }
        }
        .enableInjection()
    }
}

struct GTypingDots: View {
    var color: Color = Theme.Color.textMute

    @ObserveInjection var inject
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = (sin((t - Double(index) * 0.2) * 2 * .pi / 1.2) + 1) / 2
                    Circle()
                        .fill(color)
                        .frame(width: 5, height: 5)
                        .opacity(0.3 + 0.7 * phase)
                }
            }
        }
        .enableInjection()
    }
}
