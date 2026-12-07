import SwiftUI

struct FileDiffView: View {
    let title: String
    let old: String
    let new: String

    private var result: DiffResult {
        DiffEngine.diff(old: old, new: new)
    }

    var body: some View {
        ZStack {
            PaperBackground()
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 0) {
                    let lines = DiffEngine.compact(result, context: 3, limit: 500)
                    if lines.isEmpty {
                        Text("内容没有变化")
                            .font(Ink.sans(13))
                            .foregroundColor(Ink.inkFaint)
                            .padding(20)
                    } else {
                        ForEach(lines) { line in
                            diffRow(line)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Text(result.summary)
                    .font(Ink.mono(11))
                    .foregroundColor(Ink.inkFaint)
            }
        }
    }

    private func diffRow(_ line: DiffLine) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(line.oldNumber.map(String.init) ?? "")
                .font(Ink.mono(10))
                .foregroundColor(Ink.inkFaint)
                .frame(width: 30, alignment: .trailing)
            Text(line.newNumber.map(String.init) ?? "")
                .font(Ink.mono(10))
                .foregroundColor(Ink.inkFaint)
                .frame(width: 30, alignment: .trailing)
            Text(line.kind.marker)
                .font(Ink.mono(12, .semibold))
                .foregroundColor(color(for: line.kind))
                .frame(width: 16)
            Text(line.text.isEmpty ? " " : line.text)
                .font(Ink.mono(11))
                .foregroundColor(Ink.ink)
                .lineLimit(nil)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1.2)
        .padding(.trailing, 12)
        .background(background(for: line.kind))
    }

    private func color(for kind: DiffKind) -> Color {
        switch kind {
        case .equal: return Ink.inkFaint
        case .insert: return Ink.jade
        case .delete: return Ink.seal
        }
    }

    private func background(for kind: DiffKind) -> Color {
        switch kind {
        case .equal: return .clear
        case .insert: return Ink.jade.opacity(0.08)
        case .delete: return Ink.seal.opacity(0.08)
        }
    }
}

struct CommitSheet: View {
    @ObservedObject var workspace: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    @State private var message = ""
    @State private var isCommitting = false
    @State private var showDiffFor: EditorTab?

    private var tabs: [EditorTab] { workspace.dirtyTabs }
    private var isLocalOnly: Bool { !tabs.isEmpty && tabs.allSatisfy { $0.isLocalDraft } }

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        InkCard(padding: 14, cornerRadius: 16) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(isLocalOnly ? "保存到本地草稿" : "提交到 \(workspace.selectedRepo?.fullName ?? "仓库") · \(workspace.currentBranch)")
                                    .font(Ink.sans(12, .medium))
                                    .foregroundColor(Ink.inkFaint)
                                TextField("提交说明", text: $message, axis: .vertical)
                                    .font(Ink.sans(14))
                                    .lineLimit(1...3)
                                if message.isEmpty && !tabs.isEmpty {
                                    Text(workspace.defaultCommitMessage(for: tabs))
                                        .font(Ink.sans(11))
                                        .foregroundColor(Ink.inkFaint)
                                }
                            }
                        }

                        if let progress = workspace.commitProgress {
                            ProgressView(value: progress.fraction) {
                                Text(progress.step)
                                    .font(Ink.sans(11))
                                    .foregroundColor(Ink.inkSoft)
                            }
                            .tint(Ink.seal)
                            .padding(.horizontal, 4)
                        }

                        InkSectionHeader(title: "待提交文件（\(tabs.count)）",
                                         subtitle: isLocalOnly ? "本地草稿会直接写入 Documents" : "多文件会合成一次 Git 提交")
                        ForEach(tabs) { tab in
                            Button {
                                showDiffFor = tab
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "doc.text")
                                        .font(.system(size: 12))
                                        .foregroundColor(Ink.seal)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tab.path)
                                            .font(Ink.mono(11))
                                            .foregroundColor(Ink.ink)
                                            .lineLimit(1)
                                        Text(DiffEngine.diff(old: tab.original, new: tab.text).summary)
                                            .font(Ink.sans(10))
                                            .foregroundColor(Ink.inkFaint)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9))
                                        .foregroundColor(Ink.inkFaint)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Ink.card.opacity(0.8)))
                            }
                            .buttonStyle(InkPlainButtonStyle())
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("提交改动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isCommitting ? "处理中…" : (isLocalOnly ? "保存" : "提交")) {
                        Task {
                            isCommitting = true
                            let ok = await workspace.commitAll(message: message)
                            isCommitting = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(isCommitting || tabs.isEmpty)
                }
            }
            .sheet(item: $showDiffFor) { tab in
                NavigationStack {
                    FileDiffView(title: tab.fileName, old: tab.original, new: tab.text)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { showDiffFor = nil }
                            }
                        }
                }
            }
        }
    }
}

