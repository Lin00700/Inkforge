import Foundation
import SwiftUI

@MainActor
final class BuildStore: ObservableObject {

    weak var app: AppModel?

    @Published var workflows: [GHWorkflow] = []
    @Published var runs: [GHWorkflowRun] = []
    @Published var selectedRunID: Int?
    @Published var jobs: [GHJob] = []
    @Published var logText = ""
    @Published var digest: LogDigest?
    @Published var artifacts: [GHArtifact] = []
    @Published var releases: [GHRelease] = []
    @Published var localIPAs: [LocalIPA] = []
    @Published var inspection: [String: IPAInfo] = [:]
    @Published var inspectingName: String?

    @Published var loading = false
    @Published var loadingLogs = false
    @Published var busyText: String?
    @Published var errorText: String?
    @Published var downloadProgress: [String: Double] = [:]
    @Published var downloadNote: [String: String] = [:]
    @Published var autoRefresh = true
    @Published var lastUpdated: Date?

    private var pollTask: Task<Void, Never>?
    private var lastRepo: RepoRef?

    init() {
        localIPAs = LocalStore.listIPAs()
    }

    private var client: GitHubClient {
        app?.client ?? GitHubClient(token: "")
    }

    var selectedRun: GHWorkflowRun? {
        runs.first { $0.id == selectedRunID }
    }

    var activeRuns: [GHWorkflowRun] {
        runs.filter { $0.isRunning }
    }

    // MARK: - 轮询

