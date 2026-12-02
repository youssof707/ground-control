import Inject
import SwiftUI
import UIKit

struct QueuedMessagesTray: View {
    let queue: RemoteSessionQueue
    let onEdit: (RemoteQueuedMessage) async throws -> Void
    let onSendNow: (RemoteQueuedMessage) async throws -> Void
    let onRemove: (RemoteQueuedMessage) async throws -> Void
    let onReorder: ([String]) async throws -> Void
    @State private var busy: Set<String> = []
    @State private var error: String?
    @State private var order: [String]?

    private var items: [RemoteQueuedMessage] {
        guard let order else { return queue.items }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return queue.items.enumerated()
            .sorted { (rank[$0.element.id] ?? order.count + $0.offset) < (rank[$1.element.id] ?? order.count + $1.offset) }
            .map(\.element)
    }

    @ObserveInjection var inject
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1 + 2) {
            QueueStrip(
                items: items,
                busy: busy,
                onEdit: { perform($0, onEdit) },
                onSendNow: { perform($0, onSendNow) },
                onRemove: { perform($0, onRemove, haptic: GHaptics.soft) },
                onMove: { id, delta in move(id, by: delta) },
                onReorder: { ids in
                    order = ids
                    commit(ids)
                }
            )
            .frame(height: QueueStrip.cardHeight)
            if let error {
                GInlineError(error)
            }
        }
        .animation(Theme.Motion.spring, value: error)
        .onChange(of: queue.items.map(\.id)) { _, ids in
            busy.formIntersection(ids)
        }
        .enableInjection()
    }

    private func move(_ id: String, by delta: Int) {
        var ids = items.map(\.id)
        guard let from = ids.firstIndex(of: id) else { return }
        let to = from + delta
        guard ids.indices.contains(to) else { return }
        ids.swapAt(from, to)
        GHaptics.selection()
        order = ids
        commit(ids)
    }

    private func commit(_ ids: [String]) {
        guard ids != queue.items.map(\.id) else {
            order = nil
            return
        }
        error = nil
        Task {
            do {
                try await onReorder(ids)
                GHaptics.light()
            } catch {
                GHaptics.error()
                self.error = GError.message(error)
            }
            order = nil
        }
    }

    private func perform(
        _ item: RemoteQueuedMessage,
        _ action: @escaping (RemoteQueuedMessage) async throws -> Void,
        haptic: @escaping @MainActor () -> Void = GHaptics.light
    ) {
        guard !busy.contains(item.id) else { return }
        busy.insert(item.id)
        error = nil
        Task {
            do {
                try await action(item)
                haptic()
            } catch {
                GHaptics.error()
                self.error = GError.message(error)
            }
            busy.remove(item.id)
        }
    }
}

private struct QueueStrip: UIViewRepresentable {
    let items: [RemoteQueuedMessage]
    let busy: Set<String>
    let onEdit: (RemoteQueuedMessage) -> Void
    let onSendNow: (RemoteQueuedMessage) -> Void
    let onRemove: (RemoteQueuedMessage) -> Void
    let onMove: (String, Int) -> Void
    let onReorder: ([String]) -> Void

