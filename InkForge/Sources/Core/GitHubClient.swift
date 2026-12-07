import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - 错误

enum GitHubError: LocalizedError {
    case missingToken
    case badURL
    case unauthorized(String)
    case forbidden(String)
    case notFound(String)
    case conflict(String)
    case rateLimited(String)
    case validation(String)
    case server(Int, String)
    case network(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .missingToken: return "还没有填写 GitHub 令牌（PAT）"
        case .badURL: return "请求地址拼装失败"
        case .unauthorized(let detail): return "GitHub 令牌无效或已过期。\(detail)"
        case .forbidden(let detail): return "GitHub 拒绝了这个操作：\(detail)"
        case .notFound(let detail): return "找不到资源：\(detail)"
        case .conflict(let detail): return "提交冲突：\(detail)"
        case .rateLimited(let detail): return "GitHub API 限流：\(detail)"
        case .validation(let detail): return "GitHub 校验失败：\(detail)"
        case .server(let code, let detail): return "GitHub 服务器错误（\(code)）：\(detail)"
        case .network(let detail): return detail
        case .decoding(let detail): return "返回数据解析失败：\(detail)"
        }
    }
}

struct FileChange: Identifiable, Equatable {
    let path: String
    let content: String?
    let isDelete: Bool

    var id: String { path }
}

final class GitHubClient {

    private(set) var token: String
    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private(set) var lastScopes: String?
    private(set) var lastRateRemaining: Int?
    private(set) var lastRateReset: Date?

    init(token: String) {
        self.token = token
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        #if canImport(Darwin)
        config.waitsForConnectivity = false
        #endif
        config.httpAdditionalHeaders = ["User-Agent": "InkForge/1.0 (iOS)"]
        self.session = URLSession(configuration: config)
    }

    func updateToken(_ token: String) {
        self.token = token
    }

    // MARK: - 最底层请求

    private func makeRequest(_ path: String, method: String = "GET", query: [URLQueryItem] = [],
                             body: Data? = nil, accept: String = "application/vnd.github+json") throws -> URLRequest {
        guard !token.isEmpty else { throw GitHubError.missingToken }
        var components = URLComponents(string: "https://api.github.com/" + path)
        if !query.isEmpty {
            components?.queryItems = query
        }
        guard let url = components?.url else { throw GitHubError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("InkForge/1.0", forHTTPHeaderField: "User-Agent")
        if let body = body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func sendRaw(_ path: String, method: String = "GET", query: [URLQueryItem] = [],
                         body: Data? = nil, accept: String = "application/vnd.github+json") async throws -> Data {
        let request = try makeRequest(path, method: method, query: query, body: body, accept: accept)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw GitHubError.network(Self.networkMessage(error))
        }
        guard let http = response as? HTTPURLResponse else {
            throw GitHubError.server(0, "没有收到 HTTP 响应")
        }
        if let scopes = http.value(forHTTPHeaderField: "X-OAuth-Scopes") {
            lastScopes = scopes
        }
        if let remaining = http.value(forHTTPHeaderField: "X-RateLimit-Remaining"), let value = Int(remaining) {
            lastRateRemaining = value
            if let reset = http.value(forHTTPHeaderField: "X-RateLimit-Reset"), let stamp = Double(reset) {
                lastRateReset = Date(timeIntervalSince1970: stamp)
            }
        }
        if (200..<300).contains(http.statusCode) {
            return data
        }
        throw mapError(status: http.statusCode, data: data, headers: http)
    }

    private func send<T: Decodable>(_ path: String, method: String = "GET", query: [URLQueryItem] = [],
                                    bodyData: Data? = nil, accept: String = "application/vnd.github+json") async throws -> T {
        let data = try await sendRaw(path, method: method, query: query, body: bodyData, accept: accept)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw GitHubError.decoding(error.localizedDescription)
        }
    }

    private func sendVoid(_ path: String, method: String, query: [URLQueryItem] = [], bodyData: Data? = nil) async throws {
        _ = try await sendRaw(path, method: method, query: query, body: bodyData)
    }

