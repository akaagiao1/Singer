import Foundation

public final class ClashAPIClient: @unchecked Sendable {
    private var port: Int
    private var secret: String
    private let session: URLSession

    public init(port: Int = 19090, secret: String = "singer-local") {
        self.port = port
        self.secret = secret
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    public func configure(port: Int, secret: String) {
        self.port = port
        self.secret = secret
    }

    // MARK: - REST Endpoints

    public func isReady() async -> Bool {
        guard let req = makeRequest(path: "/version") else { return false }
        do {
            let (_, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                return (200...299).contains(http.statusCode)
            }
            return false
        } catch {
            return false
        }
    }

    public func selectProxy(group: String, nodeName: String) async throws {
        let encodedGroup = group.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? group
        guard var req = makeRequest(path: "/proxies/\(encodedGroup)", method: "PUT") else { return }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["name": nodeName])
        _ = try await session.data(for: req)
    }

    public func setMode(_ mode: ProxyMode) async throws {
        guard var req = makeRequest(path: "/configs", method: "PATCH") else { return }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["mode": mode.rawValue])
        _ = try await session.data(for: req)
    }

    public func testDelay(nodeName: String, testURL: String = "https://www.gstatic.com/generate_204", timeoutMs: Int = 4500) async -> Int? {
        let encodedName = nodeName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? nodeName
        let encodedURL = testURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? testURL
        guard let req = makeRequest(path: "/proxies/\(encodedName)/delay?timeout=\(timeoutMs)&url=\(encodedURL)") else {
            return nil
        }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            let decoded = try JSONDecoder().decode(ClashDelayResponse.self, from: data)
            return decoded.delay
        } catch {
            return nil
        }
    }

    public func fetchConnections() async -> ClashConnectionsSnapshot? {
        guard let req = makeRequest(path: "/connections") else { return nil }
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return try JSONDecoder().decode(ClashConnectionsSnapshot.self, from: data)
        } catch {
            return nil
        }
    }

    public func closeConnection(id: String) async {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        guard let req = makeRequest(path: "/connections/\(encoded)", method: "DELETE") else { return }
        _ = try? await session.data(for: req)
    }

    public func closeAllConnections() async {
        guard let req = makeRequest(path: "/connections", method: "DELETE") else { return }
        _ = try? await session.data(for: req)
    }

    // MARK: - WebSocket Streams

    public func streamTraffic(
        onPoint: @escaping @Sendable (ClashTrafficResponse) -> Void
    ) -> Task<Void, Never> {
        streamWebSocket(path: "/traffic") { data in
            if let decoded = try? JSONDecoder().decode(ClashTrafficResponse.self, from: data) {
                onPoint(decoded)
            }
        }
    }

    public func streamLogs(
        onLog: @escaping @Sendable (CoreLogEntry) -> Void
    ) -> Task<Void, Never> {
        streamWebSocket(path: "/logs?level=info") { data in
            if let decoded = try? JSONDecoder().decode(ClashLogPayload.self, from: data) {
                onLog(CoreLogEntry(level: decoded.type, message: decoded.payload))
            }
        }
    }

    private func streamWebSocket(
        path: String,
        onMessageData: @escaping @Sendable (Data) -> Void
    ) -> Task<Void, Never> {
        Task.detached { [weak self] in
            while !Task.isCancelled {
                guard let self, let req = self.makeWebSocketRequest(path: path) else {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }
                let wsTask = self.session.webSocketTask(with: req)
                wsTask.resume()

                while !Task.isCancelled {
                    do {
                        let msg = try await wsTask.receive()
                        switch msg {
                        case .string(let text):
                            if let data = text.data(using: .utf8) {
                                onMessageData(data)
                            }
                        case .data(let data):
                            onMessageData(data)
                        @unknown default:
                            break
                        }
                    } catch {
                        wsTask.cancel(with: .goingAway, reason: nil)
                        break
                    }
                }

                if Task.isCancelled {
                    wsTask.cancel(with: .normalClosure, reason: nil)
                    break
                }
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
        }
    }

    // MARK: - Request Builders

    private func makeRequest(path: String, method: String = "GET") -> URLRequest? {
        let separator = path.contains("?") ? "&" : "?"
        let tokenEncoded = secret.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? secret
        let urlString = "http://127.0.0.1:\(port)\(path)\(separator)token=\(tokenEncoded)"
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if !secret.isEmpty {
            req.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func makeWebSocketRequest(path: String) -> URLRequest? {
        let separator = path.contains("?") ? "&" : "?"
        let tokenEncoded = secret.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? secret
        let urlString = "ws://127.0.0.1:\(port)\(path)\(separator)token=\(tokenEncoded)"
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        if !secret.isEmpty {
            req.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        }
        return req
    }
}
