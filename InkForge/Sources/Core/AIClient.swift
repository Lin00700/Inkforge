import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct AIMessage: Codable {
    let role: String
    let content: String
}

struct AIClient {

    struct Reply {
        let text: String
        let promptTokens: Int?
        let completionTokens: Int?
    }

    let baseURL: String
    let model: String
    let apiKey: String

    static let quickTests: [String] = [
        "你好，请用一句话介绍你自己。",
        "返回一个 JSON：{\"ok\":true}"
    ]

    func chat(messages: [AIMessage], temperature: Double = 0.3, maxTokens: Int = 4096) async throws -> Reply {
        let endpoint = Self.endpoint(from: baseURL)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        var body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "temperature": temperature,
            "max_tokens": maxTokens,
            "stream": false
        ]
        if model.lowercased().contains("reasoner") {
            body.removeValue(forKey: "temperature")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let session = AIClient.session
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw AIClient.mapNetworkError(error, host: endpoint.host ?? baseURL)
        }
        guard let http = response as? HTTPURLResponse else {
            throw AIClient.error("接口没有返回有效响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = AIClient.extractError(from: data) ?? String(data: data, encoding: .utf8) ?? ""
            throw AIClient.error("AI 接口返回 \(http.statusCode)：\(AIClient.trim(message))")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIClient.error("返回内容不是 JSON，检查 Base URL 是否指向 /v1")
        }
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
            throw AIClient.error("AI 接口报错：\(message)")
        }
        var text: String?
        if let choices = json["choices"] as? [[String: Any]], let first = choices.first {
            if let message = first["message"] as? [String: Any] {
                if let content = message["content"] as? String {
                    text = content
                } else if let parts = message["content"] as? [[String: Any]] {
                    text = parts.compactMap { $0["text"] as? String }.joined()
                }
                if (text ?? "").isEmpty, let reasoning = message["reasoning_content"] as? String {
                    text = reasoning
                }
            } else if let content = first["text"] as? String {
                text = content
            }
        }
        if text == nil, let output = json["output"] as? [String: Any], let content = output["text"] as? String {
            text = content
        }
        guard let reply = text, !reply.isEmpty else {
            throw AIClient.error("AI 没有返回内容，检查模型名「\(model)」是否可用")
        }
        let usage = json["usage"] as? [String: Any]
        return Reply(text: reply,
                     promptTokens: usage?["prompt_tokens"] as? Int,
                     completionTokens: usage?["completion_tokens"] as? Int)
    }

    static func endpoint(from base: String) -> URL {
        var text = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = "https://api.openai.com/v1" }
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix("/chat/completions") {
            return URL(string: text) ?? URL(string: "https://api.openai.com/v1/chat/completions")!
        }
        return URL(string: text + "/chat/completions") ?? URL(string: "https://api.openai.com/v1/chat/completions")!
    }

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 180
        #if canImport(Darwin)
        config.waitsForConnectivity = false
        #endif
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static func error(_ message: String) -> NSError {
        NSError(domain: "InkForge.AI", code: -100, userInfo: [NSLocalizedDescriptionKey: message])
    }

    static func mapNetworkError(_ error: URLError, host: String) -> NSError {
        let message: String
        switch error.code {
        case .notConnectedToInternet:
            message = "没有网络连接。检查 Wi-Fi / 蜂窝数据，或到「设置 → 墨码 → 无线数据」放行。"
        case .timedOut:
            message = "连接 \(host) 超时。模型可能在生成长回答，或网络不稳定。"
        case .cannotFindHost, .cannotConnectToHost:
            message = "连不上 \(host)。检查 Base URL 是否写对（一般以 /v1 结尾），以及是否需要代理。"
        case .secureConnectionFailed, .serverCertificateUntrusted:
            message = "与 \(host) 的 HTTPS 握手失败，检查代理或证书。"
        case .cancelled:
            message = "请求已取消。"
        default:
            message = "请求失败：\(error.localizedDescription)"
        }
        return NSError(domain: "InkForge.AI", code: error.errorCode, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private static func extractError(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let error = json["error"] as? [String: Any] {
            if let message = error["message"] as? String { return message }
            if let code = error["code"] as? String { return code }
        }
        if let message = json["message"] as? String { return message }
        return nil
    }

    private static func trim(_ text: String) -> String {
        let cleaned = text.replacingOccurrences(of: "\n", with: " ")
        return cleaned.count > 300 ? String(cleaned.prefix(300)) + "…" : cleaned
    }

    /// 从 AI 回复里取出第一个代码块；没有代码块则返回 nil。
    static func codeBlock(from reply: String) -> String? {
        guard let startRange = reply.range(of: "```") else { return nil }
        var rest = reply[startRange.upperBound...]
        // 跳过语言标记那一行
        if let newline = rest.firstIndex(of: "\n") {
            rest = rest[rest.index(after: newline)...]
        }
        guard let endRange = rest.range(of: "```") else { return nil }
        let code = String(rest[..<endRange.lowerBound])
        return code.trimmingCharacters(in: .newlines)
    }
}