    /// 分支名里可能有斜杠，放进 URL 路径时必须整段百分号编码。
    private func refPath(_ ref: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return ref.addingPercentEncoding(withAllowedCharacters: allowed) ?? ref
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        do { return try encoder.encode(value) } catch { throw GitHubError.badURL }
    }

    private func mapError(status: Int, data: Data, headers: HTTPURLResponse) -> GitHubError {
        let detail = Self.errorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: status)
        switch status {
        case 401:
            return .unauthorized("令牌可能被撤销，或复制时漏了字符。")
        case 403:
            if let remaining = headers.value(forHTTPHeaderField: "X-RateLimit-Remaining"), remaining == "0" {
                let reset = headers.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap { Double($0) }
                var when = "稍后"
                if let reset = reset {
                    let minutes = max(1, Int((reset - Date().timeIntervalSince1970) / 60))
                    when = "约 " + String(minutes) + " 分钟后"
                }
                return .rateLimited("请求次数用完，\(when)恢复；可换 PAT 或等待。")
            }
            if detail.lowercased().contains("workflow") {
                return .forbidden("令牌缺少 workflow 权限。请到 PAT 设置里勾选 workflow 后重新保存。")
            }
            return .forbidden(detail)
        case 404:
            return .notFound(detail)
        case 409:
            return .conflict("远端文件已变化，请刷新后重试。")
        case 422:
            return .validation(detail)
        default:
            return .server(status, detail)
        }
    }

    static func errorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let text = String(data: data, encoding: .utf8) ?? ""
            return text.isEmpty ? nil : String(text.prefix(400))
        }
        var parts: [String] = []
        if let message = json["message"] as? String { parts.append(message) }
        if let errors = json["errors"] as? [[String: Any]] {
            for error in errors {
                if let message = error["message"] as? String { parts.append(message) }
                else if let field = error["field"] as? String, let code = error["code"] as? String {
                    parts.append("\(field): \(code)")
                }
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "；")
    }

    static func networkMessage(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet: return "没有网络。检查 Wi-Fi / 蜂窝数据，或到「设置 → 墨码 → 无线数据」放行。"
        case .timedOut: return "连接 GitHub 超时，网络可能不稳或需要代理。"
        case .cannotFindHost, .cannotConnectToHost: return "连不上 api.github.com，检查网络或代理。"
        case .secureConnectionFailed: return "与 GitHub 的 HTTPS 握手失败，检查代理证书。"
        case .cancelled: return "请求已取消。"
        default: return "网络请求失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 账号

    func currentUser() async throws -> GHUser {
        try await send("user")
    }

    func rateLimit() async throws -> (remaining: Int, limit: Int) {
        struct Response: Decodable {
            struct Rate: Decodable { let limit: Int; let remaining: Int }
            let rate: Rate
        }
        let response: Response = try await send("rate_limit")
        return (response.rate.remaining, response.rate.limit)
    }

    struct ScopeRequirement: Identifiable {
        let id: String
        let detail: String
    }

    /// PAT 需要的权限说明（用于设置页展示）。
    static let requiredScopes: [ScopeRequirement] = [
        ScopeRequirement(id: "repo", detail: "读写仓库代码、分支、提交（私有库必须）"),
        ScopeRequirement(id: "workflow", detail: "推送或更新 .github/workflows 打包流水线"),
        ScopeRequirement(id: "read:user", detail: "读取你的 GitHub 用户名与头像")
    ]

    // MARK: - 仓库

    func repositories(page: Int = 1, perPage: Int = 100) async throws -> [GHRepo] {
        let query = [
            URLQueryItem(name: "sort", value: "pushed"),
            URLQueryItem(name: "direction", value: "desc"),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
            URLQueryItem(name: "page", value: "\(page)"),
            URLQueryItem(name: "affiliation", value: "owner,collaborator,organization_member")
        ]
        return try await send("user/repos", query: query)
    }

    func allRepositories(limit: Int = 300) async throws -> [GHRepo] {
        var result: [GHRepo] = []
        var page = 1
        while result.count < limit {
            let batch = try await repositories(page: page, perPage: 100)
            if batch.isEmpty { break }
            result.append(contentsOf: batch)
            if batch.count < 100 { break }
            page += 1
        }
        return result
    }

    func repository(_ repo: RepoRef) async throws -> GHRepo {
        try await send("repos/\(repo.owner)/\(repo.name)")
    }

    func createRepository(name: String, description: String, isPrivate: Bool, autoInit: Bool) async throws -> GHRepo {
        let body = GHRepoCreateRequest(name: name, description: description, isPrivate: isPrivate, autoInit: autoInit)
        return try await send("user/repos", method: "POST", bodyData: try encode(body))
    }

    func deleteRepository(_ repo: RepoRef) async throws {
        try await sendVoid("repos/\(repo.owner)/\(repo.name)", method: "DELETE")
    }

    // MARK: - 分支与树

    func branches(_ repo: RepoRef, perPage: Int = 100) async throws -> [GHBranch] {
        try await send("repos/\(repo.owner)/\(repo.name)/branches", query: [URLQueryItem(name: "per_page", value: "\(perPage)")])
    }

    func branch(_ repo: RepoRef, name: String) async throws -> GHBranch {
        try await send("repos/\(repo.owner)/\(repo.name)/branches/\(refPath(name))")
    }

    func createBranch(_ repo: RepoRef, from base: String, name: String) async throws {
        let baseBranch: GHBranch = try await branch(repo, name: base)
        struct Body: Encodable { let ref: String; let sha: String }
        let body = Body(ref: "refs/heads/\(name)", sha: baseBranch.commit.sha)
        try await sendVoid("repos/\(repo.owner)/\(repo.name)/git/refs", method: "POST", bodyData: try encode(body))
    }

    func tree(_ repo: RepoRef, ref: String) async throws -> [GHTreeEntry] {
        do {
            let response: GHTreeResponse = try await send("repos/\(repo.owner)/\(repo.name)/git/trees/\(refPath(ref))",
                                                          query: [URLQueryItem(name: "recursive", value: "1")])
            return response.tree
        } catch GitHubError.notFound {
            // 分支名带斜杠时先解析成 commit sha 再取树
            let info: GHBranch = try await branch(repo, name: ref)
            let response: GHTreeResponse = try await send("repos/\(repo.owner)/\(repo.name)/git/trees/\(info.commit.sha)",
                                                          query: [URLQueryItem(name: "recursive", value: "1")])
            return response.tree
        }
    }

    // MARK: - 文件内容

    func fileContent(_ repo: RepoRef, path: String, ref: String?) async throws -> (text: String, sha: String?) {
        let encodedPath = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        var query: [URLQueryItem] = []
        if let ref = ref, !ref.isEmpty {
            query.append(URLQueryItem(name: "ref", value: ref))
        }
        let data = try await sendRaw("repos/\(repo.owner)/\(repo.name)/contents/\(encodedPath)", query: query)
        var first: GHContentEntry?
        if let single = try? decoder.decode(GHContentEntry.self, from: data) {
            first = single
        } else if let list = try? decoder.decode([GHContentEntry].self, from: data) {
            first = list.first
        }
        guard let entry = first else {
            throw GitHubError.decoding("这个路径不是可读取的文件：\(path)")
        }
        if let content = entry.content, entry.encoding == "base64" {
            let cleaned = content.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
            if let raw = Data(base64Encoded: cleaned), let text = String(data: raw, encoding: .utf8) {
                return (text, entry.sha)
            }
        }
        if let download = entry.downloadURL, let url = URL(string: download) {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            let (raw, _) = try await session.data(for: request)
            let text = String(data: raw, encoding: .utf8) ?? ""
            return (text, entry.sha)
        }
        throw GitHubError.decoding("文件内容为空或不是文本：\(path)")
    }

    func directory(_ repo: RepoRef, path: String, ref: String?) async throws -> [GHContentEntry] {
        var query: [URLQueryItem] = []
        if let ref = ref, !ref.isEmpty { query.append(URLQueryItem(name: "ref", value: ref)) }
        let encoded = path.split(separator: "/").map { String($0) }.joined(separator: "/")
        if encoded.isEmpty {
            return try await send("repos/\(repo.owner)/\(repo.name)/contents", query: query)
        }
        return try await send("repos/\(repo.owner)/\(repo.name)/contents/\(encoded)", query: query)
    }

    // MARK: - 提交

    func commits(_ repo: RepoRef, branch: String, page: Int = 1, perPage: Int = 30) async throws -> [GHCommitSummary] {
        try await send("repos/\(repo.owner)/\(repo.name)/commits", query: [
            URLQueryItem(name: "sha", value: branch),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
            URLQueryItem(name: "page", value: "\(page)")
        ])
    }

    func commitDetail(_ repo: RepoRef, sha: String) async throws -> GHCommitDetail {
        try await send("repos/\(repo.owner)/\(repo.name)/commits/\(sha)")
    }

    /// 单文件提交：有 sha 就更新，没有就新建。走 Contents API，简单直接。
    func commitFile(_ repo: RepoRef, path: String, content: String, message: String,
                    branch: String?, previousSHA: String?) async throws -> String? {
        struct Body: Encodable {
            let message: String
            let content: String
            let sha: String?
            let branch: String?
        }
        let encoded = content.data(using: .utf8)?.base64EncodedString() ?? ""
        let body = Body(message: message, content: encoded, sha: previousSHA, branch: branch)
        let encodedPath = path.split(separator: "/").map { String($0) }.joined(separator: "/")
        let data = try await sendRaw("repos/\(repo.owner)/\(repo.name)/contents/\(encodedPath)",
                                     method: "PUT", body: try encode(body))
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let commit = json["commit"] as? [String: Any], let sha = commit["sha"] as? String {
            return sha
        }
        return nil
    }

    func deleteFile(_ repo: RepoRef, path: String, message: String, branch: String?, sha: String) async throws {
        struct Body: Encodable { let message: String; let sha: String; let branch: String? }
        let encodedPath = path.split(separator: "/").map { String($0) }.joined(separator: "/")
        try await sendVoid("repos/\(repo.owner)/\(repo.name)/contents/\(encodedPath)", method: "DELETE",
                           bodyData: try encode(Body(message: message, sha: sha, branch: branch)))
    }

    /// 多文件一次提交：Git Data API（blob → tree → commit → 更新 ref）。
    func commitBatch(_ repo: RepoRef, branch: String, message: String, changes: [FileChange],
                     progress: ((Int, Int, String) -> Void)? = nil) async throws -> String {
        let effective = changes.filter { $0.isDelete || $0.content != nil }
        guard !effective.isEmpty else { throw GitHubError.validation("没有需要提交的改动") }

        progress?(0, effective.count, "读取分支最新提交")
        let ref: GHGitRef = try await send("repos/\(repo.owner)/\(repo.name)/git/ref/heads/\(refPath(branch))")
        let baseCommitSHA = ref.object.sha
        let baseCommit: GHGitCommit = try await send("repos/\(repo.owner)/\(repo.name)/git/commits/\(baseCommitSHA)")

        var entries: [GHGitTreeRequest.Entry] = []
        for (index, change) in effective.enumerated() {
            if change.isDelete {
                entries.append(GHGitTreeRequest.Entry(path: change.path, mode: "100644", type: "blob", sha: nil))
                progress?(index + 1, effective.count, "标记删除 \(change.path)")
                continue
            }
            progress?(index + 1, effective.count, "上传 \(PathTools.fileName(of: change.path))")
            let body = GHGitBlobRequest(content: Data((change.content ?? "").utf8).base64EncodedString(), encoding: "base64")
            let blob: GHGitBlobResponse = try await send("repos/\(repo.owner)/\(repo.name)/git/blobs",
                                                         method: "POST", bodyData: try encode(body))
            entries.append(GHGitTreeRequest.Entry(path: change.path, mode: "100644", type: "blob", sha: blob.sha))
        }

        progress?(effective.count, effective.count, "生成新的文件树")
        let treeRequest = GHGitTreeRequest(baseTree: baseCommit.tree.sha, tree: entries)
        let newTree: GHGitTreeResponse = try await send("repos/\(repo.owner)/\(repo.name)/git/trees",
                                                        method: "POST", bodyData: try encode(treeRequest))

        progress?(effective.count, effective.count, "创建提交")
        let commitRequest = GHGitCommitRequest(message: message, tree: newTree.sha, parents: [baseCommitSHA])
        let newCommit: GHGitCommitResponse = try await send("repos/\(repo.owner)/\(repo.name)/git/commits",
                                                            method: "POST", bodyData: try encode(commitRequest))

        progress?(effective.count, effective.count, "更新分支 \(branch)")
        let update = GHGitRefUpdate(sha: newCommit.sha, force: false)
        do {
            try await sendVoid("repos/\(repo.owner)/\(repo.name)/git/refs/heads/\(refPath(branch))",
                               method: "PATCH", bodyData: try encode(update))
        } catch GitHubError.validation(let detail) {
            throw GitHubError.conflict("分支在这期间有了新提交（\(detail)）。请刷新后重新提交。")
        }
        return newCommit.sha
    }

    // MARK: - 搜索

    func searchCode(query: String, repo: RepoRef?, perPage: Int = 30) async throws -> GHCodeSearchResult {
        var q = query
        if let repo = repo { q += " repo:\(repo.fullName)" }
        return try await send("search/code", query: [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ], accept: "application/vnd.github.text-match+json")
    }

    func searchRepositories(query: String, perPage: Int = 30) async throws -> [GHRepo] {
        struct Response: Decodable { let items: [GHRepo] }
        let response: Response = try await send("search/repositories", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ])
        return response.items
    }

    // MARK: - Actions

    func workflows(_ repo: RepoRef) async throws -> [GHWorkflow] {
        let response: GHWorkflowList = try await send("repos/\(repo.owner)/\(repo.name)/actions/workflows")
        return response.workflows
    }

    func dispatch(_ repo: RepoRef, workflowID: Int, ref: String, inputs: [String: String] = [:]) async throws {
        var body: [String: Any] = ["ref": ref]
        if !inputs.isEmpty { body["inputs"] = inputs }
        let data = try JSONSerialization.data(withJSONObject: body, options: [])
        try await sendVoid("repos/\(repo.owner)/\(repo.name)/actions/workflows/\(workflowID)/dispatches",
                           method: "POST", bodyData: data)
    }

    func runs(_ repo: RepoRef, workflowID: Int?, page: Int = 1, perPage: Int = 25) async throws -> [GHWorkflowRun] {
        let path: String
        if let workflowID = workflowID {
            path = "repos/\(repo.owner)/\(repo.name)/actions/workflows/\(workflowID)/runs"
        } else {
            path = "repos/\(repo.owner)/\(repo.name)/actions/runs"
        }
        let response: GHWorkflowRunsResponse = try await send(path, query: [
            URLQueryItem(name: "per_page", value: "\(perPage)"),
            URLQueryItem(name: "page", value: "\(page)")
        ])
        return response.workflowRuns
    }

    func run(_ repo: RepoRef, runID: Int) async throws -> GHWorkflowRun {
        try await send("repos/\(repo.owner)/\(repo.name)/actions/runs/\(runID)")
    }

    func jobs(_ repo: RepoRef, runID: Int) async throws -> [GHJob] {
        let response: GHJobsResponse = try await send("repos/\(repo.owner)/\(repo.name)/actions/runs/\(runID)/jobs",
                                                      query: [URLQueryItem(name: "per_page", value: "50")])
        return response.jobs
    }

    func jobLog(_ repo: RepoRef, jobID: Int) async throws -> String {
        let data = try await sendRaw("repos/\(repo.owner)/\(repo.name)/actions/jobs/\(jobID)/logs")
        if data.count > 2, data[0] == 0x50, data[1] == 0x4B {
            if let archive = try? ZipArchive(data: data) {
                var chunks: [String] = []
                let entries = archive.entries.filter { !$0.isDirectory }.sorted { $0.name < $1.name }
                for entry in entries {
                    if let text = try? archive.text(for: entry) {
                        chunks.append("===== \(entry.name) =====\n" + text)
                    }
                }
                if !chunks.isEmpty { return chunks.joined(separator: "\n\n") }
            }
        }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    func logsForRun(_ repo: RepoRef, runID: Int) async throws -> String {
        let allJobs = try await jobs(repo, runID: runID)
        var chunks: [String] = []
        for job in allJobs {
            guard job.conclusion == "failure" || job.conclusion == "timed_out" || job.conclusion == nil else { continue }
            do {
                let text = try await jobLog(repo, jobID: job.id)
                chunks.append("######## Job: \(job.name) ########\n" + text)
            } catch {
                chunks.append("######## Job: \(job.name) ########\n（日志读取失败：\(error.localizedDescription)）")
            }
        }
        if chunks.isEmpty {
            for job in allJobs.prefix(2) {
                if let text = try? await jobLog(repo, jobID: job.id) {
                    chunks.append("######## Job: \(job.name) ########\n" + text)
                }
            }
        }
        return chunks.joined(separator: "\n\n")
    }

    func rerun(_ repo: RepoRef, runID: Int, failedOnly: Bool = false) async throws {
        let suffix = failedOnly ? "rerun-failed-jobs" : "rerun"
        try await sendVoid("repos/\(repo.owner)/\(repo.name)/actions/runs/\(runID)/\(suffix)", method: "POST")
    }

    func cancel(_ repo: RepoRef, runID: Int) async throws {
        try await sendVoid("repos/\(repo.owner)/\(repo.name)/actions/runs/\(runID)/cancel", method: "POST")
    }

    func artifacts(_ repo: RepoRef, runID: Int) async throws -> [GHArtifact] {
        let response: GHArtifactsResponse = try await send("repos/\(repo.owner)/\(repo.name)/actions/runs/\(runID)/artifacts")
        return response.artifacts
    }

    func downloadArtifact(_ repo: RepoRef, artifactID: Int, to destination: URL, progress: @escaping (Double, Int) -> Void) async throws -> URL {
        let request = try makeRequest("repos/\(repo.owner)/\(repo.name)/actions/artifacts/\(artifactID)/zip", accept: "application/vnd.github+json")
        let downloader = FileDownloader(destination: destination, progress: progress)
        return try await downloader.download(request: request)
    }

    // MARK: - Releases

    func releases(_ repo: RepoRef, perPage: Int = 30) async throws -> [GHRelease] {
        try await send("repos/\(repo.owner)/\(repo.name)/releases", query: [URLQueryItem(name: "per_page", value: "\(perPage)")])
    }

    func download(url: URL, to destination: URL, progress: @escaping (Double, Int) -> Void) async throws -> URL {
        var request = URLRequest(url: url)
        request.timeoutInterval = 600
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("InkForge/1.0", forHTTPHeaderField: "User-Agent")
        let downloader = FileDownloader(destination: destination, progress: progress)
        return try await downloader.download(request: request)
    }
}

