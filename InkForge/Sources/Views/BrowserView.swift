import SwiftUI

struct BrowserView: View {
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel

    let repo: GHRepo?
    var draft: DraftProject?

    @State private var editorPath: String?
    @State private var showCommit = false
    @State private var showHistory = false
    @State private var showNewFile = false
    @State private var showCodeSearch = false
    @State private var showWorkflowPicker = false
    @State private var newFileName = ""
    @State private var newFileContent = ""
    @State private var renamingPath: String?
    @State private var renameText = ""
    @State private var pendingDelete: String?

    private var isDraft: Bool { draft != nil }
    private var title: String { repo?.name ?? draft?.name ?? "仓库" }

    var body: some View {
        ZStack {
            PaperBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    headerCard
                    if !isDraft {
                        branchBar
                    }
                    searchBar
                    breadcrumb
                    if workspace.busy != nil && workspace.tree.isEmpty {
                        BusyBanner(text: workspace.busy ?? "")
                    }
                    fileList
                    if let error = workspace.errorText {
                        Text(error)
                            .font(Ink.sans(12))
                            .foregroundColor(Ink.seal)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showNewFile = true } label: { Label("新建文件", systemImage: "doc.badge.plus") }
                    if !isDraft {
                        Button { showWorkflowPicker = true } label: { Label("注入打包流", systemImage: "gearshape.2") }
                        Button { showHistory = true } label: { Label("提交历史", systemImage: "clock.arrow.circlepath") }
                    }
                    Button {
                        Task { await reload() }
                    } label: { Label("刷新", systemImage: "arrow.clockwise") }
                    if let repo = repo, let url = URL(string: "https://github.com/\(repo.fullName)") {
                        Link(destination: url) {
                            Label("在 GitHub 打开", systemImage: "safari")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundColor(Ink.inkSoft)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showCommit = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "arrow.up.circle")
                            .foregroundColor(workspace.dirtyTabs.isEmpty ? Ink.inkFaint : Ink.seal)
                        if !workspace.dirtyTabs.isEmpty {
                            Text("\(workspace.dirtyTabs.count)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(3)
                                .background(Circle().fill(Ink.seal))
                                .offset(x: 7, y: -7)
                        }
                    }
                }
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { editorPath != nil },
            set: { if !$0 { editorPath = nil } }
        )) {
            if let path = editorPath {
                EditorView(workspace: workspace, path: path)
            }
        }
        .sheet(isPresented: $showCommit) {
            CommitSheet(workspace: workspace)
                .environmentObject(app)
        }
        .sheet(isPresented: $showHistory) {
            CommitHistoryView(workspace: workspace)
        }
        .sheet(isPresented: $showCodeSearch) {
            CodeSearchSheet(workspace: workspace, onOpen: { item in
                showCodeSearch = false
                Task {
                    await workspace.openSearchResult(item)
                    editorPath = item.path
                }
            })
            .environmentObject(app)
        }
        .sheet(isPresented: $showWorkflowPicker) {
            WorkflowPickerSheet(workspace: workspace, repo: repo)
                .environmentObject(app)
        }
        .sheet(isPresented: $showNewFile) {
            newFileSheet
        }
        .sheet(item: Binding(
            get: { renamingPath.map { RenameItem(path: $0) } },
            set: { if $0 == nil { renamingPath = nil } }
        )) { item in
            renameSheet(item.path)
        }
        .alert(item: Binding(
            get: { pendingDelete.map { DeleteItem(path: $0) } },
            set: { if $0 == nil { pendingDelete = nil } }
        )) { item in
            Alert(title: Text("删除 \(PathTools.fileName(of: item.path))？"),
                  message: Text("会在仓库里生成一次删除提交。"),
                  primaryButton: .destructive(Text("删除")) {
                      Task {
                          if workspace.mode == .remote {
                              _ = await workspace.deleteRemoteFile(path: item.path)
                          }
                      }
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
        .task {
            if let draft = draft {
                if workspace.activeDraft?.id != draft.id {
                    await workspace.openDraft(draft)
                }
            } else if let repo = repo {
                if workspace.selectedRepo?.fullName != repo.fullName {
                    await workspace.open(repo: repo)
                }
            }
        }
    }

    // MARK: - 顶部

    private var headerCard: some View {
        InkCard(padding: 16, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: isDraft ? "folder" : (repo?.isPrivate == true ? "lock" : "book.closed"))
                        .foregroundColor(Ink.seal)
                    Text(isDraft ? (draft?.name ?? "草稿") : (repo?.fullName ?? ""))
                        .font(Ink.serif(17, .semibold))
                        .foregroundColor(Ink.ink)
                        .lineLimit(1)
                    if let repo = repo, repo.isPrivate {
                        StatusPill(text: "私有", color: Ink.gold)
                    }
                    Spacer()
                    if !isDraft {
                        Text("\(workspace.tree.filter { $0.isBlob }.count) 文件")
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
                if let description = repo?.description, !description.isEmpty {
                    Text(description)
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkSoft)
                        .lineLimit(2)
                }
                if isDraft {
                    Text("本地草稿 · 直接写进 Documents/Drafts")
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.inkFaint)
                } else if let repo = repo {
                    Text("更新于 \(DateText.relative(repo.pushedAt ?? repo.updatedAt)) · \(repo.language ?? "未标注语言")")
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.inkFaint)
                }
            }
        }
    }

    private var branchBar: some View {
        HStack(spacing: 8) {
            Menu {
                if workspace.branches.isEmpty {
                    Button("main") { Task { await workspace.switchBranch("main") } }
                } else {
                    ForEach(workspace.branches) { branch in
                        Button {
                            Task { await workspace.switchBranch(branch.name) }
                        } label: {
                            if branch.name == workspace.currentBranch {
                                Label(branch.name, systemImage: "checkmark")
                            } else {
                                Text(branch.name)
                            }
                        }
                    }
                }
                Divider()
                Button {
                    pendingNewBranch = true
                } label: {
                    Label("新建分支…", systemImage: "plus")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 11))
                    Text(workspace.currentBranch)
                        .font(Ink.mono(12))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8))
                }
                .foregroundColor(Ink.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Ink.fog.opacity(0.6)))
                .overlay(Capsule().stroke(Ink.line.opacity(0.7), lineWidth: 0.7))
            }

            Button {
                showCodeSearch = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 11))
                    Text("全库搜代码")
                        .font(Ink.sans(11))
                }
                .foregroundColor(Ink.inkSoft)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Ink.card.opacity(0.7)))
                .overlay(Capsule().stroke(Ink.line.opacity(0.6), lineWidth: 0.7))
            }

            Spacer()

            if let progress = workspace.commitProgress {
                Text("\(Int(progress.fraction * 100))%")
                    .font(Ink.mono(10))
                    .foregroundColor(Ink.inkFaint)
            }
        }
        .alert("新建分支", isPresented: $pendingNewBranch) {
            TextField("分支名，例如 feature/login", text: $newBranchName)
            Button("创建") {
                Task {
                    if await workspace.createBranch(named: newBranchName) {
                        newBranchName = ""
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会从当前分支 \(workspace.currentBranch) 拉出新分支并切过去。")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundColor(Ink.inkFaint)
            TextField("按文件名过滤（跨目录）", text: $workspace.treeFilter)
                .font(Ink.sans(12))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !workspace.treeFilter.isEmpty {
                Button {
                    workspace.treeFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(Ink.inkFaint)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 11).fill(Ink.card.opacity(0.8)))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Ink.line.opacity(0.7), lineWidth: 0.7))
    }

    private var breadcrumb: some View {
        HStack(spacing: 6) {
            Button {
                workspace.currentDirectory = ""
                workspace.treeFilter = ""
            } label: {
                Text(isDraft ? (draft?.name ?? "根目录") : (repo?.name ?? "根目录"))
                    .font(Ink.sans(11, .medium))
                    .foregroundColor(workspace.currentDirectory.isEmpty ? Ink.inkFaint : Ink.seal)
            }
            let crumbs = workspace.pathBreadcrumb()
            ForEach(crumbs.indices, id: \.self) { index in
                Image(systemName: "chevron.right")
                    .font(.system(size: 7))
                    .foregroundColor(Ink.inkFaint)
                Button {
                    let joined = crumbs.prefix(index + 1).joined(separator: "/")
                    workspace.enter(directory: joined)
                } label: {
                    Text(crumbs[index])
                        .font(Ink.sans(11, .medium))
                        .foregroundColor(index == crumbs.count - 1 ? Ink.inkFaint : Ink.seal)
                }
            }
            Spacer()
            if !workspace.currentDirectory.isEmpty && workspace.treeFilter.isEmpty {
                Button {
                    workspace.goUp()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up")
                        Text("上一级")
                    }
                    .font(Ink.sans(10))
                    .foregroundColor(Ink.inkSoft)
                }
            }
        }
    }

    // MARK: - 文件列表

    private var fileList: some View {
        VStack(spacing: 6) {
            ForEach(workspace.folderNames, id: \.self) { folder in
                Button {
                    workspace.enter(directory: PathTools.join(workspace.currentDirectory, folder))
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 13))
                            .foregroundColor(Ink.gold)
                        Text(folder)
                            .font(Ink.sans(13, .medium))
                            .foregroundColor(Ink.ink)
                        Spacer()
                        Text("\(workspace.fileCount(inFolder: folder))")
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9))
                            .foregroundColor(Ink.inkFaint)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Ink.card.opacity(0.75)))
                }
                .buttonStyle(InkPlainButtonStyle())
            }

            ForEach(workspace.currentFiles) { entry in
                fileRow(entry)
            }

            if workspace.folderNames.isEmpty && workspace.currentFiles.isEmpty && workspace.busy == nil {
                EmptyStateView(symbol: "folder", title: "这个目录是空的",
                               message: isDraft ? "可以用右上角菜单新建文件。" : "可以从右上角菜单新建文件，或注入打包流。")
            }
        }
    }

    private func fileRow(_ entry: GHTreeEntry) -> some View {
        Button {
            open(path: entry.path)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon(for: entry.path))
                    .font(.system(size: 12))
                    .foregroundColor(color(for: entry.path))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(PathTools.fileName(of: entry.path))
                        .font(Ink.sans(13))
                        .foregroundColor(Ink.ink)
                        .lineLimit(1)
                    if workspace.treeFilter.isEmpty {
                        Text(entry.path)
                            .font(Ink.mono(9))
                            .foregroundColor(Ink.inkFaint)
                            .lineLimit(1)
                    } else {
                        Text(entry.path)
                            .font(Ink.mono(9))
                            .foregroundColor(Ink.inkFaint)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let size = entry.size, size > 0 {
                    Text(ByteFormatter.compact(size))
                        .font(Ink.mono(9))
                        .foregroundColor(Ink.inkFaint)
                }
                if workspace.tabs.contains(where: { $0.path == entry.path && $0.isDirty }) {
                    Circle().fill(Ink.seal).frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(Ink.card.opacity(0.72)))
        }
        .buttonStyle(InkPlainButtonStyle())
        .contextMenu {
            Button {
                open(path: entry.path)
            } label: { Label("打开", systemImage: "doc.text") }
            if !isDraft && workspace.mode == .remote {
                Button {
                    renameText = entry.path
                    renamingPath = entry.path
                } label: { Label("重命名", systemImage: "pencil") }
                Button(role: .destructive) {
                    pendingDelete = entry.path
                } label: { Label("删除", systemImage: "trash") }
            }
        }
    }

    private func open(path: String) {
        if isDraft {
            workspace.openDraftFile(path: path)
            editorPath = path
        } else {
            Task {
                await workspace.openFile(path: path)
                if workspace.tabs.contains(where: { $0.path == path }) {
                    editorPath = path
                } else {
                    app.showToast(workspace.errorText ?? "这个文件打不开", isError: true)
                }
            }
        }
    }

    private func reload() async {
        if isDraft {
            if let draft = draft {
                await workspace.openDraft(draft)
            }
        } else if let repo = repo {
            await workspace.open(repo: repo)
        }
    }

    private func icon(for path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return "swift"
        case "yml", "yaml": return "gearshape.2"
        case "json", "plist": return "curlybraces"
        case "md", "txt": return "text.alignleft"
        case "png", "jpg", "jpeg", "heic": return "photo"
        case "sh": return "terminal"
        default: return "doc.text"
        }
    }

    private func color(for path: String) -> Color {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return Ink.seal
        case "yml", "yaml": return Ink.jade
        case "json", "plist": return Ink.gold
        default: return Ink.inkSoft
        }
    }

    // MARK: - 新建 / 重命名

    @State private var pendingNewBranch = false
    @State private var newBranchName = ""

    private var newFileSheet: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                VStack(alignment: .leading, spacing: 12) {
                    InkCard(padding: 14, cornerRadius: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("文件路径")
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.inkFaint)
                            TextField("例如 Sources/NewView.swift", text: $newFileName)
                                .font(Ink.mono(12))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    InkCard(padding: 12, cornerRadius: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("初始内容（可留空）")
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.inkFaint)
                            TextEditor(text: $newFileContent)
                                .font(Ink.mono(11))
                                .frame(minHeight: 180)
                                .scrollContentBackground(.hidden)
                        }
                    }
                    Spacer()
                }
                .padding(16)
            }
            .navigationTitle("新建文件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showNewFile = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        createFile()
                        showNewFile = false
                    }
                    .disabled(newFileName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if newFileName.isEmpty {
                    newFileName = workspace.currentDirectory.isEmpty ? "" : workspace.currentDirectory + "/"
                }
            }
        }
    }

    private func createFile() {
        let path = PathTools.normalize(newFileName)
        guard !path.isEmpty else { return }
        if isDraft, let draft = draft {
            let target = draft.url.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? newFileContent.write(to: target, atomically: true, encoding: .utf8)
            if !workspace.draftFiles.contains(where: { $0.path == path }) {
                workspace.draftFiles.append(TemplateFile(path: path, content: newFileContent))
            }
            workspace.draftFiles = workspace.draftFiles.map {
                $0.path == path ? TemplateFile(path: path, content: newFileContent) : $0
            }
            workspace.openDraftFile(path: path)
        } else {
            let repoRef = repo?.ref
            let tabID = "remote:\(repo?.fullName ?? ""):\(path)"
            if !workspace.tabs.contains(where: { $0.id == tabID }) {
                let tab = EditorTab(id: tabID, path: path, original: "", text: newFileContent,
                                    sha: nil, repo: repoRef, isLocalDraft: false)
                workspace.tabs.append(tab)
                workspace.activeTabID = tab.id
            }
        }
        newFileContent = ""
        newFileName = ""
        editorPath = path
    }

    private func renameSheet(_ path: String) -> some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                VStack(alignment: .leading, spacing: 12) {
                    Text("把 \(path) 改成：")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkSoft)
                    TextField("新路径", text: $renameText)
                        .font(Ink.mono(12))
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Ink.card))
                    Spacer()
                }
                .padding(16)
            }
            .navigationTitle("重命名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { renamingPath = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let target = renameText
                        renamingPath = nil
                        Task {
                            _ = await workspace.renameRemoteFile(from: path, to: target)
                        }
                    }
                    .disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct RenameItem: Identifiable {
    let path: String
    var id: String { path }
}

