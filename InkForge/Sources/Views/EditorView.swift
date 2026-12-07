import SwiftUI
import UIKit

struct EditorView: View {
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel
    let path: String

    @State private var controller = CodeEditorController()
    @State private var cursorLine = 1
    @State private var showOutline = false
    @State private var showFind = false
    @State private var showDiff = false
    @State private var showAI = false
    @State private var showCommit = false
    @State private var showSnippets = false
    @State private var findText = ""
    @State private var findMessage: String?

    private var tab: EditorTab? {
        if let exact = workspace.tabs.first(where: { $0.path == path && $0.isLocalDraft == (workspace.mode == .draft) }) {
            return exact
        }
        return workspace.tabs.first { $0.path == path }
    }

    var body: some View {
        ZStack {
            PaperBackground()
            if let tab = tab {
                VStack(spacing: 0) {
                    topBar(tab)
                    if showFind {
                        findBar
                    }
                    Divider().overlay(Ink.line.opacity(0.5))
                    CodeEditorView(
                        text: workspace.binding(for: tab.id),
                        isLoading: .constant(false),
                        path: tab.path,
                        fontSize: app.fontSize,
                        colorScheme: app.appearance.colorScheme ?? .light,
                        language: CodeLanguage.from(path: tab.path),
                        controller: controller,
                        showLineNumbers: app.showLineNumbers
                    )
                    bottomBar(tab)
                }
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在打开 \(PathTools.fileName(of: path))…")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkFaint)
                }
            }
        }
        .navigationTitle(tab?.fileName ?? PathTools.fileName(of: path))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    Button {
                        prepareOutline()
                    } label: {
                        Image(systemName: "list.bullet.indent")
                    }
                    Button {
                        if let tab = tab, tab.isLocalDraft {
                            workspace.saveLocalTab(tab)
                        } else {
                            showCommit = true
                        }
                    } label: {
                        Image(systemName: tab?.isLocalDraft == true ? "square.and.arrow.down" : "arrow.up.circle")
                    }
                    Menu {
                        Button { showDiff = true } label: { Label("差异预览", systemImage: "plus.forwardslash.minus") }
                        Button { showSnippets = true } label: { Label("插入代码片段", systemImage: "text.badge.plus") }
                        Button {
                            app.chat.contextPaths.insert(path)
                            showAI = true
                        } label: { Label("问 AI 改这段代码", systemImage: "sparkles") }
                        Divider()
                        Button {
                            app.setFontSize(app.fontSize + 1)
                        } label: { Label("放大字号（\(Int(app.fontSize))）", systemImage: "textformat.size.larger") }
                        Button {
                            app.setFontSize(app.fontSize - 1)
                        } label: { Label("缩小字号", systemImage: "textformat.size.smaller") }
                        Divider()
                        if let tab = tab {
                            Button(role: .destructive) {
                                workspace.discardChanges(tab.id)
                            } label: { Label("放弃改动", systemImage: "arrow.uturn.backward") }
                        }
                        Button {
                            UIPasteboard.general.string = path
                            app.showToast("已复制路径")
                        } label: { Label("复制文件路径", systemImage: "doc.on.doc") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .foregroundColor(Ink.inkSoft)
            }
        }
        .sheet(isPresented: $showOutline) {
            OutlineSheet(items: OutlineParser.items(in: tab?.text ?? "", language: CodeLanguage.from(path: path)),
                         onSelect: { item in
                             showOutline = false
                             controller.jump(toLine: item.line)
                         })
        }
        .sheet(isPresented: $showDiff) {
            if let tab = tab {
                NavigationStack {
                    FileDiffView(title: tab.fileName, old: tab.original, new: tab.text)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { showDiff = false }
                            }
                        }
                }
            }
        }
        .sheet(isPresented: $showSnippets) {
            SnippetSheet { snippet in
                showSnippets = false
                controller.insert(snippet.code)
                app.showToast("已插入 \(snippet.title)")
            }
        }
        .sheet(isPresented: $showCommit) {
            CommitSheet(workspace: workspace)
                .environmentObject(app)
        }
        .sheet(isPresented: $showAI) {
            AIView(chat: app.chat, workspace: workspace)
                .environmentObject(app)
        }
        .onAppear {
            controller.onCursorLineChanged = { line in
                cursorLine = line
            }
        }
        .onDisappear {
            if let tab = tab, tab.isLocalDraft {
                workspace.saveLocalTab(tab)
            }
        }
    }

    // MARK: - 顶栏

    private func topBar(_ tab: EditorTab) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(tab.fileName)
                        .font(Ink.sans(13, .medium))
                        .foregroundColor(Ink.ink)
                    if tab.isDirty {
                        Circle().fill(Ink.seal).frame(width: 5, height: 5)
                    }
                }
                Text(tab.path)
                    .font(Ink.mono(9))
                    .foregroundColor(Ink.inkFaint)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                if showFind {
                    showFind = false
                } else {
                    showFind = true
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundColor(showFind ? Ink.seal : Ink.inkSoft)
            }
            Button {
                prepareOutline()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 11))
                    Text("大纲")
                        .font(Ink.sans(10))
                }
                .foregroundColor(Ink.inkSoft)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Ink.card.opacity(0.8)))
            }
            Button {
                app.chat.contextPaths.insert(path)
                showAI = true
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10))
                    Text("AI")
                        .font(Ink.sans(10, .medium))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Ink.seal))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundColor(Ink.inkFaint)
            TextField("在文件里查找", text: $findText)
                .font(Ink.mono(12))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { find(forward: true) }
            if let message = findMessage {
                Text(message)
                    .font(Ink.sans(10))
                    .foregroundColor(Ink.seal)
            }
            Button {
                find(forward: false)
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11))
            }
            Button {
                find(forward: true)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11))
            }
            Button {
                showFind = false
                findMessage = nil
                controller.dismissKeyboard()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11))
            }
        }
        .foregroundColor(Ink.inkSoft)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Ink.card.opacity(0.9))
    }

    private func find(forward: Bool) {
        guard !findText.isEmpty else { return }
        let found = controller.find(findText, forward: forward)
        findMessage = found ? nil : "没有找到"
    }

    // MARK: - 底栏

    private func bottomBar(_ tab: EditorTab) -> some View {
        HStack(spacing: 12) {
            Text("行 \(cursorLine)")
                .font(Ink.mono(10))
                .foregroundColor(Ink.inkFaint)
            Text("\(tab.text.count) 字")
                .font(Ink.mono(10))
                .foregroundColor(Ink.inkFaint)
            Text("\(OffsetLineMap.lineCount(for: tab.text)) 行")
                .font(Ink.mono(10))
                .foregroundColor(Ink.inkFaint)
            if tab.isLocalDraft {
                Text("本地草稿")
                    .font(Ink.sans(9))
                    .foregroundColor(Ink.jade)
            }
            Spacer()
            Button {
                app.setFontSize(app.fontSize - 1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .semibold))
            }
            Text("\(Int(app.fontSize))")
                .font(Ink.mono(10))
                .foregroundColor(Ink.inkFaint)
            Button {
                app.setFontSize(app.fontSize + 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
            }
        }
        .foregroundColor(Ink.inkSoft)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Ink.card.opacity(0.85))
    }

    private func prepareOutline() {
        if let tab = tab, tab.text.isEmpty {
            app.showToast("文件还是空的，先写点内容", isError: true)
            return
        }
        showOutline = true
    }
}

