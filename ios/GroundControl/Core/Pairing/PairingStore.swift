import Foundation
import Observation

@MainActor @Observable
final class PairingStore {
    static let shared = PairingStore()

    private static let account = "pairing"

    private(set) var pairing: Pairing?
    private(set) var client: APIClient?
    var repairing = false
    var incoming: Pairing?
    var notice: String?

    private init() {
        if let data = Keychain.read(Self.account), let saved = try? JSONDecoder().decode(Pairing.self, from: data) {
            pairing = saved
            client = APIClient(pairing: saved)
        }
    }

    func save(_ next: Pairing) {
        if let data = try? JSONEncoder().encode(next) {
            Keychain.write(data, account: Self.account)
        }
        pairing = next
        client = APIClient(pairing: next)
        repairing = false
        incoming = nil
        notice = nil
    }

    func unpair(notice: String? = nil) {
        Keychain.delete(Self.account)
        pairing = nil
        client = nil
        repairing = false
        incoming = nil
        self.notice = notice
    }

    func handleUnauthorized(token: String) {
        guard pairing?.token == token else { return }
        unpair(notice: APIError.unpaired.message)
    }

    func beginRepair() {
        notice = nil
        incoming = nil
        repairing = true
    }

    func cancelRepair() {
        incoming = nil
        notice = nil
        repairing = false
    }

    @discardableResult
    func handle(url: URL) -> Bool {
        guard url.scheme?.lowercased() == Pairing.scheme else { return false }
        repairing = true
        if let parsed = Pairing.parse(url) {
            notice = nil
            incoming = parsed
        } else {
            incoming = nil
            notice = "That pairing link is incomplete. Copy it again from Ground Control settings on your Mac."
        }
        return true
    }

    static func verify(_ candidate: Pairing) async throws -> RemoteInfo {
        let client = APIClient(pairing: candidate, reportsUnpaired: false, timeout: 8)
        do {
            return try await client.request("GET", "/v1/info")
        } catch let error as APIError {
            if error.status == 401 { throw APIError.unpaired }
            throw error
        }
    }
}
