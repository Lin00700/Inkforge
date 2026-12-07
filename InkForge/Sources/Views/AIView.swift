import SwiftUI

struct AIView: View {
    @ObservedObject var chat: ChatStore
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel

    @State private var showContextSheet = false
    @State private var showSessionList = false
    @State private var showConfigPicker = false
    @State private var pendingAction: AIQuickAction?
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                VStack(spacing: 0) {
                    header
                    if !isConfigured {
                        configWarning
                    }
                    Divider().overlay(Ink.line.opacity(0.5))
                    messagesView
                    if let patch = chat.pendingPatch {
                        patchCard(patch)
                    }
                    if let error = chat.errorText {
                        Text(error)
                            .font(Ink.sans(11))
                            .foregroundColor(Ink.seal)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                    }
                    quickActions
                    inputBar
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showContextSheet) {
                ContextSheet(chat: chat, workspace: workspace)
                    .environmentObject(app)
            }
            .sheet(isPresented: $showSessionList) {
                SessionListSheet(chat: chat)
            }
            .sheet(isPresented: $showConfigPicker) {
                ConfigSwitchSheet(app: app)
                    .environmentObject(app)
            }
        }
    }

    private var isConfigured: Bool {
        !app.activeConfig.baseURL.isEmpty && !app.activeConfig.model.isEmpty && !app.activeAPIKey.isEmpty
    }

    // MARK: - 顶部

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Ink.seal.opacity(0.1)).frame(width: 36, height: 36)
                    Image(systemName: "sparkles")
                        .font(.system(size: 15))
                        .foregroundColor(Ink.seal)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("AI 编程助手")
                        .font(Ink.serif(17, .semibold))
                        .foregroundColor(Ink.ink)
                    Button {
                        showConfigPicker = true
                    } label: {
                        HStack(spacing: 3) {
                            Text(app.activeConfig.name)
                            Text("·")
                            Text(app.activeConfig.model.isEmpty ? "未选模型" : app.activeConfig.model)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7))
                        }
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.inkFaint)
                    }
                }
                Spacer()
                Button {
                    showSessionList = true
                } label: {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .foregroundColor(Ink.inkSoft)
                }
                Button {
                    chat.newSession()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .foregroundColor(Ink.inkSoft)
                }
            }

            HStack(spacing: 8) {
                Button {
                    showContextSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                        Text(chat.contextPaths.isEmpty ? "选择上下文文件" : "已选 \(chat.contextPaths.count) 个文件")
                            .font(Ink.sans(11))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7))
                    }
                    .foregroundColor(chat.contextPaths.isEmpty ? Ink.inkSoft : Ink.seal)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Ink.card.opacity(0.85)))
                    .overlay(Capsule().stroke(Ink.line.opacity(0.7), lineWidth: 0.7))
                }
                Text(chat.activeTitle)
                    .font(Ink.sans(10))
                    .foregroundColor(Ink.inkFaint)
                    .lineLimit(1)
                Spacer()
                if chat.isSending {
                    HStack(spacing: 4) {
                        ProgressView().scaleEffect(0.6)
                        Text(chat.statusText)
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var configWarning: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 11))
            Text("还没有可用的 AI 配置：到「设置 → AI 接口」选一套并填 Key。")
                .font(Ink.sans(11))
            Spacer()
            Button("配置") { showConfigPicker = true }
                .font(Ink.sans(11, .medium))
        }
        .foregroundColor(Ink.gold)
        .padding(10)
        .background(Ink.gold.opacity(0.1))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: - 对话

    private var messagesView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if chat.messages.isEmpty {
                        introCard
                    }
                    ForEach(chat.messages) { message in
                        MessageBubble(message: message)
                            .id(message.id)
                    }
                    if chat.isSending {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.7)
                            Text(chat.statusText.isEmpty ? "思考中…" : chat.statusText)
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.inkFaint)
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .onChange(of: chat.messages.count) { _ in
                if let last = chat.messages.last {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var introCard: some View {
        InkCard(padding: 16, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("让它读懂你的仓库")
                    .font(Ink.serif(16, .semibold))
                    .foregroundColor(Ink.ink)
                Text("先勾选要参考的文件（最多 8 个），再直接说需求。回复里的代码块可以一键预览差异并应用到编辑器。")
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkSoft)
                    .lineSpacing(2)
                HStack(spacing: 6) {
                    Image(systemName: "lock")
                    Text("不点发送就不会发出任何请求；Key 只在本机钥匙串。")
                }
                .font(Ink.sans(10))
                .foregroundColor(Ink.inkFaint)
            }
        }
    }

    private func patchCard(_ patch: SuggestedPatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12))
                    .foregroundColor(Ink.seal)
                Text(patch.summary)
                    .font(Ink.sans(11, .medium))
                    .foregroundColor(Ink.ink)
                Spacer()
                Button {
                    chat.pendingPatch = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10))
                        .foregroundColor(Ink.inkFaint)
                }
            }
            let diff = DiffEngine.diff(old: patch.original, new: patch.suggested)
            Text("\(patch.path) · \(diff.summary)")
                .font(Ink.mono(9))
                .foregroundColor(Ink.inkFaint)
            HStack(spacing: 10) {
                NavigationLink {
                    FileDiffView(title: PathTools.fileName(of: patch.path), old: patch.original, new: patch.suggested)
                } label: {
                    Text("看差异")
                }
                .buttonStyle(InkButtonStyle(compact: true))

                Button("应用到编辑器") {
                    chat.applyPendingPatch()
                }
                .buttonStyle(SealButtonStyle(compact: true))
                Spacer()
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Ink.card)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.seal.opacity(0.3), lineWidth: 0.8))
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    // MARK: - 快捷指令

    private var quickActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AIQuickAction.allCases) { action in
                    Button {
                        handle(action)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: action.symbol)
                                .font(.system(size: 10))
                            Text(action.title)
                                .font(Ink.sans(11))
                        }
                        .foregroundColor(pendingAction == action ? .white : Ink.inkSoft)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(pendingAction == action ? Ink.seal : Ink.card.opacity(0.9))
                        )
                        .overlay(Capsule().stroke(Ink.line.opacity(0.7), lineWidth: 0.7))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    private func handle(_ action: AIQuickAction) {
        app.haptic()
        if action == .addFeature {
            pendingAction = .addFeature
            inputFocused = true
            return
        }
        pendingAction = nil
        Task {
            await chat.send("请按下面的要求处理上面勾选的上下文。", quickAction: action)
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if chat.input.isEmpty {
                    Text(pendingAction == .addFeature ? "描述要加的功能，例如「加一个深色模式开关」" : "说点什么，例如「帮我修这个编译报错」")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkFaint)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
                TextField("", text: $chat.input, axis: .vertical)
                    .font(Ink.sans(13))
                    .lineLimit(1...5)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .focused($inputFocused)
            }
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Ink.card)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.line.opacity(0.8), lineWidth: 0.8))
            )

            Button {
                let text = chat.input
                let action = pendingAction
                pendingAction = nil
                inputFocused = false
                Task {
                    await chat.send(text, quickAction: action)
                }
            } label: {
                Image(systemName: chat.isSending ? "hourglass" : "arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(chat.isSending ? Ink.inkFaint : Ink.seal))
            }
            .disabled(chat.isSending || chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .padding(.top, 4)
    }
}