// MARK: - 大纲

struct OutlineSheet: View {
    let items: [OutlineItem]
    var onSelect: (OutlineItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""

    private var filtered: [OutlineItem] {
        let query = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return items }
        return items.filter { $0.title.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12))
                            .foregroundColor(Ink.inkFaint)
                        TextField("过滤结构与 MARK", text: $filter)
                            .font(Ink.sans(12))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Ink.card))
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    if items.isEmpty {
                        EmptyStateView(symbol: "list.bullet.indent", title: "这个文件还没有可跳转的结构",
                                       message: "struct、class、func 和 // MARK: 会出现在这里。")
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(filtered) { item in
                                    Button {
                                        onSelect(item)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(item.kind.symbol)
                                                .font(Ink.mono(11, .semibold))
                                                .foregroundColor(color(item.kind))
                                                .frame(width: 16)
                                            Text(item.title)
                                                .font(Ink.sans(13))
                                                .foregroundColor(Ink.ink)
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(item.line)")
                                                .font(Ink.mono(10))
                                                .foregroundColor(Ink.inkFaint)
                                        }
                                        .padding(.leading, 12 + CGFloat(item.depth) * 12)
                                        .padding(.trailing, 14)
                                        .padding(.vertical, 8)
                                        .background(item.kind == .mark ? Ink.fog.opacity(0.35) : Color.clear)
                                    }
                                    .buttonStyle(InkPlainButtonStyle())
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                }
            }
            .navigationTitle("大纲")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func color(_ kind: OutlineKind) -> Color {
        switch kind {
        case .type: return Ink.seal
        case .function: return Ink.jade
        case .mark: return Ink.gold
        case .property: return Ink.inkSoft
        }
    }
}

// MARK: - 片段

struct SnippetSheet: View {
    var onInsert: (CodeSnippet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var snippets: [CodeSnippet] { SnippetLibrary.snippets(matching: query) }

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundColor(Ink.inkFaint)
                            TextField("搜片段，例如 keychain / sheet / 打包", text: $query)
                                .font(Ink.sans(12))
                                .textInputAutocapitalization(.never)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Ink.card))

                        ForEach(snippets) { snippet in
                            Button {
                                onInsert(snippet)
                                dismiss()
                            } label: {
                                InkCard(padding: 12, cornerRadius: 14) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(snippet.title)
                                                .font(Ink.sans(13, .medium))
                                                .foregroundColor(Ink.ink)
                                            Spacer()
                                            Text(snippet.language)
                                                .font(Ink.mono(9))
                                                .foregroundColor(Ink.inkFaint)
                                        }
                                        Text(snippet.subtitle)
                                            .font(Ink.sans(11))
                                            .foregroundColor(Ink.inkSoft)
                                        Text(snippet.code.split(separator: "\n").prefix(2).joined(separator: "\n"))
                                            .font(Ink.mono(9))
                                            .foregroundColor(Ink.inkFaint)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .buttonStyle(InkPlainButtonStyle())
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("代码片段")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
