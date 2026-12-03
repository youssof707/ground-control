import Foundation

extension Date {
    init(ms: Double) {
        self.init(timeIntervalSince1970: ms / 1000)
    }
}

enum SessionStatus: String, Codable, Hashable, Sendable {
    case idle
    case running
    case awaitingPermission = "awaiting_permission"
    case done
    case errored
    case cancelled
    case usageLimit = "usage_limit"

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SessionStatus(rawValue: raw) ?? .idle
    }
}

enum SessionMode: String, Codable, Hashable, Sendable {
    case plan
    case acceptEdits

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SessionMode(rawValue: raw) ?? .plan
    }
}

enum RemoteSectionColor: String, Codable, Hashable, Sendable {
    case blue
    case red
    case gray

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RemoteSectionColor(rawValue: raw) ?? .gray
    }
}

struct RemoteSessionGroup: Codable, Hashable, Sendable {
    let id: String
    let name: String
    let color: RemoteSectionColor
    let createdAt: Double
}

struct RemoteSessionWorktree: Codable, Hashable, Sendable {
    let id: String
    let name: String
    let baseDir: String
    let color: RemoteSectionColor
}

struct RemoteSessionSummary: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    let status: SessionStatus
    let mode: SessionMode
    let cwd: String
    let folderName: String
    let model: String?
    let displayedModel: String?
    let modelPending: Bool?
    let contextTokens: Double?
    let usage: RemoteSessionUsage?
    let createdAt: Double?
    let updatedAt: Double
    let pendingPermissions: Int
    let backgroundTasks: Int?
    let isScheduled: Bool
    var group: RemoteSessionGroup?
    var worktree: RemoteSessionWorktree?
    var babysit: BabysitConfig?

    var updatedDate: Date { Date(ms: updatedAt) }
    var isBabysat: Bool { babysit?.isArmed == true }
    var isRunning: Bool { status == .running }
    var liveTasks: Int { backgroundTasks ?? 0 }
    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled session" : trimmed
    }
}

struct RemoteSessionUsage: Codable, Hashable, Sendable {
    let input: Double
    let output: Double
}

struct RemoteModelChoice: Encodable, Hashable, Sendable {
    let model: String?

    private enum Keys: String, CodingKey { case model }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        if let model { try c.encode(model, forKey: .model) } else { try c.encodeNil(forKey: .model) }
    }
}

struct RemoteModelRow: Decodable, Identifiable, Hashable, Sendable {
    let value: String?
    let title: String
    let subtitle: String?
    let selected: Bool

    var id: String { value ?? "__default__" }
}

struct RemoteModelRowsResponse: Decodable, Sendable {
    let rows: [RemoteModelRow]
}

struct RemoteSetSessionModelBody: Encodable, Sendable {
    let model: String?
    let resume: Bool

    private enum Keys: String, CodingKey { case model, resume }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        if let model { try c.encode(model, forKey: .model) } else { try c.encodeNil(forKey: .model) }
        try c.encode(resume, forKey: .resume)
    }
}

struct RemoteDeletedSession: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let sessionId: String
    let title: String
    let folderName: String
    let deletedAt: Double
    let worktreeDeleted: Bool

    var deletedDate: Date { Date(ms: deletedAt) }
    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled session" : trimmed
    }
}

enum RemoteTranscriptKind: String, Codable, Hashable, Sendable {
    case user
    case assistant
    case thinking
    case tool
    case marker
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RemoteTranscriptKind(rawValue: raw) ?? .unknown
    }
}

struct RemoteTranscriptItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let ts: Double
    let kind: RemoteTranscriptKind
    let text: String
    let toolName: String?
    let toolSummary: String?
    let isError: Bool?
    let images: [RemoteImageAttachment]?

    var failed: Bool { isError ?? false }
    var failedResultOnly: Bool { failed && toolSummary == nil }
}

enum RemotePermissionKind: String, Codable, Hashable, Sendable {
    case tool
    case plan
    case question

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RemotePermissionKind(rawValue: raw) ?? .tool
    }
}

struct RemotePermissionRequest: Codable, Identifiable, Hashable, Sendable {
    let requestId: String
    let sessionId: String
    let toolName: String
    let input: [String: JSONValue]
    let kind: RemotePermissionKind

