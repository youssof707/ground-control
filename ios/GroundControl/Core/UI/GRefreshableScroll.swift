import SwiftUI

struct GRefreshableScroll<Content: View>: View {
    let action: () async -> Void
    @ViewBuilder let content: () -> Content
    @State private var pull: CGFloat = 0
    @State private var peak: CGFloat = 0
    @State private var refreshing = false

    private let threshold: CGFloat = 64
    private let hold: CGFloat = 48

    init(action: @escaping () async -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.action = action
        self.content = content
    }

    var body: some View {
        ScrollView {
            content()
        }
        .contentMargins(.top, refreshing ? hold : 0, for: .scrollContent)
        .scrollBounceBehavior(.always, axes: .vertical)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            pull = max(0, -offset)
            peak = max(peak, pull)
        }
        .onScrollPhaseChange { old, new in
            if new == .interacting {
                peak = 0
            } else if old == .interacting, peak >= threshold, !refreshing {
                run()
            }
        }
        .overlay(alignment: .top) {
            indicator
        }
        .animation(Theme.Motion.spring, value: refreshing)
    }

    private var indicator: some View {
        let progress = min(1, pull / threshold)
        return ZStack {
            if refreshing {
                GSpinner(size: 18)
            } else {
                Circle()
                    .trim(from: 0, to: 0.75 * progress)
                    .stroke(.foreground, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .frame(width: 16, height: 16)
                    .rotationEffect(.degrees(Double(progress) * 270))
            }
        }
        .foregroundStyle(progress >= 1 || refreshing ? Theme.Color.accent : Theme.Color.textMute)
        .frame(width: 32, height: 32)
        .background(Theme.Color.surface, in: Circle())
        .overlay(Circle().strokeBorder(Theme.Color.border, lineWidth: Theme.Layout.hairline))
        .gShadow(Theme.Shadow.md)
        .opacity(refreshing ? 1 : progress)
        .offset(y: refreshing ? 8 : min(pull, threshold) - 36)
        .allowsHitTesting(false)
    }

    private func run() {
        refreshing = true
        let impact = UIImpactFeedbackGenerator(style: .light)
        impact.impactOccurred()
        Task {
            await action()
            refreshing = false
        }
    }
}
