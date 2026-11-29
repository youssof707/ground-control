import SwiftUI
import UIKit

struct GNavProbe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> GNavProbeController {
        GNavProbeController()
    }

    func updateUIViewController(_ controller: GNavProbeController, context: Context) {}
}

final class GNavProbeController: UIViewController {
    override func loadView() {
        let probe = UIView(frame: .zero)
        probe.isUserInteractionEnabled = false
        probe.isAccessibilityElement = false
        view = probe
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        install()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        install()
    }

    private func install() {
        let found = navigationController ?? sequence(first: view as UIResponder, next: \.next)
            .lazy
            .compactMap { $0 as? UINavigationController }
            .first
        guard let found else { return }
        GNavPopSupport.install(on: found)
    }
}

@MainActor
enum GNavPopSupport {
    private static let installed = NSMapTable<UINavigationController, GNavPopDelegates>.weakToStrongObjects()

    static func install(on navigation: UINavigationController) {
        let delegates = installed.object(forKey: navigation) ?? GNavPopDelegates(navigation: navigation)
        installed.setObject(delegates, forKey: navigation)
        delegates.attach()
    }
}

final class GNavPopDelegates: NSObject {
    private weak var navigation: UINavigationController?
    private let edge: GEdgePopDelegate
    private var content: GContentPopProxy?

    init(navigation: UINavigationController) {
        self.navigation = navigation
        edge = GEdgePopDelegate(navigation: navigation)
        super.init()
    }

    func attach() {
        guard let navigation else { return }
        if let recognizer = navigation.interactivePopGestureRecognizer, recognizer.delegate !== edge {
            recognizer.delegate = edge
        }
        guard let recognizer = navigation.interactiveContentPopGestureRecognizer,
              !(recognizer.delegate is GContentPopProxy) else { return }
        let proxy = GContentPopProxy(navigation: navigation, original: recognizer.delegate)
        content = proxy
        recognizer.delegate = proxy
    }
}

final class GEdgePopDelegate: NSObject, UIGestureRecognizerDelegate {
    private weak var navigation: UINavigationController?

    init(navigation: UINavigationController) {
        self.navigation = navigation
        super.init()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let navigation else { return false }
        return navigation.viewControllers.count > 1 && navigation.transitionCoordinator == nil
    }
}

final class GContentPopProxy: NSObject, UIGestureRecognizerDelegate {
    private weak var navigation: UINavigationController?
    private weak var original: UIGestureRecognizerDelegate?

    init(navigation: UINavigationController, original: UIGestureRecognizerDelegate?) {
        self.navigation = navigation
        self.original = original
        super.init()
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let original, original.responds(to: aSelector) { return original }
        return super.forwardingTarget(for: aSelector)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        original?.gestureRecognizer?(gestureRecognizer, shouldReceive: touch) ?? true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        original?.gestureRecognizer?(gestureRecognizer, shouldRecognizeSimultaneouslyWith: otherGestureRecognizer) ?? false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        original?.gestureRecognizer?(gestureRecognizer, shouldRequireFailureOf: otherGestureRecognizer) ?? false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        original?.gestureRecognizer?(gestureRecognizer, shouldBeRequiredToFailBy: otherGestureRecognizer) ?? false
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if original?.gestureRecognizerShouldBegin?(gestureRecognizer) == true { return true }
        guard let navigation,
              navigation.viewControllers.count > 1,
              navigation.transitionCoordinator == nil,
              let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
        let velocity = pan.velocity(in: navigation.view)
        guard velocity.x > 0, velocity.x > abs(velocity.y) * 1.5 else { return false }
        let location = pan.location(in: navigation.view)
        let translation = pan.translation(in: navigation.view)
        let start = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
        return !startsInBlockingView(navigation.view.hitTest(start, with: nil))
    }

    private func startsInBlockingView(_ view: UIView?) -> Bool {
        var current = view
        while let next = current {
            if next is UITextInput || next is UIControl { return true }
            if let scroll = next as? UIScrollView, scroll.isScrollEnabled {
                let inset = scroll.adjustedContentInset
                if scroll.contentSize.width + inset.left + inset.right > scroll.bounds.width + 0.5 { return true }
            }
            current = next.superview
        }
        return false
    }
}
