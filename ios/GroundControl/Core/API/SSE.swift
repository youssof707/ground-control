import Foundation

struct SSEEvent: Sendable {
    let event: String
    let data: String
}

enum SSEMessage: Sendable {
    case open
    case event(SSEEvent)
}

extension APIClient {
    func events(_ path: String) -> AsyncThrowingStream<SSEMessage, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var req = try makeRequest("GET", path, bodyData: nil)
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                    let bytes: URLSession.AsyncBytes
                    let response: URLResponse
                    do {
                        (bytes, response) = try await eventSession().bytes(for: req)
                    } catch {
                        throw APIError.from(error)
                    }
                    guard let http = response as? HTTPURLResponse else {
                        throw APIError(status: nil, message: "Invalid response from your Mac.")
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        var errBody = Data()
                        for try await b in bytes { errBody.append(b) }
                        await reportIfUnpaired(http.statusCode)
                        throw APIError.from(status: http.statusCode, data: errBody)
                    }
                    continuation.yield(.open)
                    var parser = SSEParser()
                    var line = Data()
                    do {
                        for try await byte in bytes {
                            if byte == 0x0A {
                                if line.last == 0x0D { line.removeLast() }
                                if let event = parser.feed(String(decoding: line, as: UTF8.self)) {
                                    continuation.yield(.event(event))
                                }
                                line.removeAll(keepingCapacity: true)
                            } else {
                                line.append(byte)
                            }
                        }
                    } catch {
                        throw APIError.from(error)
                    }
                    if let event = parser.feed("") { continuation.yield(.event(event)) }
                    continuation.finish()
                } catch {
                    if error is CancellationError || (error as? URLError)?.code == .cancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: APIError.from(error))
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct SSEParser {
    private var event = ""
    private var dataLines: [String] = []

    mutating func feed(_ line: String) -> SSEEvent? {
        if line.isEmpty {
            defer { event = ""; dataLines = [] }
            guard !dataLines.isEmpty else { return nil }
            return SSEEvent(event: event.isEmpty ? "message" : event, data: dataLines.joined(separator: "\n"))
        }
        if line.hasPrefix(":") { return nil }
        let name: Substring
        var value: Substring
        if let idx = line.firstIndex(of: ":") {
            name = line[line.startIndex..<idx]
            value = line[line.index(after: idx)...]
            if value.first == " " { value = value.dropFirst() }
        } else {
            name = line[...]
            value = ""
        }
        switch name {
        case "event": event = String(value)
        case "data": dataLines.append(String(value))
        default: break
        }
        return nil
    }
}