    var id: String { requestId }
}

enum ScheduleStatusColor: String, Codable, Hashable, Sendable {
    case green
    case yellow
    case red

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ScheduleStatusColor(rawValue: raw) ?? .yellow
    }
}

struct RemoteScheduleStatus: Codable, Hashable, Sendable {
    let color: ScheduleStatusColor
    let line: String
    let at: Double

    var date: Date { Date(ms: at) }
}

struct RemoteScheduleSummary: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    var enabled: Bool
    let timingLabel: String
    let nextRunAt: Double?
    var lastStatus: RemoteScheduleStatus?
    let lastRunAt: Double?
    let running: Bool
    let title: String?
    let prompt: String?
    let cwd: String?
    let folderName: String?
    let model: String?
    let kind: ScheduleKind?
    let babysit: BabysitConfig?
    var alwaysShowStatus: Bool?
    let chimeOnYellow: Bool?
    let chimeOnRed: Bool?
    let sessionId: String?
    let lastSkipReason: String?
    let lastError: String?
    let group: RemoteSessionGroup?

    var nextRunDate: Date? { nextRunAt.map(Date.init(ms:)) }
    var lastRunDate: Date? { lastRunAt.map(Date.init(ms:)) }
    var isEditable: Bool { kind != nil && prompt != nil && cwd != nil }
}

enum ScheduleKind: Codable, Hashable, Sendable {
    case once(at: Double)
    case repeating(everyMs: Double)
    case daily(minuteOfDay: Int)
    case weekly(days: [Int], minuteOfDay: Int)

    private enum Keys: String, CodingKey { case type, at, everyMs, minuteOfDay, days }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "once": self = .once(at: try c.decode(Double.self, forKey: .at))
        case "repeat": self = .repeating(everyMs: try c.decode(Double.self, forKey: .everyMs))
        case "daily": self = .daily(minuteOfDay: try c.decode(Int.self, forKey: .minuteOfDay))
        case "weekly":
            self = .weekly(
                days: try c.decode([Int].self, forKey: .days),
                minuteOfDay: try c.decode(Int.self, forKey: .minuteOfDay)
            )
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown schedule kind")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .once(let at):
            try c.encode("once", forKey: .type)
            try c.encode(at, forKey: .at)
        case .repeating(let everyMs):
            try c.encode("repeat", forKey: .type)
            try c.encode(everyMs, forKey: .everyMs)
        case .daily(let minuteOfDay):
            try c.encode("daily", forKey: .type)
            try c.encode(minuteOfDay, forKey: .minuteOfDay)
        case .weekly(let days, let minuteOfDay):
            try c.encode("weekly", forKey: .type)
            try c.encode(days, forKey: .days)
            try c.encode(minuteOfDay, forKey: .minuteOfDay)
        }
    }
}

enum BabysitGateRule: Codable, Hashable, Sendable {
    case none
    case approve
    case deny(message: String)

    private enum Keys: String, CodingKey { case action, message }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .action) {
        case "approve": self = .approve
        case "deny": self = .deny(message: (try? c.decode(String.self, forKey: .message)) ?? "")
        default: self = .none
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .none: try c.encode("none", forKey: .action)
        case .approve: try c.encode("approve", forKey: .action)
        case .deny(let message):
            try c.encode("deny", forKey: .action)
            try c.encode(message, forKey: .message)
        }
    }
}

enum BabysitQuestionRule: Codable, Hashable, Sendable {
    case none
    case answer(message: String)

    private enum Keys: String, CodingKey { case action, message }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if try c.decode(String.self, forKey: .action) == "answer",
           let message = try? c.decode(String.self, forKey: .message) {
            self = .answer(message: message)
        } else {
            self = .none
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .none: try c.encode("none", forKey: .action)
        case .answer(let message):
            try c.encode("answer", forKey: .action)
            try c.encode(message, forKey: .message)
        }
    }
}

struct BabysitConfig: Codable, Hashable, Sendable {
    var plan: BabysitGateRule
    var permission: BabysitGateRule
    var question: BabysitQuestionRule
    var keepAwake: Bool
    var autoResume: Bool