// MARK: - 气泡

struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool { message.role == "user" }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                if !message.contextFiles.isEmpty && isUser {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                        Text(message.contextFiles.map { PathTools.fileName(of: $0) }.joined(separator: "、"))
                            .lineLimit(1)
                    }
                    .font(Ink.sans(9))
                    .foregroundColor(isUser ? Color.white.opacity(0.75) : Ink.inkFaint)
                }
                let segments = Self.segments(of: message.content)
                ForEach(segments.indices, id: \.self) { index in
                    let segment = segments[index]
                    if segment.isCode {
                        Text(segment.text)
                            .font(Ink.mono(10.5))
                            .foregroundColor(Ink.ink)
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Ink.fog.opacity(0.6)))
                    } else {
                        Text(segment.text)
                            .font(Ink.sans(13))
                            .foregroundColor(isUser ? .white : Ink.ink)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                }
                Text(DateText.clock(message.date))
                    .font(Ink.sans(8))
                    .foregroundColor(isUser ? Color.white.opacity(0.6) : Ink.inkFaint)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(isUser ? Ink.seal : Ink.card)
            )
            if !isUser { Spacer(minLength: 20) }
        }
    }

    struct Segment {
        let text: String
        let isCode: Bool
    }

    static func segments(of content: String) -> [Segment] {
        var result: [Segment] = []
        let parts = content.components(separatedBy: "```")
        for (index, part) in parts.enumerated() {
            var text = part
            if index % 2 == 1 {
                // 去掉语言标记行
                if let newline = text.firstIndex(of: "\n") {
                    text = String(text[text.index(after: newline)...])
                }
                if !text.isEmpty {
                    result.append(Segment(text: text, isCode: true))
                }
            } else {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    result.append(Segment(text: trimmed, isCode: false))
                }
            }
        }
        return result
    }
}

