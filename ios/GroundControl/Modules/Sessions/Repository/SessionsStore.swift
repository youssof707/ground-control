import Foundation
import Observation

@MainActor @Observable
final class SessionsStore {
    static let shared = SessionsStore()

    private(set) var sessions: [RemoteSessionSummary] = []
    private(set) var loaded = false
    private(set) var error: String?
    private(set) var transcripts: [String: [RemoteTranscriptItem]] = [:]
    private(set) var transcriptErrors: [String: String] = [:]
    private(set) var removed: Set<String> = []
    private(set) var queues: [String: RemoteSessionQueue] = [:]
    private(set) var deleted: [RemoteDeletedSession] = []
    private(set) var deletedLoaded = false
    private(set) var deletedError: String?

    @ObservationIgnored private var listTask: Task<Void, Never>?
    @ObservationIgnored private var transcriptTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var buffered: [String: [RemoteTranscriptItem]] = [:]
    @ObservationIgnored private var watching: [String: Int] = [:]

    private init() {}

    func session(_ id: String) -> RemoteSessionSummary? {
        sessions.first { $0.id == id }
    }

    func load() async {
        if let listTask {
            await listTask.value
            return
        }
        let task = Task { await performLoad() }
        listTask = task
        await task.value
        if listTask == task { listTask = nil }
    }

    private func performLoad() async {
        do {
            let list = try await SessionsRepository.list()
            guard !Task.isCancelled else { return }
            let ids = Set(list.map(\.id))
            let gone = Set(sessions.map(\.id)).subtracting(ids)
            sessions = Self.sorted(list)
            removed.subtract(ids)
            removed.formUnion(gone)
            for id in gone {
                transcripts[id] = nil
                transcriptErrors[id] = nil
            }
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = GError.message(error)
        }
        loaded = true
    }

    func loadTranscript(_ id: String) async {
        if let existing = transcriptTasks[id] {
            await existing.value
            return
        }
        let task = Task { await performTranscriptLoad(id) }
        transcriptTasks[id] = task
        await task.value
        if transcriptTasks[id] == task { transcriptTasks[id] = nil }
    }

    private func performTranscriptLoad(_ id: String) async {
        buffered[id] = []
        do {
            var items = try await SessionsRepository.transcript(id)
            guard !Task.isCancelled else { return }
            for item in buffered[id] ?? [] {
                if let index = items.firstIndex(where: { $0.id == item.id }) {
                    items[index] = item
                } else {
                    items.append(item)
                }
            }
            transcripts[id] = items
            transcriptErrors[id] = nil
        } catch {
            guard !Task.isCancelled else { return }
            transcriptErrors[id] = GError.message(error)
        }
        buffered[id] = nil
    }

    func queue(_ id: String) -> RemoteSessionQueue {
        queues[id] ?? .empty
    }

    func loadQueue(_ id: String) async {
        guard let next = try? await SessionsRepository.queue(id) else { return }
        queues[id] = next
    }

    func enqueue(_ sessionId: String, text: String, images: [RemoteImageAttachment] = []) async throws {
        let models = ModelSwitchStore.shared
        let choice = models.takeNext(sessionId)
        let item: RemoteQueuedMessage
        do {
            item = try await SessionsRepository.enqueue(sessionId, text: text, images: images, switchModel: choice)
        } catch {
            models.restoreNext(sessionId, choice)
            throw error
        }
        var current = queue(sessionId)
        guard !current.items.contains(where: { $0.id == item.id }) else { return }
        current.items.append(item)
        queues[sessionId] = current
    }

    func removeQueued(_ sessionId: String, messageId: String) async throws {
        let before = queues[sessionId]
        dropQueued(sessionId, messageId: messageId)
        do {
            try await SessionsRepository.removeQueued(sessionId, messageId: messageId)
        } catch {
            if let before, queues[sessionId]?.items.contains(where: { $0.id == messageId }) != true {
                queues[sessionId] = before
            }
            throw error
        }
    }

    func takeQueued(_ sessionId: String, messageId: String) async throws -> RemoteTakenMessage {
        let taken = try await SessionsRepository.takeQueued(sessionId, messageId: messageId)
        dropQueued(sessionId, messageId: messageId)
        return taken
    }

    func sendQueuedNow(_ sessionId: String, messageId: String) async throws {
        try await SessionsRepository.sendQueuedNow(sessionId, messageId: messageId)
        dropQueued(sessionId, messageId: messageId)
    }

    func reorderQueued(_ sessionId: String, ids: [String]) async throws {
        guard var current = queues[sessionId] else { return }
        let before = current
        let rank = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        current.items.sort { (rank[$0.id] ?? .max) < (rank[$1.id] ?? .max) }
        queues[sessionId] = current
        do {
            queues[sessionId] = try await SessionsRepository.reorderQueue(sessionId, ids: ids)
        } catch {
            if queues[sessionId] == current { queues[sessionId] = before }
            throw error
        }
    }

