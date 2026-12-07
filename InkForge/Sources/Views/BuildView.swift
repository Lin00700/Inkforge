import SwiftUI

struct BuildView: View {
    @ObservedObject var build: BuildStore
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel

    enum Section: String, CaseIterable, Identifiable {
        case runs
        case products
        case local

        var id: String { rawValue }
        var title: String {
            switch self {
            case .runs: return "编译"
            case .products: return "产物"
            case .local: return "本地 IPA"
            }
        }
    }

    @State private var section: Section = .runs
    @State private var selectedWorkflowID: Int?
    @State private var showAIFix = false
    @State private var sharePayload: SharePayload?
    @State private var showImporter = false
    @State private var pendingDelete: LocalIPA?

    private var repo: GHRepo? { workspace.selectedRepo }

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                VStack(spacing: 0) {
                    topBar
                    Picker("分区", selection: $section) {
                        ForEach(Section.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if let repo = repo {
                                switch section {
                                case .runs: runsSection(repo)
                                case .products: productsSection(repo)
                                case .local: localSection
                                }
                            } else {
                                chooseRepoCard
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 30)
                    }
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showAIFix) {
                AIView(chat: app.chat, workspace: workspace)
                    .environmentObject(app)
            }
            .sheet(item: $sharePayload) { payload in
                ShareSheet(items: payload.items)
            }
            .sheet(isPresented: $showImporter) {
                DocumentPicker(allowsMultiple: false, asCopy: true, contentTypes: [.item]) { urls in
                    if let url = urls.first {
                        build.inspectFile(url: url)
                    }
                }
            }
            .alert(item: $pendingDelete) { ipa in
                Alert(title: Text("删除 \(ipa.name)？"),
                      message: Text("只删除本地文件，不影响 GitHub 上的 Release。"),
                      primaryButton: .destructive(Text("删除")) { build.delete(ipa) },
                      secondaryButton: .cancel(Text("取消")))
            }
            .onAppear {
                if let repo = repo {
                    build.start(repo: repo.ref)
                } else if let first = workspace.recentRepoObjects.first {
                    Task {
                        await workspace.open(repo: first)
                        build.start(repo: first.ref)
                    }
                } else {
                    Task {
                        await workspace.loadRepositories()
                        if let first = workspace.recentRepoObjects.first ?? workspace.repos.first {
                            await workspace.open(repo: first)
                            build.start(repo: first.ref)
                        }
                    }
                }
            }
            .onDisappear {
                build.stop()
            }
        }
    }

    // MARK: - 顶部

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Ink.seal.opacity(0.1)).frame(width: 36, height: 36)
                    Image(systemName: "hammer")
                        .font(.system(size: 15))
                        .foregroundColor(Ink.seal)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("云端编译")
                        .font(Ink.serif(17, .semibold))
                        .foregroundColor(Ink.ink)
                    if let repo = repo {
                        Text("\(repo.fullName) · \(workspace.currentBranch)")
                            .font(Ink.mono(10))
                            .foregroundColor(Ink.inkFaint)
                            .lineLimit(1)
                    } else {
                        Text("选一个仓库开始")
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
                Spacer()
                Menu {
                    ForEach(workspace.repos.prefix(60)) { item in
                        Button(item.fullName) {
                            Task {
                                await workspace.open(repo: item)
                                build.start(repo: item.ref)
                            }
                        }
                    }
                    if workspace.repos.isEmpty {
                        Button("先去代码页拉取仓库") {}
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundColor(Ink.inkSoft)
                }
            }
            HStack(spacing: 8) {
                Toggle(isOn: $build.autoRefresh) {
                    Text("自动刷新")
                        .font(Ink.sans(11))
                        .foregroundColor(Ink.inkSoft)
                }
                .toggleStyle(.switch)
                .tint(Ink.seal)
                .scaleEffect(0.8, anchor: .leading)
                if build.loading {
                    ProgressView().scaleEffect(0.6)
                }
                if let updated = build.lastUpdated {
                    Text("更新于 \(DateText.clock(updated))")
                        .font(Ink.sans(9))
                        .foregroundColor(Ink.inkFaint)
                }
                Spacer()
                Button {
                    if let repo = repo {
                        Task { await build.refresh(repo: repo.ref, full: true) }
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13))
                        .foregroundColor(Ink.inkSoft)
                }
                if let repo = repo, let url = URL(string: "https://github.com/\(repo.fullName)/actions") {
                    Link(destination: url) {
                        Image(systemName: "safari")
                            .font(.system(size: 13))
                            .foregroundColor(Ink.inkSoft)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var chooseRepoCard: some View {
        InkCard(padding: 16, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("还没有选中仓库")
                    .font(Ink.sans(14, .semibold))
                    .foregroundColor(Ink.ink)
                Text("先去「代码」里打开一个仓库，或在上面菜单里选一个。")
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkSoft)
                if let recent = workspace.recentRepoObjects.first {
                    Button("打开 \(recent.fullName)") {
                        Task {
                            await workspace.open(repo: recent)
                            build.start(repo: recent.ref)
                        }
                    }
                    .buttonStyle(SealButtonStyle(compact: true))
                }
            }
        }
    }

    // MARK: - 编译分区

    private func runsSection(_ repo: GHRepo) -> some View {
        Group {
            triggerCard(repo)
            if let error = build.errorText {
                Text(error)
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.seal)
            }
            if let progress = workspace.commitProgress {
                BusyBanner(text: progress.step, progress: progress.fraction)
            }
            runList(repo)
            if let run = build.selectedRun {
                jobsCard(repo, run)
                logCard(repo, run)
            }
        }
    }

    private func triggerCard(_ repo: GHRepo) -> some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("出包流水线")
                        .font(Ink.sans(12, .medium))
                        .foregroundColor(Ink.inkFaint)
                    Spacer()
                    Text("\(build.workflows.count) 条")
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.inkFaint)
                }
                Menu {
                    ForEach(build.workflows) { workflow in
                        Button(workflow.name) { selectedWorkflowID = workflow.id }
                    }
                    if build.workflows.isEmpty {
                        Button("没有找到 workflow") {}
                    }
                } label: {
                    HStack {
                        Image(systemName: "gearshape.2")
                            .foregroundColor(Ink.seal)
                        Text(selectedWorkflowName)
                            .font(Ink.sans(13))
                            .foregroundColor(Ink.ink)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9))
                            .foregroundColor(Ink.inkFaint)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Ink.fog.opacity(0.45)))
                }
                HStack(spacing: 10) {
                    Button {
                        guard let workflow = build.workflows.first(where: { $0.id == selectedWorkflowID }) ?? build.workflows.first else {
                            app.showToast("仓库里还没有 workflow，先去「代码」菜单注入打包流", isError: true)
                            return
                        }
                        Task { await build.trigger(workflow, repo: repo.ref, branch: workspace.currentBranch) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10))
                            Text("触发编译")
                        }
                    }
                    .buttonStyle(SealButtonStyle(compact: true))

                    Button {
                        Task { await build.refresh(repo: repo.ref, full: true) }
                    } label: {
                        Text("刷新状态")
                    }
                    .buttonStyle(InkButtonStyle(compact: true))
                    Spacer()
                    Text("分支 \(workspace.currentBranch)")
                        .font(Ink.mono(10))
                        .foregroundColor(Ink.inkFaint)
                }
                if build.workflows.isEmpty {
                    Text("这个仓库还没有 .github/workflows。到「代码」页右上角菜单点「注入打包流」，选一套模板即可。")
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.gold)
                }
            }
        }
    }

    private var selectedWorkflowName: String {
        if let id = selectedWorkflowID, let workflow = build.workflows.first(where: { $0.id == id }) {
            return workflow.name
        }
        return build.workflows.first?.name ?? "选择 workflow"
    }

    private func runList(_ repo: GHRepo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionHeader(title: "最近运行", subtitle: build.runs.isEmpty ? nil : "点一条看每一步状态")
            if build.runs.isEmpty && !build.loading {
                Text("还没有运行记录。点上面的「触发编译」，或往 main 推一次提交。")
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.inkFaint)
                    .padding(.vertical, 6)
            }
            ForEach(build.runs) { run in
                Button {
                    Task { await build.select(repo: repo.ref, run: run) }
                } label: {
                    runRow(run)
                }
                .buttonStyle(InkPlainButtonStyle())
            }
        }
    }

    private func runRow(_ run: GHWorkflowRun) -> some View {
        let selected = build.selectedRunID == run.id
        return HStack(alignment: .top, spacing: 10) {
            statusIcon(run)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(run.name ?? "Workflow")
                        .font(Ink.sans(13, .medium))
                        .foregroundColor(Ink.ink)
                        .lineLimit(1)
                    Text("#\(run.runNumber ?? 0)")
                        .font(Ink.mono(10))
                        .foregroundColor(Ink.inkFaint)
                    statusPill(run)
                }
                Text(run.displayTitle ?? run.headSHA.map { String($0.prefix(7)) } ?? "—")
                    .font(Ink.sans(10))
                    .foregroundColor(Ink.inkSoft)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if let branch = run.headBranch {
                        Label(branch, systemImage: "arrow.triangle.branch")
                            .font(Ink.sans(9))
                            .foregroundColor(Ink.inkFaint)
                    }
                    if let duration = DateText.duration(from: run.createdAt, to: run.conclusion == nil ? nil : run.updatedAt) {
                        Text(duration)
                            .font(Ink.sans(9))
                            .foregroundColor(Ink.inkFaint)
                    }
                    Text(DateText.relative(run.createdAt))
                        .font(Ink.sans(9))
                        .foregroundColor(Ink.inkFaint)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: selected ? "chevron.down" : "chevron.right")
                .font(.system(size: 9))
                .foregroundColor(Ink.inkFaint)
                .padding(.top, 8)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(selected ? Ink.seal.opacity(0.07) : Ink.card.opacity(0.8))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Ink.seal.opacity(0.4) : Ink.line.opacity(0.6), lineWidth: 0.8))
        )
    }

    private func statusIcon(_ run: GHWorkflowRun) -> some View {
        Group {
            if run.isRunning {
                ProgressView().scaleEffect(0.7).frame(width: 20, height: 20)
            } else if run.isSuccess {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(Ink.jade)
            } else if run.isFailure {
                Image(systemName: "xmark.octagon.fill")
                    .foregroundColor(Ink.seal)
            } else {
                Image(systemName: "minus.circle")
                    .foregroundColor(Ink.inkFaint)
            }
        }
        .font(.system(size: 16))
        .frame(width: 20, height: 20)
        .padding(.top, 1)
    }

    private func statusPill(_ run: GHWorkflowRun) -> some View {
        Group {
            if run.isRunning {
                StatusPill(text: run.status == "queued" ? "排队中" : "编译中", color: Ink.gold)
            } else if run.isSuccess {
                StatusPill(text: "成功", color: Ink.jade)
            } else if run.isFailure {
                StatusPill(text: run.conclusion == "cancelled" ? "已取消" : "失败", color: Ink.seal)
            } else {
                StatusPill(text: run.conclusion ?? "未知", color: Ink.inkFaint)
            }
        }
    }

    private func jobsCard(_ repo: GHRepo, _ run: GHWorkflowRun) -> some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Job 与步骤")
                        .font(Ink.sans(12, .medium))
                        .foregroundColor(Ink.inkFaint)
                    Spacer()
                    if run.isRunning {
                        Button("取消运行") {
                            Task { await build.cancel(repo: repo.ref, run: run) }
                        }
                        .font(Ink.sans(11))
                        .foregroundColor(Ink.seal)
                    } else {
                        Button("重新运行") {
                            Task { await build.rerun(repo: repo.ref, run: run) }
                        }
                        .font(Ink.sans(11))
                        .foregroundColor(Ink.seal)
                    }
                }
                ForEach(build.jobs) { job in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: job.conclusion == "success" ? "checkmark.circle" : (job.conclusion == "failure" ? "xmark.circle" : "clock"))
                                .font(.system(size: 11))
                                .foregroundColor(job.conclusion == "success" ? Ink.jade : (job.conclusion == "failure" ? Ink.seal : Ink.gold))
                            Text(job.name)
                                .font(Ink.sans(12, .medium))
                                .foregroundColor(Ink.ink)
                            Spacer()
                            if let duration = DateText.duration(from: job.startedAt, to: job.completedAt) {
                                Text(duration)
                                    .font(Ink.mono(9))
                                    .foregroundColor(Ink.inkFaint)
                            }
                        }
                        ForEach(job.steps ?? []) { step in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(stepColor(step))
                                    .frame(width: 5, height: 5)
                                Text(step.name)
                                    .font(Ink.sans(10))
                                    .foregroundColor(step.conclusion == "skipped" ? Ink.inkFaint : Ink.inkSoft)
                                    .lineLimit(1)
                                Spacer()
                                if step.status == "in_progress" {
                                    Text("进行中")
                                        .font(Ink.sans(8))
                                        .foregroundColor(Ink.gold)
                                }
                            }
                            .padding(.leading, 14)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Ink.fog.opacity(0.3)))
                }
                if build.jobs.isEmpty {
                    Text("正在读取 Job…")
                        .font(Ink.sans(11))
                        .foregroundColor(Ink.inkFaint)
                }
            }
        }
    }

    private func issueLocation(file: String, line: Int?) -> String {
        if let line = line {
            return file + ":" + String(line)
        }
        return file
    }

    private func stepColor(_ step: GHStep) -> Color {
        switch step.conclusion {
        case "success": return Ink.jade
        case "failure": return Ink.seal
        case "skipped": return Ink.line
        default: return step.status == "in_progress" ? Ink.gold : Ink.line
        }
    }

    private func logCard(_ repo: GHRepo, _ run: GHWorkflowRun) -> some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("日志")
                        .font(Ink.sans(12, .medium))
                        .foregroundColor(Ink.inkFaint)
                    Spacer()
                    if build.loadingLogs {
                        ProgressView().scaleEffect(0.6)
                    }
                    Button(build.logText.isEmpty ? "读取日志" : "重新读取") {
                        Task { await build.loadLogs(repo: repo.ref, run: run) }
                    }
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.seal)
                }

                if let digest = build.digest, !digest.issues.isEmpty {
                    HStack(spacing: 6) {
                        StatusPill(text: "\(digest.issues.count) 条报错", color: Ink.seal, filled: true)
                        if digest.buildFailed {
                            StatusPill(text: "BUILD FAILED", color: Ink.seal)
                        }
                        Spacer()
                    }
                    ForEach(digest.issues.prefix(8)) { issue in
                        VStack(alignment: .leading, spacing: 2) {
                            if let file = issue.file {
                                Text(issueLocation(file: file, line: issue.line))
                                    .font(Ink.mono(9))
                                    .foregroundColor(Ink.seal)
                            }
                            Text(issue.message)
                                .font(Ink.mono(10))
                                .foregroundColor(Ink.inkSoft)
                                .lineLimit(3)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Ink.seal.opacity(0.06)))
                    }
                    Button {
                        showAIFix = true
                        Task {
                            await app.chat.fixBuildErrors(log: build.logText, repo: repo.ref, workspace: workspace)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10))
                            Text("丢给 AI 修错")
                        }
                    }
                    .buttonStyle(SealButtonStyle(compact: true))
                }

                if !build.logText.isEmpty {
                    ScrollView {
                        Text(build.logText.suffix(6000))
                            .font(Ink.mono(9))
                            .foregroundColor(Ink.inkSoft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 220)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Ink.fog.opacity(0.35)))
                } else if !build.loadingLogs {
                    Text("编译失败时，读日志能直接提取 error / fatal 行，并一键交给 AI 定位文件。")
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.inkFaint)
                }
            }
        }
    }

    // MARK: - 产物分区

    private func productsSection(_ repo: GHRepo) -> some View {
        Group {
            if let run = build.selectedRun {
                InkCard(padding: 14, cornerRadius: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("本次运行的产物")
                                .font(Ink.sans(12, .medium))
                                .foregroundColor(Ink.inkFaint)
                            Spacer()
                            Text("#\(run.runNumber ?? 0)")
                                .font(Ink.mono(10))
                                .foregroundColor(Ink.inkFaint)
                        }
                        if build.artifacts.isEmpty {
                            Text("这个 Run 没有 Artifact。若 workflow 里配了 Release，可以在下面按版本下载。")
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.inkFaint)
                        }
                        ForEach(build.artifacts) { artifact in
                            artifactRow(artifact, repo: repo)
                        }
                    }
                }
            }

            InkSectionHeader(title: "历史 Release", subtitle: "每个版本附带的未签名 IPA 都能直接拉")
            if build.releases.isEmpty {
                Text("还没有 Release。workflow 里的 softprops/action-gh-release 会在成功后自动发布。")
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.inkFaint)
            }
            ForEach(build.releases) { release in
                InkCard(padding: 14, cornerRadius: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "tag")
                                .font(.system(size: 11))
                                .foregroundColor(Ink.seal)
                            Text(release.tagName)
                                .font(Ink.mono(12, .medium))
                                .foregroundColor(Ink.ink)
                            if release.prerelease {
                                StatusPill(text: "预发布", color: Ink.gold)
                            }
                            Spacer()
                            Text(DateText.relative(release.publishedAt ?? release.createdAt))
                                .font(Ink.sans(9))
                                .foregroundColor(Ink.inkFaint)
                        }
                        if let name = release.name, !name.isEmpty {
                            Text(name)
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.inkSoft)
                                .lineLimit(2)
                        }
                        ForEach(release.assets.filter { $0.name.lowercased().hasSuffix(".ipa") }) { asset in
                            HStack(spacing: 8) {
                                Image(systemName: "shippingbox")
                                    .font(.system(size: 12))
                                    .foregroundColor(Ink.jade)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(asset.name)
                                        .font(Ink.mono(10))
                                        .foregroundColor(Ink.ink)
                                        .lineLimit(1)
                                    Text(ByteFormatter.text(asset.size ?? 0))
                                        .font(Ink.sans(9))
                                        .foregroundColor(Ink.inkFaint)
                                }
                                Spacer()
                                if let progress = build.downloadProgress["asset-\(asset.id)"] {
                                    ProgressView(value: progress)
                                        .frame(width: 70)
                                        .tint(Ink.seal)
                                } else {
                                    Button("下载") {
                                        Task { await build.downloadAsset(asset, repo: repo.ref) }
                                    }
                                    .buttonStyle(SealButtonStyle(compact: true))
                                }
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Ink.fog.opacity(0.3)))
                        }
                    }
                }
            }
        }
    }

    private func artifactRow(_ artifact: GHArtifact, repo: GHRepo) -> some View {
        let key = "artifact-\(artifact.id)"
        return HStack(spacing: 8) {
            Image(systemName: "archivebox")
                .font(.system(size: 12))
                .foregroundColor(artifact.expired == true ? Ink.inkFaint : Ink.seal)
            VStack(alignment: .leading, spacing: 1) {
                Text(artifact.name)
                    .font(Ink.mono(10))
                    .foregroundColor(Ink.ink)
                    .lineLimit(1)
                Text("\(ByteFormatter.text(artifact.sizeInBytes ?? 0)) · \(DateText.relative(artifact.createdAt))")
                    .font(Ink.sans(9))
                    .foregroundColor(Ink.inkFaint)
            }
            Spacer()
            if artifact.expired == true {
                Text("已过期")
                    .font(Ink.sans(9))
                    .foregroundColor(Ink.inkFaint)
            } else if let progress = build.downloadProgress[key] {
                HStack(spacing: 4) {
                    ProgressView(value: progress)
                        .frame(width: 60)
                        .tint(Ink.seal)
                    Text(build.downloadNote[key] ?? "")
                        .font(Ink.sans(8))
                        .foregroundColor(Ink.inkFaint)
                }
            } else {
                Button("下载") {
                    Task { await build.downloadArtifact(artifact, repo: repo.ref) }
                }
                .buttonStyle(SealButtonStyle(compact: true))
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Ink.fog.opacity(0.3)))
    }

    // MARK: - 本地 IPA

    private var localSection: some View {
        Group {
            InkCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("本地 IPA 库")
                            .font(Ink.sans(12, .medium))
                            .foregroundColor(Ink.inkFaint)
                        Spacer()
                        Text(ByteFormatter.text(LocalStore.ipaSize()))
                            .font(Ink.mono(9))
                            .foregroundColor(Ink.inkFaint)
                    }
                    Text("下载的包会存到 Documents/IPAs。验过 Bundle ID、版本、最低系统与 arm64 后，再分享给全能签。")
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.inkFaint)
                    HStack(spacing: 10) {
                        Button {
                            showImporter = true
                        } label: {
                            Text("导入 IPA 验包")
                        }
                        .buttonStyle(InkButtonStyle(compact: true))
                        Button {
                            build.reloadLocalIPAs()
                        } label: {
                            Text("刷新")
                        }
                        .buttonStyle(InkButtonStyle(compact: true))
                        Spacer()
                        if !build.localIPAs.isEmpty {
                            Button(role: .destructive) {
                                build.clearAllIPAs()
                            } label: {
                                Text("清空")
                            }
                            .buttonStyle(InkButtonStyle(compact: true))
                        }
                    }
                }
            }

            if build.localIPAs.isEmpty {
                EmptyStateView(symbol: "shippingbox", title: "还没有本地 IPA",
                               message: "在「产物」里下载，或从「文件」导入一个 .ipa 来验包。")
            }

            ForEach(build.localIPAs) { ipa in
                ipaCard(ipa)
            }
        }
    }

    private func ipaCard(_ ipa: LocalIPA) -> some View {
        InkCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "shippingbox.fill")
                        .foregroundColor(Ink.jade)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ipa.name)
                            .font(Ink.mono(11, .medium))
                            .foregroundColor(Ink.ink)
                            .lineLimit(1)
                        Text("\(ipa.sizeText) · \(DateText.full(ipa.createdAt))")
                            .font(Ink.sans(9))
                            .foregroundColor(Ink.inkFaint)
                    }
                    Spacer()
                    Menu {
                        Button {
                            sharePayload = SharePayload(items: [ipa.url])
                        } label: { Label("分享到全能签", systemImage: "square.and.arrow.up") }
                        Button {
                            build.inspect(ipa)
                        } label: { Label("重新验包", systemImage: "checkmark.shield") }
                        Button(role: .destructive) {
                            pendingDelete = ipa
                        } label: { Label("删除", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundColor(Ink.inkSoft)
                    }
                }

                if let info = build.inspection[ipa.name] {
                    inspectionView(info)
                } else if build.inspectingName == ipa.name {
                    HStack(spacing: 6) {
                        ProgressView().scaleEffect(0.6)
                        Text("正在解析包内容…")
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                } else {
                    Button {
                        build.inspect(ipa)
                    } label: {
                        Text("验包")
                    }
                    .buttonStyle(SealButtonStyle(compact: true))
                }
            }
        }
    }

    private func inspectionView(_ info: IPAInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            infoRow("Bundle ID", info.bundleIdentifier ?? "—", mono: true)
            infoRow("版本", info.versionText, mono: true)
            infoRow("最低系统", "iOS \(info.minimumOS ?? "—")", mono: true)
            infoRow("架构", info.architectures.isEmpty ? "未识别" : info.architectures.joined(separator: ", "), mono: true)
            infoRow("大小", "\(ByteFormatter.text(info.fileSize))（解压 \(ByteFormatter.text(info.appSize))）", mono: false)
            if !info.extensions.isEmpty {
                infoRow("扩展", info.extensions.compactMap { $0.bundleIdentifier }.joined(separator: "\n"), mono: true)
            }
            HStack(alignment: .top, spacing: 6) {
                Text("SHA-256")
                    .font(Ink.sans(9))
                    .foregroundColor(Ink.inkFaint)
                    .frame(width: 62, alignment: .leading)
                Text(info.sha256)
                    .font(Ink.mono(8))
                    .foregroundColor(Ink.inkSoft)
                    .textSelection(.enabled)
            }
            if !info.warnings.isEmpty {
                ForEach(info.warnings, id: \.self) { warning in
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 9))
                            .foregroundColor(Ink.gold)
                        Text(warning)
                            .font(Ink.sans(9))
                            .foregroundColor(Ink.gold)
                    }
                }
            }
            HStack(spacing: 8) {
                if info.bundleIdentifier == nil || !info.architectures.contains("arm64") {
                    Text("建议先确认包完整再安装")
                        .font(Ink.sans(9))
                        .foregroundColor(Ink.seal)
                }
                Spacer()
                Button {
                    if let ipa = build.localIPAs.first(where: { $0.name == info.fileName }) {
                        sharePayload = SharePayload(items: [ipa.url])
                    }
                } label: {
                    Text("分享")
                }
                .buttonStyle(SealButtonStyle(compact: true))
            }
        }
        .padding(.top, 4)
    }

    private func infoRow(_ title: String, _ value: String, mono: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(title)
                .font(Ink.sans(9))
                .foregroundColor(Ink.inkFaint)
                .frame(width: 62, alignment: .leading)
            Text(value)
                .font(mono ? Ink.mono(10) : Ink.sans(10))
                .foregroundColor(Ink.ink)
                .textSelection(.enabled)
        }
    }
}

struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}