// MARK: - 上下文选择

struct ContextSheet: View {
    @ObservedObject var chat: ChatStore
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""

    private var paths: [String] {
        let all = chat.availableContextPaths()
        let query = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return all }
        return all.filter { $0.lowercased().contains(query) }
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
                        TextField("搜索文件名", text: $filter)
                            .font(Ink.sans(12))
                            .textInputAutocapitalization(.never)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Ink.card))
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(paths, id: \.self) { path in
                                Button {
                                    chat.toggleContext(path)
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: chat.contextPaths.contains(path) ? "checkmark.square.fill" : "square")
                                            .foregroundColor(chat.contextPaths.contains(path) ? Ink.seal : Ink.inkFaint)
                                        Text(path)
                                            .font(Ink.mono(11))
                                            .foregroundColor(Ink.ink)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                                }
                                .buttonStyle(InkPlainButtonStyle())
                            }
                            if paths.isEmpty {
                                EmptyStateView(symbol: "doc", title: "还没有可选文件",
                                               message: "先在「代码」里打开一个仓库或草稿。")
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
            .navigationTitle("选择上下文（\(chat.contextPaths.count)/8）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("清空") { chat.clearContext() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct SessionListSheet: View {
    @ObservedObject var chat: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(chat.sessions) { session in
                            Button {
                                chat.activeSessionID = session.id
                                dismiss()
                            } label: {
                                InkCard(padding: 12, cornerRadius: 14) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(session.title)
                                                .font(Ink.sans(13, .medium))
                                                .foregroundColor(Ink.ink)
                                                .lineLimit(1)
                                            Text("\(session.messages.count) 条 · \(DateText.relative(session.updatedAt))")
                                                .font(Ink.sans(10))
                                                .foregroundColor(Ink.inkFaint)
                                        }
                                        Spacer()
                                        if session.id == chat.activeSessionID {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(Ink.seal)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(InkPlainButtonStyle())
                            .contextMenu {
                                Button(role: .destructive) {
                                    chat.deleteSession(session.id)
                                } label: { Label("删除对话", systemImage: "trash") }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("对话历史")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        chat.newSession()
                        dismiss()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }
}

struct ConfigSwitchSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(app.aiConfigs) { config in
                            Button {
                                app.setActiveConfig(config.id)
                                dismiss()
                            } label: {
                                InkCard(padding: 12, cornerRadius: 14) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(config.name)
                                                .font(Ink.sans(13, .medium))
                                                .foregroundColor(Ink.ink)
                                            Text("\(config.model) · \(config.baseURL)")
                                                .font(Ink.mono(9))
                                                .foregroundColor(Ink.inkFaint)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if config.id == app.activeConfigID {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(Ink.seal)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(InkPlainButtonStyle())
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("切换 AI 配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
