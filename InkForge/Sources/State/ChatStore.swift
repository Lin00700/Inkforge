import Foundation
import SwiftUI

struct SuggestedPatch: Identifiable, Equatable {
    let id = UUID()
    let path: String
    let original: String
    let suggested: String
    let tabID: String?
    let summary: String
}

enum AIQuickAction: String, CaseIterable, Identifiable {
    case chinese
    case fixBuild
    case addFeature
    case security

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chinese: return "简体中文汉化"
        case .fixBuild: return "修复编译报错"
        case .addFeature: return "添加新功能"
        case .security: return "代码安全体检"
        }
    }

    var symbol: String {
        switch self {
        case .chinese: return "character.book.closed"
        case .fixBuild: return "wrench.and.screwdriver"
        case .addFeature: return "plus.square.on.square"
        case .security: return "lock.shield"
        }
    }

    var prompt: String {
        switch self {
        case .chinese:
            return "把下面代码里所有面向用户的英文文案改成自然、地道的简体中文（注释可以保留原语言），不要改变任何逻辑、标识符与接口。最后用 ```swift 代码块给出修改后的完整文件，并用三行以内的中文说明改了哪些文案。"
        case .fixBuild:
            return "下面是一次失败的 GitHub Actions / xcodebuild 编译日志和对应源码。请定位真正的根因，给出修复后的完整文件（用 ```swift 代码块，路径写在代码块前），并说明为什么。不要建议降低最低 iOS 版本或引入第三方依赖。"
        case .addFeature:
            return "在保持零第三方依赖、纯 SwiftUI、iOS 16+ 的前提下，为这段代码实现下面的需求。给出修改后的完整文件（```swift 代码块），并列出改了哪些地方。如果涉及多个文件，逐个给出。"
        case .security:
            return "以资深 iOS 安全工程师的角度体检下面代码：密钥/令牌是否硬编码、是否走 ATS、是否存在任意路径写入、WebView 与 URL 处理、日志泄露、Keychain 使用、越权访问等。用简体中文按「风险等级 / 位置 / 说明 / 修复」列出，必要时给代码。"
        }
    }
}

@MainActor
final class ChatStore: ObservableObject {

    weak var app: AppModel?
    weak var workspace: WorkspaceStore?

    @Published var sessions: [ChatSession] = []
    @Published var activeSessionID: String?
    @Published var input = ""
    @Published var isSending = false
    @Published var errorText: String?
    @Published var statusText = ""
    @Published var contextPaths: Set<String> = []
    @Published var contextPreview: [String: String] = [:]
    @Published var pendingPatch: SuggestedPatch?
    @Published var pendingQuickAction: AIQuickAction?

    private let folderName = "AI"
    private var fileName: String { "chats.json" }

    init() {
        load()
        if sessions.isEmpty {
            let session = ChatSession()
            sessions = [session]
            activeSessionID = session.id
        } else {
            activeSessionID = sessions.first?.id
        }
    }

    private var fileURL: URL {
        let folder = (try? LocalStore.folder(folderName)) ?? LocalStore.documents
        return folder.appendingPathComponent(fileName)
    }

