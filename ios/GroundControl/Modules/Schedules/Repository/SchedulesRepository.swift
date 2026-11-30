import Foundation

@MainActor
enum SchedulesRepository {
    static func list() async throws -> [RemoteScheduleSummary] {
        let response: RemoteSchedulesResponse = try await APIClient.current().request("GET", "/v1/schedules")
        return response.schedules
    }

    static func run(_ id: String) async throws {
        try await APIClient.current().requestVoid("POST", path(id, "run"))
    }

    static func stop(_ id: String) async throws {
        try await APIClient.current().requestVoid("POST", path(id, "stop"))
    }

    static func clearStatus(_ id: String) async throws {
        try await APIClient.current().requestVoid("POST", path(id, "clear-status"))
    }

    static func setEnabled(_ id: String, enabled: Bool) async throws {
        try await APIClient.current()
            .requestVoid("POST", path(id, "enabled"), body: RemoteSetScheduleEnabledBody(enabled: enabled))
    }

    static func setAlwaysShow(_ id: String, alwaysShow: Bool) async throws {
        try await APIClient.current()
            .requestVoid("POST", path(id, "always-show"), body: RemoteSetScheduleAlwaysShowBody(alwaysShowStatus: alwaysShow))
    }

    static func create(_ input: RemoteScheduleInput) async throws -> RemoteScheduleSummary {
        let response: RemoteScheduleResponse = try await APIClient.current()
            .request("POST", "/v1/schedules", body: input, timeout: APIClient.slowTimeout)
        return response.schedule
    }

    static func update(_ id: String, _ input: RemoteScheduleInput) async throws -> RemoteScheduleSummary {
        let response: RemoteScheduleResponse = try await APIClient.current()
            .request("PUT", "/v1/schedules/\(id.pathSegment)", body: input, timeout: APIClient.slowTimeout)
        return response.schedule
    }

    static func remove(_ id: String) async throws {
        try await APIClient.current().requestVoid("DELETE", "/v1/schedules/\(id.pathSegment)")
    }

    static func defaults() async throws -> RemoteScheduleDefaults {
        try await APIClient.current().request("GET", "/v1/schedules/defaults")
    }

    static func models() async throws -> [RemoteModel] {
        let response: RemoteModelsResponse = try await APIClient.current()
            .request("GET", "/v1/models", timeout: APIClient.slowTimeout)
        return response.models
    }

    private static func path(_ id: String, _ action: String) -> String {
        "/v1/schedules/\(id.pathSegment)/\(action)"
    }
}
