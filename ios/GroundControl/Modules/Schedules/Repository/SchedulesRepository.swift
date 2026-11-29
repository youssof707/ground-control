import Foundation

@MainActor
enum SchedulesRepository {
    static func list() async throws -> [RemoteScheduleSummary] {
        let response: RemoteSchedulesResponse = try await APIClient.current().request("GET", "/v1/schedules")
        return response.schedules
    }

    static func run(_ id: String) async throws {
        try await APIClient.current().requestVoid("POST", "/v1/schedules/\(id.pathSegment)/run")
    }

    static func setEnabled(_ id: String, enabled: Bool) async throws {
        try await APIClient.current()
            .requestVoid("POST", "/v1/schedules/\(id.pathSegment)/enabled", body: RemoteSetScheduleEnabledBody(enabled: enabled))
    }
}
