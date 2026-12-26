import Foundation

struct CloudAPIError: LocalizedError, Equatable {
    let message: String
    let statusCode: Int

    var errorDescription: String? { message }
}

enum CloudEndpointResolver {
    static func defaultBaseURLString() -> String {
        #if targetEnvironment(simulator)
        return "http://127.0.0.1:8787"
        #else
        return "http://192.168.50.91:8787"
        #endif
    }

    static func normalizedBaseURLString(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return nil }
        if !s.contains("://") { s = "http://" + s }
        guard let comps = URLComponents(string: s),
              let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              comps.host?.isEmpty == false else {
            return nil
        }
        return s
    }

    static func webSocketURL(baseURLString: String, token: String) -> URL? {
        guard let normalized = normalizedBaseURLString(baseURLString) else { return nil }
        var wsString = normalized
        if wsString.hasPrefix("https://") {
            wsString = "wss://" + wsString.dropFirst("https://".count)
        } else if wsString.hasPrefix("http://") {
            wsString = "ws://" + wsString.dropFirst("http://".count)
        }
        var comps = URLComponents(string: wsString + "/ws")
        comps?.queryItems = [URLQueryItem(name: "token", value: token)]
        return comps?.url
    }
}

private struct CloudErrorBody: Decodable { let error: String }

final class CloudAPIClient {
    var baseURLString: String

    init(baseURLString: String) {
        self.baseURLString = baseURLString
    }

    func get<T: Decodable>(_ path: String, token: String?) async throws -> T {
        try await send(path: path, method: "GET", bodyData: nil, token: token)
    }

    func post<T: Decodable, B: Encodable>(_ path: String, body: B, token: String?) async throws -> T {
        let data = try JSONEncoder().encode(body)
        return try await send(path: path, method: "POST", bodyData: data, token: token)
    }

    func postEmpty<T: Decodable>(_ path: String, token: String?) async throws -> T {
        let data = try JSONEncoder().encode([String: String]())
        return try await send(path: path, method: "POST", bodyData: data, token: token)
    }

    func patch<T: Decodable, B: Encodable>(_ path: String, body: B, token: String?) async throws -> T {
        let data = try JSONEncoder().encode(body)
        return try await send(path: path, method: "PATCH", bodyData: data, token: token)
    }

    private func send<T: Decodable>(path: String, method: String, bodyData: Data?, token: String?) async throws -> T {
        guard let base = CloudEndpointResolver.normalizedBaseURLString(baseURLString),
              let url = URL(string: base + path) else {
            throw CloudAPIError(message: "服务器地址格式不正确，请在右上角「服务器」中检查", statusCode: 0)
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = bodyData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw CloudAPIError(
                message: "无法连接聊天服务器（\(base)）。请确认后端已启动、手机与电脑在同一 Wi-Fi 下。",
                statusCode: -1
            )
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else {
            let serverMsg = try? JSONDecoder().decode(CloudErrorBody.self, from: data).error
            let fallback = status == 401 ? "登录已过期，请重新登录" : "请求失败（HTTP \(status)）"
            throw CloudAPIError(message: serverMsg ?? fallback, statusCode: status)
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw CloudAPIError(message: "服务器返回数据解析失败（HTTP \(status)）", statusCode: status)
        }
    }
}