struct DeleteItem: Identifiable {
    let path: String
    var id: String { path }
}

// MARK: - 全库代码搜索

struct CodeSearchSheet: View {
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var onOpen: (GHCodeSearchItem) -> Void

    @State private var query = ""
    @State private var searching = false

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(Ink.inkFaint)
                        TextField("搜索代码关键词，例如 URLSession", text: $query)
                            .font(Ink.sans(13))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { runSearch() }
                        Button("搜索") { runSearch() }
                            .buttonStyle(SealButtonStyle(compact: true))
                            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                    if searching {
                        ProgressView().padding()
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(workspace.codeResults) { item in
                                Button {
                                    onOpen(item)
                                } label: {
                                    InkCard(padding: 12, cornerRadius: 14) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(item.path)
                                                .font(Ink.mono(11))
                                                .foregroundColor(Ink.ink)
                                            if let fragment = item.textMatches?.first?.fragment {
                                                Text(fragment.replacingOccurrences(of: "\n", with: " "))
                                                    .font(Ink.mono(10))
                                                    .foregroundColor(Ink.inkFaint)
                                                    .lineLimit(3)
                                            }
                                        }
                                    }
                                }
                                .buttonStyle(InkPlainButtonStyle())
                            }
                            if workspace.codeResults.isEmpty && !searching {
                                Text("在 \(workspace.selectedRepo?.fullName ?? "仓库") 里按关键词搜代码（GitHub 代码搜索，只搜默认分支）。")
                                    .font(Ink.sans(12))
                                    .foregroundColor(Ink.inkFaint)
                                    .padding(20)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 20)
                    }
                }
            }
            .navigationTitle("全库搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func runSearch() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        workspace.codeSearchQuery = text
        searching = true
        Task {
            await workspace.searchCode()
            searching = false
        }
    }
}

