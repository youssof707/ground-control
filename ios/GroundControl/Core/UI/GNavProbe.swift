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
    private let gate: GFullPopGate
    private var pan: UIPanGestureRecognizer?

    init(navigation: UINavigationController) {
        self.navigation = navigation
        edge = GEdgePopDelegate(navigation: navigation)
        gate = GFullPopGate(navigation: navigation)
        super.init()
    }

    func attach() {
        guard let navigation else { return }
        if let recognizer = navigation.interactivePopGestureRecognizer, recognizer.delegate !== edge {
            recognizer.delegate = edge
        }
        navigation.interactiveContentPopGestureRecognizer?.isEnabled = false
        guard pan == nil else { return }
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = gate
        navigation.view.addGestureRecognizer(recognizer)
        pan = recognizer
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .ended,
              let navigation,
              navigation.viewControllers.count > 1,
              navigation.transitionCoordinator == nil else { return }
        let translation = recognizer.translation(in: navigation.view)
        let velocity = recognizer.velocity(in: navigation.view)
        let farEnough = translation.x > min(navigation.view.bounds.width * 0.2, 80)
        let flicked = velocity.x > 450
        guard farEnough || flicked, velocity.x > -60 else { return }
        navigation.popViewController(animated: true)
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

final class GFullPopGate: NSObject, UIGestureRecognizerDelegate {
    private weak var navigation: UINavigationController?

    init(navigation: UINavigationController) {
        self.navigation = navigation
        super.init()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard let navigation, navigation.viewControllers.count > 1,
              let scroll = otherGestureRecognizer.view as? UIScrollView,
              otherGestureRecognizer === scroll.panGestureRecognizer,
              scroll.isDescendant(of: navigation.view) else { return false }
        return !Self.scrollsHorizontally(scroll) || Self.atLeadingEdge(scroll)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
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
            if next is UISlider || next is UISwitch { return true }
            if let input = next as? UIResponder & UITextInput, input.isFirstResponder { return true }
            if let scroll = next as? UIScrollView, Self.scrollsHorizontally(scroll), !Self.atLeadingEdge(scroll) {
                return true
            }
            current = next.superview
        }
        return false
    }

    private static func scrollsHorizontally(_ scroll: UIScrollView) -> Bool {
        guard scroll.isScrollEnabled else { return false }
        let inset = scroll.adjustedContentInset
        return scroll.contentSize.width + inset.left + inset.right > scroll.bounds.width + 0.5
    }

    private static func atLeadingEdge(_ scroll: UIScrollView) -> Bool {
        let rtl = scroll.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let inset = scroll.adjustedContentInset
        if rtl {
            let maxOffset = scroll.contentSize.width + inset.right - scroll.bounds.width
            return scroll.contentOffset.x >= maxOffset - 0.5
        }
        return scroll.contentOffset.x <= -inset.left + 0.5
    }
}
