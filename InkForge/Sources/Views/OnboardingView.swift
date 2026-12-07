import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var step = 0
    @State private var tokenInput = ""
    @State private var tokenVisible = false

    struct Feature: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let detail: String
    }

    private let features: [Feature] = [
        Feature(id: "edit", symbol: "chevron.left.forwardslash.chevron.right", title: "随手改代码",
                detail: "浏览任意 GitHub 仓库，带行号、语法着色、大纲跳转和键盘代码符号栏。"),
        Feature(id: "ai", symbol: "sparkles", title: "AI 帮你改",
                detail: "接自己的 OpenAI 兼容接口，跨文件选中上下文，出补丁、修编译错误。"),
        Feature(id: "build", symbol: "hammer", title: "云端出包",
                detail: "触发 GitHub Actions 无签名打包，盯进度、看日志、下载 IPA 验包。"),
        Feature(id: "install", symbol: "checkmark.seal", title: "装进手机",
                detail: "验过 Bundle ID、版本与 arm64 后，直接分享到全能签重签安装。")
    ]

    var body: some View {
        ZStack {
            PaperBackground()
            VStack(spacing: 0) {
                header
                TabView(selection: $step) {
                    welcomePage.tag(0)
                    tokenPage.tag(1)
                    aiPage.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                footer
            }
        }
        .onAppear {
            tokenInput = app.token
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Ink.seal.opacity(0.1)).frame(width: 44, height: 44)
                Text("墨")
                    .font(Ink.serif(22, .semibold))
                    .foregroundColor(Ink.seal)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("墨码 InkForge")
                    .font(Ink.serif(20, .semibold))
                    .foregroundColor(Ink.ink)
                Text("手机上的代码与出包工作台")
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkFaint)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Text("稍后")
                    .font(Ink.sans(13))
                    .foregroundColor(Ink.inkFaint)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private var welcomePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("三步开始")
                    .font(Ink.serif(26, .semibold))
                    .foregroundColor(Ink.ink)
                    .padding(.top, 10)
                Text("不用电脑、不用 Xcode，手机就能完成「改代码 → 云端编译 → 拿到 IPA」。")
                    .font(Ink.sans(14))
                    .foregroundColor(Ink.inkSoft)
                    .lineSpacing(4)

                ForEach(features) { item in
                    InkCard(padding: 14, cornerRadius: 16) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 17, weight: .regular))
                                .foregroundColor(Ink.seal)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(Ink.sans(14, .semibold))
                                    .foregroundColor(Ink.ink)
                                Text(item.detail)
                                    .font(Ink.sans(12))
                                    .foregroundColor(Ink.inkSoft)
                                    .lineSpacing(2)
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 12))
                    Text("令牌和 API Key 只存本机钥匙串，不上传任何服务器。")
                        .font(Ink.sans(11))
                }
                .foregroundColor(Ink.inkFaint)
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    private var tokenPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("连接 GitHub")
                    .font(Ink.serif(24, .semibold))
                    .foregroundColor(Ink.ink)
                    .padding(.top, 10)
                Text("需要一个 Personal Access Token（PAT）。它相当于给墨码的一把专用钥匙，可以随时吊销。")
                    .font(Ink.sans(13))
                    .foregroundColor(Ink.inkSoft)
                    .lineSpacing(3)

                InkCard(padding: 14, cornerRadius: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("第一步")
                                .font(Ink.sans(11, .semibold))
                                .foregroundColor(Ink.seal)
                            Spacer()
                            Link(destination: URL(string: "https://github.com/settings/tokens/new?scopes=repo,workflow,read:user&description=InkForge")!) {
                                HStack(spacing: 4) {
                                    Text("去创建令牌")
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 10))
                                }
                                .font(Ink.sans(12, .medium))
                                .foregroundColor(Ink.seal)
                            }
                        }
                        Text("勾选 repo（读写仓库）和 workflow（推送打包流水线），有效期建议 90 天。")
                            .font(Ink.sans(12))
                            .foregroundColor(Ink.inkSoft)
                        HStack(spacing: 4) {
                            Text("repo").font(Ink.mono(11)).foregroundColor(Ink.jade)
                            Text("workflow").font(Ink.mono(11)).foregroundColor(Ink.jade)
                            Text("read:user").font(Ink.mono(11)).foregroundColor(Ink.jade)
                        }
                    }
                }

                InkCard(padding: 14, cornerRadius: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("第二步：粘贴令牌")
                            .font(Ink.sans(11, .semibold))
                            .foregroundColor(Ink.inkFaint)
                        HStack {
                            Group {
                                if tokenVisible {
                                    TextField("ghp_… 或 github_pat_…", text: $tokenInput)
                                } else {
                                    SecureField("ghp_… 或 github_pat_…", text: $tokenInput)
                                }
                            }
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(Ink.mono(13))
                            Button {
                                tokenVisible.toggle()
                            } label: {
                                Image(systemName: tokenVisible ? "eye.slash" : "eye")
                                    .foregroundColor(Ink.inkFaint)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Ink.fog.opacity(0.5)))

                        HStack(spacing: 10) {
                            Button {
                                Task { await connect() }
                            } label: {
                                HStack(spacing: 6) {
                                    if app.verifying { ProgressView().scaleEffect(0.7) }
                                    Text(app.verifying ? "正在验证…" : "保存并验证")
                                }
                            }
                            .buttonStyle(SealButtonStyle(compact: true))
                            .disabled(app.verifying || tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)

                            if let user = app.user {
                                Label(user.login, systemImage: "checkmark.circle.fill")
                                    .font(Ink.sans(12))
                                    .foregroundColor(Ink.jade)
                            }
                        }
                        if let error = app.authError {
                            Text(error)
                                .font(Ink.sans(11))
                                .foregroundColor(Ink.seal)
                        }
                        if let scopes = app.scopes, !scopes.isEmpty {
                            Text("令牌权限：\(scopes)")
                                .font(Ink.mono(10))
                                .foregroundColor(Ink.inkFaint)
                        }
                    }
                }

                Button {
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "folder")
                        Text("先看看内置示例工程（不需要 GitHub）")
                    }
                }
                .buttonStyle(InkButtonStyle(compact: true))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    private var aiPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("AI 是可选的")
                    .font(Ink.serif(24, .semibold))
                    .foregroundColor(Ink.ink)
                    .padding(.top, 10)
                Text("墨码不捆绑任何 AI，也不会偷偷调用。你填自己的 OpenAI 兼容接口，Key 存在本机钥匙串；不点发送就不会发出任何请求。")
                    .font(Ink.sans(13))
                    .foregroundColor(Ink.inkSoft)
                    .lineSpacing(3)

                ForEach(AIQuickAction.allCases) { action in
                    InkCard(padding: 12, cornerRadius: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: action.symbol)
                                .foregroundColor(Ink.seal)
                                .frame(width: 22)
                            Text(action.title)
                                .font(Ink.sans(13, .medium))
                                .foregroundColor(Ink.ink)
                            Spacer()
                        }
                    }
                }

                Text("稍后可以在「设置 → AI 接口」里添加多套配置并一键切换。")
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.inkFaint)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    private var footer: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<3) { index in
                    Capsule()
                        .fill(index == step ? Ink.seal : Ink.line)
                        .frame(width: index == step ? 20 : 6, height: 6)
                        .animation(.easeOut(duration: 0.2), value: step)
                }
            }
            HStack(spacing: 12) {
                if step > 0 {
                    Button("上一步") { step -= 1 }
                        .buttonStyle(InkButtonStyle(compact: true))
                }
                Spacer()
                if step < 2 {
                    Button(step == 0 ? "连接 GitHub" : "下一步") { step += 1 }
                        .buttonStyle(SealButtonStyle(compact: true))
                } else {
                    Button("完成，开始使用") { dismiss() }
                        .buttonStyle(SealButtonStyle(compact: true))
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 18)
        .padding(.top, 6)
        .background(Ink.paper.opacity(0.92))
    }

    private func connect() async {
        app.saveToken(tokenInput)
        await app.verifyToken()
        if app.user != nil {
            await app.workspace.loadRepositories()
            app.haptic(.medium)
            step = 2
        }
    }
}
