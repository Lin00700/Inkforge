import Foundation

// 墨码 InkForge · Linux 核心逻辑单元测试（Swift 6.0.3）
// 只覆盖不依赖 SwiftUI / UIKit / Security 的纯逻辑，iOS 上同一份代码参与编译。

var passed = 0
var failed = 0
var failures: [String] = []

func expect(_ condition: Bool, _ name: String, detail: String = "") {
    if condition {
        passed += 1
    } else {
        failed += 1
        failures.append("✗ \(name)\(detail.isEmpty ? "" : "  → \(detail)")")
        print("✗ \(name)\(detail.isEmpty ? "" : "  → \(detail)")")
    }
}

func expectEqual<T: Equatable>(_ a: T, _ b: T, _ name: String) {
    expect(a == b, name, detail: "期望 \(b)，实际 \(a)")
}

func section(_ name: String) {
    print("\n== \(name) ==")
}

// MARK: - RepoParser

section("仓库地址解析")
expectEqual(RepoParser.repo(from: "Lin00700/Inkforge")?.fullName, "Lin00700/Inkforge", "owner/repo")
expectEqual(RepoParser.repo(from: "https://github.com/Lin00700/Inkforge.git")?.name, "Inkforge", "HTTPS + .git")
expectEqual(RepoParser.repo(from: "https://github.com/Lin00700/Inkforge/blob/main/Sources/App.swift")?.owner, "Lin00700", "blob 链接取 owner")
expectEqual(RepoParser.repo(from: "git@github.com:Lin00700/Inkforge.git")?.name, "Inkforge", "SSH 地址")
expect(RepoParser.repo(from: "不是仓库地址") == nil, "无效输入返回 nil")
let location = RepoParser.fileLocation(from: "https://github.com/Lin00700/Inkforge/blob/main/InkForge/Sources/App.swift")
expectEqual(location?.branch, "main", "解析分支")
expectEqual(location?.path, "InkForge/Sources/App.swift", "解析文件路径")
expectEqual(location?.repo.name, "Inkforge", "解析仓库名")

section("路径工具")
expectEqual(PathTools.parent(of: "Sources/Views/Home.swift"), "Sources/Views", "父路径")
expectEqual(PathTools.parent(of: "README.md"), "", "根目录父路径为空")
expectEqual(PathTools.normalize("Sources/./Views/../App.swift"), "Sources/App.swift", "路径规范化")
expect(PathTools.isEditable("Sources/App.swift"), "swift 可编辑")
expect(!PathTools.isEditable("Assets/icon.png"), "png 不可编辑")
expectEqual(PathTools.fileName(of: "a/b/c.yml"), "c.yml", "取文件名")

// MARK: - SHA256

