import Foundation

struct TemplateFile: Equatable {
    let path: String
    let content: String
}

enum WorkflowTemplate: String, CaseIterable, Identifiable {
    case xcodegen
    case xcodeProject
    case flutter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .xcodegen: return "XcodeGen 工程"
        case .xcodeProject: return "已有 .xcodeproj / .xcworkspace"
        case .flutter: return "Flutter iOS"
        }
    }

    var subtitle: String {
        switch self {
        case .xcodegen: return "仓库里只有 project.yml，构建时自动生成工程"
        case .xcodeProject: return "工程文件已提交，直接 xcodebuild"
        case .flutter: return "flutter build ios --no-codesign 后打包"
        }
    }

    var fileName: String {
        switch self {
        case .xcodegen: return ".github/workflows/build-ipa.yml"
        case .xcodeProject: return ".github/workflows/build-ipa.yml"
        case .flutter: return ".github/workflows/build-ipa.yml"
        }
    }

    var note: String {
        switch self {
        case .xcodegen: return "需要仓库根目录有 project.yml；本 App 的一键模板就是这种。"
        case .xcodeProject: return "自动找 .xcworkspace 或 .xcodeproj，存在 Podfile 时先 pod install。"
        case .flutter: return "需要仓库是 Flutter 项目（pubspec.yaml），构建机装 stable 版 Flutter。"
        }
    }

    func content(appName: String) -> String {
        switch self {
        case .xcodegen: return WorkflowTemplate.xcodegenYAML
        case .xcodeProject: return WorkflowTemplate.xcodeprojYAML
        case .flutter: return WorkflowTemplate.flutterYAML
        }
    }

    static let commonHeader = #"""
name: Build unsigned IPA

on:
  push:
    branches: [main]
  workflow_dispatch:

permissions:
  contents: write

"""#

    static let xcodegenYAML: String = commonHeader + #"""
jobs:
  build:
    runs-on: macos-15-intel
    steps:
      - uses: actions/checkout@v4
      - name: Show toolchain
        run: |
          xcodebuild -version
          xcrun --sdk iphoneos --show-sdk-version
      - name: Install XcodeGen
        run: brew install xcodegen
      - name: Generate project
        run: xcodegen generate
      - name: Build (unsigned)
        run: |
          set -o pipefail
          PROJECT=$(ls -d *.xcodeproj | head -1)
          SCHEME=$(xcodebuild -list -project "$PROJECT" -json | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["project"]["schemes"][0])')
          echo "project=$PROJECT scheme=$SCHEME"
          xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
            -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
            CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGNING_IDENTITY="" \
            CURRENT_PROJECT_VERSION=${{ github.run_number }} build 2>&1 | tee build.log
      - name: Show errors
        if: failure()
        run: grep -E "error:" build.log | sort -u | head -80 | while IFS= read -r line; do echo "::error::${line}"; done
      - name: Package IPA
        run: |
          APP=$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name "*.app" | head -1)
          test -d "$APP" || { echo "::error::找不到 .app"; exit 1; }
          rm -rf Payload unsigned.ipa
          mkdir -p Payload
          cp -R "$APP" Payload/
          zip -qry unsigned.ipa Payload
          mv unsigned.ipa "$(basename "$APP" .app)-unsigned.ipa"
          ls -lh *.ipa
          shasum -a 256 *.ipa | tee checksum.txt
      - uses: actions/upload-artifact@v4
        with:
          name: unsigned-ipa
          path: |
            *.ipa
            checksum.txt
          if-no-files-found: error
      - name: Publish Release
        uses: softprops/action-gh-release@v2
        with:
          tag_name: build-${{ github.run_number }}
          name: build ${{ github.run_number }}
          body: |
            未签名 IPA，由墨码 InkForge 模板生成。
            安装前请先删除手机上的旧版本。
          files: |
            *.ipa
            checksum.txt
"""#

    static let xcodeprojYAML: String = commonHeader + #"""