    static let cardHeight: CGFloat = 40
    static let cardGap: CGFloat = 8
    static let handleWidth: CGFloat = 36

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> QueueCollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = Self.cardGap
        layout.minimumInteritemSpacing = Self.cardGap
        let view = QueueCollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.clipsToBounds = false
        view.showsHorizontalScrollIndicator = false
        view.alwaysBounceHorizontal = false
        view.decelerationRate = .fast
        view.dragInteractionEnabled = false
        context.coordinator.attach(view)
        return view
    }

    func updateUIView(_ view: QueueCollectionView, context: Context) {
        context.coordinator.strip = self
        context.coordinator.apply(items)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {
        var strip: QueueStrip?
        private var dataSource: UICollectionViewDiffableDataSource<Int, String>?
        private var byId: [String: RemoteQueuedMessage] = [:]
        private var ids: [String] = []
        private weak var view: QueueCollectionView?
        private var movingId: String?
        private weak var movingCell: UICollectionViewCell?
        private var grabOffset: CGFloat = 0
        private var fingerX: CGFloat = 0
        private var cardY: CGFloat = 0
        private var lastIndex: Int?
        private var link: CADisplayLink?
        private var lastTick: CFTimeInterval = 0

        func attach(_ view: QueueCollectionView) {
            self.view = view
            view.delegate = self
            view.onWidthChange = { [weak view] in view?.collectionViewLayout.invalidateLayout() }
            let grab = UILongPressGestureRecognizer(target: self, action: #selector(grabbed(_:)))
            grab.minimumPressDuration = 0
            grab.allowableMovement = .greatestFiniteMagnitude
            grab.delegate = self
            view.addGestureRecognizer(grab)
            let registration = UICollectionView.CellRegistration<UICollectionViewCell, String> { [weak self] cell, _, id in
                self?.configure(cell, id)
            }
            let dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: view) { collectionView, indexPath, id in
                collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
            }
            dataSource.reorderingHandlers.canReorderItem = { [weak self] _ in self?.movingId != nil }
            dataSource.reorderingHandlers.didReorder = { [weak self] transaction in
                guard let self else { return }
                self.ids = transaction.finalSnapshot.itemIdentifiers
                self.strip?.onReorder(self.ids)
            }
            self.dataSource = dataSource
        }

        private func configure(_ cell: UICollectionViewCell, _ id: String) {
            guard let strip, let item = byId[id] else { return }
            cell.contentConfiguration = UIHostingConfiguration {
                QueuedMessageCard(
                    item: item,
                    busy: strip.busy.contains(id),
                    lifted: movingId == id,
                    draggable: ids.count > 1,
                    onEdit: { strip.onEdit(item) },
                    onRemove: { strip.onRemove(item) },
                    onSendNow: { strip.onSendNow(item) },
                    onMoveEarlier: { strip.onMove(id, -1) },
                    onMoveLater: { strip.onMove(id, 1) }
                )
            }
            .margins(.all, 0)
            cell.backgroundConfiguration = .clear()
        }

        func apply(_ items: [RemoteQueuedMessage]) {
            guard let dataSource, let view else { return }
            byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guard movingId == nil else { return }
            let next = items.map(\.id)
            let grew = next.count > ids.count
            let countChanged = next.count != ids.count
            ids = next
            var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
            snapshot.appendSections([0])
            snapshot.appendItems(next)
            snapshot.reconfigureItems(next.filter { dataSource.snapshot().itemIdentifiers.contains($0) })
            dataSource.apply(snapshot, animatingDifferences: view.window != nil)
            if countChanged {
                view.collectionViewLayout.invalidateLayout()
            }
            if grew, let last = next.indices.last {
                view.scrollToItem(at: IndexPath(item: last, section: 0), at: .right, animated: true)
            }
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
            let width = collectionView.bounds.width
            let card = ids.count == 1 ? width : min(240, width * 0.72)
            return CGSize(width: max(card, 1), height: QueueStrip.cardHeight)
        }

        private func handleHit(_ point: CGPoint, in collectionView: UICollectionView) -> IndexPath? {
            guard
                let indexPath = collectionView.indexPathForItem(at: point),
                let cell = collectionView.cellForItem(at: indexPath)
            else { return nil }
            let local = cell.convert(point, from: collectionView)
            guard local.x <= QueueStrip.handleWidth else { return nil }
            return indexPath
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view, movingId == nil, ids.count > 1 else { return false }
            guard let indexPath = handleHit(touch.location(in: view), in: view), ids.indices.contains(indexPath.item) else { return false }
            return strip?.busy.contains(ids[indexPath.item]) != true
        }

        @objc private func grabbed(_ recognizer: UILongPressGestureRecognizer) {
            guard let view else { return }
            let point = recognizer.location(in: view)
            switch recognizer.state {
            case .began:
                begin(at: point, in: view)
            case .changed:
                fingerX = point.x - view.contentOffset.x
                track()
            case .ended:
                finish(commit: true)
            default:
                finish(commit: false)
            }
        }

        private func begin(at point: CGPoint, in view: QueueCollectionView) {
            guard
                let indexPath = view.indexPathForItem(at: point),
                ids.indices.contains(indexPath.item),
                let cell = view.cellForItem(at: indexPath)
            else { return }
            movingId = ids[indexPath.item]
            guard view.beginInteractiveMovementForItem(at: indexPath) else {
                movingId = nil
                return
            }
            movingCell = cell
            grabOffset = cell.center.x - point.x
            cardY = cell.center.y
            fingerX = point.x - view.contentOffset.x
            lastIndex = indexPath.item
            cell.layer.zPosition = 10
            configure(cell, ids[indexPath.item])
            GHaptics.medium()
            lastTick = CACurrentMediaTime()
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        private func track() {
            guard let view, movingId != nil else { return }
            let half = (movingCell?.bounds.width ?? 0) / 2
            let raw = view.contentOffset.x + fingerX + grabOffset
            let x = min(max(raw, half), max(half, view.contentSize.width - half))
            let target = CGPoint(x: x, y: cardY)
            view.updateInteractiveMovementTargetPosition(target)
            if let cell = movingCell, let index = view.indexPath(for: cell)?.item, index != lastIndex {
                lastIndex = index
                GHaptics.selection()
            }
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = link.timestamp
            let dt = min(max(now - lastTick, 0), 1.0 / 30)
            lastTick = now
            guard let view, movingId != nil else { return }
            let edge: CGFloat = 64
            let width = view.bounds.width
            var factor: CGFloat = 0
            if fingerX < edge {
                factor = -min(1, (edge - fingerX) / edge)
            } else if fingerX > width - edge {
                factor = min(1, (fingerX - (width - edge)) / edge)
            }
            guard factor != 0 else { return }
            let speed: CGFloat = 1400 * factor * abs(factor)
            let minX = -view.adjustedContentInset.left
            let maxX = max(minX, view.contentSize.width + view.adjustedContentInset.right - width)
            let next = min(max(view.contentOffset.x + speed * CGFloat(dt), minX), maxX)
            guard next != view.contentOffset.x else { return }
            view.contentOffset.x = next
            track()
        }

        private func finish(commit: Bool) {
            link?.invalidate()
            link = nil
            guard let view, let id = movingId else { return }
            if commit {
                view.endInteractiveMovement()
                GHaptics.light()
            } else {
                view.cancelInteractiveMovement()
            }
            movingId = nil
            lastIndex = nil
            if let cell = movingCell {
                cell.layer.zPosition = 0
                configure(cell, id)
            }
            movingCell = nil
        }

        func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
            guard movingId == nil, handleHit(point, in: collectionView) == nil else { return nil }
            guard let indexPath = indexPaths.first, ids.indices.contains(indexPath.item) else { return nil }
            let id = ids[indexPath.item]
            guard let strip, let item = byId[id], !strip.busy.contains(id) else { return nil }
            let index = indexPath.item
            let count = ids.count
            return UIContextMenuConfiguration(identifier: id as NSString, previewProvider: nil) { _ in
                var actions: [UIMenuElement] = [
                    UIAction(title: "Edit", image: UIImage(systemName: "pencil")) { _ in strip.onEdit(item) },
                    UIAction(title: "Send now", image: UIImage(systemName: GSymbol.send)) { _ in strip.onSendNow(item) },
                ]
                if index > 0 {
                    actions.append(UIAction(title: "Move earlier", image: UIImage(systemName: "arrow.left")) { _ in strip.onMove(id, -1) })
                }
                if index < count - 1 {
                    actions.append(UIAction(title: "Move later", image: UIImage(systemName: "arrow.right")) { _ in strip.onMove(id, 1) })
                }
                actions.append(UIAction(title: "Remove from queue", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in strip.onRemove(item) })
                return UIMenu(children: actions)
            }
        }

        func collectionView(_ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration, highlightPreviewForItemAt indexPath: IndexPath) -> UITargetedPreview? {
            targetedPreview(collectionView, indexPath)
        }

        func collectionView(_ collectionView: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration, dismissalPreviewForItemAt indexPath: IndexPath) -> UITargetedPreview? {
            targetedPreview(collectionView, indexPath)
        }

        private func targetedPreview(_ collectionView: UICollectionView, _ indexPath: IndexPath) -> UITargetedPreview? {
            guard let cell = collectionView.cellForItem(at: indexPath) else { return nil }
            let parameters = UIPreviewParameters()
            parameters.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: Theme.Radius.card)
            parameters.backgroundColor = .clear
            return UITargetedPreview(view: cell, parameters: parameters)
        }
    }
}

