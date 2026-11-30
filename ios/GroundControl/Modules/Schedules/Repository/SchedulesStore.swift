import Foundation
import Observation

@MainActor @Observable
final class SchedulesStore {
    static let shared = SchedulesStore()

    private(set) var schedules: [RemoteScheduleSummary] = []
    private(set) var loaded = false
    private(set) var error: String?
    private(set) var models: [RemoteModel]?
    private(set) var defaults: RemoteScheduleDefaults?

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var modelsTask: Task<Void, Never>?

    private init() {}

    func schedule(_ id: String) -> RemoteScheduleSummary? {
        schedules.first { $0.id == id }
    }

    func schedule(forSession sessionId: String) -> RemoteScheduleSummary? {
        schedules.first { $0.sessionId == sessionId }
    }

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

    func loadFormData() async {
        async let defaults: Void = loadDefaults()
        async let models: Void = loadModels()
        _ = await (defaults, models)
    }

    private func loadDefaults() async {
        guard let next = try? await SchedulesRepository.defaults() else { return }
        defaults = next
    }

    private func loadModels() async {
        if models != nil { return }
        if let modelsTask {
            await modelsTask.value
            return
        }
        let task = Task {
            if let next = try? await SchedulesRepository.models() { models = next }
        }
        modelsTask = task
        await task.value
        modelsTask = nil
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
        mutate(schedule.id) { $0.enabled = enabled }
    }

    func setAlwaysShow(_ schedule: RemoteScheduleSummary, alwaysShow: Bool) async throws {
        try await SchedulesRepository.setAlwaysShow(schedule.id, alwaysShow: alwaysShow)
        mutate(schedule.id) { $0.alwaysShowStatus = alwaysShow }
    }

    func run(_ schedule: RemoteScheduleSummary) async throws {
        try await SchedulesRepository.run(schedule.id)
    }

    func stop(_ schedule: RemoteScheduleSummary) async throws {
        try await SchedulesRepository.stop(schedule.id)
    }

    func clearStatus(_ schedule: RemoteScheduleSummary) async throws {
        try await SchedulesRepository.clearStatus(schedule.id)
        mutate(schedule.id) { $0.lastStatus = nil }
    }

    func create(_ input: RemoteScheduleInput) async throws -> RemoteScheduleSummary {
        let created = try await SchedulesRepository.create(input)
        upsert(created)
        return created
    }

    func update(_ id: String, _ input: RemoteScheduleInput) async throws -> RemoteScheduleSummary {
        let updated = try await SchedulesRepository.update(id, input)
        upsert(updated)
        return updated
    }

    func remove(_ schedule: RemoteScheduleSummary) async throws {
        try await SchedulesRepository.remove(schedule.id)
        schedules.removeAll { $0.id == schedule.id }
    }

    func reset() {
        loadTask?.cancel()
        loadTask = nil
        modelsTask?.cancel()
        modelsTask = nil
        schedules = []
        loaded = false
        error = nil
        models = nil
        defaults = nil
    }

    private func upsert(_ schedule: RemoteScheduleSummary) {
        if let index = schedules.firstIndex(where: { $0.id == schedule.id }) {
            schedules[index] = schedule
        } else {
            schedules.append(schedule)
        }
    }

    private func mutate(_ id: String, _ change: (inout RemoteScheduleSummary) -> Void) {
        guard let index = schedules.firstIndex(where: { $0.id == id }) else { return }
        change(&schedules[index])
    }
}