    static let empty = BabysitConfig(plan: .none, permission: .none, question: .none, keepAwake: false, autoResume: false)

    var isArmed: Bool {
        plan != .none || permission != .none || question != .none || keepAwake || autoResume
    }
}

struct RemoteScheduleInput: Encodable, Sendable {
    let title: String?
    let prompt: String
    let cwd: String
    let model: String?
    let kind: ScheduleKind
    let babysit: BabysitConfig
    let alwaysShowStatus: Bool
    let chimeOnYellow: Bool
    let chimeOnRed: Bool
}

struct RemoteScheduleResponse: Decodable, Sendable {
    let schedule: RemoteScheduleSummary
}

struct RemoteScheduleDefaults: Decodable, Sendable {
    let defaultModel: String?
    let defaultBabysit: BabysitConfig?
    let defaultCwd: String?
}

struct RemoteModel: Decodable, Identifiable, Hashable, Sendable {
    let value: String
    let displayName: String
    let description: String

    var id: String { value }
}

struct RemoteModelsResponse: Decodable, Sendable {
    let models: [RemoteModel]
}

struct RemoteSetScheduleAlwaysShowBody: Encodable, Sendable {
    let alwaysShowStatus: Bool
}

struct RemoteWorkspace: Codable, Identifiable, Hashable, Sendable {
    let cwd: String
    let folderName: String

    var id: String { cwd }
}

struct RemoteInfo: Codable, Hashable, Sendable {
    let name: String
    let version: String
    let tailnetIp: String
}

struct RemoteStartSessionBody: Encodable, Sendable {
    let cwd: String
    let prompt: String
    let images: [RemoteImageAttachment]?
    let mode: SessionMode
}

enum RemoteImageMediaType: String, Codable, Hashable, Sendable {
    case jpeg = "image/jpeg"
    case png = "image/png"
    case gif = "image/gif"
    case webp = "image/webp"
}

struct RemoteImageAttachment: Codable, Hashable, Sendable {
    let mediaType: RemoteImageMediaType
    let data: String
}

struct RemoteSendMessageBody: Encodable, Sendable {
    let text: String
    let images: [RemoteImageAttachment]?
    var switchModel: RemoteModelChoice?
}

struct RemoteQueuedMessage: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let text: String
    let imageCount: Int
    let queuedAt: Double
    let error: String?

    var failed: Bool { error != nil }
}

struct RemoteSessionQueue: Codable, Hashable, Sendable {
    var held: Bool
    var items: [RemoteQueuedMessage]

    static let empty = RemoteSessionQueue(held: false, items: [])
}

struct RemoteBackgroundTask: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let type: String?
    let description: String
    let startedAt: Double
    let dueAt: Double?
    let schedule: String?

    var isScheduled: Bool { type == "wakeup" || type == "cron" }

    var kind: String {
        guard let type else { return "task" }
        if type == "wakeup" { return "wakeup" }
        if type == "cron" { return "loop" }
        if type == "detached_process" { return "detached" }
        let lower = type.lowercased()
        if lower.contains("bash") || lower.contains("shell") { return "shell" }
        if lower.contains("agent") { return "agent" }
        if lower.contains("workflow") { return "workflow" }
        return "task"
    }
}

struct RemoteSessionGit: Codable, Hashable, Sendable {
    let branch: String?
    let head: String?
    let changed: Int
}

struct RemoteSessionGitResponse: Decodable, Sendable {
    let git: RemoteSessionGit?
}

struct RemoteBackgroundTasksResponse: Decodable, Sendable {
    let tasks: [RemoteBackgroundTask]
}

struct RemoteQueueItemResponse: Decodable, Sendable {
    let item: RemoteQueuedMessage
}

struct RemoteTakenMessage: Decodable, Sendable {
    let text: String
    let images: [RemoteImageAttachment]
}

struct RemoteReorderQueueBody: Encodable, Sendable {
    let ids: [String]
}

struct RemoteRenameSessionBody: Encodable, Sendable {
    let title: String
}

struct RemoteSetBabysitBody: Encodable, Sendable {
    let config: BabysitConfig?