    // MARK: - 持久化

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode([ChatSession].self, from: data) {
            sessions = decoded
        }
    }

    func save() {
        do {
            let data = try JSONEncoder().encode(sessions)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // 存不进磁盘不影响当前对话
        }
    }

    var activeSession: ChatSession? {
        get { sessions.first { $0.id == activeSessionID } }
        set {
            guard let newValue = newValue, let index = sessions.firstIndex(where: { $0.id == newValue.id }) else { return }
            sessions[index] = newValue
        }
    }

    var messages: [ChatMessage] {
        sessions.first { $0.id == activeSessionID }?.messages ?? []
    }

    var activeTitle: String {
        sessions.first { $0.id == activeSessionID }?.title ?? "新的对话"
    }

    func newSession() {
        let session = ChatSession()
        sessions.insert(session, at: 0)
        activeSessionID = session.id
        pendingPatch = nil
        save()
    }

    func deleteSession(_ id: String) {
        sessions.removeAll { $0.id == id }
        if activeSessionID == id {
            activeSessionID = sessions.first?.id
            if activeSessionID == nil {
                newSession()
            }
        }
        save()
    }

    func clearActive() {
        guard let id = activeSessionID else { return }
        if let index = sessions.firstIndex(where: { $0.id == id }) {
            sessions[index].messages = []
            sessions[index].title = "新的对话"
            sessions[index].updatedAt = Date()
        }
        pendingPatch = nil
        save()
    }

    // MARK: - 上下文

    func toggleContext(_ path: String) {
        if contextPaths.contains(path) {
            contextPaths.remove(path)
        } else {
            guard contextPaths.count < 8 else {
                app?.showToast("最多同时勾选 8 个文件作为上下文", isError: true)
                return
            }
            contextPaths.insert(path)
        }
    }

    func clearContext() {
        contextPaths.removeAll()
        contextPreview.removeAll()
    }

    /// 打开本地草稿时，把草稿文件也纳入可选上下文。
    func availableContextPaths() -> [String] {
        var paths = Set<String>()
        if let workspace = workspace {
            for tab in workspace.tabs { paths.insert(tab.path) }
            if !workspace.currentDirectory.isEmpty {
                for entry in workspace.currentFiles.prefix(40) { paths.insert(entry.path) }
            } else {
                for entry in workspace.tree.filter({ $0.isBlob }).prefix(60) { paths.insert(entry.path) }
            }
        }
        return paths.sorted()
    }

    func loadContextPreviews() async {
        guard let workspace = workspace else { return }
        for path in contextPaths where contextPreview[path] == nil {
            if let tab = workspace.tabs.first(where: { $0.path == path }) {
                contextPreview[path] = tab.text
            } else if workspace.mode == .draft {
                if let file = workspace.draftFiles.first(where: { $0.path == path }) {
                    contextPreview[path] = file.content
                }
            } else if let repo = workspace.selectedRepo {
                if let result = try? await app?.client.fileContent(repo.ref, path: path, ref: workspace.currentBranch) {
                    contextPreview[path] = result.text
                }
            }
        }
    }

    // MARK: - 发送

    func send(_ text: String, quickAction: AIQuickAction? = nil) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let app = app else { return }
        let config = app.activeConfig
        let key = app.apiKey(for: config)
        if config.baseURL.isEmpty || config.model.isEmpty {
            errorText = "先在「设置 → AI 接口」里选一套配置并填写 Base URL 与模型名。"
            return
        }
        if key.isEmpty {
            errorText = "这套 AI 配置还没有 API Key。打开设置贴上 Key（只存本机钥匙串）。"
            return
        }
        guard let id = activeSessionID else { return }
        isSending = true
        errorText = nil
        statusText = "整理上下文…"
        defer {
            isSending = false
            statusText = ""
        }

        await loadContextPreviews()
        var contextBlock = ""
        if !contextPaths.isEmpty {
            var chunks: [String] = []
            var budget = 42_000
            for path in contextPaths.sorted() {
                guard let content = contextPreview[path] else { continue }
                let clipped = content.count > 14_000 ? String(content.prefix(14_000)) + "\n// …（已截断）" : content
                let block = "### 文件：\(path)\n```\n\(clipped)\n```"
                if block.count > budget { break }
                budget -= block.count
                chunks.append(block)
            }
            if !chunks.isEmpty {
                contextBlock = "\n\n以下是用户勾选的仓库文件，供参考：\n" + chunks.joined(separator: "\n\n")
            }
        }

        let userMessage = ChatMessage(role: "user", content: trimmed + contextBlock,
                                      contextFiles: Array(contextPaths).sorted())
        append(userMessage, sessionID: id)
        input = ""

        var requestMessages: [AIMessage] = [
            AIMessage(role: "system", content: Self.systemPrompt)
        ]
        let history = (sessions.first { $0.id == id }?.messages ?? []).suffix(12)
        for message in history {
            requestMessages.append(AIMessage(role: message.role, content: message.content))
        }
        if let quickAction = quickAction {
            requestMessages.append(AIMessage(role: "user", content: quickAction.prompt))
        }

        statusText = "AI 正在思考…"
        let client = AIClient(baseURL: config.baseURL, model: config.model, apiKey: key)
        do {
            let reply = try await client.chat(messages: requestMessages)
            append(ChatMessage(role: "assistant", content: reply.text), sessionID: id)
            buildPatchPreview(from: reply.text)
            if let title = sessions.first(where: { $0.id == id })?.messages.first(where: { $0.role == "user" })?.content {
                renameSession(id, with: title)
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func append(_ message: ChatMessage, sessionID: String) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessions[index].messages.append(message)
        sessions[index].updatedAt = Date()
        save()
    }

    private func renameSession(_ id: String, with text: String) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let firstLine = text.split(separator: "\n").first.map(String.init) ?? text
        let title = String(firstLine.prefix(18))
        if sessions[index].title == "新的对话" && !title.isEmpty {
            sessions[index].title = title
            save()
        }
    }

    // MARK: - 补丁预览

    func buildPatchPreview(from reply: String) {
        guard let code = AIClient.codeBlock(from: reply) else {
            pendingPatch = nil
            return
        }
        // 路径优先取回复里 ``` 前的「文件：xxx」标记，否则用当前编辑的文件
        var path = workspace?.activeTab?.path ?? ""
        let ns = reply as NSString
        let markerPattern = "文件[：:]\\s*([^\\n`]+)"
        if let regex = try? NSRegularExpression(pattern: markerPattern),
           let match = regex.firstMatch(in: reply, range: NSRange(location: 0, length: ns.length)),
           match.numberOfRanges > 1 {
            let candidate = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            if !candidate.isEmpty, candidate.contains(".") {
                path = candidate
            }
        }
        let tab = workspace?.tabs.first { $0.path == path } ?? workspace?.activeTab
        guard let target = tab else {
            pendingPatch = nil
            return
        }
        pendingPatch = SuggestedPatch(path: target.path, original: target.original,
                                      suggested: code, tabID: target.id,
                                      summary: "AI 给出了 \(PathTools.fileName(of: target.path)) 的完整替换稿")
    }

    func applyPendingPatch() {
        guard let patch = pendingPatch, let workspace = workspace else { return }
        guard let tabID = patch.tabID, let index = workspace.tabs.firstIndex(where: { $0.id == tabID }) else {
            app?.showToast("找不到对应的编辑器标签页", isError: true)
            return
        }
        workspace.tabs[index].text = patch.suggested
        workspace.activeTabID = tabID
        pendingPatch = nil
        app?.showToast("已应用到编辑器，检查差异后再提交")
    }

    // MARK: - Actions 报错急救

    func fixBuildErrors(log: String, repo: RepoRef, workspace: WorkspaceStore) async {
        let digest = ActionsLogParser.digest(from: log)
        let snippet = digest.issues.prefix(6).map { issue -> String in
            var line = "• \(issue.message)"
            if let file = issue.file {
                line = "• \(file)"
                if let number = issue.line { line += ":\(number)" }
                line += " — \(issue.message)"
            }
            return line
        }.joined(separator: "\n")

        var filesBlock = ""
        let paths = ActionsLogParser.referencedPaths(from: log, repoNames: [repo.name])
        for path in paths.prefix(4) {
            if let result = try? await app?.client.fileContent(repo, path: path, ref: workspace.currentBranch) {
                let clipped = result.text.count > 12_000 ? String(result.text.prefix(12_000)) + "\n// …（已截断）" : result.text
                filesBlock += "\n### 文件：\(path)\n```\n\(clipped)\n```\n"
                contextPaths.insert(path)
                contextPreview[path] = result.text
            }
        }

        let prompt = """
        编译失败了，请帮我修好。

        Run：第 \(digest.totalLines) 行日志，提取到 \(digest.issues.count) 条报错。
        \(snippet.isEmpty ? "（日志里没有标准 error: 行，请从下面原始日志里找根因）" : snippet)

        仓库：\(repo.fullName)，分支：\(workspace.currentBranch)
        \(filesBlock.isEmpty ? "" : "\n相关源码：" + filesBlock)

        原始日志（尾部 8000 字）：
        ```
        \(String(log.suffix(8000)))
        ```
        """
        pendingQuickAction = .fixBuild
        await send(prompt, quickAction: .fixBuild)
    }

    static let systemPrompt = """
    你是「墨码 InkForge」内置的 iOS 开发助手，服务对象是习惯在手机上改代码、用 GitHub Actions 云端出未签名 IPA、再用全能签安装的个人开发者。
    约定：
    1. 一律用简体中文回答，先给结论再解释，语气直接、具体。
    2. 目标是纯原生 SwiftUI + Foundation + Security + UIKit，iOS 16+，不能引入任何第三方 SwiftPM 依赖。
    3. 需要改文件时，用 ```swift 代码块给出可直接替换的完整文件，并在代码块前写「文件：路径」；路径使用仓库内相对路径。
    4. 不要建议在手机上本地 xcodebuild（不可行），出包一律走 GitHub Actions。
    5. 不要编造 API；不确定时明确说不确定，并给出可验证的做法。
    """
}
