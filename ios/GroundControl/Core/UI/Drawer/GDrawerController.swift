import SwiftUI
import UIKit

final class GDrawerRootView: UIView {
    var onEscape: () -> Bool = { false }

    override func accessibilityPerformEscape() -> Bool {
        onEscape()
    }
}

final class GDrawerController: UIViewController, UIGestureRecognizerDelegate {
    private typealias Tokens = Theme.Motion.Drawer

    private let drawer: GDrawer
    private let sidebarHost: UIHostingController<AnyView>
    private let mainHost: UIHostingController<AnyView>
    private let sidebarContainer = UIView()
    private let sidebarDim = UIView()
    private let cardWrapper = UIView()
    private let cardShadow = UIView()
    private let cardClip = UIView()
    private let cardDim = UIView()
    private let cardBorder = UIView()
    private let cardShield = UIView()
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
    private lazy var catcher = UILongPressGestureRecognizer(target: self, action: #selector(handleCatch(_:)))
    private var animator: UIViewPropertyAnimator?
    private var progress: CGFloat = 0
    private var panStart: CGFloat = 0
    private var panning = false
    private var holding = false
    private var catchStart: CGPoint = .zero
    private var catchOnCard = false
    private var committed = false
    private var settled = false
    private var laidOutSize: CGSize = .zero
    private let quietedSidebarScrolls = NSHashTable<UIScrollView>.weakObjects()
    private let quietedMainScrolls = NSHashTable<UIScrollView>.weakObjects()

    init(drawer: GDrawer, sidebar: AnyView, main: AnyView) {
        self.drawer = drawer
        sidebarHost = UIHostingController(rootView: sidebar)
        mainHost = UIHostingController(rootView: main)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(sidebar: AnyView, main: AnyView) {
        sidebarHost.rootView = sidebar
        mainHost.rootView = main
    }

    private var drawerWidth: CGFloat {
        max(1, min(view.bounds.width * Tokens.widthRatio, Tokens.maxWidth))
    }

    private var reduceMotion: Bool {
        UIAccessibility.isReduceMotionEnabled
    }

    override func loadView() {
        let root = GDrawerRootView()
        root.onEscape = { [weak self] in
            guard let self, self.committed else { return false }
            self.settle(open: false, velocity: 0)
            return true
        }
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(Theme.Color.win)

        sidebarHost.view.backgroundColor = UIColor(Theme.Color.win)
        sidebarDim.backgroundColor = .black
        sidebarDim.isUserInteractionEnabled = false
        addChild(sidebarHost)
        sidebarContainer.addSubview(sidebarHost.view)
        sidebarContainer.addSubview(sidebarDim)
        view.addSubview(sidebarContainer)
        sidebarHost.didMove(toParent: self)

        cardShadow.backgroundColor = .clear
        cardShadow.isUserInteractionEnabled = false
        cardShadow.layer.shadowColor = UIColor.black.cgColor
        cardShadow.layer.shadowOpacity = Tokens.shadowOpacity
        cardShadow.layer.shadowRadius = Tokens.shadowRadius
        cardShadow.layer.shadowOffset = CGSize(width: -6, height: 0)

        cardClip.clipsToBounds = true
        cardClip.layer.cornerCurve = .continuous
        cardClip.backgroundColor = UIColor(Theme.Color.bg)

        mainHost.view.backgroundColor = UIColor(Theme.Color.bg)
        cardDim.backgroundColor = .black
        cardDim.isUserInteractionEnabled = false
        cardBorder.backgroundColor = .clear
        cardBorder.isUserInteractionEnabled = false
        cardBorder.layer.cornerCurve = .continuous
        cardBorder.layer.borderWidth = Theme.Layout.hairline
        cardBorder.layer.borderColor = UIColor(Theme.Color.border).cgColor
        cardShield.backgroundColor = .clear
        cardShield.isAccessibilityElement = false

        addChild(mainHost)
        cardClip.addSubview(mainHost.view)
        cardClip.addSubview(cardDim)
        cardClip.addSubview(cardBorder)
        cardClip.addSubview(cardShield)
        cardWrapper.addSubview(cardShadow)
        cardWrapper.addSubview(cardClip)
        view.addSubview(cardWrapper)
        mainHost.didMove(toParent: self)

        pan.delegate = self
        view.addGestureRecognizer(pan)
        tap.delegate = self
        cardWrapper.addGestureRecognizer(tap)
        catcher.minimumPressDuration = 0
        catcher.allowableMovement = .greatestFiniteMagnitude
        catcher.cancelsTouchesInView = false
        catcher.delaysTouchesEnded = false
        catcher.delegate = self
        view.addGestureRecognizer(catcher)

        committed = drawer.isOpen
        settled = drawer.isOpen
        progress = drawer.isOpen ? 1 : 0
        sidebarHost.view.isHidden = !drawer.isOpen
        cardShield.isUserInteractionEnabled = drawer.isOpen
        tap.isEnabled = drawer.isOpen
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        let width = drawerWidth
        sidebarContainer.bounds = CGRect(x: 0, y: 0, width: width, height: size.height)
        sidebarContainer.center = CGPoint(x: width / 2, y: size.height / 2)
        sidebarHost.view.frame = sidebarContainer.bounds
        sidebarDim.frame = sidebarContainer.bounds
        cardWrapper.bounds = CGRect(origin: .zero, size: size)
        cardWrapper.center = CGPoint(x: size.width / 2, y: size.height / 2)
        cardShadow.frame = cardWrapper.bounds
        cardClip.frame = cardWrapper.bounds
        mainHost.view.frame = cardClip.bounds
        cardDim.frame = cardClip.bounds
        cardBorder.frame = cardClip.bounds
        cardShield.frame = cardClip.bounds
        cardShadow.layer.shadowPath = UIBezierPath(roundedRect: cardWrapper.bounds, cornerRadius: Tokens.cornerRadius).cgPath
        guard size != laidOutSize else { return }
        laidOutSize = size
        if let animator {
            animator.stopAnimation(true)
            self.animator = nil
            apply(committed ? 1 : 0)
            didSettle(committed)
        } else {
            apply(progress)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !committed && animator == nil {
            quietScrolls(in: sidebarHost.view, into: quietedSidebarScrolls)
        }
    }

    private func apply(_ p: CGFloat, keepRadius: Bool = false) {
        let width = drawerWidth
        let clamped = min(max(p, 0), 1)
        progress = p
        cardWrapper.transform = CGAffineTransform(translationX: p * width, y: 0)
        if !keepRadius {
            let radius = Tokens.cornerRadius * min(1, clamped / Tokens.cornerRamp)
            cardClip.layer.cornerRadius = radius
            cardBorder.layer.cornerRadius = radius
        }
        cardDim.alpha = Tokens.cardDim * clamped
        cardShadow.alpha = clamped
        cardBorder.alpha = clamped
        let shift = reduceMotion ? 0 : min(0, -Tokens.parallax * width * (1 - p))
        sidebarContainer.transform = CGAffineTransform(translationX: shift, y: 0)
        sidebarDim.alpha = Tokens.sidebarDim * (1 - clamped)
    }

    private func presentationProgress() -> CGFloat {
        guard let layer = cardWrapper.layer.presentation() else { return progress }
        return layer.affineTransform().tx / drawerWidth
    }

    private func interrupt() {
        guard let animator else { return }
        let p = presentationProgress()
        animator.stopAnimation(true)
        self.animator = nil
        apply(p)
    }

    private func rubberBanded(_ raw: CGFloat) -> CGFloat {
        if raw <= 0 { return 0 }
        if raw <= 1 { return raw }
        let over = raw - 1
        let limit = Tokens.overshootLimit
        return 1 + (1 - 1 / (over * Tokens.rubberBand / limit + 1)) * limit
    }

    func settle(open: Bool, velocity: CGFloat) {
        holding = false
        if panning {
            panning = false
            pan.isEnabled = false
            pan.isEnabled = true
        }
        interrupt()
        let target: CGFloat = open ? 1 : 0
        let distance = (target - progress) * drawerWidth
        if abs(distance) < 0.5 && velocity == 0 {
            commit(open)
            apply(target)
            didSettle(open)
            return
        }
        let reduce = reduceMotion
        let duration = reduce ? Tokens.reducedDuration : Tokens.duration
        let ceiling = open ? Tokens.maxRelativeVelocity : 2 * .pi / duration * Tokens.closingVelocityMargin
        let relative = abs(distance) > 1 ? min(max(velocity / distance, -Tokens.maxRelativeVelocity), ceiling) : 0
        let flung = open && !reduce && abs(velocity) > Tokens.flingVelocity
        let bounce = flung ? Tokens.flingBounce : Tokens.bounce
        let timing = UISpringTimingParameters(
            duration: duration,
            bounce: bounce,
            initialVelocity: CGVector(dx: relative, dy: 0)
        )
        commit(open)
        let next = UIViewPropertyAnimator(duration: duration, timingParameters: timing)
        next.addAnimations { [weak self] in
            self?.apply(target, keepRadius: !open)
        }
        next.addCompletion { [weak self] position in
            guard let self, position == .end else { return }
            self.animator = nil
            self.didSettle(open)
        }
        animator = next
        next.startAnimation()
    }

    private func commit(_ open: Bool) {
        if open != committed && open != settled {
            GHaptics.soft()
        }
        committed = open
        drawer.didCommit(open)
        if open {
            beginOpening()
        } else {
            cardShield.isUserInteractionEnabled = false
            tap.isEnabled = false
        }
    }

    private func beginOpening() {
        if sidebarHost.view.isHidden {
            sidebarHost.view.isHidden = false
            restoreScrolls(quietedSidebarScrolls)
        }
        view.window?.endEditing(true)
        cardShield.isUserInteractionEnabled = true
        tap.isEnabled = true
    }

    private func didSettle(_ open: Bool) {
        let changed = open != settled
        settled = open
        if open {
            quietScrolls(in: mainHost.view, into: quietedMainScrolls)
            cardClip.accessibilityElementsHidden = true
            sidebarContainer.accessibilityViewIsModal = true
        } else {
            apply(0)
            sidebarHost.view.isHidden = true
            quietScrolls(in: sidebarHost.view, into: quietedSidebarScrolls)
            restoreScrolls(quietedMainScrolls)
            cardShield.isUserInteractionEnabled = false
            tap.isEnabled = false
            cardClip.accessibilityElementsHidden = false
            sidebarContainer.accessibilityViewIsModal = false
        }
        if changed {
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
    }

    private func quietScrolls(in root: UIView, into table: NSHashTable<UIScrollView>) {
        var stack = [root]
        while let next = stack.popLast() {
            if let scroll = next as? UIScrollView, scroll.scrollsToTop {
                scroll.scrollsToTop = false
                table.add(scroll)
            }
            stack.append(contentsOf: next.subviews)
        }
    }

    private func restoreScrolls(_ table: NSHashTable<UIScrollView>) {
        for scroll in table.allObjects {
            scroll.scrollsToTop = true
        }
        table.removeAllObjects()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let width = drawerWidth
        switch gesture.state {
        case .began:
            GHaptics.prepare()
            interrupt()
            holding = false
            panning = true
            panStart = progress
            beginOpening()
        case .changed:
            guard panning else { return }
            apply(rubberBanded(panStart + gesture.translation(in: view).x / width))
        case .ended, .cancelled, .failed:
            guard panning else { return }
            panning = false
            let velocity = gesture.velocity(in: view).x
            let rate = Tokens.projectionRate
            let projected = progress * width + (velocity / 1000) * rate / (1 - rate)
            let open = gesture.state == .ended ? projected / width > 0.5 : progress > 0.5
            settle(open: open, velocity: gesture.state == .ended ? velocity : 0)
        default:
            break
        }
    }

    @objc private func handleTap() {
        guard animator == nil, !holding, !panning, committed else { return }
        settle(open: false, velocity: 0)
    }

    @objc private func handleCatch(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard animator != nil, committed, !panning else { return }
            GHaptics.prepare()
            interrupt()
            holding = true
            catchStart = gesture.location(in: view)
            catchOnCard = cardWrapper.bounds.contains(gesture.location(in: cardWrapper))
        case .ended, .cancelled, .failed:
            guard holding, !panning else { return }
            holding = false
            guard catchOnCard else {
                settle(open: committed, velocity: 0)
                return
            }
            let end = gesture.location(in: view)
            let moved = hypot(end.x - catchStart.x, end.y - catchStart.y) > Tokens.tapSlop
            if gesture.state == .ended && !moved {
                settle(open: false, velocity: 0)
            } else {
                settle(open: progress > 0.5, velocity: 0)
            }
        default:
            break
        }
    }

    private var isRestingClosed: Bool {
        animator == nil && !committed && progress <= 0
    }

    private var panEligible: Bool {
        !isRestingClosed || drawer.gate()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === catcher { return animator != nil && committed && !panning }
        if gestureRecognizer === tap { return animator == nil && !holding && !panning && committed }
        guard gestureRecognizer === pan else { return true }
        guard isRestingClosed else { return true }
        guard drawer.gate() else { return false }
        return cardWrapper.bounds.contains(touch.location(in: cardWrapper))
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan else { return true }
        let velocity = pan.velocity(in: view)
        guard abs(velocity.x) > abs(velocity.y) * Tokens.directionBias else { return false }
        if animator != nil || holding { return true }
        return committed ? velocity.x < 0 : velocity.x > 0
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === pan, panEligible else { return false }
        return otherGestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer.view is UIScrollView
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === catcher || otherGestureRecognizer === catcher
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}
