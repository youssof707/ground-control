import Observation

@MainActor
@Observable
final class GDrawer {
    private(set) var isOpen = false
    @ObservationIgnored var gate: @MainActor () -> Bool = { true }
    @ObservationIgnored weak var controller: GDrawerController?

    func open() {
        guard let controller else {
            isOpen = true
            return
        }
        controller.settle(open: true, velocity: 0)
    }

    func close() {
        guard let controller else {
            isOpen = false
            return
        }
        controller.settle(open: false, velocity: 0)
    }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func didCommit(_ open: Bool) {
        if isOpen != open { isOpen = open }
    }
}