jobs:
  build:
    runs-on: macos-15-intel
    steps:
      - uses: actions/checkout@v4
      - name: Show toolchain
        run: |
          xcodebuild -version
          xcrun --sdk iphoneos --show-sdk-version
      - name: Pods (optional)
        run: |
          if [ -f Podfile ]; then
            pod install --repo-update || pod install
          else
            echo "没有 Podfile，跳过"
          fi
      - name: Build (unsigned)
        run: |
          set -o pipefail
          if ls *.xcworkspace >/dev/null 2>&1; then
            CONTAINER="-workspace $(ls -d *.xcworkspace | head -1)"
          else
            CONTAINER="-project $(ls -d *.xcodeproj | head -1)"
          fi
          SCHEME=$(xcodebuild -list $CONTAINER -json | python3 -c 'import json,sys;d=json.load(sys.stdin);k="workspace" if "workspace" in d else "project";print(d[k]["schemes"][0])')
          echo "container=$CONTAINER scheme=$SCHEME"
          xcodebuild $CONTAINER -scheme "$SCHEME" -configuration Release \
            -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
            CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGNING_IDENTITY="" \
            CURRENT_PROJECT_VERSION=${{ github.run_number }} build 2>&1 | tee build.log
      - name: Show errors
        if: failure()
        run: grep -E "error:" build.log | sort -u | head -80 | while IFS= read -r line; do echo "::error::${line}"; done
      - name: Package IPA
        run: |
          APP=$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name "*.app" | head -1)
          test -d "$APP" || { echo "::error::找不到 .app"; exit 1; }
          rm -rf Payload unsigned.ipa
          mkdir -p Payload
          cp -R "$APP" Payload/
          zip -qry unsigned.ipa Payload
          mv unsigned.ipa "$(basename "$APP" .app)-unsigned.ipa"
          ls -lh *.ipa
          shasum -a 256 *.ipa | tee checksum.txt
      - uses: actions/upload-artifact@v4
        with:
          name: unsigned-ipa
          path: |
            *.ipa
            checksum.txt
          if-no-files-found: error
      - name: Publish Release
        uses: softprops/action-gh-release@v2
        with:
          tag_name: build-${{ github.run_number }}
          name: build ${{ github.run_number }}
          body: |
            未签名 IPA，由墨码 InkForge 模板生成。
          files: |
            *.ipa
            checksum.txt
"""#

    static let flutterYAML: String = commonHeader + #"""
jobs:
  build:
    runs-on: macos-15-intel
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true
      - name: Flutter doctor
        run: flutter --version && flutter doctor -v | head -40
      - name: Build iOS (no codesign)
        run: |
          flutter pub get
          flutter build ios --release --no-codesign 2>&1 | tee build.log
      - name: Package IPA
        run: |
          APP="build/ios/iphoneos/Runner.app"
          test -d "$APP" || { echo "::error::找不到 Runner.app"; exit 1; }
          rm -rf Payload Flutter-unsigned.ipa
          mkdir -p Payload
          cp -R "$APP" Payload/
          zip -qry Flutter-unsigned.ipa Payload
          ls -lh Flutter-unsigned.ipa
          shasum -a 256 Flutter-unsigned.ipa | tee checksum.txt
      - uses: actions/upload-artifact@v4
        with:
          name: unsigned-ipa
          path: |
            Flutter-unsigned.ipa
            checksum.txt
          if-no-files-found: error
      - name: Publish Release
        uses: softprops/action-gh-release@v2
        with:
          tag_name: build-${{ github.run_number }}
          name: build ${{ github.run_number }}
          body: |
            Flutter 未签名 IPA，由墨码 InkForge 模板生成。
          files: |
            Flutter-unsigned.ipa
            checksum.txt
"""#
}

enum ProjectTemplate {

    /// 「一键新建 IPA 工程」推送的完整可编译模板。
    static func files(appName: String, displayName: String, bundleID: String) -> [TemplateFile] {
        [
            TemplateFile(path: "project.yml", content: projectYAML(appName: appName, bundleID: bundleID)),
            TemplateFile(path: "Sources/App.swift", content: appSwift(displayName: displayName)),
            TemplateFile(path: "Sources/ContentView.swift", content: contentSwift(displayName: displayName)),
            TemplateFile(path: "Info.plist", content: infoPlist(displayName: displayName)),
            TemplateFile(path: "Resources/README.txt", content: "这个文件夹留给图片、字体、JSON 等资源，XcodeGen 会自动打进 App。\n"),
            TemplateFile(path: "README.md", content: readme(appName: appName)),
            TemplateFile(path: WorkflowTemplate.xcodegen.fileName, content: WorkflowTemplate.xcodegenYAML),
            TemplateFile(path: ".gitignore", content: gitignore)
        ]
    }

    static func projectYAML(appName: String, bundleID: String) -> String {
        return #"""
name: \#(appName)
options:
  bundleIdPrefix: com.lin
  deploymentTarget:
    iOS: "16.0"
  createIntermediateGroups: false
settings:
  base:
    SWIFT_VERSION: "5.0"
    IPHONEOS_DEPLOYMENT_TARGET: "16.0"
    DEAD_CODE_STRIPPING: YES
