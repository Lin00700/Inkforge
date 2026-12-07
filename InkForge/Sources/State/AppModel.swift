import Foundation
import SwiftUI
import UIKit

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

@MainActor
final class AppModel: ObservableObject {

    // 账号
    @Published var token: String
    @Published var user: GHUser?
    @Published var scopes: String?
    @Published var verifying = false
    @Published var authError: String?

    // AI
    @Published var aiConfigs: [AIConfig]
    @Published var activeConfigID: String
    @Published var aiTesting = false

    // 外观与编辑
    @Published var appearance: InkAppearance
    @Published var fontSize: CGFloat
    @Published var showLineNumbers: Bool
    @Published var hapticsEnabled: Bool

    // 提示
    @Published var toast: ToastMessage?

    let client: GitHubClient
    let workspace: WorkspaceStore
    let build: BuildStore
    let chat: ChatStore

    private let defaults = UserDefaults.standard
    private var toastTask: Task<Void, Never>?

    static let tokenKey = "github-pat"
    static let configKey = "inkforge.ai.configs"
    static let activeConfigKey = "inkforge.ai.active"
    static let appearanceKey = "inkforge.appearance"
    static let fontSizeKey = "inkforge.fontSize"
    static let lineNumbersKey = "inkforge.lineNumbers"
    static let hapticsKey = "inkforge.haptics"

    init() {
        let savedToken = KeychainStore.read(AppModel.tokenKey) ?? ""
        self.token = savedToken
        self.client = GitHubClient(token: savedToken)

        let configs: [AIConfig]
        if let data = defaults.data(forKey: AppModel.configKey),
           let decoded = try? JSONDecoder().decode([AIConfig].self, from: data),
           !decoded.isEmpty {
            configs = decoded
        } else {
            configs = AppModel.defaultConfigs
        }
        self.aiConfigs = configs
        self.activeConfigID = defaults.string(forKey: AppModel.activeConfigKey) ?? configs[0].id
        self.appearance = InkAppearance(rawValue: defaults.string(forKey: AppModel.appearanceKey) ?? "system") ?? .system
        let storedSize = defaults.double(forKey: AppModel.fontSizeKey)
        self.fontSize = storedSize > 8 ? CGFloat(storedSize) : 14
        self.showLineNumbers = defaults.object(forKey: AppModel.lineNumbersKey) as? Bool ?? true
        self.hapticsEnabled = defaults.object(forKey: AppModel.hapticsKey) as? Bool ?? true

        let workspace = WorkspaceStore()
        let build = BuildStore()
        let chat = ChatStore()
        self.workspace = workspace
        self.build = build
        self.chat = chat
        workspace.app = self
        build.app = self
        chat.app = self
        chat.workspace = workspace
    }

    static let defaultConfigs: [AIConfig] = [
        AIConfig(id: "preset-openai", name: "OpenAI", baseURL: "https://api.openai.com/v1",
                 model: "gpt-4o-mini", keychainKey: "ai-key-openai"),
        AIConfig(id: "preset-deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1",
                 model: "deepseek-chat", keychainKey: "ai-key-deepseek"),
        AIConfig(id: "preset-siliconflow", name: "硅基流动", baseURL: "https://api.siliconflow.cn/v1",
                 model: "Qwen/Qwen2.5-72B-Instruct", keychainKey: "ai-key-siliconflow"),
        AIConfig(id: "preset-openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1",
                 model: "openai/gpt-4o-mini", keychainKey: "ai-key-openrouter"),
        AIConfig(id: "preset-zhipu", name: "智谱 GLM", baseURL: "https://open.bigmodel.cn/api/paas/v4",
                 model: "glm-4-flash", keychainKey: "ai-key-zhipu"),
        AIConfig(id: "preset-custom", name: "自定义", baseURL: "",
                 model: "", keychainKey: "ai-key-custom")
    ]

    // MARK: - 账号

    var isSignedIn: Bool { !token.trimmingCharacters(in: .whitespaces).isEmpty }

    var activeConfig: AIConfig {
        aiConfigs.first { $0.id == activeConfigID } ?? aiConfigs[0]
    }

    var activeAPIKey: String {
        KeychainStore.read(activeConfig.keychainKey) ?? ""
    }