private final class QueueCollectionView: UICollectionView {
    var onWidthChange: (() -> Void)?
    private var lastWidth: CGFloat = 0

    override func layoutSubviews() {
        if bounds.width != lastWidth {
            lastWidth = bounds.width
            onWidthChange?()
        }
        super.layoutSubviews()
    }
}

private struct QueuedMessageCard: View {
    let item: RemoteQueuedMessage
    let busy: Bool
    let lifted: Bool
    let draggable: Bool
    let onEdit: () -> Void
    let onRemove: () -> Void
    let onSendNow: () -> Void
    let onMoveEarlier: (() -> Void)?
    let onMoveLater: (() -> Void)?
    @State private var pressed = false

    static func preview(of item: RemoteQueuedMessage) -> String {
        let collapsed = item.text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if !collapsed.isEmpty { return collapsed }
        return item.imageCount == 1 ? "1 image" : "\(item.imageCount) images"
    }

    private var preview: String { Self.preview(of: item) }

    @ObserveInjection var inject
    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            HStack(spacing: 0) {
                handle
                Button(action: onEdit) {
                    content
                }
                .buttonStyle(QueueCardPressStyle(pressed: $pressed))
                .disabled(busy)
                .accessibilityLabel("Queued message: \(preview)")
                .accessibilityHint("Moves it back into the message box. Drag the handle to reorder.")
            }
            .background(background, in: shape)
            .overlay {
                shape
                    .fill(Theme.Color.sheen.opacity(pressed && !lifted ? 0.06 : 0))
                    .allowsHitTesting(false)
            }
            .overlay(shape.strokeBorder(border, lineWidth: lifted ? 1 : Theme.Layout.hairline))
            .clipShape(shape)
            .compositingGroup()
            .shadow(color: .black.opacity(lifted ? 0.55 : 0), radius: lifted ? 18 : 0, y: lifted ? 10 : 0)
            .scaleEffect(lifted ? 1.05 : 1)
            .animation(Theme.Motion.pressRelease, value: lifted)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Send now", onSendNow)
            .accessibilityAction(named: "Remove from queue", onRemove)
            .accessibilityAction(named: "Move earlier") { onMoveEarlier?() }
            .accessibilityAction(named: "Move later") { onMoveLater?() }
        }
        .enableInjection()
    }

    private var background: Color {
        if item.failed { return Theme.Color.dangerSoft }
        return lifted ? Theme.Color.surfaceHi : Theme.Color.surface
    }

    private var border: Color {
        if item.failed { return Theme.Color.dangerBorder }
        return lifted ? Theme.Color.accentBorder : Theme.Color.border
    }

    private var content: some View {
        HStack(spacing: 8) {
            Text(item.failed ? "Couldn't send: \(preview)" : preview)
                .font(Theme.Font.make(.md))
                .foregroundStyle(item.failed ? Theme.Color.danger : Theme.Color.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if item.imageCount > 0, !item.text.isEmpty {
                HStack(spacing: 3) {
                    GIcon(GSymbol.photo, size: 9)
                    Text("\(item.imageCount)")
                        .font(Theme.Font.mono(10, .medium))
                }
                .foregroundStyle(Theme.Color.textMute)
                .accessibilityLabel(item.imageCount == 1 ? "1 image" : "\(item.imageCount) images")
            }
        }
        .padding(.trailing, Theme.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var handle: some View {
        ZStack {
            if busy {
                GSpinner(size: 10)
                    .foregroundStyle(Theme.Color.textMute)
            } else {
                GIcon(GSymbol.grip, size: 12, weight: .semibold)
                    .rotationEffect(.degrees(90))
                    .foregroundStyle(lifted ? Theme.Color.accent : draggable ? Theme.Color.textMute : Theme.Color.textFaint)
            }
        }
        .frame(width: QueueStrip.handleWidth, height: QueueStrip.cardHeight)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }
}

private struct QueueCardPressStyle: ButtonStyle {
    @Binding var pressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed, initial: true) { _, now in
                pressed = now
            }
    }
}

