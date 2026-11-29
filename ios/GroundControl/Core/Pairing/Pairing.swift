import Foundation

struct Pairing: Codable, Equatable, Hashable, Sendable {
    static let scheme = "gcremote"
    static let defaultPort = 41751

    let host: String
    let port: Int
    let token: String
    let name: String

    var address: String { "\(host):\(port)" }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? host : trimmed
    }

    var baseURL: URL? {
        var c = URLComponents()
        c.scheme = "http"
        c.host = host
        c.port = port
        return c.url
    }

    func named(_ fallback: String) -> Pairing {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else { return self }
        return Pairing(host: host, port: port, token: token, name: fallback)
    }

    static func parse(_ raw: String) -> Pairing? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text) else { return nil }
        return parse(url)
    }

    static func parse(_ url: URL) -> Pairing? {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == scheme
        else { return nil }
        let target = (components.host ?? components.path).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard target.lowercased() == "pair" else { return nil }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value { values[item.name] = value }
        }
        guard
            let host = values["h"]?.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty,
            isValidHost(host),
            let token = values["t"]?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty
        else { return nil }
        let port: Int
        if let raw = values["p"] {
            guard let value = Int(raw), (1...65535).contains(value) else { return nil }
            port = value
        } else {
            port = defaultPort
        }
        let name = values["n"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Pairing(host: host, port: port, token: token, name: name)
    }

    private static func isValidHost(_ host: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-:"))
        return host.unicodeScalars.allSatisfy { allowed.contains($0) } && host.count <= 253
    }
}