    func saveToken(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        token = trimmed
        _ = KeychainStore.save(trimmed, for: AppModel.tokenKey)
        client.updateToken(trimmed)
        user = nil
        scopes = nil
        authError = nil
    }

    func verifyToken() async {
        guard isSignedIn else {
            authError = "请先填入 GitHub 令牌"
            return
        }
        verifying = true
        authError = nil
        defer { verifying = false }
        do {
            let fetched = try await client.currentUser()
            user = fetched
            _ = await refreshScopes()
            defaults.set(fetched.login, forKey: "inkforge.lastUser")
            showToast("已连接 GitHub：\(fetched.login)")
        } catch {
            authError = error.localizedDescription
        }
    }

    @discardableResult
    private func refreshScopes() async -> Bool {
        // 通过一次轻量请求让 client 捕获 X-OAuth-Scopes 头
        _ = try? await client.repositories(page: 1, perPage: 1)
        scopes = client.lastScopes
        return true
    }

    var scopeList: [String] {
        (scopes ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var hasWorkflowScope: Bool { scopeList.contains("workflow") }

    // MARK: - AI 配置

    func saveAIConfigs() {
        if let data = try? JSONEncoder().encode(aiConfigs) {
            defaults.set(data, forKey: AppModel.configKey)
        }
        defaults.set(activeConfigID, forKey: AppModel.activeConfigKey)
    }

    func updateConfig(_ config: AIConfig) {
        if let index = aiConfigs.firstIndex(where: { $0.id == config.id }) {
            aiConfigs[index] = config
        } else {
            aiConfigs.append(config)
        }
        saveAIConfigs()
    }

    func addConfig() -> AIConfig {
        let config = AIConfig(id: UUID().uuidString, name: "新配置", baseURL: "https://",
                              model: "", keychainKey: "ai-key-" + UUID().uuidString)
        aiConfigs.append(config)
        saveAIConfigs()
        return config
    }

    func deleteConfig(_ config: AIConfig) {
        guard aiConfigs.count > 1 else {
            showToast("至少保留一套 AI 配置", isError: true)
            return
        }
        KeychainStore.delete(config.keychainKey)
        aiConfigs.removeAll { $0.id == config.id }
        if activeConfigID == config.id, let first = aiConfigs.first {
            activeConfigID = first.id
        }
        saveAIConfigs()
    }

    func setActiveConfig(_ id: String) {
        activeConfigID = id
        defaults.set(id, forKey: AppModel.activeConfigKey)
    }

    func apiKey(for config: AIConfig) -> String {
        KeychainStore.read(config.keychainKey) ?? ""
    }

    func saveAPIKey(_ key: String, for config: AIConfig) {
        _ = KeychainStore.save(key, for: config.keychainKey)
    }

    func testAIConfig(_ config: AIConfig) async {
        let key = apiKey(for: config)
        guard !config.baseURL.isEmpty, !config.model.isEmpty else {
            showToast("先填 Base URL 与模型名", isError: true)
            return
        }
        aiTesting = true
        defer { aiTesting = false }
        let client = AIClient(baseURL: config.baseURL, model: config.model, apiKey: key)
        do {
            let reply = try await client.chat(messages: [AIMessage(role: "user", content: "只回复两个字：可用")], maxTokens: 16)
            showToast("\(config.name) 连通正常：\(String(reply.text.prefix(20)))")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    // MARK: - 外观

    func setAppearance(_ value: InkAppearance) {
        appearance = value
        defaults.set(value.rawValue, forKey: AppModel.appearanceKey)
    }

    func setFontSize(_ value: CGFloat) {
        fontSize = min(26, max(10, value))
        defaults.set(Double(fontSize), forKey: AppModel.fontSizeKey)
    }

    func setShowLineNumbers(_ value: Bool) {
        showLineNumbers = value
        defaults.set(value, forKey: AppModel.lineNumbersKey)
    }

    // MARK: - 提示

    func showToast(_ text: String, isError: Bool = false) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toast = ToastMessage(text: text, isError: isError)
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: isError ? 5_000_000_000 : 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeIn(duration: 0.25)) { self?.toast = nil }
            }
        }
    }

    func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
