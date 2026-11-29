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

struct RemoteSessionSummary: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let status: SessionStatus
    let mode: SessionMode
    let cwd: String
    let folderName: String
    let model: String?
    let updatedAt: Double
    let pendingPermissions: Int
    let isScheduled: Bool

    var updatedDate: Date { Date(ms: updatedAt) }
    var isRunning: Bool { status == .running }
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

    var failed: Bool { isError ?? false }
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
    let enabled: Bool
    let timingLabel: String
    let nextRunAt: Double?
    let lastStatus: RemoteScheduleStatus?
    let lastRunAt: Double?
    let running: Bool

    var nextRunDate: Date? { nextRunAt.map(Date.init(ms:)) }
    var lastRunDate: Date? { lastRunAt.map(Date.init(ms:)) }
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
    let mode: SessionMode
}

struct RemoteSendMessageBody: Encodable, Sendable {
    let text: String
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
    case resync

    private struct Envelope: Decodable { let type: String }
    private struct SessionPayload: Decodable { let session: RemoteSessionSummary }
    private struct RemovedPayload: Decodable { let sessionId: String }
    private struct TranscriptPayload: Decodable { let sessionId: String; let item: RemoteTranscriptItem }
    private struct PermissionsPayload: Decodable { let requests: [RemotePermissionRequest] }
    private struct SchedulesPayload: Decodable { let schedules: [RemoteScheduleSummary] }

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
        case "resync":
            return .resync
        default:
            return nil
        }
    }
}
