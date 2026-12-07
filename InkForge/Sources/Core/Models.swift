import Foundation

// MARK: - GitHub 用户与仓库

struct GHUser: Codable, Identifiable, Equatable {
    let login: String
    let id: Int
    let name: String?
    let avatarURL: String?
    let publicRepos: Int?
    let totalPrivateRepos: Int?
    let htmlURL: String?

    enum CodingKeys: String, CodingKey {
        case login, id, name
        case avatarURL = "avatar_url"
        case publicRepos = "public_repos"
        case totalPrivateRepos = "total_private_repos"
        case htmlURL = "html_url"
    }
}

struct GHRepo: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let fullName: String
    let owner: GHOwner
    let isPrivate: Bool
    let description: String?
    let defaultBranch: String
    let updatedAt: String?
    let pushedAt: String?
    let language: String?
    let stargazersCount: Int?
    let size: Int?
    let fork: Bool
    let archived: Bool
    let htmlURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name, owner, description, language, size, fork, archived
        case fullName = "full_name"
        case isPrivate = "private"
        case defaultBranch = "default_branch"
        case updatedAt = "updated_at"
        case pushedAt = "pushed_at"
        case stargazersCount = "stargazers_count"
        case htmlURL = "html_url"
    }

    struct GHOwner: Codable, Equatable {
        let login: String
        let avatarURL: String?

        enum CodingKeys: String, CodingKey {
            case login
            case avatarURL = "avatar_url"
        }
    }
}

extension GHRepo {
    var ref: RepoRef { RepoRef(owner: owner.login, name: name) }
}

// MARK: - 分支 / 内容 / 树

struct GHBranch: Codable, Identifiable, Equatable {
    let name: String
    let commit: GHBranchCommit
    var id: String { name }

    struct GHBranchCommit: Codable, Equatable {
        let sha: String
    }
}

struct GHContentEntry: Codable, Identifiable, Equatable {
    let name: String
    let path: String
    let sha: String
    let size: Int?
    let type: String
    let downloadURL: String?
    let content: String?
    let encoding: String?

    var id: String { path }
    var isDirectory: Bool { type == "dir" }
    var isFile: Bool { type == "file" }

    enum CodingKeys: String, CodingKey {
        case name, path, sha, size, type, content, encoding
        case downloadURL = "download_url"
    }
}

struct GHTreeEntry: Codable, Identifiable, Equatable {
    let path: String
    let mode: String
    let type: String
    let sha: String
    let size: Int?

    var id: String { path }
    var isBlob: Bool { type == "blob" }
    var isTree: Bool { type == "tree" }
}

struct GHTreeResponse: Codable {
    let sha: String
    let tree: [GHTreeEntry]
    let truncated: Bool?
}

// MARK: - 提交

struct GHCommitSummary: Codable, Identifiable, Equatable {
    let sha: String
    let commit: GHCommitInfo
    let author: GHAuthor?
    let htmlURL: String?

    var id: String { sha }
    var shortSHA: String { String(sha.prefix(7)) }
    var message: String { commit.message }

    enum CodingKeys: String, CodingKey {
        case sha, commit, author
        case htmlURL = "html_url"
    }
}

struct GHCommitInfo: Codable, Equatable {
    let message: String
    let author: GHCommitPerson?
    let committer: GHCommitPerson?
}

struct GHCommitPerson: Codable, Equatable {
    let name: String
    let email: String?
    let date: String?
}

struct GHAuthor: Codable, Equatable {
    let login: String
    let avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case login
        case avatarURL = "avatar_url"
    }
}

struct GHCommitDetail: Codable, Equatable {
    let sha: String
    let commit: GHCommitInfo
    let files: [GHCommitFile]?
}

struct GHCommitFile: Codable, Identifiable, Equatable {
    let filename: String
    let status: String
    let additions: Int?
    let deletions: Int?
    let changes: Int?
    let patch: String?
    let previousFilename: String?

    var id: String { filename }

    enum CodingKeys: String, CodingKey {
        case filename, status, additions, deletions, changes, patch
        case previousFilename = "previous_filename"
    }
}

// MARK: - 搜索结果

struct GHCodeSearchResult: Codable {
    let totalCount: Int
    let incompleteResults: Bool?
    let items: [GHCodeSearchItem]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case incompleteResults = "incomplete_results"
        case items
    }
}

struct GHCodeSearchItem: Codable, Identifiable, Equatable {
    let name: String
    let path: String
    let sha: String
    let htmlURL: String?
    let repository: GHRepo?
    let textMatches: [GHTextMatch]?

