import SwiftUI
import Observation

enum GOverlayKind { case modal, sheet }

struct GOverlayItem: Identifiable {
    let id: UUID
    var kind: GOverlayKind
    var onBackdrop: () -> Void
    var content: () -> AnyView
}

@MainActor
@Observable
final class GOverlayController {
    private(set) var items: [GOverlayItem] = []

    func present(_ item: GOverlayItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
    }

    func dismiss(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    func dismissAll() {
        items.removeAll()
    }

    func isPresented(_ id: UUID) -> Bool {
        items.contains { $0.id == id }
    }
}

struct GPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let kind: GOverlayKind
    let allowBackdrop: () -> Bool
    let build: (_ dismiss: @escaping () -> Void) -> AnyView
    @Environment(GOverlayController.self) private var overlay: GOverlayController?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, value in sync(value) }
            .onDisappear { overlay?.dismiss(id) }
    }

    private func sync(_ value: Bool) {
        guard let overlay else { return }
        guard value else {
            overlay.dismiss(id)
            return
        }
        UIApplication.dismissKeyboard()
        let binding = $isPresented
        let close: () -> Void = { binding.wrappedValue = false }
        let allow = allowBackdrop
        let build = build
        overlay.present(
            GOverlayItem(
                id: id,
                kind: kind,
                onBackdrop: { if allow() { close() } },
                content: { build(close) }
            )
        )
    }
}

struct GOverlayLayer: View {
    let controller: GOverlayController
    @State private var size: CGSize = .zero

    var body: some View {
        ZStack {
            ForEach(Array(controller.items.enumerated()), id: \.element.id) { index, item in
                Theme.Color.scrim
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { item.onBackdrop() }
                    .transition(.opacity)
                    .zIndex(Double(index * 2))
                panel(item)
                    .zIndex(Double(index * 2 + 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .environment(\.gScreenSize, size)
        .environment(controller)
        .animation(Theme.Motion.sheet, value: controller.items.map(\.id))
        .allowsHitTesting(!controller.items.isEmpty)
    }

    @ViewBuilder
    private func panel(_ item: GOverlayItem) -> some View {
        switch item.kind {
        case .modal:
            item.content()
                .padding(Theme.Space.s4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        case .sheet:
            item.content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .transition(.move(edge: .bottom))
        }
    }
}

struct GOverlayHost: ViewModifier {
    @State private var controller = GOverlayController()

    func body(content: Content) -> some View {
        content
            .environment(controller)
            .overlay { GOverlayLayer(controller: controller) }
    }
}

extension View {
    func gOverlayHost() -> some View {
        modifier(GOverlayHost())
    }
}
