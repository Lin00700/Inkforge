import Foundation

struct CodeSnippet: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let language: String
    let code: String
    let tags: [String]
}

enum SnippetLibrary {

    static let all: [CodeSnippet] = swiftUI + networking + storage + workflow + misc

    static func snippets(matching query: String) -> [CodeSnippet] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.title.lowercased().contains(q)
                || $0.subtitle.lowercased().contains(q)
                || $0.tags.contains(where: { $0.lowercased().contains(q) })
        }
    }

    static let swiftUI: [CodeSnippet] = [
        CodeSnippet(id: "swiftui-page", title: "SwiftUI 页面骨架", subtitle: "NavigationView + 列表 + 空状态", language: "swift", code: """
import SwiftUI

struct PageView: View {
    @State private var items: [String] = []

    var body: some View {
        NavigationView {
            List {
                if items.isEmpty {
                    Text("还没有内容")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(items, id: \\.self) { item in
                        Text(item)
                    }
                    .onDelete { offsets in
                        items.remove(atOffsets: offsets)
                    }
                }
            }
            .navigationTitle("页面")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") { items.append("新条目") }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
""", tags: ["页面", "list", "模板"]),
        CodeSnippet(id: "swiftui-stateobject", title: "@StateObject 数据源", subtitle: "ObservableObject + @Published", language: "swift", code: """
@MainActor
final class Store: ObservableObject {
    @Published private(set) var items: [String] = []
    @Published var isLoading = false

    func load() async {
        isLoading = true
        defer { isLoading = false }
        // 在这里取数据
    }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.append(trimmed)
    }
}

struct StoreView: View {
    @StateObject private var store = Store()

    var body: some View {
        List(store.items, id: \\.self) { Text($0) }
            .task { await store.load() }
    }
}
""", tags: ["状态", "observable", "mvvm"]),
        CodeSnippet(id: "swiftui-sheet", title: "弹出 Sheet", subtitle: "带导航栏的模态页", language: "swift", code: """
.sheet(isPresented: $showSheet) {
    NavigationView {
        List {
            Text("内容")
        }
        .navigationTitle("选择")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("完成") { showSheet = false }
            }
        }
    }
}
""", tags: ["sheet", "modal"]),
        CodeSnippet(id: "swiftui-async", title: "Task + 刷新", subtitle: "async/await 加载与下拉刷新", language: "swift", code: """
.refreshable {
    await load()
}
.task {
    await load()
}

private func load() async {
    do {
        let value = try await service.fetch()
        items = value
    } catch {
        errorText = error.localizedDescription
    }
}
""", tags: ["async", "refresh"])
    ]

    static let networking: [CodeSnippet] = [
        CodeSnippet(id: "urlsession-get", title: "URLSession GET", subtitle: "async/await + 中文错误", language: "swift", code: """
struct Service {
    let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func fetch(_ url: URL, token: String?) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token {
            request.setValue("Bearer \\(token)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            guard (200..<300).contains(http.statusCode) else {
                throw NSError(domain: "Service", code: http.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: "服务器返回 \\(http.statusCode)"])
            }
            return data
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet: throw NSError(domain: "Service", code: -1, userInfo: [NSLocalizedDescriptionKey: "没有网络，检查 Wi-Fi / 蜂窝数据"])
            case .timedOut: throw NSError(domain: "Service", code: -2, userInfo: [NSLocalizedDescriptionKey: "请求超时，稍后重试"])
            case .cannotFindHost: throw NSError(domain: "Service", code: -3, userInfo: [NSLocalizedDescriptionKey: "找不到服务器，检查地址或代理"])
            default: throw error
            }
        }
    }
}
""", tags: ["网络", "urlsession", "async"]),
        CodeSnippet(id: "post-json", title: "POST JSON", subtitle: "编码请求体并解析响应", language: "swift", code: """
struct Payload: Codable {
    let name: String
    let count: Int
}

struct Result: Codable {
    let id: String
}

func post(_ url: URL, body: Payload) async throws -> Result {
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)
    let (data, _) = try await URLSession.shared.data(for: request)
    return try JSONDecoder().decode(Result.self, from: data)
}
""", tags: ["网络", "post", "codable"])
    ]

    static let storage: [CodeSnippet] = [
        CodeSnippet(id: "keychain", title: "Keychain 存密钥", subtitle: "Security 框架读写", language: "swift", code: """
import Security

enum Keychain {
    static func save(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "app",
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "app",
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "app",
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}
""", tags: ["keychain", "安全", "存储"]),
        CodeSnippet(id: "documents", title: "Documents 读写", subtitle: "落盘 JSON / 文件列表", language: "swift", code: """
enum Files {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func folder(_ name: String) throws -> URL {
        let url = documents.appendingPathComponent(name, isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    static func saveJSON<T: Encodable>(_ value: T, name: String) throws {
        let data = try JSONEncoder().encode(value)
        try data.write(to: documents.appendingPathComponent(name), options: .atomic)
    }

    static func loadJSON<T: Decodable>(_ type: T.Type, name: String) throws -> T {
        let data = try Data(contentsOf: documents.appendingPathComponent(name))
        return try JSONDecoder().decode(type, from: data)
    }
}
""", tags: ["文件", "存储", "json"])
    ]

    static let workflow: [CodeSnippet] = [
        CodeSnippet(id: "wf-xcodegen", title: "build-ipa.yml（XcodeGen）", subtitle: "macos-15-intel 无签名出包 + Release", language: "yaml", code: WorkflowTemplate.xcodegenYAML, tags: ["actions", "workflow", "打包"]),
        CodeSnippet(id: "wf-flutter", title: "build-ipa.yml（Flutter）", subtitle: "Flutter 无签名打包", language: "yaml", code: WorkflowTemplate.flutterYAML, tags: ["flutter", "workflow"]),
        CodeSnippet(id: "gitignore", title: ".gitignore（iOS）", subtitle: "Xcode 常用忽略项", language: "text", code: ProjectTemplate.gitignore, tags: ["git"])
    ]

    static let misc: [CodeSnippet] = [
        CodeSnippet(id: "info-plist", title: "Info.plist 片段", subtitle: "显示名 / 版本 / 屏幕方向", language: "xml", code: """
<key>CFBundleDisplayName</key>
<string>我的应用</string>
<key>CFBundleShortVersionString</key>
<string>1.0.0</string>
<key>CFBundleVersion</key>
<string>1</string>
<key>UISupportedInterfaceOrientations</key>
<array>
    <string>UIInterfaceOrientationPortrait</string>
</array>
""", tags: ["plist", "配置"]),
        CodeSnippet(id: "project-yml", title: "project.yml 最小工程", subtitle: "XcodeGen 描述文件", language: "yaml", code: ProjectTemplate.projectYAML(appName: "MyApp", bundleID: "com.lin.myapp"), tags: ["xcodegen", "工程"])
    ]
}
