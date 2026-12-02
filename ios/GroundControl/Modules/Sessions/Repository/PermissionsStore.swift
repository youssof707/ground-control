import Foundation
import Observation

@MainActor @Observable
final class PermissionsStore {
    static let shared = PermissionsStore()

    private(set) var requests: [RemotePermissionRequest] = []
    private(set) var loaded = false
    private(set) var error: String?

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    private init() {}

    func requests(for sessionId: String) -> [RemotePermissionRequest] {
        requests.filter { $0.sessionId == sessionId }
    }

    func load() async {
        if let loadTask {
            await loadTask.value
            return
        }
        let task = Task {
            do {
                let next = try await PermissionsRepository.list()
                guard !Task.isCancelled else { return }
                requests = next
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.error = GError.message(error)
            }
            loaded = true
        }
        loadTask = task
        await task.value
        if loadTask == task { loadTask = nil }
    }

    func apply(_ event: RemoteEvent) {
        switch event {
        case .permissions(let next):
            requests = next
            loaded = true
        case .resync:
            Task { await load() }
        default:
            break
        }
    }

    func respond(_ request: RemotePermissionRequest, decision: RemotePermissionDecision) async throws {
        let models = ModelSwitchStore.shared
        let deferred = ModelSwitchStore.defers(request) ? models.takeNext(request.sessionId) : nil
        do {
            try await PermissionsRepository.respond(request.requestId, decision: decision, switchModel: deferred)
        } catch let error as APIError where error.status == 404 {
            requests.removeAll { $0.requestId == request.requestId }
            return
        } catch {
            models.restoreNext(request.sessionId, deferred)
            throw error
        }
        requests.removeAll { $0.requestId == request.requestId }
    }

    func reset() {
        loadTask?.cancel()
        loadTask = nil
        requests = []
        loaded = false
        error = nil
    }
}