targets:
  \#(appName):
    type: application
    platform: iOS
    sources:
      - path: Sources
      - path: Resources
        buildPhase: resources
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: \#(bundleID)
        INFOPLIST_FILE: Info.plist
        MARKETING_VERSION: "1.0.0"
        CURRENT_PROJECT_VERSION: "1"
        TARGETED_DEVICE_FAMILY: "1"
        CODE_SIGN_STYLE: Manual
        DEVELOPMENT_TEAM: ""
schemes:
  \#(appName):
    build:
      targets:
        \#(appName): all
    run:
      config: Release
"""#
    }

    static func appSwift(displayName: String) -> String {
        return #"""
import SwiftUI

@main
struct TemplateApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var items: [String] = ["在墨码里打开这个文件", "改一行，提交", "点编译拿 IPA"]
    @Published var title: String = "\#(displayName)"

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.append(trimmed)
    }
}
"""#
    }

    static func contentSwift(displayName: String) -> String {
        return #"""
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: AppStore
    @State private var draft: String = ""

    var body: some View {
        NavigationView {
            List {
                Section {
                    Text("这是「\#(displayName)」的起始页面。")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
                Section(header: Text("清单")) {
                    ForEach(store.items, id: \.self) { item in
                        HStack(spacing: 10) {
                            Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                            Text(item)
                        }
                    }
                    .onDelete { indexSet in
                        store.items.remove(atOffsets: indexSet)
                    }
                }
                Section {
                    HStack {
                        TextField("添加一条", text: $draft)
                        Button("加入") {
                            store.add(draft)
                            draft = ""
                        }
                    }
                }
            }
            .navigationTitle(store.title)
        }
        .navigationViewStyle(.stack)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView().environmentObject(AppStore())
    }
}
"""#
    }

    static func infoPlist(displayName: String) -> String {
        return #"""
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>\#(displayName)</string>
	<key>CFBundleExecutable</key>
	<string>$(EXECUTABLE_NAME)</string>
	<key>CFBundleIdentifier</key>
	<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$(PRODUCT_NAME)</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>$(MARKETING_VERSION)</string>
	<key>CFBundleVersion</key>
	<string>$(CURRENT_PROJECT_VERSION)</string>
	<key>LSRequiresIPhoneOS</key>
	<true/>
	<key>MinimumOSVersion</key>
	<string>16.0</string>
	<key>UILaunchScreen</key>
	<dict/>
	<key>UISupportedInterfaceOrientations</key>
	<array>
		<string>UIInterfaceOrientationPortrait</string>
	</array>
</dict>
</plist>
"""#
    }

    static func readme(appName: String) -> String {
        return #"""
# \#(appName)

用「墨码 InkForge」在手机上新建的 SwiftUI 工程模板。

## 怎么出包

1. 在墨码的「编译」页选择本仓库，点「触发编译」。
2. GitHub Actions 会在 `macos-15-intel` 上执行 `xcodegen generate` + 无签名打包。
3. 成功后下载 `*-unsigned.ipa`，用全能签重签安装。

## 本地结构

- `project.yml`：XcodeGen 工程描述
- `Sources/App.swift`：入口与状态
- `Sources/ContentView.swift`：首个页面
- `Info.plist`：App 信息
- `.github/workflows/build-ipa.yml`：云端出包流水线

改代码后直接提交，云端会重新出包。
"""#
    }

    static let gitignore = """
.DS_Store
build/
DerivedData/
*.xcodeproj/xcuserdata/
*.xcworkspace/xcuserdata/
"""

    // MARK: - 内置示例工程

    /// 未连接 GitHub 也能体验的示例工程：带大纲、TODO、Diff 与打包流。
    static func sampleFiles() -> [TemplateFile] {
        [
            TemplateFile(path: "InkSample/project.yml", content: sampleProjectYAML),
            TemplateFile(path: "InkSample/Sources/App.swift", content: sampleAppSwift),
            TemplateFile(path: "InkSample/Sources/InkBoard.swift", content: sampleBoardSwift),
            TemplateFile(path: "InkSample/Sources/InkStore.swift", content: sampleStoreSwift),
            TemplateFile(path: "InkSample/Info.plist", content: infoPlist(displayName: "墨板")),
            TemplateFile(path: "InkSample/.github/workflows/build-ipa.yml", content: WorkflowTemplate.xcodegenYAML),
            TemplateFile(path: "InkSample/README.md", content: "这是墨码内置的示例工程「墨板」。\n\n试着改一行、看大纲、插入片段、比较差异，再到「编译」页了解出包流程。\n")
        ]
    }

    static let sampleProjectYAML = #"""
