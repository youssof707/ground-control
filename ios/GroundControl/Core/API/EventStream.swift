import Foundation
import Observation

@MainActor @Observable
final class EventStream {
    enum Phase: Equatable {
        case idle
        case connecting
        case connected
        case reconnecting
    }

    static let shared = EventStream()

    private(set) var phase: Phase = .idle
    private(set) var lastError: String?
    private(set) var connectedAt: Date?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var eventHandlers: [(RemoteEvent) -> Void] = []
    @ObservationIgnored private var connectHandlers: [() -> Void] = []

    private init() {}

    func onEvent(_ handler: @escaping (RemoteEvent) -> Void) {
        eventHandlers.append(handler)
    }

    func onConnect(_ handler: @escaping () -> Void) {
        connectHandlers.append(handler)
    }

    var isRunning: Bool { task != nil }

    func start(client: APIClient) {
        if task != nil, token == client.pairing.token { return }
        stop()
        token = client.pairing.token
        phase = .connecting
        lastError = nil
        task = Task { [weak self] in
            await self?.run(client: client)
        }
    }

    func resume(client: APIClient) {
        if task != nil, token == client.pairing.token, phase == .connected || phase == .connecting { return }
        restart(client: client)
    }

    func restart(client: APIClient) {
        stop()
        start(client: client)
    }

    func stop() {
        task?.cancel()
        task = nil
        token = nil
        phase = .idle
        connectedAt = nil
    }

    private func run(client: APIClient) async {
        var delay: Double = 1
        while !Task.isCancelled {
            do {
                for try await message in client.events("/v1/events") {
                    if Task.isCancelled { return }
                    switch message {
                    case .open:
                        phase = .connected
                        connectedAt = .now
                        lastError = nil
                        delay = 1
                        connectHandlers.forEach { $0() }
                    case .event(let raw):
                        guard let event = RemoteEvent.decode(Data(raw.data.utf8)) else { continue }
                        eventHandlers.forEach { $0(event) }
                    }
                }
                if Task.isCancelled { return }
                lastError = "The connection to your Mac closed."
            } catch {
                if Task.isCancelled { return }
                let apiError = APIError.from(error)
                if apiError.isUnpaired { return }
                lastError = apiError.message
            }
            phase = .reconnecting
            connectedAt = nil
            try? await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 30)
        }
    }
}
