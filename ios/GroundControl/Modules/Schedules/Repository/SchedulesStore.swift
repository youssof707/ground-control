import Foundation
import Observation

@MainActor @Observable
final class SchedulesStore {
    static let shared = SchedulesStore()

    private(set) var schedules: [RemoteScheduleSummary] = []
    private(set) var loaded = false
    private(set) var error: String?

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    private init() {}

    func load() async {
        if let loadTask {
            await loadTask.value
            return
        }
        let task = Task {
            do {
                let next = try await SchedulesRepository.list()
                guard !Task.isCancelled else { return }
                schedules = next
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
        case .schedules(let next):
            schedules = next
            loaded = true
            error = nil
        case .resync:
            Task { await load() }
        default:
            break
        }
    }

    func setEnabled(_ schedule: RemoteScheduleSummary, enabled: Bool) async throws {
        try await SchedulesRepository.setEnabled(schedule.id, enabled: enabled)
        guard let index = schedules.firstIndex(where: { $0.id == schedule.id }) else { return }
        let current = schedules[index]
        schedules[index] = RemoteScheduleSummary(
            id: current.id,
            name: current.name,
            enabled: enabled,
            timingLabel: current.timingLabel,
            nextRunAt: current.nextRunAt,
            lastStatus: current.lastStatus,
            lastRunAt: current.lastRunAt,
            running: current.running
        )
    }

    func run(_ schedule: RemoteScheduleSummary) async throws {
        try await SchedulesRepository.run(schedule.id)
    }

    func reset() {
        loadTask?.cancel()
        loadTask = nil
        schedules = []
        loaded = false
        error = nil
    }
}
