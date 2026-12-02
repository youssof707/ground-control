import Inject
import SwiftUI
import Observation

struct GOverlayItem: Identifiable {
    let id: UUID
    var onBackdrop: () -> Void
    var content: () -> AnyView
}

@MainActor
@Observable
final class GOverlayController {
    private(set) var items: [GOverlayItem] = []
    private(set) var sheets: Set<UUID> = []

    var isPresenting: Bool { !items.isEmpty || !sheets.isEmpty }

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

    func trackSheet(_ id: UUID, presented: Bool) {
        if presented {
            sheets.insert(id)
        } else {
            sheets.remove(id)
        }
    }
}

struct GPresenter: ViewModifier {
    @Binding var isPresented: Bool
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
                onBackdrop: { if allow() { close() } },
                content: { build(close) }
            )
        )
    }
}

struct GOverlayLayer: View {
    let controller: GOverlayController
    @State private var size: CGSize = .zero

    private static let panelTransition = AnyTransition.asymmetric(
        insertion: AnyTransition.opacity.combined(with: .scale(scale: 0.94)).animation(Theme.Motion.spring),
        removal: AnyTransition.opacity.animation(Theme.Motion.fast)
    )

    @ObserveInjection var inject
    var body: some View {
        ZStack {
            ForEach(Array(controller.items.enumerated()), id: \.element.id) { index, item in
                Theme.Color.scrim
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { item.onBackdrop() }
                    .transition(.opacity)
                    .zIndex(Double(index * 2))
                item.content()
                    .padding(Theme.Space.s4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(Self.panelTransition)
                    .zIndex(Double(index * 2 + 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .environment(\.gScreenSize, size)
        .environment(controller)
        .animation(Theme.Motion.overlay, value: controller.items.map(\.id))
        .allowsHitTesting(!controller.items.isEmpty)
        .enableInjection()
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