    private func dropQueued(_ sessionId: String, messageId: String) {
        guard var current = queues[sessionId] else { return }
        current.items.removeAll { $0.id == messageId }
        queues[sessionId] = current
    }

    func watch(_ id: String) {
        watching[id, default: 0] += 1
    }

    func unwatch(_ id: String) {
        let next = (watching[id] ?? 1) - 1
        watching[id] = next > 0 ? next : nil
    }

    func apply(_ event: RemoteEvent) {
        switch event {
        case .session(let summary):
            upsert(summary)
        case .sessionRemoved(let id):
            sessions.removeAll { $0.id == id }
            transcripts[id] = nil
            queues[id] = nil
            removed.insert(id)
        case .transcript(let sessionId, let item):
            if buffered[sessionId] != nil {
                buffered[sessionId]?.append(item)
            }
            guard var items = transcripts[sessionId] else { return }
            if let index = items.lastIndex(where: { $0.id == item.id }) {
                items[index] = item
            } else {
                items.append(item)
            }
            transcripts[sessionId] = items
        case .queue(let sessionId, let queue):
            queues[sessionId] = queue
        case .resync:
            Task { await resync() }
        case .permissions, .schedules:
            break
        }
    }

    func resync() async {
        let active = Set(watching.keys)
        for id in transcripts.keys where !active.contains(id) {
            transcripts[id] = nil
        }
        for id in queues.keys where !active.contains(id) {
            queues[id] = nil
        }
        await load()
        for id in active where !removed.contains(id) {
            await loadTranscript(id)
            await loadQueue(id)
        }
    }

    func upsert(_ summary: RemoteSessionSummary) {
        removed.remove(summary.id)
        if let index = sessions.firstIndex(where: { $0.id == summary.id }) {
            sessions[index] = summary
        } else {
            sessions.append(summary)
        }
        sessions = Self.sorted(sessions)
    }

    func send(_ sessionId: String, text: String, images: [RemoteImageAttachment] = []) async throws {
        let models = ModelSwitchStore.shared
        let choice = models.takeNext(sessionId)
        do {
            try await SessionsRepository.send(sessionId, text: text, images: images, switchModel: choice)
        } catch {
            models.restoreNext(sessionId, choice)
            throw error
        }
    }

    func rename(_ sessionId: String, title: String) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        try await SessionsRepository.rename(sessionId, title: trimmed)
        guard let index = sessions.firstIndex(where: { $0.id == sessionId }) else { return }
        sessions[index].title = trimmed
    }

    func setBabysit(_ sessionId: String, config: BabysitConfig?) async throws {
        upsert(try await SessionsRepository.setBabysit(sessionId, config: config))
    }

    func delete(_ sessionId: String) async throws {
        try await SessionsRepository.delete(sessionId)
        sessions.removeAll { $0.id == sessionId }
        transcripts[sessionId] = nil
        transcriptErrors[sessionId] = nil
    }

    func interrupt(_ sessionId: String) async throws {
        try await SessionsRepository.interrupt(sessionId)
    }

    func loadDeleted() async {
        do {
            deleted = try await SessionsRepository.deleted()
            deletedError = nil
        } catch {
            deletedError = GError.message(error)
        }
        deletedLoaded = true
    }

    func restore(_ entry: RemoteDeletedSession) async throws {
        let summary = try await SessionsRepository.restore(entry.id)
        deleted.removeAll { $0.id == entry.id }
        upsert(summary)
    }

    func start(cwd: String, prompt: String, images: [RemoteImageAttachment] = [], mode: SessionMode) async throws -> RemoteSessionSummary {
        let summary = try await SessionsRepository.start(cwd: cwd, prompt: prompt, images: images, mode: mode)
        upsert(summary)
        return summary
    }

    func reset() {
        listTask?.cancel()
        listTask = nil
        transcriptTasks.values.forEach { $0.cancel() }
        transcriptTasks = [:]
        buffered = [:]
        sessions = []
        transcripts = [:]
        transcriptErrors = [:]
        queues = [:]
        removed = []
        deleted = []
        deletedLoaded = false
        deletedError = nil
        loaded = false
        error = nil
    }

    private static func sorted(_ list: [RemoteSessionSummary]) -> [RemoteSessionSummary] {
        list.sorted { a, b in
            let ka = a.createdAt ?? a.updatedAt
            let kb = b.createdAt ?? b.updatedAt
            return ka != kb ? ka > kb : a.id > b.id
        }
    }
}
