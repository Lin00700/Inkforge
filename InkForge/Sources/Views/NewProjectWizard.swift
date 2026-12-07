import SwiftUI

struct NewProjectWizard: View {
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    enum Target: String, CaseIterable, Identifiable {
        case createRepo
        case existing
        case local

        var id: String { rawValue }
        var title: String {
            switch self {
            case .createRepo: return "新建 GitHub 仓库"
            case .existing: return "已有空仓库"
            case .local: return "只存本地"
            }
        }
    }

    @State private var target: Target = .createRepo
    @State private var name = ""
    @State private var displayName = ""
    @State private var bundleID = ""
    @State private var summary = ""
    @State private var isPrivate = false
    @State private var selectedExisting: GHRepo?
    @State private var onlyWorkflow = false
    @State private var workflowTemplate: WorkflowTemplate = .xcodegen
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        targetPicker
                        if target != .local {
                            detailsCard
                        } else {
                            localNameCard
                        }
                        if target == .existing {
                            existingRepoCard
                        }
                        templateCard
                        if let errorText = errorText {
                            Text(errorText)
                                .font(Ink.sans(12))
                                .foregroundColor(Ink.seal)
                                .padding(.horizontal, 4)
                        }
                        if let progress = workspace.commitProgress {
                            BusyBanner(text: progress.step, progress: progress.fraction)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("新建工程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isWorking ? "处理中…" : "开始") {
                        Task { await run() }
                    }
                    .disabled(isWorking || !canRun)
                }
            }
        }
        .onAppear {
            if bundleID.isEmpty {
                bundleID = "com.lin." + slug(name.isEmpty ? "inkapp" : name).replacingOccurrences(of: "-", with: "")
            }
            if let repo = workspace.repos.first, selectedExisting == nil {
                selectedExisting = repo
            }
        }
    }

    private var canRun: Bool {
        switch target {
        case .createRepo:
            return !name.trimmingCharacters(in: .whitespaces).isEmpty && app.isSignedIn
        case .existing:
            return selectedExisting != nil && app.isSignedIn
        case .local:
            return !name.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private var targetPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionHeader(title: "放到哪里")
            Picker("目标", selection: $target) {
                ForEach(Target.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            if target == .createRepo && !app.isSignedIn {
                Text("需要先在设置里连接 GitHub 才能建库；也可以选「只存本地」。")
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.seal)
            }
        }
    }

    private var detailsCard: some View {
        InkCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 12) {
                field("仓库名", text: $name, placeholder: "例如 InkNote")
                field("显示名", text: $displayName, placeholder: "桌面上的中文名，例如 墨记")
                field("Bundle ID", text: $bundleID, placeholder: "com.lin.inknote", mono: true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("简介（可选）")
                        .font(Ink.sans(11))
                        .foregroundColor(Ink.inkFaint)
                    TextField("一句话说明这个 App", text: $summary)
                        .font(Ink.sans(13))
                }
                Toggle(isOn: $isPrivate) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("私有仓库")
                            .font(Ink.sans(13, .medium))
                            .foregroundColor(Ink.ink)
                        Text("为了能用 Actions 出包，私有库同样需要 repo + workflow 权限")
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
                .tint(Ink.seal)
            }
        }
    }

    private var localNameCard: some View {
        InkCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 10) {
                field("草稿名称", text: $name, placeholder: "例如 墨记")
                Text("草稿会生成在 Documents/Drafts 里，可以先用编辑器写着，再决定推到哪个仓库。")
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.inkFaint)
            }
        }
    }

    private var existingRepoCard: some View {
        InkCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("选择仓库")
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.inkFaint)
                if workspace.repos.isEmpty {
                    Text("仓库列表为空，先回到列表刷新一次。")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkFaint)
                } else {
                    Menu {
                        ForEach(workspace.repos.prefix(200)) { repo in
                            Button(repo.fullName) { selectedExisting = repo }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "book.closed")
                                .foregroundColor(Ink.seal)
                            Text(selectedExisting?.fullName ?? "选择一个仓库")
                                .font(Ink.sans(13))
                                .foregroundColor(Ink.ink)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10))
                                .foregroundColor(Ink.inkFaint)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Ink.fog.opacity(0.45)))
                    }
                }
                Toggle(isOn: $onlyWorkflow) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("只注入打包流")
                            .font(Ink.sans(13, .medium))
                            .foregroundColor(Ink.ink)
                        Text("仓库里已经有工程文件时选这个，不会覆盖已有源码")
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
                .tint(Ink.seal)
                if onlyWorkflow {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("打包模板")
                            .font(Ink.sans(11))
                            .foregroundColor(Ink.inkFaint)
                        Picker("打包模板", selection: $workflowTemplate) {
                            ForEach(WorkflowTemplate.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Ink.seal)
                        Text(workflowTemplate.note)
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
            }
        }
    }

    private var templateCard: some View {
        InkCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(onlyWorkflow && target == .existing ? "将要注入" : "将生成的文件")
                        .font(Ink.sans(12, .semibold))
                        .foregroundColor(Ink.ink)
                    Spacer()
                    if !onlyWorkflow || target != .existing {
                        StatusPill(text: "SwiftUI 水墨模板", color: Ink.jade)
                    }
                }
                let files = onlyWorkflow && target == .existing
                    ? [workflowTemplate.fileName]
                    : ProjectTemplate.files(appName: name.isEmpty ? "App" : name,
                                            displayName: displayName.isEmpty ? name : displayName,
                                            bundleID: bundleID.isEmpty ? "com.lin.app" : bundleID).map { $0.path }
                ForEach(files, id: \.self) { path in
                    HStack(spacing: 7) {
                        Image(systemName: path.hasSuffix(".yml") ? "gearshape.2" : "doc.text")
                            .font(.system(size: 10))
                            .foregroundColor(Ink.inkFaint)
                        Text(path)
                            .font(Ink.mono(11))
                            .foregroundColor(Ink.inkSoft)
                        Spacer()
                    }
                }
                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                    Text("打包流使用 macos-15-intel + XcodeGen + 无签名打包，成功后自动发 Release。")
                }
                .font(Ink.sans(10))
                .foregroundColor(Ink.inkFaint)
                .padding(.top, 2)
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, placeholder: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(Ink.sans(11))
                .foregroundColor(Ink.inkFaint)
            TextField(placeholder, text: text)
                .font(mono ? Ink.mono(12) : Ink.sans(13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: text.wrappedValue) { value in
                    if title == "仓库名", bundleID.isEmpty || bundleID.hasPrefix("com.lin.") {
                        bundleID = "com.lin." + slug(value.isEmpty ? "inkapp" : value).replacingOccurrences(of: "-", with: "")
                    }
                }
        }
    }

    private func slug(_ value: String) -> String {
        let lower = value.lowercased().trimmingCharacters(in: .whitespaces)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        let filtered = String(lower.unicodeScalars.filter { allowed.contains($0) })
        return filtered.isEmpty ? "inkapp" : filtered
    }

    private func run() async {
        errorText = nil
        isWorking = true
        defer { isWorking = false }
        let finalName = name.trimmingCharacters(in: .whitespaces)
        let finalDisplay = displayName.trimmingCharacters(in: .whitespaces).isEmpty ? finalName : displayName

        switch target {
        case .createRepo:
            let repo = await workspace.createRepository(name: slug(finalName), description: summary,
                                                        isPrivate: isPrivate, displayName: finalDisplay,
                                                        bundleID: bundleID)
            if repo == nil {
                errorText = workspace.errorText
            } else {
                dismiss()
            }

        case .existing:
            guard let repo = selectedExisting else { return }
            let ok: Bool
            if onlyWorkflow {
                ok = await workspace.injectWorkflow(workflowTemplate, into: repo)
            } else {
                ok = await workspace.pushTemplate(to: repo, displayName: finalDisplay,
                                                  bundleID: bundleID.isEmpty ? "com.lin." + slug(repo.name) : bundleID)
            }
            if ok {
                await workspace.open(repo: repo)
                dismiss()
            } else {
                errorText = workspace.errorText
            }

        case .local:
            let files = ProjectTemplate.files(appName: finalName, displayName: finalDisplay,
                                               bundleID: bundleID.isEmpty ? "com.lin." + slug(finalName) : bundleID)
            workspace.createDraft(named: finalName, files: files)
            dismiss()
        }
    }
}
