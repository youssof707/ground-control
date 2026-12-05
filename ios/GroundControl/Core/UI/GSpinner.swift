import Inject
import SwiftUI

struct GSpinner: View {
    var size: CGFloat

    init(size: CGFloat = 14) {
        self.size = size
    }

    @ObserveInjection var inject
    var body: some View {
        TimelineView(.animation) { context in
            let line = max(1.5, size * 0.12)
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.7) / 0.7
            ZStack {
                Circle()
                    .stroke(.foreground.opacity(0.25), lineWidth: line)
                Circle()
                    .trim(from: 0.75, to: 1)
                    .stroke(.foreground, style: StrokeStyle(lineWidth: line, lineCap: .round))
            }
            .frame(width: size - line, height: size - line)
            .rotationEffect(.degrees(turn * 360))
            .frame(width: size, height: size)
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