struct QueueSendButton: View {
    let disabled: Bool
    let onQueue: () async throws -> Void
    let onSendNow: () async throws -> Void
    var error: Binding<String?>
    @State private var working = false

    @ObserveInjection var inject
    var body: some View {
        Menu {
            Button {
                run(onQueue)
            } label: {
                Label("Queue for when Claude finishes", systemImage: GSymbol.queue)
            }
            Button {
                run(onSendNow)
            } label: {
                Label("Send now", systemImage: GSymbol.send)
            }
        } label: {
            label
        } primaryAction: {
            run(onQueue)
        }
        .menuStyle(.button)
        .buttonStyle(QueueSendButtonStyle(disabled: disabled || working))
        .disabled(disabled || working)
        .accessibilityLabel("Queue message")
        .accessibilityHint("Sends after Claude finishes. Touch and hold to send now instead.")
        .enableInjection()
    }

    private var label: some View {
        HStack(spacing: 5) {
            if working {
                GSpinner(size: 11)
            } else {
                GIcon(GSymbol.queue, size: 11)
            }
            Text("Queue")
                .font(Theme.Font.of(12.5, .semibold))
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    private func run(_ action: @escaping () async throws -> Void) {
        guard !working else { return }
        error.wrappedValue = nil
        working = true
        Task {
            do {
                try await action()
            } catch {
                self.error.wrappedValue = GError.message(error)
            }
            working = false
        }
    }
}

private struct QueueSendButtonStyle: ButtonStyle {
    let disabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.Color.accentInk)
            .background(configuration.isPressed ? Theme.Color.accentHi : Theme.Color.accent, in: Capsule())
            .contentShape(Capsule())
            .opacity(disabled ? 0.45 : 1)
            .animation(Theme.Motion.fast, value: disabled)
            .gPressFeel(configuration.isPressed, scale: 0.94)
    }
}