// MARK: - 带进度的文件下载

final class FileDownloader: NSObject, URLSessionDownloadDelegate {

    private let destination: URL
    private let progress: (Double, Int) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var failure: Error?
    private var tempURL: URL?

    init(destination: URL, progress: @escaping (Double, Int) -> Void) {
        self.destination = destination
        self.progress = progress
        super.init()
    }

    func download(request: URLRequest) async throws -> URL {
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        self.session = session
        let task = session.downloadTask(with: request)
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else {
            progress(0, Int(totalBytesWritten))
            return
        }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), Int(totalBytesWritten))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: destination.path) {
                try manager.removeItem(at: destination)
            }
            try manager.copyItem(at: location, to: destination)
            tempURL = destination
        } catch {
            failure = GitHubError.network("保存下载文件失败：\(error.localizedDescription)")
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        var forwarded = request
        let host = request.url?.host ?? ""
        if host != "api.github.com" && host != "github.com" && host != "uploads.github.com" {
            forwarded.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(forwarded)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer {
            session.finishTasksAndInvalidate()
            self.session = nil
        }
        guard let continuation = continuation else { return }
        self.continuation = nil
        if let error = error {
            if let temp = task.response, let http = temp as? HTTPURLResponse, http.statusCode >= 400 {
                continuation.resume(throwing: GitHubError.server(http.statusCode, "下载失败，可能需要重新登录或令牌权限不足"))
            } else {
                continuation.resume(throwing: GitHubError.network(error.localizedDescription))
            }
            return
        }
        if let failure = failure {
            continuation.resume(throwing: failure)
            return
        }
        if let url = tempURL {
            continuation.resume(returning: url)
        } else {
            continuation.resume(throwing: GitHubError.network("下载完成但文件不可用"))
        }
    }
}