    var id: String { (repository?.fullName ?? "") + ":" + path }

    enum CodingKeys: String, CodingKey {
        case name, path, sha, repository
        case htmlURL = "html_url"
        case textMatches = "text_matches"
    }
}

struct GHTextMatch: Codable, Equatable {
    let fragment: String?
    let matches: [GHTextMatchRange]?
}

struct GHTextMatchRange: Codable, Equatable {
    let text: String?
    let indices: [Int]?
}

// MARK: - Actions

struct GHWorkflow: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let path: String
    let state: String
    let badgeURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name, path, state
        case badgeURL = "badge_url"
    }
}

struct GHWorkflowList: Codable {
    let totalCount: Int
    let workflows: [GHWorkflow]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case workflows
    }
}

struct GHWorkflowRun: Codable, Identifiable, Equatable {
    let id: Int
    let name: String?
    let displayTitle: String?
    let headBranch: String?
    let headSHA: String?
    let status: String?
    let conclusion: String?
    let event: String?
    let runNumber: Int?
    let runAttempt: Int?
    let createdAt: String?
    let updatedAt: String?
    let htmlURL: String?
    let workflowID: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, status, conclusion, event
        case displayTitle = "display_title"
        case headBranch = "head_branch"
        case headSHA = "head_sha"
        case runNumber = "run_number"
        case runAttempt = "run_attempt"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case htmlURL = "html_url"
        case workflowID = "workflow_id"
    }

    var isRunning: Bool { status == "in_progress" || status == "queued" || status == "requested" || status == "waiting" }
    var isSuccess: Bool { conclusion == "success" }
    var isFailure: Bool { conclusion == "failure" || conclusion == "timed_out" || conclusion == "startup_failure" }
}

struct GHWorkflowRunsResponse: Codable {
    let totalCount: Int
    let workflowRuns: [GHWorkflowRun]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case workflowRuns = "workflow_runs"
    }
}

struct GHJob: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let status: String?
    let conclusion: String?
    let startedAt: String?
    let completedAt: String?
    let steps: [GHStep]?
    let runnerName: String?

    enum CodingKeys: String, CodingKey {
        case id, name, status, conclusion, steps
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case runnerName = "runner_name"
    }
}

struct GHStep: Codable, Identifiable, Equatable {
    let name: String
    let status: String?
    let conclusion: String?
    let number: Int

    var id: Int { number }
}

struct GHJobsResponse: Codable {
    let totalCount: Int
    let jobs: [GHJob]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case jobs
    }
}

struct GHArtifact: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let sizeInBytes: Int?
    let expired: Bool?
    let createdAt: String?
    let archiveDownloadURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name, expired
        case sizeInBytes = "size_in_bytes"
        case createdAt = "created_at"
        case archiveDownloadURL = "archive_download_url"
    }
}

struct GHArtifactsResponse: Codable {
    let totalCount: Int
    let artifacts: [GHArtifact]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case artifacts
    }
}

// MARK: - Releases

struct GHRelease: Codable, Identifiable, Equatable {
    let id: Int
    let tagName: String
    let name: String?
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let createdAt: String?
    let publishedAt: String?
    let htmlURL: String?
    let assets: [GHAsset]

    enum CodingKeys: String, CodingKey {
        case id, name, body, draft, prerelease, assets
        case tagName = "tag_name"
        case createdAt = "created_at"
        case publishedAt = "published_at"
        case htmlURL = "html_url"
    }
}

struct GHAsset: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let size: Int?
    let contentType: String?
    let browserDownloadURL: String?
    let downloadCount: Int?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, size
        case contentType = "content_type"
        case browserDownloadURL = "browser_download_url"
        case downloadCount = "download_count"
        case updatedAt = "updated_at"
    }
}

// MARK: - Git Data API

struct GHGitRef: Codable {
    let ref: String
    let object: GHGitObject
}

struct GHGitObject: Codable {
    let sha: String
    let type: String?
    let url: String?
}

struct GHGitCommit: Codable {
    let sha: String
    let tree: GHGitObject
}

struct GHGitTreeRequest: Codable {
    struct Entry: Codable {
        let path: String
        let mode: String
        let type: String
        let sha: String?

        enum CodingKeys: String, CodingKey {
            case path, mode, type, sha
        }

        init(path: String, mode: String, type: String, sha: String?) {
            self.path = path
            self.mode = mode
            self.type = type
            self.sha = sha
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(path, forKey: .path)
            try container.encode(mode, forKey: .mode)
            try container.encode(type, forKey: .type)
            if let sha = sha {
                try container.encode(sha, forKey: .sha)
            } else {
                try container.encodeNil(forKey: .sha)
            }
        }
    }
    let baseTree: String?
    let tree: [Entry]

