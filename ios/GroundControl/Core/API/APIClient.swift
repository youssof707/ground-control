import Foundation

struct APIError: Error, LocalizedError, Sendable {
    let status: Int?
    let message: String
    var isOffline: Bool = false

    var isUnpaired: Bool { status == 401 }
    var isForbidden: Bool { status == 403 }
    var errorDescription: String? { message }

    static let unreachable = APIError(
        status: nil,
        message: "Can't reach your Mac. Make sure Tailscale is on on both devices and Remote access is enabled in Ground Control settings.",
        isOffline: true
    )

    static let unpaired = APIError(status: 401, message: "This pairing code was reset. Scan the new code.")

    static let forbidden = APIError(
        status: 403,
        message: "Your Mac only accepts connections over Tailscale. Turn Tailscale on on this iPhone and try again."
    )

    static let notPaired = APIError(status: nil, message: "This iPhone isn't paired with a Mac yet.")

    static func from(_ error: Error) -> APIError {
        if let e = error as? APIError { return e }
        if let e = error as? URLError {
            switch e.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
                 .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
                 .secureConnectionFailed, .resourceUnavailable:
                return .unreachable
            case .cancelled:
                return APIError(status: nil, message: "Request cancelled.")
            default:
                return APIError(status: nil, message: e.localizedDescription)
            }
        }
        return APIError(status: nil, message: error.localizedDescription)
    }

    static func from(status: Int, data: Data) -> APIError {
        switch status {
        case 401: return .unpaired
        case 403: return .forbidden
        default: return APIError(status: status, message: decodeMessage(from: data, status: status))
        }
    }

    static func decodeMessage(from data: Data, status: Int) -> String {
        struct Body: Decodable { let error: String? }
        if let body = try? JSONDecoder().decode(Body.self, from: data), let e = body.error, !e.isEmpty {
            return e
        }
        switch status {
        case 404: return "That item no longer exists on your Mac."
        case 409: return "Your Mac couldn't do that right now. Try again in a moment."
        default: return "Request failed (\(status))."
        }
    }
}

private struct AnyEncodable: Encodable {
    let value: any Encodable
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

extension String {
    var pathSegment: String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }
}

final class APIClient: Sendable {
    static let slowTimeout: TimeInterval = 60

    let pairing: Pairing
    let baseURL: URL
    private let session: URLSession
    private let streamSession: URLSession
    private let reportsUnpaired: Bool
    private let requestTimeout: TimeInterval

    init(pairing: Pairing, reportsUnpaired: Bool = true, timeout: TimeInterval = 20) {
        self.pairing = pairing
        self.baseURL = pairing.baseURL ?? URL(string: "http://127.0.0.1:\(Pairing.defaultPort)")!
        self.reportsUnpaired = reportsUnpaired
        self.requestTimeout = timeout

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = max(timeout, Self.slowTimeout)
        config.timeoutIntervalForResource = max(timeout * 3, Self.slowTimeout * 2)
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)

        let stream = URLSessionConfiguration.ephemeral
        stream.timeoutIntervalForRequest = 45
        stream.timeoutIntervalForResource = 60 * 60 * 24
        stream.waitsForConnectivity = false
        stream.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.streamSession = URLSession(configuration: stream)
    }

    func makeRequest(_ method: String, _ path: String, bodyData: Data?) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
            throw APIError(status: nil, message: "Invalid path")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(pairing.token)", forHTTPHeaderField: "Authorization")
        if let bodyData {
            req.httpBody = bodyData
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    func rawRequest(_ method: String, _ path: String, bodyData: Data? = nil, timeout: TimeInterval? = nil) async throws -> Data {
        var req = try makeRequest(method, path, bodyData: bodyData)
        req.timeoutInterval = timeout ?? requestTimeout
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError.from(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError(status: nil, message: "Invalid response from your Mac.")
        }
        guard (200..<300).contains(http.statusCode) else {
            await reportIfUnpaired(http.statusCode)
            throw APIError.from(status: http.statusCode, data: data)
        }
        return data
    }

    func request<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil, timeout: TimeInterval? = nil) async throws -> T {
        let data = try await rawRequest(method, path, bodyData: try encode(body), timeout: timeout)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError(status: nil, message: "Unexpected response from your Mac. Update Ground Control and try again.")
        }
    }

    func requestVoid(_ method: String, _ path: String, body: (any Encodable)? = nil, timeout: TimeInterval? = nil) async throws {
        _ = try await rawRequest(method, path, bodyData: try encode(body), timeout: timeout)
    }

    func reportIfUnpaired(_ status: Int) async {
        guard status == 401, reportsUnpaired else { return }
        let token = pairing.token
        await MainActor.run { PairingStore.shared.handleUnauthorized(token: token) }
    }

    func eventSession() -> URLSession { streamSession }

    private func encode(_ body: (any Encodable)?) throws -> Data? {
        guard let body else { return nil }
        return try JSONEncoder().encode(AnyEncodable(value: body))
    }
}

extension APIClient {
    @MainActor
    static func current() throws -> APIClient {
        guard let client = PairingStore.shared.client else { throw APIError.notPaired }
        return client
    }
}