    private enum Keys: String, CodingKey { case config }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        if let config {
            try c.encode(config, forKey: .config)
        } else {
            try c.encodeNil(forKey: .config)
        }
    }
}

struct RemotePermissionDecisionBody: Encodable, Sendable {
    let decision: RemotePermissionDecision
    let switchModel: RemoteModelChoice?

    private enum Keys: String, CodingKey { case switchModel }

    func encode(to encoder: Encoder) throws {
        try decision.encode(to: encoder)
        var c = encoder.container(keyedBy: Keys.self)
        try c.encodeIfPresent(switchModel, forKey: .switchModel)
    }
}

enum RemotePermissionDecision: Encodable, Sendable {
    case allow(answers: [String: String]? = nil)
    case deny(message: String? = nil)

    private enum Keys: String, CodingKey { case behavior, answers, message }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .allow(let answers):
            try c.encode("allow", forKey: .behavior)
            try c.encodeIfPresent(answers, forKey: .answers)
        case .deny(let message):
            try c.encode("deny", forKey: .behavior)
            try c.encodeIfPresent(message, forKey: .message)
        }
    }
}

struct RemoteSetScheduleEnabledBody: Encodable, Sendable {
    let enabled: Bool
}

struct RemoteSessionsResponse: Decodable, Sendable {
    let sessions: [RemoteSessionSummary]
}

struct RemoteDeletedSessionsResponse: Decodable, Sendable {
    let sessions: [RemoteDeletedSession]
}

struct RemoteRestoreSessionResponse: Decodable, Sendable {
    let session: RemoteSessionSummary
}

struct RemoteTranscriptResponse: Decodable, Sendable {
    let items: [RemoteTranscriptItem]
}

struct RemoteStartSessionResponse: Decodable, Sendable {
    let session: RemoteSessionSummary
}

struct RemotePermissionsResponse: Decodable, Sendable {
    let requests: [RemotePermissionRequest]
}

struct RemoteWorkspacesResponse: Decodable, Sendable {
    let workspaces: [RemoteWorkspace]
}

struct RemoteSchedulesResponse: Decodable, Sendable {
    let schedules: [RemoteScheduleSummary]
}

enum RemoteEvent: Sendable {
    case session(RemoteSessionSummary)
    case sessionRemoved(String)
    case transcript(sessionId: String, item: RemoteTranscriptItem)
    case permissions([RemotePermissionRequest])
    case schedules([RemoteScheduleSummary])
    case queue(sessionId: String, queue: RemoteSessionQueue)
    case resync

    private struct Envelope: Decodable { let type: String }
    private struct SessionPayload: Decodable { let session: RemoteSessionSummary }
    private struct RemovedPayload: Decodable { let sessionId: String }
    private struct TranscriptPayload: Decodable { let sessionId: String; let item: RemoteTranscriptItem }
    private struct PermissionsPayload: Decodable { let requests: [RemotePermissionRequest] }
    private struct SchedulesPayload: Decodable { let schedules: [RemoteScheduleSummary] }
    private struct QueuePayload: Decodable { let sessionId: String; let held: Bool; let items: [RemoteQueuedMessage] }

    static func decode(_ data: Data) -> RemoteEvent? {
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: data) else { return nil }
        switch envelope.type {
        case "session":
            return (try? decoder.decode(SessionPayload.self, from: data)).map { .session($0.session) }
        case "sessionRemoved":
            return (try? decoder.decode(RemovedPayload.self, from: data)).map { .sessionRemoved($0.sessionId) }
        case "transcript":
            return (try? decoder.decode(TranscriptPayload.self, from: data)).map {
                .transcript(sessionId: $0.sessionId, item: $0.item)
            }
        case "permissions":
            return (try? decoder.decode(PermissionsPayload.self, from: data)).map { .permissions($0.requests) }
        case "schedules":
            return (try? decoder.decode(SchedulesPayload.self, from: data)).map { .schedules($0.schedules) }
        case "queue":
            return (try? decoder.decode(QueuePayload.self, from: data)).map {
                .queue(sessionId: $0.sessionId, queue: RemoteSessionQueue(held: $0.held, items: $0.items))
            }
        case "resync":
            return .resync
        default:
            return nil
        }
    }
}