name: InkSample
options:
  bundleIdPrefix: com.lin.sample
  deploymentTarget:
    iOS: "16.0"
settings:
  base:
    SWIFT_VERSION: "5.0"
    IPHONEOS_DEPLOYMENT_TARGET: "16.0"
targets:
  InkSample:
    type: application
    platform: iOS
    sources:
      - path: Sources
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.lin.sample.inksample
        INFOPLIST_FILE: Info.plist
        MARKETING_VERSION: "1.0.0"
        CURRENT_PROJECT_VERSION: "1"
"""#

    static let sampleAppSwift = #"""
import SwiftUI

// MARK: - 入口

@main
struct InkSampleApp: App {
    @StateObject private var store = InkStore()

    var body: some Scene {
        WindowGroup {
            InkBoard()
                .environmentObject(store)
        }
    }
}

// MARK: - 主题

enum InkPalette {
    static let paper = Color(red: 0.965, green: 0.945, blue: 0.894)
    static let ink = Color(red: 0.102, green: 0.094, blue: 0.082)
    static let seal = Color(red: 0.690, green: 0.227, blue: 0.180)
}

extension Color {
    static let inkPaper = InkPalette.paper
    static let inkStroke = InkPalette.ink
    static let inkSeal = InkPalette.seal
}

struct InkDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.inkStroke.opacity(0.15))
            .frame(height: 0.5)
    }
}
"""#

    static let sampleStoreSwift = #"""
import Foundation

// MARK: - 便签数据

struct InkNote: Identifiable, Codable, Equatable {
    let id: UUID
    var text: String
    var createdAt: Date

    init(id: UUID = UUID(), text: String, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

@MainActor
final class InkStore: ObservableObject {
    @Published private(set) var notes: [InkNote] = [
        InkNote(text: "在手机上也能改代码"),
        InkNote(text: "点右上角大纲跳到想看的方法")
    ]

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        notes.insert(InkNote(text: trimmed), at: 0)
    }

    func remove(at offsets: IndexSet) {
        notes.remove(atOffsets: offsets)
    }
}
"""#

    static let sampleBoardSwift = #"""
import SwiftUI

// MARK: - 墨板页面

struct InkBoard: View {
    @EnvironmentObject private var store: InkStore
    @State private var draft: String = ""
    @State private var showSettings = false

    var body: some View {
        NavigationView {
            ZStack {
                Color.inkPaper.ignoresSafeArea()
                VStack(spacing: 0) {
                    header
                    InkDivider()
                    list
                    composer
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showSettings) {
                settingsSheet
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: 顶部

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("墨板")
                    .font(.system(size: 28, weight: .semibold, design: .serif))
                    .foregroundColor(.inkStroke)
                Text("今天写下 \(store.notes.count) 条")
                    .font(.system(size: 12))
                    .foregroundColor(.inkStroke.opacity(0.55))
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Text("设置")
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .overlay(
                        Capsule().stroke(Color.inkStroke.opacity(0.25), lineWidth: 1)
                    )
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: 列表

    private var list: some View {
        List {
            ForEach(store.notes) { note in
                VStack(alignment: .leading, spacing: 5) {
                    Text(note.text)
                        .font(.system(size: 15))
                        .foregroundColor(.inkStroke)
                    Text(note.createdAt, style: .time)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.inkStroke.opacity(0.45))
                }
                .listRowBackground(Color.clear)
            }
            .onDelete { offsets in
                store.remove(at: offsets)
            }
        }
        .listStyle(.plain)
        .background(Color.clear)
    }

    // MARK: 输入

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("写点什么⋯", text: $draft)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white.opacity(0.55))
                )
            Button {
                store.add(draft)
                draft = ""
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(10)
                    .background(Circle().fill(Color.inkSeal))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.inkPaper)
    }

    // MARK: 设置

    private var settingsSheet: some View {
        NavigationView {
            List {
                Section(header: Text("关于")) {
                    Text("墨板是墨码内置的示例工程，用来体验编辑器、大纲和差异对比。")
                        .font(.system(size: 13))
                }
                Section(header: Text("可以试试")) {
                    Text("• 改一句话，看行级 Diff")
                    Text("• 打开右上角大纲跳转 MARK")
                    Text("• 用片段栏插入一段 SwiftUI 模板")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { showSettings = false }
                }
            }
        }
    }
}

struct InkBoard_Previews: PreviewProvider {
    static var previews: some View {
        InkBoard().environmentObject(InkStore())
    }
}
"""#
}
