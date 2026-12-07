# 墨码 InkForge

手机上的 iOS 编程与云端出包工作台：**在 iPhone 上浏览/修改 GitHub 仓库代码 → AI 辅助改代码/修报错 → 触发 GitHub Actions 无签名编译 → 下载并验包 `.ipa` → 分享到全能签安装**。

纯原生 SwiftUI，零第三方依赖，简体中文，水墨风，iOS 16+，arm64。

- Bundle ID：`com.lin.inkforge`
- 版本：`1.0.0`
- 最低系统：iOS 16.0

## 功能

### 代码页签
- GitHub REST API + Personal Access Token（存 Keychain），支持公开/私有仓库、搜索过滤、最近打开。
- 递归目录树、按文件名跨目录过滤、分支切换 / 从当前分支新建分支、最近提交历史与单次提交改动文件。
- 文件编辑：`UITextView` 行号 + 基础语法着色（Swift / YAML / JSON / XML / Markdown）、字号调节、查找定位、未保存标记。
- 键盘上方 Swift 快捷符号栏（`{}` `()` `[]` `<>`、`:`、`->`、`.`、`"`、`//`、Tab 缩进、撤销/重做、收起键盘）。
- 代码片段库（SwiftUI 页面、`@StateObject`、`URLSession`、Keychain、`.gitignore`、三种打包流模板），一键插入光标处。
- 多标签暂存：同时改多个文件，行级 Diff 预览后再用 Git Data API 合成 **一次提交**；失败自动说明冲突。
- 代码大纲：识别 `struct/class/enum/protocol/extension/func/actor` 与 `// MARK:`，点击跳转。
- 全库代码搜索（GitHub Search API）、文件重命名 / 删除 / 新建。
- 「注入打包流」：为已有工程写入 XcodeGen / 已有 xcodeproj / Flutter 三套 `build-ipa.yml` 之一（需 PAT 带 `workflow` 权限，失败给出复制指引）。
- 本地草稿箱：`Documents/Drafts/` 新建完整模板工程、导入 `.swift`/`.txt`/`.zip`，离线也能编辑、大纲、Diff。
- 新建工程向导：手机直接 `POST /user/repos` 建公开/私有仓库并推送完整可编译模板，或给已有空库推模板，或只存本地。

### AI 页签
- OpenAI 兼容接口（Base URL / 模型 / Key 存 Keychain），支持 **多套配置**（OpenAI、DeepSeek、硅基流动、OpenRouter、智谱 GLM、自定义）一键切换与连通性测试。
- 默认不发出任何请求：只有点发送才调用，且只带用户勾选的文件（最多 8 个，跨文件上下文）。
- 多轮对话持久化到 `Documents/AI/chats.json`，可新建/切换/删除会话。
- AI 回复中的代码块可一键预览行级差异并应用到编辑器暂存区。
- 快捷指令：简体中文汉化、修复编译报错、添加新功能、代码安全体检。
- 「Actions 报错急救」：编译失败时提取 `error:` / `fatal:` 与对应源码，一键交给 AI 出修复稿。

### 编译页签
- 读取仓库 workflow，`workflow_dispatch` 一键触发，8 秒轮询最新 Run。
- Run 列表（排队 / 编译中 / 成功 / 失败、耗时、提交摘要、分支），Job 与每一步状态。
- 读取失败 Job 日志（自动解压 GitHub logs zip），提取并高亮 `error:` / `fatal:` / `BUILD FAILED`，支持重新运行 / 取消运行 / 打开网页。
- Artifact 下载（进度条），自动解包出 `.ipa` 存入 `Documents/IPAs/`。
- 历史 Release 列表与 `.ipa` 附件下载。
- 本地 IPA 验包：纯 Swift ZIP + Plist + Mach-O 解析，展示 `CFBundleIdentifier`、`CFBundleShortVersionString`、`CFBundleVersion`、`MinimumOSVersion`、架构（arm64）、内嵌扩展、代码签名痕迹与 **SHA-256**，并给出风险提示；确认后一键分享到全能签。

### 设置页签
- 三档外观：跟随系统 / 宣纸日间 / 夜墨夜间；编辑器字号、行号、触感反馈。
- GitHub PAT 管理与权限核对（`repo` / `workflow` / `read:user`），一键直达创建页。
- 多套 AI 配置增删改与测试。
- 本地 IPA 管理（体积统计、清空）。
- 白话指南：怎么建 PAT、为什么手机必须云端编译、怎么用全能签安装、隐私边界。

## 工程结构

```
InkForge/
  Sources/
    App/        入口与根视图
    Core/       GitHub / AI / 高亮 / 大纲 / Diff / 日志 / ZIP / IPA 验包 / 模板
    Design/     水墨设计系统与 CodeEditorView（行号、着色、键盘符号栏）
    State/      AppModel、WorkspaceStore、BuildStore、ChatStore
    Views/      代码、AI、编译、设置、草稿、新建向导
  Assets.xcassets/
  Info.plist
project.yml               XcodeGen 描述
Tools/make_icon.py        自绘水墨 AppIcon
Tests/                    纯逻辑单元测试（Linux Swift 可跑）
```

## 本地校验

```sh
# 语法
swiftc -parse $(find InkForge/Sources -name '*.swift')

# 核心逻辑单元测试（Linux，无需 UIKit）
./Tests/run-tests.sh
```

测试覆盖：仓库地址解析、路径工具、SHA-256 标准向量、Swift/YAML/JSON 着色、代码大纲与行号映射、行级 Diff 与 unified patch、Actions 日志提取、ZIP 中央目录与 deflate 解压、IPA 验包（Bundle ID/版本/arm64/扩展/SHA-256）、模板与片段库、AI 代码块解析、草稿导入。

## 云端出包

仓库里的 `.github/workflows/build-ipa.yml`：

- `runs-on: macos-15-intel`
- `brew install xcodegen` → `xcodegen generate`
- `xcodebuild ... CODE_SIGNING_ALLOWED=NO`
- 打包 `Payload/*.app` → `InkForge-unsigned.ipa`
- 上传 Artifact + 发布 Release（`build-<run_number>`）

## 安装

1. 在墨码的「编译 → 产物 / 本地 IPA」下载 `.ipa`。
2. 先看验包信息：Bundle ID 应为 `com.lin.inkforge`，版本 `1.0.0 (n)`，最低 iOS 16.0，含 arm64。
3. 分享到全能签，用自己的证书重签（本 App 无扩展，单 target 签名即可）。
4. 安装前删除手机上的旧版本，避免 Bundle ID 冲突。

## 隐私

- GitHub PAT 与 AI Key 只存 iOS Keychain（`AfterFirstUnlock`，仅本机）。
- 没有中间服务器；代码与请求只在你、GitHub、你选择的 AI 接口之间传输。
- AI 不使用时不发请求；日志、草稿、IPA 都在 App 沙盒内，卸载即删除。
