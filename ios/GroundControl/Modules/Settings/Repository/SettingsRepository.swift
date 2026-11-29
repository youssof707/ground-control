import Foundation

@MainActor
enum SettingsRepository {
    static func info() async throws -> RemoteInfo {
        try await APIClient.current().request("GET", "/v1/info")
    }
}
