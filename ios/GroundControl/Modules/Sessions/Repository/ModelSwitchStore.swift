import Foundation
import Observation

@MainActor @Observable
final class ModelSwitchStore {
    static let shared = ModelSwitchStore()

    struct Pending: Hashable {
        let model: String?
        let seq: Int
    }

    private(set) var switching: [String: Pending] = [:]
    private(set) var failed: [String: String] = [:]
    private(set) var next: [String: RemoteModelChoice] = [:]
    @ObservationIgnored private var seq = 0

    private init() {}

    static func defers(_ request: RemotePermissionRequest) -> Bool {
        request.kind == .plan || request.kind == .question
    }

    func label(for session: RemoteSessionSummary) -> String? {
        if let pending = switching[session.id] { return pending.model }
        if let choice = next[session.id] { return choice.model }
        return session.displayedModel
    }

    func setNext(_ sessionId: String, _ choice: RemoteModelChoice?) {
        next[sessionId] = choice
    }

    func takeNext(_ sessionId: String) -> RemoteModelChoice? {
        next.removeValue(forKey: sessionId)
    }

    func restoreNext(_ sessionId: String, _ choice: RemoteModelChoice?) {
        guard let choice, next[sessionId] == nil else { return }
        next[sessionId] = choice
    }

    func pick(_ sessionId: String, model: String?, deferred: Bool, resume: Bool) {
        failed[sessionId] = nil
        if deferred {
            next[sessionId] = RemoteModelChoice(model: model)
            return
        }
        next[sessionId] = nil
        seq += 1
        let ticket = Pending(model: model, seq: seq)
        switching[sessionId] = ticket
        Task {
            do {
                try await SessionsRepository.setModel(sessionId, model: model, resume: resume)
                guard switching[sessionId] == ticket else { return }
                switching[sessionId] = nil
                GHaptics.success()
            } catch {
                guard switching[sessionId] == ticket else { return }
                switching[sessionId] = nil
                failed[sessionId] = GError.message(error)
                GHaptics.error()
            }
        }
    }

    func reset() {
        switching = [:]
        failed = [:]
        next = [:]
    }
}

enum ModelName {
    static func format(_ id: String?) -> String {
        guard let id else { return "Default" }
        let bare = id.replacingOccurrences(of: #"\[[^\]]*\]\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if let m = bare.firstMatch(of: /^claude-([a-z]+)-(\d+)(?:[-.](\d+))?/) {
            return "\(m.1.capitalized) \(m.2)\(m.3.map { ".\($0)" } ?? "")"
        }
        if let m = bare.firstMatch(of: /^claude-(\d+)(?:[-.](\d+))?-([a-z]+)/) {
            return "\(m.3.capitalized) \(m.1)\(m.2.map { ".\($0)" } ?? "")"
        }
        if bare.wholeMatch(of: /[a-z]+/) != nil { return bare.capitalized }
        return bare
    }

    static func tokens(_ n: Double) -> String {
        if n >= 1_000_000 { return String(format: "%.2fM", n / 1_000_000) }
        if n >= 10_000 { return "\(Int((n / 1_000).rounded()))K" }
        if n >= 1_000 { return String(format: "%.1fK", n / 1_000) }
        return "\(Int(n))"
    }
}
