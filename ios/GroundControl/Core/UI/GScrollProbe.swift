import SwiftUI
import UIKit

struct GScrollProbe: UIViewRepresentable {
    var scrollsToTop: Bool
    var topSignal: Int

    func makeUIView(context: Context) -> GScrollProbeView {
        GScrollProbeView()
    }

    func updateUIView(_ view: GScrollProbeView, context: Context) {
        view.scrollsToTop = scrollsToTop
        if view.topSignal != topSignal {
            let first = view.topSignal == nil
            view.topSignal = topSignal
            if !first { view.scrollToTop() }
        }
        view.apply()
    }
}

final class GScrollProbeView: UIView {
    var scrollsToTop = true
    var topSignal: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
    }

    private var scrollView: UIScrollView? {
        sequence(first: superview, next: { $0?.superview })
            .lazy
            .compactMap { $0 as? UIScrollView }
            .first
    }

    func apply() {
        scrollView?.scrollsToTop = scrollsToTop
    }

    func scrollToTop() {
        guard let scrollView else { return }
        let top = CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top)
        guard scrollView.contentOffset.y > top.y + 0.5 else { return }
        scrollView.setContentOffset(top, animated: true)
    }
}

extension EnvironmentValues {
    @Entry var gScrollsToTop = true
    @Entry var gScrollTopSignal = 0
}