    func start(repo: RepoRef) {
        lastRepo = repo
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self = self else { return }
            await self.refresh(repo: repo, full: true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if Task.isCancelled { break }
                guard self.autoRefresh else { continue }
                if self.runs.contains(where: { $0.isRunning }) || self.selectedRunID == nil {
                    await self.refresh(repo: repo, full: false)
                } else {
                    await self.refreshRunsOnly(repo: repo)
                }
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh(repo: RepoRef, full: Bool = true) async {
        if loading { return }
        loading = true
        errorText = nil
        defer {
            loading = false
            lastUpdated = Date()
        }
        do {
            if full || workflows.isEmpty {
                workflows = try await client.workflows(repo)
            }
            let latest = try await client.runs(repo, workflowID: nil, perPage: 20)
            runs = latest
            if selectedRunID == nil, let first = latest.first {
                selectedRunID = first.id
            }
            if full {
                releases = (try? await client.releases(repo)) ?? releases
            }
            if let id = selectedRunID, let run = latest.first(where: { $0.id == id }) {
                await loadRunDetail(repo: repo, run: run, quiet: true)
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    func refreshRunsOnly(repo: RepoRef) async {
        guard let latest = try? await client.runs(repo, workflowID: nil, perPage: 20) else { return }
        runs = latest
        if let id = selectedRunID, let run = latest.first(where: { $0.id == id }) {
            await loadRunDetail(repo: repo, run: run, quiet: true)
        }
    }

    // MARK: - Run 详情

    func select(repo: RepoRef, run: GHWorkflowRun) async {
        selectedRunID = run.id
        logText = ""
        digest = nil
        await loadRunDetail(repo: repo, run: run, quiet: false)
    }

    func loadRunDetail(repo: RepoRef, run: GHWorkflowRun, quiet: Bool) async {
        do {
            async let jobsTask = client.jobs(repo, runID: run.id)
            async let artifactsTask = client.artifacts(repo, runID: run.id)
            jobs = try await jobsTask
            artifacts = try await artifactsTask
        } catch {
            if !quiet { errorText = error.localizedDescription }
        }
    }

    func loadLogs(repo: RepoRef, run: GHWorkflowRun) async {
        loadingLogs = true
        errorText = nil
        defer { loadingLogs = false }
        do {
            let text = try await client.logsForRun(repo, runID: run.id)
            logText = text
            digest = ActionsLogParser.digest(from: text)
            if text.isEmpty {
                errorText = "这个 Run 还没有可读日志（可能仍在排队）。"
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - 触发 / 重跑 / 取消

    func trigger(_ workflow: GHWorkflow, repo: RepoRef, branch: String) async {
        busyText = "正在触发 \(workflow.name)…"
        errorText = nil
        defer { busyText = nil }
        do {
            try await client.dispatch(repo, workflowID: workflow.id, ref: branch)
            app?.showToast("已触发 \(workflow.name)，稍等片刻会出现在列表里")
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await refresh(repo: repo, full: false)
        } catch {
            errorText = error.localizedDescription
        }
    }

    func rerun(repo: RepoRef, run: GHWorkflowRun, failedOnly: Bool = false) async {
        busyText = "正在重新运行…"
        defer { busyText = nil }
        do {
            try await client.rerun(repo, runID: run.id, failedOnly: failedOnly)
            app?.showToast("已请求重新运行")
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await refresh(repo: repo, full: false)
        } catch {
            errorText = error.localizedDescription
        }
    }

    func cancel(repo: RepoRef, run: GHWorkflowRun) async {
        busyText = "正在取消…"
        defer { busyText = nil }
        do {
            try await client.cancel(repo, runID: run.id)
            app?.showToast("已发送取消请求")
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await refresh(repo: repo, full: false)
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - 下载 IPA

    func downloadArtifact(_ artifact: GHArtifact, repo: RepoRef) async {
        guard !(artifact.expired ?? false) else {
            errorText = "这个 Artifact 已过期（默认保留 90 天）。"
            return
        }
        let key = "artifact-\(artifact.id)"
        downloadProgress[key] = 0
        downloadNote[key] = "准备下载…"
        errorText = nil
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("\(artifact.id).zip")
        do {
            _ = try await client.downloadArtifact(repo, artifactID: artifact.id, to: temp) { done, bytes in
                Task { @MainActor [weak self] in
                    self?.downloadProgress[key] = done
                    self?.downloadNote[key] = ByteFormatter.text(bytes)
                }
            }
            downloadNote[key] = "解包中…"
            let data = try Data(contentsOf: temp)
            let ipaURL = try IPAInspector.extractIPA(from: data, workDirectory: LocalStore.ipaFolder)
            try? FileManager.default.removeItem(at: temp)
            if let ipaURL = ipaURL {
                downloadProgress[key] = 1
                downloadNote[key] = "已保存"
                localIPAs = LocalStore.listIPAs()
                if let ipa = localIPAs.first(where: { $0.url.lastPathComponent == ipaURL.lastPathComponent }) {
                    inspect(ipa)
                }
                app?.showToast("已下载 \(ipaURL.lastPathComponent)")
            } else {
                // 不是套娃 ipa，就把 zip 存下来提示
                let target = LocalStore.ipaFolder.appendingPathComponent(artifact.name + ".zip")
                try? FileManager.default.removeItem(at: target)
                try? FileManager.default.copyItem(at: temp, to: target)
                downloadProgress[key] = 1
                downloadNote[key] = "已保存 zip"
                errorText = "这个 Artifact 里没有 .ipa，已保存为 \(target.lastPathComponent)。"
            }
        } catch {
            downloadProgress[key] = nil
            downloadNote[key] = nil
            errorText = error.localizedDescription
        }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        downloadProgress[key] = nil
    }

    func downloadAsset(_ asset: GHAsset, repo: RepoRef) async {
        guard let urlString = asset.browserDownloadURL, let url = URL(string: urlString) else {
            errorText = "没有下载地址"
            return
        }
        let key = "asset-\(asset.id)"
        downloadProgress[key] = 0
        let name = asset.name.lowercased().hasSuffix(".ipa") ? asset.name : asset.name + ".ipa"
        let target = LocalStore.ipaFolder.appendingPathComponent(name)
        do {
            _ = try await client.download(url: url, to: target) { done, bytes in
                Task { @MainActor [weak self] in
                    self?.downloadProgress[key] = done
                    self?.downloadNote[key] = ByteFormatter.text(bytes)
                }
            }
            localIPAs = LocalStore.listIPAs()
            if let ipa = localIPAs.first(where: { $0.url.lastPathComponent == target.lastPathComponent }) {
                inspect(ipa)
            }
            app?.showToast("已下载 \(name)")
        } catch {
            errorText = error.localizedDescription
        }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        downloadProgress[key] = nil
    }

    // MARK: - 本地验包

    func inspect(_ ipa: LocalIPA) {
        inspectingName = ipa.name
        if inspection[ipa.name] != nil { return }
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let info = try IPAInspector.inspect(url: ipa.url)
                await MainActor.run {
                    self.inspection[ipa.name] = info
                    self.inspectingName = nil
                }
            } catch {
                await MainActor.run {
                    self.inspectingName = nil
                    self.errorText = "验包失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func inspectFile(url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let info = try IPAInspector.inspect(data: data, fileName: url.lastPathComponent)
            inspection[url.lastPathComponent] = info
            // 复制进本地 IPA 库，方便之后再次分享
            let target = LocalStore.ipaFolder.appendingPathComponent(url.lastPathComponent)
            if !FileManager.default.fileExists(atPath: target.path) {
                try? data.write(to: target, options: .atomic)
            }
            localIPAs = LocalStore.listIPAs()
            app?.showToast("已验包：\(info.bundleIdentifier ?? "未知 Bundle ID")")
        } catch {
            errorText = "验包失败：\(error.localizedDescription)"
        }
    }

    func delete(_ ipa: LocalIPA) {
        do {
            try LocalStore.deleteIPA(ipa)
            inspection[ipa.name] = nil
            localIPAs = LocalStore.listIPAs()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func clearAllIPAs() {
        try? LocalStore.clearIPAs()
        inspection.removeAll()
        localIPAs = LocalStore.listIPAs()
        app?.showToast("已清空本地 IPA")
    }

    func reloadLocalIPAs() {
        localIPAs = LocalStore.listIPAs()
    }
}
