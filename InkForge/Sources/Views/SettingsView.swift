import SwiftUI

struct SettingsView: View {
    @ObservedObject var app: AppModel
    @ObservedObject var build: BuildStore
    var showsDone: Bool = false
    @Environment(\.dismiss) private var dismiss

    @State private var tokenDraft = ""
    @State private var tokenVisible = false
    @State private var editingConfig: AIConfig?
    @State private var showAddConfig = false
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        appearanceSection
                        editorSection
                        githubSection
                        aiSection
                        ipaSection
                        guideSection
                        aboutSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
            }
            .sheet(item: $editingConfig) { config in
                ConfigEditorSheet(app: app, config: config)
            }
            .onAppear {
                tokenDraft = app.token
            }
            .alert("清空本地 IPA？", isPresented: $showClearConfirm) {
                Button("清空", role: .destructive) { build.clearAllIPAs() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会删除 Documents/IPAs 里的全部文件，共 \(ByteFormatter.text(LocalStore.ipaSize()))。")
            }
        }
    }

    // MARK: - 外观

    private var appearanceSection: some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 12) {
                InkSectionHeader(title: "外观", subtitle: "深夜写代码用夜墨，白天用宣纸")
                Picker("外观", selection: Binding(
                    get: { app.appearance },
                    set: { app.setAppearance($0) }
                )) {
                    ForEach(InkAppearance.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("编辑器字号")
                            .font(Ink.sans(12))
                            .foregroundColor(Ink.inkSoft)
                        Spacer()
                        Text("\(Int(app.fontSize)) pt")
                            .font(Ink.mono(11))
                            .foregroundColor(Ink.inkFaint)
                    }
                    Slider(value: Binding(
                        get: { Double(app.fontSize) },
                        set: { app.setFontSize(CGFloat($0)) }
                    ), in: 10...24, step: 1)
                    .tint(Ink.seal)
                }

                Toggle(isOn: Binding(
                    get: { app.showLineNumbers },
                    set: { app.setShowLineNumbers($0) }
                )) {
                    Text("显示行号")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkSoft)
                }
                .tint(Ink.seal)

                Toggle(isOn: Binding(
                    get: { app.hapticsEnabled },
                    set: {
                        app.hapticsEnabled = $0
                        UserDefaults.standard.set($0, forKey: AppModel.hapticsKey)
                    }
                )) {
                    Text("轻触反馈")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkSoft)
                }
                .tint(Ink.seal)
            }
        }
    }

    // MARK: - 编辑器

    private var editorSection: some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                InkSectionHeader(title: "编辑器")
                settingRow("键盘符号栏", "括号、箭头、缩进、撤销都在键盘上方")
                settingRow("代码片段", "\(SnippetLibrary.all.count) 个常用片段，一键插入光标处")
                settingRow("大纲跳转", "自动识别 struct / class / func / MARK")
                settingRow("行级 Diff", "提交前先看清 + / − 再推送")
            }
        }
    }

    private func settingRow(_ title: String, _ subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(Ink.seal.opacity(0.5)).frame(width: 4, height: 4).padding(.top, 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Ink.sans(12, .medium))
                    .foregroundColor(Ink.ink)
                Text(subtitle)
                    .font(Ink.sans(10))
                    .foregroundColor(Ink.inkFaint)
            }
        }
    }

    // MARK: - GitHub

    private var githubSection: some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    InkSectionHeader(title: "GitHub 连接")
                    Spacer()
                    if let user = app.user {
                        StatusPill(text: user.login, color: Ink.jade)
                    } else if app.isSignedIn {
                        StatusPill(text: "待验证", color: Ink.gold)
                    }
                }

                HStack(spacing: 8) {
                    Group {
                        if tokenVisible {
                            TextField("ghp_… 或 github_pat_…", text: $tokenDraft)
                        } else {
                            SecureField("ghp_… 或 github_pat_…", text: $tokenDraft)
                        }
                    }
                    .font(Ink.mono(11))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    Button {
                        tokenVisible.toggle()
                    } label: {
                        Image(systemName: tokenVisible ? "eye.slash" : "eye")
                            .font(.system(size: 12))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 10).fill(Ink.fog.opacity(0.45)))

                HStack(spacing: 10) {
                    Button(app.verifying ? "验证中…" : "保存并验证") {
                        app.saveToken(tokenDraft)
                        Task { await app.verifyToken() }
                    }
                    .buttonStyle(SealButtonStyle(compact: true))
                    .disabled(app.verifying)

                    if app.isSignedIn {
                        Button("断开") {
                            app.saveToken("")
                            tokenDraft = ""
                            app.showToast("已清除本机令牌")
                        }
                        .buttonStyle(InkButtonStyle(compact: true))
                    }
                    Spacer()
                    Link(destination: URL(string: "https://github.com/settings/tokens/new?scopes=repo,workflow,read:user&description=InkForge")!) {
                        Text("新建 PAT")
                            .font(Ink.sans(11))
                            .foregroundColor(Ink.seal)
                    }
                }

                if let error = app.authError {
                    Text(error)
                        .font(Ink.sans(11))
                        .foregroundColor(Ink.seal)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("需要的权限")
                        .font(Ink.sans(10, .medium))
                        .foregroundColor(Ink.inkFaint)
                    ForEach(GitHubClient.requiredScopes) { scope in
                        HStack(alignment: .top, spacing: 6) {
                            Text(scope.id)
                                .font(Ink.mono(10))
                                .foregroundColor(app.scopeList.contains(scope.id) ? Ink.jade : Ink.inkSoft)
                                .frame(width: 70, alignment: .leading)
                            Text(scope.detail)
                                .font(Ink.sans(10))
                                .foregroundColor(Ink.inkFaint)
                        }
                    }
                    if let scopes = app.scopes, !scopes.isEmpty {
                        Text("当前令牌：\(scopes)")
                            .font(Ink.mono(9))
                            .foregroundColor(Ink.inkFaint)
                            .padding(.top, 2)
                    }
                    if app.isSignedIn && !app.hasWorkflowScope {
                        Text("缺少 workflow 权限时无法直接推送打包流，但仍可读仓库、改代码。")
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.gold)
                    }
                }
            }
        }
    }

    // MARK: - AI

    private var aiSection: some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    InkSectionHeader(title: "AI 接口", subtitle: "多套配置一键切换，Key 存本机钥匙串")
                    Spacer()
                    Button {
                        let config = app.addConfig()
                        editingConfig = config
                    } label: {
                        Image(systemName: "plus.circle")
                            .foregroundColor(Ink.seal)
                    }
                }

                ForEach(app.aiConfigs) { config in
                    HStack(alignment: .top, spacing: 8) {
                        Button {
                            app.setActiveConfig(config.id)
                        } label: {
                            Image(systemName: config.id == app.activeConfigID ? "largecircle.fill.circle" : "circle")
                                .foregroundColor(config.id == app.activeConfigID ? Ink.seal : Ink.inkFaint)
                                .font(.system(size: 13))
                        }
                        .buttonStyle(InkPlainButtonStyle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(config.name)
                                .font(Ink.sans(12, .medium))
                                .foregroundColor(Ink.ink)
                            Text(config.model.isEmpty ? "未填模型" : config.model)
                                .font(Ink.mono(9))
                                .foregroundColor(Ink.inkFaint)
                                .lineLimit(1)
                            if !config.baseURL.isEmpty {
                                Text(config.baseURL)
                                    .font(Ink.mono(8))
                                    .foregroundColor(Ink.inkFaint)
                                    .lineLimit(1)
                            }
                            Text(app.apiKey(for: config).isEmpty ? "未填 Key" : "Key \(KeychainStore.masked(app.apiKey(for: config)))")
                                .font(Ink.sans(8))
                                .foregroundColor(app.apiKey(for: config).isEmpty ? Ink.gold : Ink.jade)
                        }
                        Spacer()
                        Button {
                            editingConfig = config
                        } label: {
                            Text("编辑")
                                .font(Ink.sans(10))
                                .foregroundColor(Ink.seal)
                        }
                        Button {
                            Task { await app.testAIConfig(config) }
                        } label: {
                            Text(app.aiTesting ? "…" : "测")
                                .font(Ink.sans(10))
                                .foregroundColor(Ink.inkSoft)
                        }
                        .disabled(app.aiTesting)
                    }
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(config.id == app.activeConfigID ? Ink.seal.opacity(0.06) : Ink.fog.opacity(0.25))
                    )
                }

                Text("常用平台：OpenAI、DeepSeek、硅基流动、OpenRouter、智谱 GLM；自定义接口只要兼容 /chat/completions 即可。")
                    .font(Ink.sans(9))
                    .foregroundColor(Ink.inkFaint)
            }
        }
    }

    // MARK: - IPA

    private var ipaSection: some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                InkSectionHeader(title: "本地 IPA", subtitle: "\(build.localIPAs.count) 个 · \(ByteFormatter.text(LocalStore.ipaSize()))")
                Text("位置：Documents/IPAs，可在「文件」App 里查看。分享给全能签前先看一眼验包结果。")
                    .font(Ink.sans(10))
                    .foregroundColor(Ink.inkFaint)
                HStack(spacing: 10) {
                    Button("刷新") { build.reloadLocalIPAs() }
                        .buttonStyle(InkButtonStyle(compact: true))
                    Button("清空") { showClearConfirm = true }
                        .buttonStyle(InkButtonStyle(compact: true))
                        .disabled(build.localIPAs.isEmpty)
                    Spacer()
                }
            }
        }
    }

    // MARK: - 指南

    private var guideSection: some View {
        InkCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 4) {
                InkSectionHeader(title: "白话指南")
                DisclosureGroup {
                    guideText("""
                    1. 打开 github.com/settings/tokens/new（上面的「新建 PAT」）。
                    2. Note 随便写；Expiration 选 90 天或更久。
                    3. 勾选 repo（读写仓库）与 workflow（推送打包流水线）。
                    4. 生成后复制 ghp_ 开头的一串，回到这里粘贴并验证。
                    令牌只存在本机钥匙串，不会上传；不用时随时吊销。
                    """)
                } label: {
                    guideLabel("怎么建 GitHub 令牌")
                }
                DisclosureGroup {
                    guideText("""
                    iPhone 上没有 Xcode，也不能直接跑 xcodebuild，所以墨码把编译交给 GitHub Actions 的 macOS 机器：
                    1. 仓库里放一个 .github/workflows/build-ipa.yml。
                    2. 墨码调用 workflow_dispatch 触发它。
                    3. 云端用 XcodeGen 生成工程、无签名编译、打成 Payload/*.ipa。
                    4. 成功后作为 Artifact 和 Release 附件传回来。
                    模板已经配好 macos-15-intel，免费额度也能出包。
                    """)
                } label: {
                    guideLabel("为什么必须云端编译")
                }
                DisclosureGroup {
                    guideText("""
                    1. 在「编译 → 本地 IPA」下载或导入 .ipa，先看验包：Bundle ID、版本、最低系统、arm64。
                    2. 点「分享」，选全能签（或存到「文件」再导入）。
                    3. 全能签里选自己的证书重签；有扩展的包（如键盘）要一起签。
                    4. 安装前先删掉手机上的同名旧版本，避免 Bundle ID 冲突。
                    未签名的包不能直接安装，必须重签，这是 iOS 的限制。
                    """)
                } label: {
                    guideLabel("怎么用全能签安装")
                }
                DisclosureGroup {
                    guideText("""
                    • GitHub PAT 与 AI Key 都只存 Keychain（AfterFirstUnlock，仅本机）。
                    • AI 默认不请求：只有点发送才发，且只带勾选的文件。
                    • 下载的 IPA 存沙盒 Documents，卸载 App 即删除。
                    • 代码只在你和 GitHub 之间传输，墨码没有中间服务器。
                    """)
                } label: {
                    guideLabel("安全与隐私")
                }
            }
        }
    }

    private func guideLabel(_ text: String) -> some View {
        Text(text)
            .font(Ink.sans(12, .medium))
            .foregroundColor(Ink.ink)
            .padding(.vertical, 6)
    }

    private func guideText(_ text: String) -> some View {
        Text(text)
            .font(Ink.sans(11))
            .foregroundColor(Ink.inkSoft)
            .lineSpacing(3)
            .padding(.vertical, 6)
    }

    private var aboutSection: some View {
        VStack(spacing: 6) {
            Text("墨码 InkForge 1.0.0")
                .font(Ink.serif(13, .medium))
                .foregroundColor(Ink.inkSoft)
            Text("纯 SwiftUI · 零第三方依赖 · iOS 16+ · 简体中文")
                .font(Ink.sans(10))
                .foregroundColor(Ink.inkFaint)
            Text("Bundle ID com.lin.inkforge")
                .font(Ink.mono(9))
                .foregroundColor(Ink.inkFaint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }
}

// MARK: - AI 配置编辑

struct ConfigEditorSheet: View {
    @ObservedObject var app: AppModel
    let config: AIConfig
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var baseURL = ""
    @State private var model = ""
    @State private var key = ""

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        InkCard(padding: 14, cornerRadius: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                field("名称", $name, "例如 我的 DeepSeek")
                                field("Base URL", $baseURL, "https://api.deepseek.com/v1", mono: true)
                                field("模型", $model, "deepseek-chat", mono: true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("API Key")
                                        .font(Ink.sans(10))
                                        .foregroundColor(Ink.inkFaint)
                                    SecureField("sk-…", text: $key)
                                        .font(Ink.mono(11))
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("从常用平台填入")
                                .font(Ink.sans(11, .medium))
                                .foregroundColor(Ink.inkFaint)
                            ForEach(AppModel.defaultConfigs.filter { $0.id.hasPrefix("preset-") && $0.id != "preset-custom" }) { preset in
                                Button {
                                    name = preset.name
                                    baseURL = preset.baseURL
                                    model = preset.model
                                } label: {
                                    HStack {
                                        Text(preset.name)
                                            .font(Ink.sans(12))
                                            .foregroundColor(Ink.ink)
                                        Spacer()
                                        Text(preset.model)
                                            .font(Ink.mono(9))
                                            .foregroundColor(Ink.inkFaint)
                                    }
                                    .padding(9)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(Ink.card.opacity(0.8)))
                                }
                                .buttonStyle(InkPlainButtonStyle())
                            }
                        }

                        Button(role: .destructive) {
                            app.deleteConfig(config)
                            dismiss()
                        } label: {
                            Text("删除这套配置")
                                .font(Ink.sans(12))
                        }
                        .padding(.top, 6)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("AI 配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var updated = config
                        updated.name = name.isEmpty ? "未命名" : name
                        updated.baseURL = baseURL.trimmingCharacters(in: .whitespaces)
                        updated.model = model.trimmingCharacters(in: .whitespaces)
                        app.updateConfig(updated)
                        app.saveAPIKey(key, for: updated)
                        app.showToast("已保存 \(updated.name)")
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = config.name
                baseURL = config.baseURL
                model = config.model
                key = app.apiKey(for: config)
            }
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ placeholder: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Ink.sans(10))
                .foregroundColor(Ink.inkFaint)
            TextField(placeholder, text: text)
                .font(mono ? Ink.mono(11) : Ink.sans(13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }
}