// MARK: - 注入打包流

struct WorkflowPickerSheet: View {
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    let repo: GHRepo?

    @State private var selected: WorkflowTemplate = .xcodegen
    @State private var working = false

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("给仓库补一条无签名出包的 GitHub Actions 流水线。需要 PAT 带 workflow 权限。")
                            .font(Ink.sans(12))
                            .foregroundColor(Ink.inkSoft)
                            .padding(.horizontal, 4)
                        ForEach(WorkflowTemplate.allCases) { template in
                            Button {
                                selected = template
                            } label: {
                                InkCard(padding: 14, cornerRadius: 16) {
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: selected == template ? "largecircle.fill.circle" : "circle")
                                            .foregroundColor(selected == template ? Ink.seal : Ink.inkFaint)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(template.title)
                                                .font(Ink.sans(14, .medium))
                                                .foregroundColor(Ink.ink)
                                            Text(template.subtitle)
                                                .font(Ink.sans(11))
                                                .foregroundColor(Ink.inkSoft)
                                            Text(template.note)
                                                .font(Ink.sans(10))
                                                .foregroundColor(Ink.inkFaint)
                                        }
                                        Spacer()
                                    }
                                }
                            }
                            .buttonStyle(InkPlainButtonStyle())
                        }
                        if let error = workspace.errorText {
                            Text(error)
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.seal)
                        }
                        if !app.hasWorkflowScope {
                            Text("提示：当前令牌不像是有 workflow 权限。可以先去设置里换一个带 workflow 的 PAT，或复制模板内容到 GitHub 网页手动新建。")
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.gold)
                        }
                    }
                    .padding(16)
                }
                if working {
                    Color.black.opacity(0.15).ignoresSafeArea()
                    BusyBanner(text: "正在写入 \(selected.fileName)…")
                        .padding(30)
                }
            }
            .navigationTitle("注入打包流")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("写入") {
                        guard let repo = repo else { return }
                        working = true
                        Task {
                            let ok = await workspace.injectWorkflow(selected, into: repo)
                            working = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(working || repo == nil)
                }
            }
        }
    }
}