struct CommitHistoryView: View {
    @ObservedObject var workspace: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(workspace.commits) { commit in
                            NavigationLink {
                                CommitDetailView(workspace: workspace, sha: commit.sha, title: commit.shortSHA)
                            } label: {
                                InkCard(padding: 12, cornerRadius: 14) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(commit.message.split(separator: "\n").first.map(String.init) ?? commit.message)
                                            .font(Ink.sans(13, .medium))
                                            .foregroundColor(Ink.ink)
                                            .lineLimit(2)
                                        HStack(spacing: 8) {
                                            Text(commit.shortSHA)
                                                .font(Ink.mono(10))
                                                .foregroundColor(Ink.seal)
                                            Text(commit.author?.login ?? commit.commit.author?.name ?? "—")
                                                .font(Ink.sans(10))
                                                .foregroundColor(Ink.inkFaint)
                                            Text(DateText.relative(commit.commit.author?.date))
                                                .font(Ink.sans(10))
                                                .foregroundColor(Ink.inkFaint)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(InkPlainButtonStyle())
                        }
                    }
                    .padding(16)
                }
                if workspace.commits.isEmpty {
                    EmptyStateView(symbol: "clock", title: "还没有提交记录")
                }
            }
            .navigationTitle("提交历史")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await workspace.loadCommits() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .task {
                if workspace.commits.isEmpty {
                    await workspace.loadCommits()
                }
            }
        }
    }
}

struct CommitDetailView: View {
    @ObservedObject var workspace: WorkspaceStore
    let sha: String
    let title: String

    var body: some View {
        ZStack {
            PaperBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let detail = workspace.commitDetail, detail.sha == sha {
                        InkCard(padding: 14, cornerRadius: 16) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(detail.commit.message)
                                    .font(Ink.sans(13, .medium))
                                    .foregroundColor(Ink.ink)
                                HStack(spacing: 8) {
                                    Text(String(detail.sha.prefix(10)))
                                        .font(Ink.mono(10))
                                        .foregroundColor(Ink.seal)
                                    if let author = detail.commit.author {
                                        Text(author.name)
                                            .font(Ink.sans(10))
                                            .foregroundColor(Ink.inkFaint)
                                    }
                                    Text(DateText.relative(detail.commit.author?.date))
                                        .font(Ink.sans(10))
                                        .foregroundColor(Ink.inkFaint)
                                }
                            }
                        }
                        ForEach(detail.files ?? []) { file in
                            InkCard(padding: 12, cornerRadius: 14) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        StatusPill(text: statusText(file.status),
                                                   color: file.status == "removed" ? Ink.seal : (file.status == "added" ? Ink.jade : Ink.gold))
                                        Text(file.filename)
                                            .font(Ink.mono(11))
                                            .foregroundColor(Ink.ink)
                                            .lineLimit(2)
                                    }
                                    Text("+\(file.additions ?? 0)  −\(file.deletions ?? 0)")
                                        .font(Ink.mono(10))
                                        .foregroundColor(Ink.inkFaint)
                                    if let patch = file.patch, !patch.isEmpty {
                                        Text(patch)
                                            .font(Ink.mono(10))
                                            .foregroundColor(Ink.inkSoft)
                                            .lineLimit(20)
                                            .padding(8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(RoundedRectangle(cornerRadius: 8).fill(Ink.fog.opacity(0.35)))
                                    }
                                }
                            }
                        }
                    } else {
                        ProgressView().padding(30)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await workspace.loadCommitDetail(sha)
        }
    }

    private func statusText(_ status: String) -> String {
        switch status {
        case "added": return "新增"
        case "removed": return "删除"
        case "modified": return "修改"
        case "renamed": return "重命名"
        default: return status
        }
    }
}
