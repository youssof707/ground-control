import SwiftUI
import UIKit

struct GScrollProbe: UIViewRepresentable {
    var scrollsToTop: Bool
    var topSignal: Int
    var bottomSignal: Int = 0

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
        if view.bottomSignal != bottomSignal {
            let first = view.bottomSignal == nil
            view.bottomSignal = bottomSignal
            if !first { view.pinToBottom() }
        }
        view.apply()
    }
}

final class GScrollProbeView: UIView {
    var scrollsToTop = true
    var topSignal: Int?
    var bottomSignal: Int?
    private var pinLink: CADisplayLink?
    private var pinUntil: CFTimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
        if window == nil { stopPinning() }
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

    func pinToBottom() {
        pinUntil = CACurrentMediaTime() + 0.7
        guard pinLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(stepPin))
        link.add(to: .main, forMode: .common)
        pinLink = link
        stepPin()
    }

    @objc private func stepPin() {
        guard let scrollView, CACurrentMediaTime() < pinUntil, !scrollView.isTracking else {
            stopPinning()
            return
        }
        let inset = scrollView.adjustedContentInset
        let bottom = max(-inset.top, scrollView.contentSize.height + inset.bottom - scrollView.bounds.height)
        let current = scrollView.contentOffset.y
        guard abs(bottom - current) > 0.5 else { return }
        let next = abs(bottom - current) < 2 ? bottom : current + (bottom - current) * 0.45
        scrollView.contentOffset = CGPoint(x: scrollView.contentOffset.x, y: next)
    }

    private func stopPinning() {
        pinLink?.invalidate()
        pinLink = nil
    }
}

extension EnvironmentValues {
    @Entry var gScrollsToTop = true
    @Entry var gScrollTopSignal = 0
}
