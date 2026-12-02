import Foundation

@MainActor
enum SessionsRepository {
    static func list() async throws -> [RemoteSessionSummary] {
        let response: RemoteSessionsResponse = try await APIClient.current().request("GET", "/v1/sessions")
        return response.sessions
    }

    static func transcript(_ sessionId: String) async throws -> [RemoteTranscriptItem] {
        let response: RemoteTranscriptResponse = try await APIClient.current()
            .request("GET", "/v1/sessions/\(sessionId.pathSegment)/transcript")
        return response.items
    }

    static func start(cwd: String, prompt: String, images: [RemoteImageAttachment] = [], mode: SessionMode) async throws -> RemoteSessionSummary {
        let body = RemoteStartSessionBody(cwd: cwd, prompt: prompt, images: images.isEmpty ? nil : images, mode: mode)
        let response: RemoteStartSessionResponse = try await APIClient.current().request("POST", "/v1/sessions", body: body, timeout: APIClient.slowTimeout)
        return response.session
    }

    static func send(_ sessionId: String, text: String, images: [RemoteImageAttachment] = [], switchModel: RemoteModelChoice? = nil) async throws {
        let body = RemoteSendMessageBody(text: text, images: images.isEmpty ? nil : images, switchModel: switchModel)
        try await APIClient.current()
            .requestVoid("POST", "/v1/sessions/\(sessionId.pathSegment)/messages", body: body, timeout: APIClient.slowTimeout)
    }

    static func queue(_ sessionId: String) async throws -> RemoteSessionQueue {
        try await APIClient.current().request("GET", "/v1/sessions/\(sessionId.pathSegment)/queue")
    }

    static func enqueue(_ sessionId: String, text: String, images: [RemoteImageAttachment] = [], switchModel: RemoteModelChoice? = nil) async throws -> RemoteQueuedMessage {
        let body = RemoteSendMessageBody(text: text, images: images.isEmpty ? nil : images, switchModel: switchModel)
        let response: RemoteQueueItemResponse = try await APIClient.current()
            .request("POST", "/v1/sessions/\(sessionId.pathSegment)/queue", body: body, timeout: APIClient.slowTimeout)
        return response.item
    }

    static func removeQueued(_ sessionId: String, messageId: String) async throws {
        try await APIClient.current()
            .requestVoid("DELETE", "/v1/sessions/\(sessionId.pathSegment)/queue/\(messageId.pathSegment)")
    }

    static func takeQueued(_ sessionId: String, messageId: String) async throws -> RemoteTakenMessage {
        try await APIClient.current()
            .request("POST", "/v1/sessions/\(sessionId.pathSegment)/queue/\(messageId.pathSegment)/take", timeout: APIClient.slowTimeout)
    }

    static func sendQueuedNow(_ sessionId: String, messageId: String) async throws {
        try await APIClient.current()
            .requestVoid("POST", "/v1/sessions/\(sessionId.pathSegment)/queue/\(messageId.pathSegment)/send", timeout: APIClient.slowTimeout)
    }

    static func reorderQueue(_ sessionId: String, ids: [String]) async throws -> RemoteSessionQueue {
        try await APIClient.current()
            .request("PUT", "/v1/sessions/\(sessionId.pathSegment)/queue/order", body: RemoteReorderQueueBody(ids: ids))
    }

    static func tasks(_ sessionId: String) async throws -> [RemoteBackgroundTask] {
        let response: RemoteBackgroundTasksResponse = try await APIClient.current()
            .request("GET", "/v1/sessions/\(sessionId.pathSegment)/tasks")
        return response.tasks
    }

    static func git(_ sessionId: String) async throws -> RemoteSessionGit? {
        let response: RemoteSessionGitResponse = try await APIClient.current()
            .request("GET", "/v1/sessions/\(sessionId.pathSegment)/git")
        return response.git
    }

    static func stopTask(_ sessionId: String, taskId: String) async throws {
        try await APIClient.current()
            .requestVoid("POST", "/v1/sessions/\(sessionId.pathSegment)/tasks/\(taskId.pathSegment)/stop", timeout: APIClient.slowTimeout)
    }

    static func rename(_ sessionId: String, title: String) async throws {
        try await APIClient.current()
            .requestVoid("PATCH", "/v1/sessions/\(sessionId.pathSegment)", body: RemoteRenameSessionBody(title: title))
    }

    static func setBabysit(_ sessionId: String, config: BabysitConfig?) async throws -> RemoteSessionSummary {
        let response: RemoteRestoreSessionResponse = try await APIClient.current()
            .request("PUT", "/v1/sessions/\(sessionId.pathSegment)/babysit", body: RemoteSetBabysitBody(config: config))
        return response.session
    }

    static func delete(_ sessionId: String) async throws {
        try await APIClient.current()
            .requestVoid("DELETE", "/v1/sessions/\(sessionId.pathSegment)", timeout: APIClient.slowTimeout)
    }

    static func deleted() async throws -> [RemoteDeletedSession] {
        let response: RemoteDeletedSessionsResponse = try await APIClient.current().request("GET", "/v1/sessions/deleted")
        return response.sessions
    }

    static func restore(_ entryId: String) async throws -> RemoteSessionSummary {
        let response: RemoteRestoreSessionResponse = try await APIClient.current()
            .request("POST", "/v1/sessions/deleted/\(entryId.pathSegment)/restore", timeout: APIClient.slowTimeout)
        return response.session
    }

    static func interrupt(_ sessionId: String) async throws {
        try await APIClient.current().requestVoid("POST", "/v1/sessions/\(sessionId.pathSegment)/interrupt", timeout: APIClient.slowTimeout)
    }

    static func models(_ sessionId: String, current: RemoteModelChoice?) async throws -> [RemoteModelRow] {
        var path = "/v1/sessions/\(sessionId.pathSegment)/models"
        if let current {
            let value = current.model ?? ""
            path += "?current=" + (value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?"))) ?? value)
        }
        let response: RemoteModelRowsResponse = try await APIClient.current().request("GET", path, timeout: APIClient.slowTimeout)
        return response.rows
    }

    static func setModel(_ sessionId: String, model: String?, resume: Bool) async throws {
        try await APIClient.current()
            .requestVoid("POST", "/v1/sessions/\(sessionId.pathSegment)/model", body: RemoteSetSessionModelBody(model: model, resume: resume), timeout: APIClient.slowTimeout)
    }

    static func workspaces() async throws -> [RemoteWorkspace] {
        let response: RemoteWorkspacesResponse = try await APIClient.current().request("GET", "/v1/workspaces")
        return response.workspaces
    }
}

@MainActor
enum PermissionsRepository {
    static func list() async throws -> [RemotePermissionRequest] {
        let response: RemotePermissionsResponse = try await APIClient.current().request("GET", "/v1/permissions")
        return response.requests
    }

    static func respond(_ requestId: String, decision: RemotePermissionDecision, switchModel: RemoteModelChoice? = nil) async throws {
        let body = RemotePermissionDecisionBody(decision: decision, switchModel: switchModel)
        try await APIClient.current().requestVoid("POST", "/v1/permissions/\(requestId.pathSegment)", body: body)
    }
}
