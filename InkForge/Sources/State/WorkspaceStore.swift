import Foundation
import SwiftUI

struct CommitProgressInfo: Equatable {
    let done: Int
    let total: Int
    let step: String

    var fraction: Double {
        total <= 0 ? 0 : Double(done) / Double(total)
    }
}

@MainActor
final class WorkspaceStore: ObservableObject {

    enum Mode: String, CaseIterable {
        case remote
        case draft
    }

    weak var app: AppModel?

    @Published var mode: Mode = .remote

    // 仓库
    @Published var repos: [GHRepo] = []
    @Published var repoFilter = ""
    @Published var selectedRepo: GHRepo?
    @Published var branches: [GHBranch] = []
    @Published var currentBranch = "main"
    @Published var tree: [GHTreeEntry] = []
    @Published var currentDirectory = ""
    @Published var treeFilter = ""
    @Published var recentRepos: [String] = []

    // 提交历史与搜索
    @Published var commits: [GHCommitSummary] = []
    @Published var commitDetail: GHCommitDetail?
    @Published var codeResults: [GHCodeSearchItem] = []
    @Published var codeSearchQuery = ""

    // 本地草稿
    @Published var drafts: [DraftProject] = []
    @Published var activeDraft: DraftProject?
    @Published var draftFiles: [TemplateFile] = []

    // 编辑器
    @Published var tabs: [EditorTab] = []
    @Published var activeTabID: String?
    @Published var loadingPaths: Set<String> = []

    // 状态
    @Published var busy: String?
    @Published var commitProgress: CommitProgressInfo?
    @Published var errorText: String?
    @Published var lastCommitURL: String?

    init() {
        recentRepos = UserDefaults.standard.stringArray(forKey: "inkforge.recentRepos") ?? []
        drafts = LocalStore.listDrafts()
    }

    private var client: GitHubClient {
        app?.client ?? GitHubClient(token: "")
    }

    private var defaults: UserDefaults { .standard }

    // MARK: - 仓库列表