section("SHA-256")
expectEqual(SHA256.hex(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "空数据摘要")
expectEqual(SHA256.hex(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "abc 摘要")
expectEqual(SHA256.hex(Data("The quick brown fox jumps over the lazy dog".utf8)),
            "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592", "长句摘要")

// MARK: - 语法着色

section("语法着色")
let swiftCode = """
// 入口
import SwiftUI

@main
struct InkApp: App {
    let title = "墨码"
    var count: Int = 42
}
"""
let tokens = CodeHighlighter.tokens(in: swiftCode, language: .swift)
let ns = swiftCode as NSString
func tokenText(_ token: CodeToken) -> String { ns.substring(with: token.range) }
expect(tokens.contains { tokenText($0) == "struct" && $0.kind == .keyword }, "struct 识别为关键字")
expect(tokens.contains { tokenText($0) == "SwiftUI" && $0.kind == .type }, "SwiftUI 识别为类型")
expect(tokens.contains { tokenText($0) == "\"墨码\"" && $0.kind == .string }, "字符串识别")
expect(tokens.contains { tokenText($0) == "// 入口" && $0.kind == .comment }, "注释识别")
expect(tokens.contains { tokenText($0) == "@main" && $0.kind == .attribute }, "属性识别")
expect(tokens.contains { tokenText($0) == "42" && $0.kind == .number }, "数字识别")
for token in tokens {
    expect(token.range.location >= 0 && token.range.location + token.range.length <= ns.length, "着色范围不越界")
}

let yaml = """
name: Build IPA
on:
  push:
    branches: [main]
"""
let yamlTokens = CodeHighlighter.tokens(in: yaml, language: .yaml)
let yamlNS = yaml as NSString
expect(yamlTokens.contains { yamlNS.substring(with: $0.range) == "name" && $0.kind == .key }, "YAML 键识别")
let json = "{\"ok\": true, \"count\": 3}"
let jsonTokens = CodeHighlighter.tokens(in: json, language: .json)
let jsonNS = json as NSString
expect(jsonTokens.contains { jsonNS.substring(with: $0.range) == "\"ok\"" && $0.kind == .key }, "JSON 键识别")
expect(CodeHighlighter.tokens(in: "纯文本", language: .plain).isEmpty, "纯文本不着色")

// MARK: - 大纲

section("代码大纲")
let outlineSource = """
import SwiftUI

// MARK: - 入口
@main
struct DemoApp: App {
    var body: some Scene { WindowGroup { Text("hi") } }
}

final class Store: ObservableObject {
    // MARK: 数据
    func load() async {
        print("load")
    }

    private func helper(value: Int) -> String {
        return "\\(value)"
    }
}

extension Store {
    func extra() {}
}

enum Mode {
    case a
}
"""
let outline = OutlineParser.items(in: outlineSource)
expectEqual(outline.filter { $0.kind == .mark }.count, 2, "两个 MARK")
expect(outline.contains { $0.title.hasPrefix("DemoApp") && $0.line == 5 }, "struct 行号")
expect(outline.contains { $0.title == "load()" }, "func 名称")
expect(outline.contains { $0.title == "helper(value: Int) -> String()" } == false, "带参数的签名不误判")
expect(outline.contains { $0.title == "extra()" }, "extension 内函数")
expect(outline.contains { $0.title.hasPrefix("Mode") }, "enum 识别")
expectEqual(OutlineParser.lineNumber(in: outlineSource, utf16Offset: 0), 1, "光标行号 1")
let midOffset = (outlineSource as NSString).range(of: "func load").location
expectEqual(OutlineParser.lineNumber(in: outlineSource, utf16Offset: midOffset), 11, "光标行号定位")
let offset = OutlineParser.offset(in: outlineSource, line: 11)
expectEqual(OutlineParser.lineNumber(in: outlineSource, utf16Offset: offset), 11, "行号与偏移互逆")

// MARK: - 行级差异

section("行级差异")
let oldText = "line1\nline2\nline3\nline4"
let newText = "line1\nline2 changed\nline3\nline4\nline5"
let diff = DiffEngine.diff(old: oldText, new: newText)
expectEqual(diff.additions, 2, "新增 2 行")
expectEqual(diff.deletions, 1, "删除 1 行")
expectEqual(diff.lines.filter { $0.kind == .equal }.count, 3, "相同 3 行")
expect(diff.lines.contains { $0.kind == .delete && $0.text == "line2" }, "删除行内容")
expect(diff.lines.contains { $0.kind == .insert && $0.text == "line2 changed" }, "新增行内容")
let unified = DiffEngine.unified(diff, path: "Sources/App.swift")
expect(unified.hasPrefix("--- a/Sources/App.swift"), "unified 文件头")
expect(unified.contains("@@"), "unified hunk 头")
expect(unified.contains("+line5"), "unified 新增标记")
let compact = DiffEngine.compact(diff, context: 1)
expect(compact.contains { $0.text == "line5" }, "紧凑预览包含改动")
expect(!DiffEngine.diff(old: "same", new: "same").hasChanges, "相同内容无改动")
let bigOld = (0..<2000).map { "row\($0)" }.joined(separator: "\n")
let bigNew = bigOld + "\nrow2000"
let bigDiff = DiffEngine.diff(old: bigOld, new: bigNew)
expectEqual(bigDiff.additions, 1, "大文件增量只算 1 行")
expectEqual(bigDiff.deletions, 0, "大文件不误删")

// MARK: - Actions 日志

section("编译日志提取")
let log = """
2026-12-08T00:00:00Z ##[group]Run xcodebuild
/Users/runner/work/Inkforge/Inkforge/InkForge/Sources/Views/EditorView.swift:42:18: error: cannot find 'foo' in scope
/Users/runner/work/Inkforge/Inkforge/InkForge/Sources/App.swift:7:9: warning: unused variable 'x'
/Users/runner/work/Inkforge/Inkforge/InkForge/Sources/Core/ZipReader.swift:10:5: error: cannot find 'foo' in scope
##[error]Process completed with exit code 65.
** BUILD FAILED **
"""
let digest = ActionsLogParser.digest(from: log)
expect(digest.buildFailed, "识别 BUILD FAILED")
expectEqual(digest.issues.count, 3, "报错去重后 3 条")
expect(digest.issues.contains { $0.file == "InkForge/Sources/Views/EditorView.swift" && $0.line == 42 }, "提取文件与行号")
expect(digest.issues.contains { $0.level == "error" && $0.message.contains("Process completed") }, "识别 ##[error]")
let paths = ActionsLogParser.referencedPaths(from: log, repoNames: ["Inkforge"])
expect(paths.contains("InkForge/Sources/Views/EditorView.swift"), "猜出相关源码文件")
let snippet = ActionsLogParser.contextSnippet(from: log, around: digest.issues[0], radius: 1)
expect(snippet.contains("EditorView.swift:42"), "错误上下文包含报错行")

// MARK: - ZIP 与 IPA 验包

section("ZIP / IPA 验包")
let fixturePath = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Tests/fixtures/sample.ipa")
if let ipaData = try? Data(contentsOf: fixturePath) {
    expect(ipaData.count > 500, "示例包已生成")
    if let archive = try? ZipArchive(data: ipaData) {
        expect(archive.entries.count >= 8, "中央目录条目数")
        expect(archive.entries.contains { $0.name == "Payload/InkSample.app/Info.plist" }, "找到 Info.plist")
        if let plistEntry = archive.entry(named: "Payload/InkSample.app/Info.plist"),
           let text = try? archive.text(for: plistEntry) {
            expect(text.contains("CFBundleIdentifier"), "Info.plist 解压成功")
        }
        if let chinese = archive.entry(named: "Payload/InkSample.app/说明.txt") {
            expect((try? archive.text(for: chinese))?.contains("墨码") == true, "UTF-8 文件名条目")
        } else {
            expect(false, "UTF-8 文件名条目", detail: "未找到中文条目")
        }
    } else {
        expect(false, "ZIP 解析", detail: "ZipArchive 初始化失败")
    }

    if let info = try? IPAInspector.inspect(data: ipaData, fileName: "sample.ipa") {
        expectEqual(info.bundleIdentifier, "com.lin.sample.inksample", "Bundle ID")
        expectEqual(info.shortVersion, "1.2.3", "短版本号")
        expectEqual(info.buildVersion, "7", "构建号")
        expectEqual(info.minimumOS, "16.0", "最低系统")
        expectEqual(info.displayName, "墨板", "显示名")
        expectEqual(info.architectures, ["arm64"], "arm64 架构")
        expectEqual(info.extensions.count, 1, "插件数量")
        expectEqual(info.extensions.first?.bundleIdentifier, "com.lin.sample.inksample.widget", "插件 Bundle ID")
        expectEqual(info.sha256.count, 64, "SHA-256 长度")
        expect(info.hasCodeSignature, "识别 _CodeSignature")
        expect(!info.hasProvisioningProfile, "未签名的包没有描述文件")
        expect(info.iconPresent, "识别图标资源")
        expect(info.warnings.contains { $0.contains("mobileprovision") }, "提示未签名")
    } else {
        expect(false, "IPAInspector", detail: "解析失败")
    }
} else {
    expect(false, "示例 IPA 存在", detail: fixturePath.path)
}

// MARK: - 模板与片段

section("工程模板")
let template = ProjectTemplate.files(appName: "Demo", displayName: "演示", bundleID: "com.lin.demo")
expect(template.contains { $0.path == "project.yml" }, "模板包含 project.yml")
expect(template.contains { $0.path == "Sources/App.swift" }, "模板包含 App.swift")
expect(template.contains { $0.path == ".github/workflows/build-ipa.yml" }, "模板包含 workflow")
let projectYML = template.first { $0.path == "project.yml" }?.content ?? ""
expect(projectYML.contains("Demo"), "project.yml 使用工程名")
expect(projectYML.contains("com.lin.demo"), "project.yml 使用 Bundle ID")
expect(projectYML.contains("IPHONEOS_DEPLOYMENT_TARGET: \"16.0\""), "模板最低 iOS 16")
expect(!projectYML.contains("createIntermediateGroups: true"), "不启用会卡死的 createIntermediateGroups")
let workflow = WorkflowTemplate.xcodegen.content(appName: "Demo")
expect(workflow.contains("macos-15-intel"), "workflow 使用 macos-15-intel")
expect(workflow.contains("CODE_SIGNING_ALLOWED=NO"), "workflow 无签名")
expect(workflow.contains("actions/upload-artifact@v4"), "workflow 上传产物")
expect(workflow.contains("softprops/action-gh-release@v2"), "workflow 发布 Release")
expect(workflow.contains("workflow_dispatch"), "workflow 支持手动触发")
let xcodeprojWorkflow = WorkflowTemplate.xcodeProject.content(appName: "Demo")
expect(xcodeprojWorkflow.contains("xcworkspace"), "xcodeproj 模板支持 workspace")
expect(xcodeprojWorkflow.contains("pod install"), "xcodeproj 模板处理 Podfile")
let flutterWorkflow = WorkflowTemplate.flutter.content(appName: "Demo")
expect(flutterWorkflow.contains("flutter build ios --release --no-codesign"), "Flutter 模板无签名构建")
expect(flutterWorkflow.contains("macos-15-intel"), "Flutter 模板同机池")
let samples = ProjectTemplate.sampleFiles()
expect(samples.contains { $0.path.hasSuffix("App.swift") }, "示例工程包含 App.swift")
expect(samples.contains { $0.path.hasSuffix("build-ipa.yml") }, "示例工程包含打包流")

section("代码片段")
expect(!SnippetLibrary.all.isEmpty, "片段库非空")
expectEqual(Set(SnippetLibrary.all.map { $0.id }).count, SnippetLibrary.all.count, "片段 id 唯一")
expect(SnippetLibrary.snippets(matching: "keychain").count >= 1, "搜索 Keychain")
expect(SnippetLibrary.snippets(matching: "打包").count >= 1, "按中文标签搜索")
expect(SnippetLibrary.all.allSatisfy { !$0.code.isEmpty }, "片段都有内容")
expect(SnippetLibrary.all.contains { $0.code.contains("URLSession") }, "包含网络片段")

// MARK: - AI 与格式

section("AI 回复解析")
let reply = "建议这样改：\n```swift\nstruct A {}\n```\n其余不变。"
expectEqual(AIClient.codeBlock(from: reply), "struct A {}", "提取代码块")
expect(AIClient.codeBlock(from: "没有代码") == nil, "无代码块返回 nil")
expectEqual(AIClient.endpoint(from: "https://api.deepseek.com/v1").absoluteString,
            "https://api.deepseek.com/v1/chat/completions", "补全 chat/completions")
expectEqual(AIClient.endpoint(from: "https://api.openai.com/v1/chat/completions").absoluteString,
            "https://api.openai.com/v1/chat/completions", "不重复拼接")
expectEqual(AIClient.endpoint(from: "https://x.example/v1/").absoluteString,
            "https://x.example/v1/chat/completions", "去掉尾斜杠")

section("格式化")
expectEqual(ByteFormatter.text(0), "0 B", "0 字节")
expectEqual(ByteFormatter.text(1024), "1.00 KB", "KB")
expectEqual(ByteFormatter.text(5 * 1024 * 1024), "5.00 MB", "MB")
expectEqual(ByteFormatter.compact(2048), "2K", "紧凑格式")

// MARK: - 本地草稿

section("本地草稿")
let importZipURL = URL(fileURLWithPath: "Tests/fixtures/sample.ipa")
if let data = try? Data(contentsOf: importZipURL) {
    let files = (try? LocalStore.importArchive(data: data, name: "sample.zip")) ?? []
    expect(files.contains { $0.path.hasSuffix("Info.plist") }, "导入 zip 提取文本文件")
    expect(!files.isEmpty, "导入结果非空")
} else {
    expect(false, "导入测试数据", detail: "fixture 缺失")
}
expectEqual(LocalStore.sanitize("  my app/../x "), "my app..x", "草稿名净化")

// MARK: - 结果

print("\n----------------------------------------")
print("通过 \(passed) 项，失败 \(failed) 项")
if failed > 0 {
    print("失败列表：")
    for item in failures { print("  " + item) }
    exit(1)
}
print("全部通过 ✅")
