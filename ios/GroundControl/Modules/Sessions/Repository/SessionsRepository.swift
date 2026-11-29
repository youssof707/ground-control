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

    static func start(cwd: String, prompt: String, mode: SessionMode) async throws -> RemoteSessionSummary {
        let body = RemoteStartSessionBody(cwd: cwd, prompt: prompt, mode: mode)
        let response: RemoteStartSessionResponse = try await APIClient.current().request("POST", "/v1/sessions", body: body, timeout: APIClient.slowTimeout)
        return response.session
    }

    static func send(_ sessionId: String, text: String) async throws {
        try await APIClient.current()
            .requestVoid("POST", "/v1/sessions/\(sessionId.pathSegment)/messages", body: RemoteSendMessageBody(text: text), timeout: APIClient.slowTimeout)
    }

    static func interrupt(_ sessionId: String) async throws {
        try await APIClient.current().requestVoid("POST", "/v1/sessions/\(sessionId.pathSegment)/interrupt", timeout: APIClient.slowTimeout)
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

    static func respond(_ requestId: String, decision: RemotePermissionDecision) async throws {
        try await APIClient.current().requestVoid("POST", "/v1/permissions/\(requestId.pathSegment)", body: decision)
    }
}