    enum CodingKeys: String, CodingKey {
        case baseTree = "base_tree"
        case tree
    }
}

struct GHGitTreeResponse: Codable {
    let sha: String
}

struct GHGitBlobRequest: Codable {
    let content: String
    let encoding: String
}

struct GHGitBlobResponse: Codable {
    let sha: String
}

struct GHGitCommitRequest: Codable {
    let message: String
    let tree: String
    let parents: [String]
}

struct GHGitCommitResponse: Codable {
    let sha: String
}

struct GHGitRefUpdate: Codable {
    let sha: String
    let force: Bool
}

struct GHRepoCreateRequest: Codable {
    let name: String
    let description: String?
    let isPrivate: Bool
    let autoInit: Bool

    enum CodingKeys: String, CodingKey {
        case name, description
        case isPrivate = "private"
        case autoInit = "auto_init"
    }
}

// MARK: - 本地编辑与 AI

struct EditorTab: Identifiable, Equatable {
    let id: String
    let path: String
    var original: String
    var text: String
    var sha: String?
    var repo: RepoRef?
    var isLocalDraft: Bool = false

    var isDirty: Bool { text != original }
    var fileName: String { PathTools.fileName(of: path) }
}

struct ChatMessage: Codable, Identifiable, Equatable {
    let id: String
    let role: String
    let content: String
    let date: Date
    let contextFiles: [String]

    init(id: String = UUID().uuidString, role: String, content: String, date: Date = Date(), contextFiles: [String] = []) {
        self.id = id
        self.role = role
        self.content = content
        self.date = date
        self.contextFiles = contextFiles
    }
}

struct ChatSession: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var messages: [ChatMessage]
    var updatedAt: Date

    init(id: String = UUID().uuidString, title: String = "新的对话", messages: [ChatMessage] = [], updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
    }
}

struct AIConfig: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var baseURL: String
    var model: String
    var keychainKey: String

    static func preset(_ name: String, _ baseURL: String, _ model: String) -> AIConfig {
        AIConfig(id: UUID().uuidString, name: name, baseURL: baseURL, model: model, keychainKey: "ai-key-" + UUID().uuidString)
    }
}

struct LocalIPA: Identifiable, Equatable {
    let id: String
    let url: URL
    let name: String
    let size: Int
    let createdAt: Date

    var sizeText: String { ByteFormatter.text(size) }
}

enum ByteFormatter {
    static func text(_ bytes: Int) -> String {
        if bytes <= 0 { return "0 B" }
        let units = ["B", "KB", "MB", "GB"]
        var value = Double(bytes)
        var index = 0
        while value >= 1024 && index < units.count - 1 {
            value /= 1024
            index += 1
        }
        if index == 0 { return "\(bytes) B" }
        return String(format: "%.2f %@", value, units[index])
    }

    static func compact(_ bytes: Int) -> String {
        if bytes <= 0 { return "0" }
        if bytes < 1024 { return "\(bytes)B" }
        if bytes < 1024 * 1024 { return String(format: "%.0fK", Double(bytes) / 1024) }
        return String(format: "%.1fM", Double(bytes) / 1024 / 1024)
    }
}

enum DateText {
    private static let parser: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let parserPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func date(_ text: String?) -> Date? {
        guard let text = text, !text.isEmpty else { return nil }
        if let d = parser.date(from: text) { return d }
        if let d = parserPlain.date(from: text) { return d }
        return nil
    }

    static func relative(_ text: String?) -> String {
        guard let date = date(text) else { return "—" }
        return relative(date)
    }

    static func relative(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86400 { return "\(Int(seconds / 3600)) 小时前" }
        if seconds < 86400 * 30 { return "\(Int(seconds / 86400)) 天前" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func full(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func duration(from start: String?, to end: String?) -> String? {
        guard let s = date(start) else { return nil }
        let e = date(end) ?? Date()
        let seconds = max(0, e.timeIntervalSince(s))
        if seconds < 60 { return "\(Int(seconds)) 秒" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) 分 \(Int(seconds) % 60) 秒" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }
}

// MARK: - 外观

enum InkAppearance: String, CaseIterable, Identifiable {
    case system
    case paper
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .paper: return "宣纸日间"
        case .night: return "夜墨夜间"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .paper: return "sun.max"
        case .night: return "moon"
        }
    }

}