    var filteredRepos: [GHRepo] {
        let query = repoFilter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return repos }
        return repos.filter {
            $0.name.lowercased().contains(query)
                || $0.fullName.lowercased().contains(query)
                || ($0.description ?? "").lowercased().contains(query)
                || ($0.language ?? "").lowercased().contains(query)
        }
    }

    var recentRepoObjects: [GHRepo] {
        recentRepos.compactMap { full in
            repos.first { $0.fullName.lowercased() == full.lowercased() }
        }
    }

    func loadRepositories(force: Bool = false) async {
        guard force || repos.isEmpty else { return }
        guard app?.isSignedIn == true else { return }
        busy = "正在拉取仓库列表…"
        errorText = nil
        defer { busy = nil }
        do {
            let list = try await client.allRepositories(limit: 400)
            repos = list.sorted { ($0.pushedAt ?? "") > ($1.pushedAt ?? "") }
        } catch {
            errorText = error.localizedDescription
        }
    }

    func open(repo: GHRepo) async {
        mode = .remote
        selectedRepo = repo
        currentBranch = repo.defaultBranch
        currentDirectory = ""
        treeFilter = ""
        codeResults = []
        codeSearchQuery = ""
        tree = []
        commits = []
        remember(repo)
        busy = "正在打开 \(repo.fullName)…"
        errorText = nil
        do {
            async let branchList = client.branches(repo.ref)
            async let treeList = client.tree(repo.ref, ref: repo.defaultBranch)
            async let commitList = client.commits(repo.ref, branch: repo.defaultBranch, perPage: 20)
            branches = try await branchList
            tree = try await treeList
            commits = try await commitList
        } catch {
            errorText = error.localizedDescription
        }
        busy = nil
    }

    private func remember(_ repo: GHRepo) {
        var list = recentRepos.filter { $0.lowercased() != repo.fullName.lowercased() }
        list.insert(repo.fullName, at: 0)
        recentRepos = Array(list.prefix(8))
        defaults.set(recentRepos, forKey: "inkforge.recentRepos")
    }

    func closeRepository() {
        selectedRepo = nil
        tree = []
        commits = []
        commitDetail = nil
        currentDirectory = ""
        codeResults = []
    }

    // MARK: - 分支与目录

    func switchBranch(_ name: String) async {
        guard let repo = selectedRepo, name != currentBranch else { return }
        let dirty = tabs.filter { $0.repo == repo.ref && $0.isDirty }
        if !dirty.isEmpty {
            errorText = "有 \(dirty.count) 个文件还没提交，先提交或放弃改动再切分支。"
            return
        }
        currentBranch = name
        busy = "切换到 \(name)…"
        defer { busy = nil }
        do {
            tree = try await client.tree(repo.ref, ref: name)
            commits = try await client.commits(repo.ref, branch: name, perPage: 20)
            currentDirectory = ""
            tabs.removeAll { $0.repo == repo.ref }
            activeTabID = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    func createBranch(named name: String) async -> Bool {
        guard let repo = selectedRepo else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        busy = "正在新建分支 \(trimmed)…"
        defer { busy = nil }
        do {
            try await client.createBranch(repo.ref, from: currentBranch, name: trimmed)
            branches = try await client.branches(repo.ref)
            currentBranch = trimmed
            tree = try await client.tree(repo.ref, ref: trimmed)
            app?.showToast("已新建并切到分支 \(trimmed)")
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    var childDirectories: [GHTreeEntry] {
        if !treeFilter.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        let prefix = currentDirectory.isEmpty ? "" : currentDirectory + "/"
        var result: [GHTreeEntry] = []
        for entry in tree where entry.isTree {
            guard entry.path.hasPrefix(prefix) else { continue }
            let remainder = String(entry.path.dropFirst(prefix.count))
            guard !remainder.isEmpty, !remainder.contains("/") else { continue }
            result.append(entry)
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// 当前目录下的子文件夹名（远程与本地草稿通用：从文件路径推导，避免空目录问题）。
    var folderNames: [String] {
        if !treeFilter.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        let prefix = currentDirectory.isEmpty ? "" : currentDirectory + "/"
        var names = Set<String>()
        for entry in tree where entry.isBlob && entry.path.hasPrefix(prefix) {
            let rest = entry.path.dropFirst(prefix.count)
            if let slash = rest.firstIndex(of: "/") {
                names.insert(String(rest[..<slash]))
            }
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func fileCount(inFolder folder: String) -> Int {
        let path = PathTools.join(currentDirectory, folder)
        return tree.filter { $0.isBlob && $0.path.hasPrefix(path + "/") }.count
    }

    var currentFiles: [GHTreeEntry] {
        let prefix = currentDirectory.isEmpty ? "" : currentDirectory + "/"
        let query = treeFilter.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            return tree.filter { entry in
                entry.isBlob && entry.path.lowercased().contains(query)
            }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            .prefix(300)
            .map { $0 }
        }
        return tree.filter { entry in
            guard entry.isBlob, entry.path.hasPrefix(prefix) else { return false }
            let remainder = String(entry.path.dropFirst(prefix.count))
            return !remainder.isEmpty && !remainder.contains("/")
        }
        .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    func enter(directory path: String) {
        currentDirectory = path
        treeFilter = ""
    }

    func goUp() {
        currentDirectory = PathTools.parent(of: currentDirectory)
        treeFilter = ""
    }

    func pathBreadcrumb() -> [String] {
        guard !currentDirectory.isEmpty else { return [] }
        return currentDirectory.split(separator: "/").map(String.init)
    }

    // MARK: - 文件编辑

    func openFile(path: String) async {
        guard let repo = selectedRepo else { return }
        let tabID = "remote:\(repo.fullName):\(path)"
        if let existing = tabs.first(where: { $0.id == tabID }) {
            activeTabID = existing.id
            return
        }
        loadingPaths.insert(tabID)
        errorText = nil
        defer { loadingPaths.remove(tabID) }
        do {
            let result = try await client.fileContent(repo.ref, path: path, ref: currentBranch)
            let tab = EditorTab(id: tabID, path: path, original: result.text, text: result.text,
                                sha: result.sha, repo: repo.ref, isLocalDraft: false)
            tabs.append(tab)
            activeTabID = tab.id
        } catch {
            errorText = error.localizedDescription
        }
    }

    func openDraft(_ draft: DraftProject) async {
        mode = .draft
        activeDraft = draft
        selectedRepo = nil
        tree = []
        currentDirectory = ""
        treeFilter = ""
        draftFiles = LocalStore.readFiles(in: draft.url)
        tree = draftFiles.map { file in
            GHTreeEntry(path: file.path, mode: "100644", type: "blob", sha: "", size: file.content.utf8.count)
        }
        drafts = LocalStore.listDrafts()
    }

    func openDraftFile(path: String) {
        guard let draft = activeDraft else { return }
        let tabID = "draft:\(draft.id):\(path)"
        if let existing = tabs.first(where: { $0.id == tabID }) {
            activeTabID = existing.id
            return
        }
        guard let file = draftFiles.first(where: { $0.path == path }) else { return }
        let tab = EditorTab(id: tabID, path: path, original: file.content, text: file.content,
                            sha: nil, repo: nil, isLocalDraft: true)
        tabs.append(tab)
        activeTabID = tab.id
    }

    func closeDraft() {
        mode = .remote
        activeDraft = nil
        draftFiles = []
        tree = []
        currentDirectory = ""
    }

    func createDraft(named name: String, files: [TemplateFile]) {
        do {
            let url = try LocalStore.createDraft(name: name, files: files)
            drafts = LocalStore.listDrafts()
            if let draft = drafts.first(where: { $0.url == url }) {
                Task { await openDraft(draft) }
            }
            app?.showToast("已创建草稿「\(name)」")
        } catch {
            errorText = "创建草稿失败：\(error.localizedDescription)"
        }
    }

    func deleteDraft(_ draft: DraftProject) {
        do {
            try LocalStore.deleteDraft(draft)
            drafts = LocalStore.listDrafts()
            tabs.removeAll { $0.id.hasPrefix("draft:\(draft.id):") }
            if activeDraft?.id == draft.id { closeDraft() }
            app?.showToast("已删除草稿")
        } catch {
            errorText = error.localizedDescription
        }
    }

    func importDraft(from urls: [URL]) {
        for url in urls {
            do {
                let data = try Data(contentsOf: url)
                let files = try LocalStore.importArchive(data: data, name: url.lastPathComponent)
                let name = (url.lastPathComponent as NSString).deletingPathExtension
                let folder = try LocalStore.createDraft(name: name.isEmpty ? "导入的工程" : name, files: files)
                drafts = LocalStore.listDrafts()
                if let draft = drafts.first(where: { $0.url == folder }) {
                    Task { await openDraft(draft) }
                }
                app?.showToast("已导入 \(url.lastPathComponent)（\(files.count) 个文件）")
            } catch {
                errorText = "导入失败：\(error.localizedDescription)"
            }
        }
    }

    var activeTab: EditorTab? {
        tabs.first { $0.id == activeTabID }
    }

    func binding(for tabID: String) -> Binding<String> {
        Binding(
            get: { self.tabs.first(where: { $0.id == tabID })?.text ?? "" },
            set: { newValue in
                guard let index = self.tabs.firstIndex(where: { $0.id == tabID }) else { return }
                self.tabs[index].text = newValue
            }
        )
    }

    func updateActiveText(_ text: String) {
        guard let id = activeTabID, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].text = text
    }

    func closeTab(_ id: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[index]
        if tab.isLocalDraft {
            saveLocalTab(tab)
        }
        tabs.remove(at: index)
        if activeTabID == id {
            activeTabID = tabs.last?.id
        }
    }

    func discardChanges(_ id: String) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[index].text = tabs[index].original
    }

    func saveLocalTab(_ tab: EditorTab) {
        guard tab.isLocalDraft, let draft = activeDraft else { return }
        let target = draft.url.appendingPathComponent(tab.path)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try tab.text.write(to: target, atomically: true, encoding: .utf8)
            if let index = tabs.firstIndex(where: { $0.id == tab.id }) {
                tabs[index].original = tab.text
            }
            LocalStore.touch(draft.url)
            if let index = drafts.firstIndex(where: { $0.id == draft.id }) {
                drafts[index] = DraftProject(id: draft.id, name: draft.name, url: draft.url,
                                             updatedAt: Date(), fileCount: drafts[index].fileCount)
            }
            draftFiles = draftFiles.map { $0.path == tab.path ? TemplateFile(path: $0.path, content: tab.text) : $0 }
            app?.showToast("已保存到本地草稿")
        } catch {
            errorText = "保存失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 提交

    var dirtyTabs: [EditorTab] {
        tabs.filter { $0.isDirty }
    }

    func commitAll(message: String) async -> Bool {
        let dirty = dirtyTabs
        guard !dirty.isEmpty else {
            app?.showToast("没有需要提交的改动")
            return false
        }
        if dirty.allSatisfy({ $0.isLocalDraft }) {
            for tab in dirty { saveLocalTab(tab) }
            return true
        }
        guard let repo = selectedRepo else {
            errorText = "请先选择仓库"
            return false
        }
        let remoteDirty = dirty.filter { !$0.isLocalDraft && $0.repo == repo.ref }
        guard !remoteDirty.isEmpty else {
            app?.showToast("当前改动都在本地草稿中")
            return false
        }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalMessage = text.isEmpty ? defaultCommitMessage(for: remoteDirty) : text

        busy = "正在提交 \(remoteDirty.count) 个文件…"
        commitProgress = CommitProgressInfo(done: 0, total: remoteDirty.count, step: "准备")
        defer {
            busy = nil
            commitProgress = nil
        }
        let changes = remoteDirty.map { FileChange(path: $0.path, content: $0.text, isDelete: false) }
        do {
            let sha = try await client.commitBatch(repo.ref, branch: currentBranch, message: finalMessage,
                                                   changes: changes) { [weak self] done, total, step in
                Task { @MainActor in
                    self?.commitProgress = CommitProgressInfo(done: done, total: total, step: step)
                }
            }
            applyCommittedTexts(remoteDirty)
            lastCommitURL = "https://github.com/\(repo.fullName)/commit/\(sha)"
            app?.showToast("已提交：\(String(sha.prefix(7)))")
            tree = (try? await client.tree(repo.ref, ref: currentBranch)) ?? tree
            commits = (try? await client.commits(repo.ref, branch: currentBranch, perPage: 20)) ?? commits
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func applyCommittedTexts(_ committed: [EditorTab]) {
        for tab in committed {
            if let index = tabs.firstIndex(where: { $0.id == tab.id }) {
                tabs[index].original = tab.text
            }
        }
    }

    func defaultCommitMessage(for tabs: [EditorTab]) -> String {
        if tabs.count == 1, let tab = tabs.first {
            return "更新 \(tab.path)"
        }
        let names = tabs.prefix(3).map { PathTools.fileName(of: $0.path) }.joined(separator: "、")
        return "更新 \(tabs.count) 个文件：\(names)\(tabs.count > 3 ? " 等" : "")"
    }

    func deleteRemoteFile(path: String) async -> Bool {
        guard let repo = selectedRepo else { return false }
        busy = "正在删除 \(path)…"
        defer { busy = nil }
        do {
            let content = try await client.fileContent(repo.ref, path: path, ref: currentBranch)
            guard let sha = content.sha else { throw GitHubError.notFound("拿不到文件 sha") }
            try await client.deleteFile(repo.ref, path: path, message: "删除 \(path)", branch: currentBranch, sha: sha)
            tree = (try? await client.tree(repo.ref, ref: currentBranch)) ?? tree
            tabs.removeAll { $0.path == path && $0.repo == repo.ref }
            app?.showToast("已删除 \(PathTools.fileName(of: path))")
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    func renameRemoteFile(from: String, to: String) async -> Bool {
        guard let repo = selectedRepo else { return false }
        let newPath = PathTools.normalize(to)
        guard !newPath.isEmpty, newPath != from else { return false }
        busy = "正在重命名…"
        defer { busy = nil }
        do {
            let content = try await client.fileContent(repo.ref, path: from, ref: currentBranch)
            let changes = [
                FileChange(path: from, content: nil, isDelete: true),
                FileChange(path: newPath, content: content.text, isDelete: false)
            ]
            _ = try await client.commitBatch(repo.ref, branch: currentBranch,
                                             message: "重命名 \(from) → \(newPath)", changes: changes)
            tree = (try? await client.tree(repo.ref, ref: currentBranch)) ?? tree
            app?.showToast("已重命名为 \(PathTools.fileName(of: newPath))")
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    // MARK: - 历史

    func loadCommits() async {
        guard let repo = selectedRepo else { return }
        do {
            commits = try await client.commits(repo.ref, branch: currentBranch, perPage: 30)
        } catch {
            errorText = error.localizedDescription
        }
    }

    func loadCommitDetail(_ sha: String) async {
        guard let repo = selectedRepo else { return }
        do {
            commitDetail = try await client.commitDetail(repo.ref, sha: sha)
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - 搜索

    func searchCode() async {
        guard let repo = selectedRepo else { return }
        let query = codeSearchQuery.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { codeResults = []; return }
        busy = "正在搜索代码…"
        defer { busy = nil }
        do {
            let result = try await client.searchCode(query: query, repo: repo.ref)
            codeResults = result.items
            if result.items.isEmpty {
                app?.showToast("没有匹配的代码")
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    func openSearchResult(_ item: GHCodeSearchItem) async {
        if let repoFull = item.repository?.fullName, let current = selectedRepo,
           current.fullName.lowercased() != repoFull.lowercased() {
            if let target = repos.first(where: { $0.fullName.lowercased() == repoFull.lowercased() }) {
                await open(repo: target)
            }
        }
        await openFile(path: item.path)
    }

    // MARK: - 新建工程 / 注入打包流

    func createRepository(name: String, description: String, isPrivate: Bool,
                          displayName: String, bundleID: String) async -> GHRepo? {
        busy = "正在新建仓库 \(name)…"
        errorText = nil
        do {
            let repo = try await client.createRepository(name: name, description: description,
                                                         isPrivate: isPrivate, autoInit: false)
            let files = ProjectTemplate.files(appName: name, displayName: displayName, bundleID: bundleID)
            try await pushFilesSequentially(repo.ref, branch: repo.defaultBranch, files: files, message: "初始化 InkForge 工程模板")
            repos.insert(repo, at: 0)
            busy = nil
            app?.showToast("仓库 \(repo.fullName) 已创建并推送模板")
            await open(repo: repo)
            return repo
        } catch {
            busy = nil
            errorText = error.localizedDescription
            return nil
        }
    }

    func pushTemplate(to repo: GHRepo, displayName: String, bundleID: String) async -> Bool {
        busy = "正在推送工程模板…"
        defer { busy = nil }
        do {
            let files = ProjectTemplate.files(appName: repo.name, displayName: displayName, bundleID: bundleID)
            try await pushFilesSequentially(repo.ref, branch: repo.defaultBranch, files: files, message: "推送 InkForge 工程模板")
            if selectedRepo?.fullName == repo.fullName {
                tree = (try? await client.tree(repo.ref, ref: currentBranch)) ?? tree
            }
            app?.showToast("模板已推送到 \(repo.fullName)")
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    func injectWorkflow(_ template: WorkflowTemplate, into repo: GHRepo) async -> Bool {
        busy = "正在写入打包流水线…"
        defer { busy = nil }
        do {
            let content = template.content(appName: repo.name)
            try await pushFilesSequentially(repo.ref, branch: repo.defaultBranch,
                                            files: [TemplateFile(path: template.fileName, content: content)],
                                            message: "添加 \(template.title) 无签名打包流水线")
            app?.showToast("已注入 \(template.title) 打包流")
            return true
        } catch let error as GitHubError {
            if case .forbidden(let detail) = error {
                errorText = "写入 workflow 失败：\(detail)\n可以复制模板内容，在 GitHub 网页手动新建 \(template.fileName)。"
            } else {
                errorText = error.localizedDescription
            }
            return false
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    /// 空仓库没有 ref，逐文件走 Contents API 建立第一个提交。
    private func pushFilesSequentially(_ repo: RepoRef, branch: String, files: [TemplateFile], message: String) async throws {
        var isFirst = true
        for (index, file) in files.enumerated() {
            commitProgress = CommitProgressInfo(done: index, total: files.count, step: "推送 \(file.path)")
            let commitMessage = isFirst ? message : "\(message)：\(file.path)"
            _ = try await client.commitFile(repo, path: file.path, content: file.content,
                                            message: commitMessage, branch: branch, previousSHA: nil)
            isFirst = false
        }
        commitProgress = nil
    }

    func errorTitle(for error: Error) -> String { error.localizedDescription }
}
