import SwiftUI

struct DraftsView: View {
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel

    @State private var showCreate = false
    @State private var showImporter = false
    @State private var newName = ""
    @State private var pendingDelete: DraftProject?

    var body: some View {
        ZStack {
            PaperBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    intro
                    actionRow
                    if workspace.drafts.isEmpty {
                        EmptyStateView(symbol: "doc.badge.plus", title: "还没有本地草稿",
                                       message: "新建一个模板草稿，或从「文件」导入 .swift / .zip 源码。",
                                       actionTitle: "新建草稿") { showCreate = true }
                    } else {
                        ForEach(workspace.drafts) { draft in
                            draftRow(draft)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("本地草稿")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showCreate = true } label: { Label("新建模板草稿", systemImage: "plus") }
                    Button { showImporter = true } label: { Label("导入 .swift / .zip", systemImage: "square.and.arrow.down") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundColor(Ink.inkSoft)
                }
            }
        }
        .sheet(isPresented: $showCreate) {
            createSheet
        }
        .sheet(isPresented: $showImporter) {
            DocumentPicker(allowsMultiple: true, asCopy: true) { urls in
                workspace.importDraft(from: urls)
            }
        }
        .alert(item: $pendingDelete) { draft in
            Alert(title: Text("删除草稿「\(draft.name)」？"),
                  message: Text("这会删除本地文件，无法恢复。"),
                  primaryButton: .destructive(Text("删除")) {
                      workspace.deleteDraft(draft)
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
        .onAppear {
            workspace.drafts = LocalStore.listDrafts()
        }
    }

    private var intro: some View {
        InkCard(padding: 16, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "internaldrive")
                        .foregroundColor(Ink.seal)
                    Text("存在手机上的工程")
                        .font(Ink.sans(14, .semibold))
                        .foregroundColor(Ink.ink)
                }
                Text("草稿保存在 App 的 Documents/Drafts 里，随时能改、能验语法。想变成 GitHub 仓库时，把文件复制到已建好的空库再提交即可。")
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkSoft)
                    .lineSpacing(2)
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                    Text("已在「文件」App 的「我的 iPhone → 墨码」里可见")
                }
                .font(Ink.sans(10))
                .foregroundColor(Ink.inkFaint)
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                showCreate = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("新建模板草稿")
                }
            }
            .buttonStyle(SealButtonStyle(compact: true))

            Button {
                showImporter = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down")
                    Text("导入源码")
                }
            }
            .buttonStyle(InkButtonStyle(compact: true))

            Spacer()
        }
    }

    private func draftRow(_ draft: DraftProject) -> some View {
        NavigationLink {
            BrowserView(workspace: workspace, repo: nil, draft: draft)
        } label: {
            InkCard(padding: 14, cornerRadius: 16) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Ink.jade.opacity(0.1))
                            .frame(width: 38, height: 38)
                        Image(systemName: draft.name.contains("示例") ? "book" : "folder")
                            .font(.system(size: 15))
                            .foregroundColor(Ink.jade)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(draft.name)
                                .font(Ink.sans(14, .medium))
                                .foregroundColor(Ink.ink)
                                .lineLimit(1)
                            if draft.name.contains("示例") {
                                StatusPill(text: "示例", color: Ink.gold)
                            }
                        }
                        Text("\(draft.fileCount) 个文件 · \(draft.displayDate)")
                            .font(Ink.sans(11))
                            .foregroundColor(Ink.inkFaint)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Ink.inkFaint)
                }
            }
        }
        .buttonStyle(InkPlainButtonStyle())
        .contextMenu {
            Button {
                workspace.openDraftAndFirstFile(draft)
            } label: { Label("打开第一个文件", systemImage: "doc.text") }
            Button(role: .destructive) {
                pendingDelete = draft
            } label: { Label("删除草稿", systemImage: "trash") }
        }
    }

    private var createSheet: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        InkCard(padding: 14, cornerRadius: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("草稿名称")
                                    .font(Ink.sans(12, .medium))
                                    .foregroundColor(Ink.inkFaint)
                                TextField("例如：墨板 Demo", text: $newName)
                                    .font(Ink.sans(15))
                                    .textInputAutocapitalization(.never)
                            }
                        }
                        Text("会生成一套完整可编译的 SwiftUI 水墨风工程：project.yml、Sources、Info.plist、build-ipa.yml。")
                            .font(Ink.sans(12))
                            .foregroundColor(Ink.inkSoft)
                            .lineSpacing(2)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("新建草稿")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showCreate = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        let name = newName.trimmingCharacters(in: .whitespaces)
                        let files = ProjectTemplate.files(appName: name.isEmpty ? "墨水工程" : name,
                                                          displayName: name.isEmpty ? "墨水工程" : name,
                                                          bundleID: "com.lin.ink" + "\(abs(name.hashValue % 10000))")
                        workspace.createDraft(named: name.isEmpty ? "墨水工程" : name, files: files)
                        newName = ""
                        showCreate = false
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

extension WorkspaceStore {
    func openDraftAndFirstFile(_ draft: DraftProject) {
        Task {
            await openDraft(draft)
            if let first = draftFiles.first(where: { $0.path.hasSuffix(".swift") }) ?? draftFiles.first {
                openDraftFile(path: first.path)
            }
        }
    }
}
